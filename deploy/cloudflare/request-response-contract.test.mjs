import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';

const source = await readFile(new URL('./insightflow-api.js', import.meta.url), 'utf8');
const moduleUrl = `data:text/javascript,${encodeURIComponent(source)}`;
const { default: worker } = await import(moduleUrl);

function envWith(fetchImpl) {
  const calls = [];
  return {
    calls,
    env: {
      ORACLE_VPC: {
        async fetch(request) {
          calls.push(request);
          return fetchImpl(request);
        },
      },
    },
  };
}

test('forwards streamed request bodies and preserves upstream response metadata', async () => {
  const { calls, env } = envWith(async () =>
    new Response('csv-row\r\n', {
      status: 206,
      headers: {
        'Content-Type': 'text/csv; charset=utf-8',
        'Content-Range': 'bytes 0-7/8',
        'X-Request-Trace': 'trace-test-only',
      },
    }),
  );

  const response = await worker.fetch(
    new Request('https://insightflow-api.jaiphotoshoot.workers.dev/v1/upload?chunk=1', {
      method: 'POST',
      headers: {
        Authorization: 'Bearer test-token',
        'Content-Type': 'application/octet-stream',
      },
      body: 'streamed-test-payload',
    }),
    env,
  );

  assert.equal(calls.length, 1);
  assert.equal(calls[0].method, 'POST');
  assert.equal(calls[0].url, 'http://127.0.0.1:8000/v1/upload?chunk=1');
  assert.equal(calls[0].headers.get('Authorization'), 'Bearer test-token');
  assert.equal(await calls[0].text(), 'streamed-test-payload');
  assert.equal(response.status, 206);
  assert.equal(response.headers.get('Content-Type'), 'text/csv; charset=utf-8');
  assert.equal(response.headers.get('Content-Range'), 'bytes 0-7/8');
  assert.equal(response.headers.get('X-Request-Trace'), 'trace-test-only');
  assert.equal(await response.text(), 'csv-row\r\n');
});

test('sanitizes upstream binding failures and does not expose internal details', async () => {
  const { env } = envWith(async () => {
    throw new Error('private tunnel address and credentials must not leak');
  });

  const response = await worker.fetch(
    new Request('https://insightflow-api.jaiphotoshoot.workers.dev/v1/health'),
    env,
  );

  assert.equal(response.status, 502);
  const body = await response.text();
  assert.equal(body, 'InsightFlow API gateway unavailable');
  assert.doesNotMatch(body, /private tunnel|credentials|127\.0\.0\.1/);
});
