const {test} = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const path = require('node:path');

function panel() {
  const html = fs.readFileSync(path.join(__dirname, '../web/telegram-expenses.html'), 'utf8');
  const elements = {};
  const events = {};
  const sent = [];
  const el = id => {
    assert.ok(html.includes('id="' + id + '"'));
    return elements[id] ??= {focus() {}};
  };
  let now = 0;
  const app = {
    initData:'example', isVersionAtLeast: () => true, isActive:true,
    ready() {}, expand() {}, onEvent(name, fn) { events[name] = fn; },
  };
  const document = {
    hidden:false, getElementById:el, querySelectorAll() { return []; },
    addEventListener(name, fn) { events[name] = fn; },
  };
  const window = {Telegram: {WebApp:app}, scrollTo(){}, addEventListener:document.addEventListener};
  const replies = {
    request:{challenge:'only for test', digits:8},
    verify:{grant:'test grant', seconds:300},
    command:{message:'test balance'},
    renew:{seconds:300}, lock:{error:'locked'},
  };
  const fetch = async (_url, options) => {
    const data = JSON.parse(options.body);
    sent.push(data);
    return {ok:true, json: () => replies[data.action]};
  };
  const tick = () => new Promise(resolve => setImmediate(resolve));
  vm.runInNewContext(fs.readFileSync(path.join(__dirname, '../web/telegram-expenses.js'),'utf8'), {
    document, window, navigator:{onLine:true}, setTimeout, clearTimeout, fetch, AbortController,
    setInterval:(fn, ms) => {events[ms === 1000 ? 'countdown' : 'tick'] = fn;}, Date:{now: () => now},
  });
  async function unlock() {
    await el('request').onclick();
    events.blur();
    el('code').value = '12345678';
    el('verify').onsubmit({preventDefault() {}});
    await tick();
    assert.equal(el('sheet').hidden,false);
    assert.equal(el('code').value,'');
  }
  return {app, document, events, sent, el, unlock, replies, tick, advance(ms) {now+=ms;}};
}

for (const event of ['deactivated','freeze','pagehide','visibilitychange','offline']) {
  test(event + ' immediately clears secrets and stops renewals', async () => {
    const p = panel();
    await p.unlock();
    await p.el('balance').onclick();
    p.el('note').value = 'test';
    if (event === 'visibilitychange') p.document.hidden = true;
    p.events[event]();
    assert.equal(p.el('sheet').hidden,true);
    assert.equal(p.el('message').textContent,'');
    assert.equal(p.el('note').value,'');
    assert.equal(p.sent.at(-1).action,'lock');
    p.advance(200000);
    await p.events.tick();
    assert.equal(p.sent.filter(r => r.action === 'renew').length,0);
  });
}

test('visible session renews beyond five minutes, sleep past expiry locks', async () => {
  const p = panel();
  await p.unlock();
  p.advance(185000);
  await p.events.tick();
  p.advance(140000);
  await p.events.tick();
  await p.el('balance').onclick();
  assert.equal(p.el('message').textContent,'test balance');
  assert.equal(p.sent.filter(r => r.action === 'renew').length,1);
  p.advance(310000);
  await p.events.tick();
  assert.equal(p.el('sheet').hidden,true);
});

test('late balance cannot restore a hidden sheet', async () => {
  const p = panel();
  await p.unlock();
  const late = p.el('balance').onclick();
  p.events.deactivated();
  await late;
  assert.equal(p.el('sheet').hidden,true);
  assert.equal(p.el('message').textContent,'');
});

test('a late verification is revoked when switching away', async () => {
  const p = panel();
  await p.el('request').onclick();
  p.el('verify').onsubmit({preventDefault() {}});
  p.events.deactivated();
  await p.tick();
  assert.equal(p.sent.at(-1).action,'lock');
  assert.equal(p.el('sheet').hidden,true);
});

test('review requires explicit save', async () => {
  const p = panel();
  await p.unlock();
  p.el('note').value = '-5 demo';
  p.replies.command = {message:'Preview',confirmation:'ABCDEF12'};
  await p.el('preview').onclick();
  assert.equal(p.el('confirm').hidden,false);
  assert.equal(p.sent.at(-1).text,'-5 demo');
  p.replies.command = {message:'Saved 1 entry'};
  await p.el('save').onclick();
  assert.equal(p.sent.at(-1).text,'/save ABCDEF12');
  assert.equal(p.el('confirm').hidden,true);
  assert.equal(p.el('note').value,'');
});

test('visible focus changes during and after unlock do not revoke access', async () => {
  const p = panel();
  await p.el('request').onclick();
  p.el('code').value = '12345678';
  p.el('verify').onsubmit({preventDefault() {}});
  p.events.blur();
  await p.tick();
  p.el('note').value = '-20 tea';
  p.events.blur();
  assert.equal(p.el('sheet').hidden, false);
  assert.equal(p.el('note').value, '-20 tea');
  assert.equal(p.sent.filter(r => r.action === 'lock').length, 0);
  p.app.isActive = false;
  p.events.blur();
  assert.equal(p.el('sheet').hidden, true);
  assert.equal(p.sent.at(-1).action, 'lock');
});

test('countdown keeps verification available and survives a manual lock', async () => {
  const p = panel();
  p.replies.request.retry_after = 58;
  await p.el('request').onclick();
  assert.equal(p.el('request').textContent, 'New code in 0:58');
  assert.equal(p.el('request').disabled, true);
  await p.el('request').onclick();
  assert.equal(p.sent.length, 1);
  p.el('code').value = '12345678';
  p.el('verify').onsubmit({preventDefault() {}});
  await p.tick();
  assert.equal(p.el('sheet').hidden, false);
  p.advance(57000);
  p.el('lock').onclick();
  assert.equal(p.el('request').textContent, 'New code in 0:01');
  p.advance(1000);
  p.events.countdown();
  assert.equal(p.el('request').disabled, false);
  assert.equal(p.el('request').textContent, 'Email me a code');
});

test('hourly wait and short resend wait use the server duration', async () => {
  const p = panel();
  p.replies.request = {error:'wait', retry_after: 607, hourly_limit: true};
  await p.el('request').onclick();
  assert.equal(p.el('request').textContent, 'Hourly limit · retry in 10:07');
  p.advance(607000);
  p.events.countdown();
  assert.equal(p.el('request').disabled, false);
  p.replies.request = {error:'wait',retry_after: 31,hourly_limit:false};
  await p.el('request').onclick();
  assert.equal(p.el('request').textContent, 'New code in 0:31');
});
