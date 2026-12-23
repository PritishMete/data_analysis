// Private, in-memory panel. Never copy grants, codes, notes or balances to chat or storage.
(() => {
  'use strict';
  const app = window.Telegram?.WebApp;
  const el = id => document.getElementById(id);
  const status = text => { el('status').textContent = text; };
  const endpoint = 'https://insightflow-api.jaiphotoshoot.workers.dev/v1/telegram/expenses';
  const errors = {
    reopen: 'Close this panel and use /expenses in your private bot chat to reopen it.',
    unpaired: 'This account is no longer paired. Check the linked account.',
    expired: 'The code expired. Request a new one.',
    wait: 'Please wait before requesting another code.',
    invalid_code: 'Incorrect code. Check the latest email.',
    invalid: 'Enter a note, for example -80 lunch.',
    limit: 'Daily test limit reached. Try again after midnight UTC.',
    unavailable: 'Could not confirm the result. Check your balance before retrying a save.',
  };
  if (!app?.initData || !app.isVersionAtLeast('8.0')) {
    status('Open this panel from /expenses in an updated Telegram app.');
    return;
  }

  let grant, challenge, confirmation, deadline = 0, generation = 0;
  let busy = false, renewing = false;
  let retryAt = 0, hourlyLimit = false;
  function refreshRequest() {
    if (grant) return;
    const button = el('request');
    const left = Math.max(0, Math.ceil((retryAt - Date.now()) / 1000));
    button.disabled = busy || left > 0;
    if (!left) {
      button.textContent = challenge ? 'Send a new code' : 'Email me a code';
      return;
    }
    const label = hourlyLimit ? 'Hourly limit · retry in ' : 'New code in ';
    button.textContent = label + Math.floor(left / 60) + ':' + String(left % 60).padStart(2, '0');
  }

  function setWait(reply) {
    if (!Number.isInteger(reply.retry_after) || reply.retry_after < 0) return;
    retryAt = Date.now() + reply.retry_after * 1000;
    hourlyLimit = reply.hourly_limit === true;
    refreshRequest();
  }
  const visible = () => app.isActive === true && !document.hidden && navigator.onLine;
  const valid = () => visible() && Date.now() < deadline;
  const disable = off => {
    for (const button of document.querySelectorAll('button')) {
      if (button.id !== 'lock') button.disabled = off;
    }
    refreshRequest();
  };

  async function api(data) {
    const controller = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 25000);
    try {
      const response = await fetch(endpoint, {
        method: 'POST', headers: {'Content-Type': 'application/json'},
        body: JSON.stringify(data), cache: 'no-store', credentials: 'omit',
        redirect: 'error', referrerPolicy: 'no-referrer', keepalive: data.action === 'lock',
        signal: controller.signal,
      });
      const reply = await response.json();
      return response.ok || reply.error ? reply : {error: 'unavailable'};
    } catch {
      return {error: 'unavailable'};
    } finally {
      clearTimeout(timeout);
    }
  }

  function reset(reason) {
    const old = grant;
    generation++;
    grant = challenge = confirmation = null;
    deadline = 0;
    busy = renewing = false;
    el('code').value = el('note').value = el('message').textContent = '';
    for (const id of ['verify','lock','sheet','review','confirm']) el(id).hidden = true;
    el('access').hidden = false;
    el('request').className = '';
    disable(false);
    status(reason);
    if (old) void api({action: 'lock', grant: old});
  }

  function leave() {
    // Switching to mail to collect a code before verification is safe.
    el('code').value = '';
    if (grant || (challenge && busy)) reset('Locked. Request a new code to continue.');
  }

  async function maintain() {
    if (!grant) return;
    if (!valid()) return leave();
    if (renewing || deadline - Date.now() > 120000) return;
    const epoch = generation, start = Date.now();
    renewing = true;
    const reply = await api({action: 'renew', grant});
    if (epoch !== generation) return;
    renewing = false;
    if (!valid() || reply.seconds !== 300) return leave();
    deadline = start + 300000;
  }

  async function run(action, extra = {}) {
    if (busy || !visible() || (action === 'request' && Date.now() < retryAt)) return;
    if (action === 'command' && (!grant || !valid())) return leave();
    const epoch = generation, start = Date.now();
    busy = true;
    disable(true);
    status('Working…');
    const reply = await api({action, ...extra, ...(grant ? {grant} : {})});
    if (epoch !== generation || (action === 'verify' && !visible())) {
      if (reply.grant) void api({action: 'lock', grant: reply.grant});
      if (epoch === generation) reset('Locked. Request a new code.');
      return;
    }
    busy = false;
    disable(false);
    if (action === 'request') {
      setWait(reply);
      if (reply.error === 'wait' && reply.retry_after > 0) {
        return status(challenge ? 'You can still enter the code already sent.' :
          (hourlyLimit ? 'Five codes have been sent this hour.' : 'A code was requested recently.'));
      }
      if (challenge && reply.error === 'reopen') {
        return status('Enter the current code. To request a new one, reopen the panel from Telegram.');
      }
    }
    if (reply.error === 'locked') return reset('Locked. Request a new code.');
    if (grant && !valid()) return leave();
    if (['expired','unpaired','reopen'].includes(reply.error)) return reset(errors[reply.error]);
    if (reply.error) return status(errors[reply.error] || errors.unavailable);
    status('');
    if (action === 'request') {
      if (![6,8,10].includes(reply.digits) || !reply.challenge) return reset(errors.unavailable);
      challenge = reply.challenge;
      el('code').value = '';
      el('length').textContent = reply.digits + '-digit code · valid for five minutes';
      el('code').minLength = el('code').maxLength = reply.digits;
      el('verify').hidden = false;
      refreshRequest();
      el('request').className = 'secondary';
      el('code').focus();
    } else if (action === 'verify') {
      if (!reply.grant || reply.seconds !== 300) return reset(errors.unavailable);
      challenge = null;
      grant = reply.grant;
      deadline = start + 300000;
      el('code').value = '';
      el('access').hidden = el('verify').hidden = true;
      el('lock').hidden = el('sheet').hidden = el('editor').hidden = false;
      status('Unlocked while this panel stays open.');
    } else {
      if (typeof reply.message !== 'string') return reset(errors.unavailable);
      confirmation = reply.confirmation;
      el('review').hidden = false;
      el('message').textContent = reply.message;
      el('confirm').hidden = !confirmation;
      el('editor').hidden = !!confirmation;
      if (reply.message.startsWith('Saved ') || extra.text === '/cancel') el('note').value = '';
      window.scrollTo(0,0);
    }
  }

  el('request').onclick = () => run('request', {initData: app.initData});
  el('verify').onsubmit = event => {
    event.preventDefault();
    const code = el('code').value;
    el('code').value = '';
    if (challenge) void run('verify', {challenge, code});
  };
  el('balance').onclick = () => run('command', {text: '/balance'});
  el('preview').onclick = () => {
    const text = el('note').value.trim();
    if (!text || /^\/save\b/i.test(text)) return status(errors.invalid);
    return run('command', {text});
  };
  el('save').onclick = () => confirmation && run('command', {text: '/save ' + confirmation});
  el('cancel').onclick = () => run('command', {text: '/cancel'});
  el('lock').onclick = leave;
  app.onEvent('deactivated', leave);
  app.onEvent('activated', maintain);
  document.addEventListener('visibilitychange', () => document.hidden ? leave() : maintain());
  // Keyboard focus can move to Telegram controls or the surrounding browser
  // while the Mini App stays active and visible. Blur alone is not an exit.
  window.addEventListener('blur', () => { if (!visible()) leave(); });
  document.addEventListener('freeze', leave);
  for (const name of ['offline','pagehide']) window.addEventListener(name, leave);
  setInterval(() => { if (el('request').disabled && !busy && !grant) refreshRequest(); }, 1000);
  setInterval(maintain, 15000);
  reset('');
  app.ready();
  app.expand();
})();
