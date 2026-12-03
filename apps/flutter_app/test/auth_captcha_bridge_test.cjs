const assert = require("node:assert/strict");
const { test } = require("node:test");
const vm = require("node:vm");
const fs = require("node:fs");
const path = require("node:path");
const source = fs.readFileSync(path.join(__dirname, "../web/auth_captcha.js"), "utf8");

function setup() {
  let callbacks;
  let removed = 0;
  let currentDialog;
  class Element {
    constructor(tag) { this.tag = tag; this.style = {}; this.listeners = {}; this.children = []; this.open = false; }
    setAttribute() {}
    append(...children) { this.children.push(...children); }
    appendChild(child) { this.children.push(child); }
    remove() {}
    addEventListener(type, listener) { this.listeners[type] = listener; }
    showModal() { this.open = true; currentDialog = this; }
    close() { this.open = false; }
    focus() {}
  }
  const document = {
    activeElement: new Element("input"),
    createElement: tag => new Element(tag),
    body: new Element("body"), head: new Element("head"),
  };
  const window = {
    innerWidth: 1440, setTimeout, clearTimeout,
    turnstile: {
      render: (_, options) => { callbacks = options; return "widget"; },
      remove: () => { removed++; },
    },
  };
  vm.runInNewContext(source, { window, document, Promise, Error, Object });
  return { request: window.InsightFlowAuthCaptcha.request, options: () => callbacks,
    dialog: () => currentDialog, removed: () => removed };
}

test("successful challenge returns a single fresh provider token", async () => {
  const env = setup();
  const request = env.request("configured-site-key", "password_sign_in");
  await Promise.resolve();
  assert.equal(env.dialog().open, true);
  assert.equal(env.options().action, "password_sign_in");
  env.options().callback("fresh-token");
  assert.equal(await request, "fresh-token");
  assert.equal(env.dialog().open, false);
  assert.equal(env.removed(), 1);
});

test("cancel and provider failure never return a usable token", async () => {
  const env = setup();
  const cancelled = env.request("configured-site-key", "sign_up");
  await Promise.resolve();
  env.dialog().listeners.cancel({ preventDefault() {} });
  assert.equal(await cancelled, "");
  const failed = env.request("configured-site-key", "google_sign_in");
  await Promise.resolve();
  env.options()["error-callback"]();
  await assert.rejects(failed, /CAPTCHA verification unavailable/);
});
