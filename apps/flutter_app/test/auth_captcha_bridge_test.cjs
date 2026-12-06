const assert = require("node:assert/strict");
const { test } = require("node:test");
const vm = require("node:vm");
const fs = require("node:fs");
const path = require("node:path");
const source = fs.readFileSync(path.join(__dirname, "../web/auth_captcha.js"), "utf8");
const flush = () => new Promise(resolve => setImmediate(resolve));

function setup({width = 1440, preload = true, renderThrows = false, synchronousToken} = {}) {
  let callbacks;
  let removed = 0;
  let focused = 0;
  let currentDialog;
  let nextTimer = 0;
  const timers = new Map();
  class Element {
    constructor(tag) {
      this.tag = tag; this.style = {}; this.listeners = {};
      this.children = []; this.open = false; this.removed = false;
    }
    setAttribute() {}
    append(...children) { this.children.push(...children); }
    appendChild(child) { this.children.push(child); }
    remove() { this.removed = true; }
    addEventListener(type, listener) { this.listeners[type] = listener; }
    showModal() { this.open = true; currentDialog = this; }
    close() { this.open = false; }
    focus() { focused++; }
  }
  const document = {
    activeElement: new Element("input"),
    createElement: tag => new Element(tag),
    body: new Element("body"), head: new Element("head"),
  };
  const provider = {
    render: (_, options) => {
      callbacks = options;
      if (renderThrows) throw new Error("render failed");
      if (synchronousToken !== undefined) options.callback(synchronousToken);
      return "widget";
    },
    remove: () => { removed++; },
  };
  const window = {
    innerWidth: width,
    setTimeout: (fn, delay) => {
      const id = ++nextTimer;
      timers.set(id, {fn, delay});
      return id;
    },
    clearTimeout: id => timers.delete(id),
    turnstile: preload ? provider : undefined,
  };
  vm.runInNewContext(source, { window, document, Promise, Error, Object });
  return {
    request: window.InsightFlowAuthCaptcha.request,
    requestOutcome: window.InsightFlowAuthCaptcha.requestOutcome,
    options: () => callbacks,
    dialog: () => currentDialog,
    removed: () => removed,
    focused: () => focused,
    timers: () => timers.size,
    scripts: () => document.head.children,
    installProvider: () => { window.turnstile = provider; },
    expire: delay => {
      for (const [id, timer] of [...timers]) {
        if (timer.delay === delay) {
          timers.delete(id);
          timer.fn();
        }
      }
    },
  };
}

test("successful challenge returns a fresh token and restores focus", async () => {
  const env = setup();
  const request = env.request("configured-site-key", "password_sign_in");
  await flush();
  assert.equal(env.dialog().open, true);
  assert.equal(env.options().action, "password_sign_in");
  assert.equal(env.options().size, "normal");
  env.options().callback("fresh-token");
  assert.equal(await request, "fresh-token");
  assert.equal(env.dialog().open, false);
  assert.equal(env.dialog().removed, true);
  assert.equal(env.removed(), 1);
  assert.equal(env.focused(), 1);
  assert.equal(env.timers(), 0);
});

test("cancel, close and provider failure never return a usable token", async () => {
  const env = setup();
  const cancelled = env.request("configured-site-key", "sign_up");
  await flush();
  const stale = env.options();
  env.dialog().listeners.cancel({ preventDefault() {} });
  assert.equal(await cancelled, "");
  const closed = env.request("configured-site-key", "sign_up");
  await flush();
  stale.callback("old-token");
  assert.equal(env.dialog().open, true);
  env.dialog().listeners.close();
  assert.equal(await closed, "");
  const failed = env.request("configured-site-key", "google_sign_in");
  const rejection = assert.rejects(failed, /CAPTCHA verification unavailable/);
  await flush();
  env.options()["error-callback"]();
  await rejection;
  assert.equal(env.dialog().open, false);
  assert.equal(env.timers(), 0);
});

test("expiry and timeout retry once, then fail closed", async () => {
  const env = setup({width: 375});
  for (const event of ["expired-callback", "timeout-callback"]) {
    const request = env.request("configured-site-key", "google_sign_in");
    const rejection = assert.rejects(request, /CAPTCHA verification unavailable/);
    await flush();
    const old = env.options();
    assert.equal(old.size, "compact");
    old[event]();
    assert.equal(env.dialog().open, true);
    env.expire(1000);
    old.callback("stale-token");
    assert.equal(env.dialog().open, true);
    env.options()[event]();
    await rejection;
    assert.equal(env.dialog().open, false);
    assert.equal(env.timers(), 0);
  }
  const unsupported = env.request("configured-site-key", "google_sign_in");
  const rejection = assert.rejects(unsupported, /CAPTCHA verification unavailable/);
  await flush();
  env.options()["unsupported-callback"]();
  await rejection;
  const retry = env.request("configured-site-key", "google_sign_in");
  await flush();
  env.options().callback("new-token");
  assert.equal(await retry, "new-token");
});

