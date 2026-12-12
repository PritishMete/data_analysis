import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';

const source = await readFile(new URL('../deploy/cloudflare/insightflow-api.js', import.meta.url), 'utf8');
const { default: worker } = await import('data:text/javascript;base64,' + Buffer.from(source).toString('base64'));
const gateway = 'https://api.example.test';
const unsubscribePath = '/v1/authz/email/unsubscribe';

test('the gateway forwards unsubscribe confirmation forms and rejects unrelated origins', async (t) => {
  // Node requires a duplex flag for forwarded request streams. Workers supplies it.
  const NodeRequest = globalThis.Request;
  t.mock.method(globalThis, 'Request', function (input, init) {
    return new NodeRequest(input, { ...init, duplex: 'half' });
  });
  const received = [];
  t.mock.method(globalThis, 'fetch', async (request) => {
    received.push({ path: new URL(request.url).pathname, body: await request.text() });
    return new Response('accepted');
  });

  function post(path, origin) {
    return worker.fetch(new Request(gateway + path, {
      method: 'POST',
      headers: { Origin: origin },
      body: new URLSearchParams({ token: 'test-token' }),
    }));
  }

  assert.equal((await post(unsubscribePath, gateway)).status, 200);
  assert.equal((await post(unsubscribePath, 'null')).status, 200);
  assert.equal((await post(unsubscribePath, 'https://unrelated.example.test')).status, 403);
  assert.equal((await post('/v1/authz/profile/me', gateway)).status, 403);
  assert.equal((await post('/v1/authz/profile/me', 'null')).status, 403);
  assert.deepEqual(received, [
    { path: unsubscribePath, body: 'token=test-token' },
    { path: unsubscribePath, body: 'token=test-token' },
  ]);
});
