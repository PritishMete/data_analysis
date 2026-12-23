const assert = require('node:assert/strict');
const {readFileSync} = require('node:fs');
const {test} = require('node:test');
const vm = require('node:vm');
const html = readFileSync(__dirname + '/../web/index.html', 'utf8');
const startup = html.slice(html.indexOf('var flutterStarted'), html.lastIndexOf('</script>'));

function browser(height) {
  const events = {};
  const children = [];
  const target = {addEventListener(name, fn) { events[name] = fn; }};
  const viewport = {...target, height, scale: 1};
  const document = {
    ...target, documentElement: {classList: {add() {}, toggle() {}}},
    createElement() { return {style: {}, remove() {children.splice(children.indexOf(this), 1);}}; },
    body: {appendChild(el) {children.push(el);}}, head: {appendChild() {}},
  };
  vm.runInNewContext(startup, {
    document, window: {...target, visualViewport: viewport, __insightFlowTopLevel: true},
    requestAnimationFrame(fn) { fn(); },
    setTimeout(fn) { events.timeout = fn; }, clearTimeout() { delete events.timeout; },
  });
  return {children, events, viewport, style: children[0].style};
}

test('zero height on startup or resume cannot collapse the Flutter host', () => {
  const {events, viewport, style} = browser(0);
  assert.equal(style.maxHeight, '');
  viewport.height = 795;
  events.pageshow();
  assert.equal(style.maxHeight, '795px');
  viewport.height = 0;
  events.resize();
  assert.equal(style.maxHeight, '');
  viewport.height = 495;
  events.visibilitychange();
  assert.equal(style.maxHeight, '495px');
  viewport.scale = 2;
  events.resize();
  assert.equal(style.maxHeight, '');
});

test('stalled startup offers a retry that disappears on the first frame', () => {
  const {events, children} = browser(795);
  events.timeout();
  assert.equal(children.at(-1).id, 'insightflow-retry');
  events['flutter-first-frame']();
  assert.equal(children.length, 1);
  assert.equal(events.timeout, undefined);
});

test('generated Flutter config loads the preloaded release bundle', () => {
  const source = readFileSync(__dirname + '/../web/flutter_bootstrap.js', 'utf8')
    .replace('{{flutter_js}}', '').replace('{{flutter_build_config}}', '')
    .replace('{{flutter_service_worker_version}}', 'null');
  const entry = {mainJsPath: 'main.dart.js'};
  const document = {getElementById() {return {};}, currentScript: {
    src: 'https://example.test/flutter_bootstrap.js?build=abc123'
  }};
  vm.runInNewContext(source, {URL, document, _flutter: {
    buildConfig: {builds: [entry]}, loader: {load() {}}
  }});
  assert.equal(entry.mainJsPath, 'main.dart.js?build=abc123');
  assert.ok(html.replaceAll('__INSIGHTFLOW_BUILD_COMMIT__', 'abc123').includes('href="' + entry.mainJsPath + '"'));
});