test("transient provider errors keep the modal open and retry with a new challenge", async () => {
  const env = setup();
  const request = env.request("configured-site-key", "google_sign_in");
  await flush();
  const old = env.options();
  old["error-callback"](200500);
  assert.equal(env.dialog().open, true);
  env.expire(1000);
  old.callback("stale-token");
  assert.equal(env.dialog().open, true);
  env.options().callback("fresh-token");
  assert.equal(await request, "fresh-token");
  assert.equal(env.removed(), 2);
  assert.equal(env.timers(), 0);
});

test("configuration errors fail immediately with a safe structured reason", async () => {
  const env = setup();
  const request = env.requestOutcome("configured-site-key", "google_sign_in");
  await flush();
  env.options()["error-callback"]("110200");
  assert.deepEqual(JSON.parse(await request), {error: "110200"});
  assert.equal(env.dialog().open, false);
  assert.equal(env.timers(), 0);
});

test("stalled passive verification retries once but interactive checks retain the overall bound", async () => {
  const env = setup();
  const request = env.requestOutcome("configured-site-key", "google_sign_in");
  await flush();
  env.expire(25000);
  assert.equal(env.dialog().open, true);
  env.expire(1000);
  env.options()["before-interactive-callback"]();
  env.expire(25000);
  assert.equal(env.dialog().open, true);
  env.expire(90000);
  assert.deepEqual(JSON.parse(await request), {error: "challenge_timeout"});
  assert.equal(env.dialog().open, false);
  assert.equal(env.timers(), 0);
});

test("watchdog timeout and duplicate requests cannot continue authentication", async () => {
  const env = setup();
  const first = env.request("configured-site-key", "sign_up");
  const rejection = assert.rejects(first, /CAPTCHA verification unavailable/);
  await flush();
  await assert.rejects(env.request("configured-site-key", "google_sign_in"), /CAPTCHA request unavailable/);
  env.expire(90000);
  await rejection;
  assert.equal(env.timers(), 0);
  const retry = env.request("configured-site-key", "sign_up");
  await flush();
  env.options().callback("fresh-token");
  assert.equal(await retry, "fresh-token");
});

test("malformed tokens and action inputs fail closed", async () => {
  const env = setup();
  await assert.rejects(env.request("", "sign_up"), /CAPTCHA request unavailable/);
  await assert.rejects(env.request("configured-site-key", ["sign_up"]), /CAPTCHA request unavailable/);
  await assert.rejects(env.request("configured-site-key", "bad action"), /CAPTCHA request unavailable/);
  for (const token of ["", "   ", null, "x".repeat(2049)]) {
    const request = env.request("configured-site-key", "sign_up");
    const rejection = assert.rejects(request, /CAPTCHA verification unavailable/);
    await flush();
    env.options().callback(token);
    await rejection;
  }
});

test("provider render exceptions fail closed and release pending state", async () => {
  const env = setup({renderThrows: true});
  await assert.rejects(env.request("configured-site-key", "sign_up"), /CAPTCHA verification unavailable/);
  await assert.rejects(env.request("configured-site-key", "sign_up"), /CAPTCHA verification unavailable/);
  assert.equal(env.dialog().open, false);
  assert.equal(env.timers(), 0);
});

test("synchronous success cleans up returned widget exactly once", async () => {
  const env = setup({synchronousToken: "instant-token"});
  assert.equal(await env.request("configured-site-key", "sign_up"), "instant-token");
  assert.equal(env.removed(), 1);
  assert.equal(env.timers(), 0);
});

test("provider load timeout cannot invalidate a later attempt", async () => {
  const env = setup({preload: false});
  const first = env.request("configured-site-key", "sign_up");
  const rejection = assert.rejects(first, /CAPTCHA verification unavailable/);
  const oldScript = env.scripts()[0];
  const lateError = oldScript.onerror;
  const lateLoad = oldScript.onload;
  env.expire(15000);
  await rejection;
  assert.equal(oldScript.removed, true);
  const retry = env.request("configured-site-key", "sign_up");
  const newScript = env.scripts()[1];
  lateError();
  lateLoad();
  assert.equal(newScript.removed, false);
  env.installProvider();
  newScript.onload();
  await flush();
  env.options().callback("new-token");
  assert.equal(await retry, "new-token");
  assert.equal(env.timers(), 0);
  const next = env.request("configured-site-key", "sign_up");
  await flush();
  assert.equal(env.scripts().length, 2);
  env.options().callback("next-token");
  assert.equal(await next, "next-token");
});

test("cancel while provider is loading does not reopen an old dialog", async () => {
  const env = setup({preload: false});
  const first = env.request("configured-site-key", "sign_up");
  env.dialog().listeners.cancel({preventDefault() {}});
  assert.equal(await first, "");
  const retry = env.request("configured-site-key", "google_sign_in");
  assert.equal(env.scripts().length, 1);
  env.installProvider();
  env.scripts()[0].onload();
  await flush();
  assert.equal(env.options().action, "google_sign_in");
  env.options().callback("fresh-google-token");
  assert.equal(await retry, "fresh-google-token");
  assert.equal(env.removed(), 1);
  assert.equal(env.timers(), 0);
});
