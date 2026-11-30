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

test('forwards deterministic chunked uploads and streamed downloads intact', async () => {
  const chunks = ['chunk-one\n', 'chunk-two\n', 'chunk-three\n'];
  const responseChunks = ['download-one\n', 'download-two\n'];
  const encoder = new TextEncoder();
  const { calls, env } = envWith(async () => {
    const responseStream = new ReadableStream({
      start(controller) {
        for (const chunk of responseChunks) controller.enqueue(encoder.encode(chunk));
        controller.close();
      },
    });
    return new Response(responseStream, {
      status: 200,
      headers: {
        'Content-Type': 'text/plain; charset=utf-8',
        'X-Stream-Test': 'chunked',
      },
    });
  });
  const requestStream = new ReadableStream({
    start(controller) {
      for (const chunk of chunks) controller.enqueue(encoder.encode(chunk));
      controller.close();
    },
  });

  const response = await worker.fetch(
    new Request('https://insightflow-api.jaiphotoshoot.workers.dev/v1/stream?part=7', {
      method: 'POST',
      headers: {
        Authorization: 'Bearer chunked-test-token',
        'X-InsightFlow-Dataset-ID': 'dataset-test',
      },
      body: requestStream,
      duplex: 'half',
    }),
    env,
  );

  assert.equal(calls.length, 1);
  assert.equal(calls[0].method, 'POST');
  assert.equal(calls[0].url, 'http://127.0.0.1:8000/v1/stream?part=7');
  assert.equal(calls[0].headers.get('Authorization'), 'Bearer chunked-test-token');
  assert.equal(calls[0].headers.get('X-InsightFlow-Dataset-ID'), 'dataset-test');
  assert.equal(await calls[0].text(), chunks.join(''));
  assert.equal(response.status, 200);
  assert.equal(response.headers.get('Content-Type'), 'text/plain; charset=utf-8');
  assert.equal(response.headers.get('X-Stream-Test'), 'chunked');
  assert.equal(await response.text(), responseChunks.join(''));
});
