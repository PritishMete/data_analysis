import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';

const source = await readFile(new URL('./insightflow-api.js', import.meta.url), 'utf8');
const moduleUrl = `data:text/javascript,${encodeURIComponent(source)}`;
const { default: worker } = await import(moduleUrl);

function envWithRecorder() {
  const calls = [];
  return {
    calls,
    env: {
      ORACLE_VPC: {
        async fetch(request) {
          calls.push(request);
          return new Response(JSON.stringify({ ok: true }), {
            status: 200,
            headers: { 'Content-Type': 'application/json' },
          });
        },
      },
    },
  };
}

test('plaintext GET redirects before the Oracle binding is contacted', async () => {
  const { calls, env } = envWithRecorder();
  const response = await worker.fetch(
    new Request('http://insightflow-api.jaiphotoshoot.workers.dev/v1/health?check=1'),
    env,
  );

  assert.equal(response.status, 308);
  assert.equal(
    response.headers.get('Location'),
    'https://insightflow-api.jaiphotoshoot.workers.dev/v1/health?check=1',
  );
  assert.equal(calls.length, 0);
});

test('plaintext POST redirects without opening or forwarding the request body', async () => {
  const { calls, env } = envWithRecorder();
  const response = await worker.fetch(
    new Request('http://insightflow-api.jaiphotoshoot.workers.dev/v1/upload?part=2', {
      method: 'POST',
      body: 'disposable-test-body',
    }),
    env,
  );

  assert.equal(response.status, 308);
  assert.equal(
    response.headers.get('Location'),
    'https://insightflow-api.jaiphotoshoot.workers.dev/v1/upload?part=2',
  );
  assert.equal(calls.length, 0);
});

test('HTTPS requests retain routing and query strings', async () => {
  const { calls, env } = envWithRecorder();
  const response = await worker.fetch(
    new Request('https://insightflow-api.jaiphotoshoot.workers.dev/v1/health?check=1', {
      headers: { Authorization: 'Bearer test-token' },
    }),
    env,
  );

  assert.equal(response.status, 200);
  assert.equal(calls.length, 1);
  assert.equal(calls[0].url, 'http://127.0.0.1:8000/v1/health?check=1');
  assert.equal(calls[0].headers.get('Authorization'), 'Bearer test-token');
  assert.equal(calls[0].headers.get('X-Forwarded-Proto'), 'https');
});

test('HTTPS CORS preflight allows Pages and rejects other origins', async () => {
  const { calls, env } = envWithRecorder();
  const allowed = await worker.fetch(
    new Request('https://insightflow-api.jaiphotoshoot.workers.dev/v1/privacy', {
      method: 'OPTIONS',
      headers: {
        Origin: 'https://insightflow-3e8.pages.dev',
        'Access-Control-Request-Method': 'GET',
      },
    }),
    env,
  );
  const rejected = await worker.fetch(
    new Request('https://insightflow-api.jaiphotoshoot.workers.dev/v1/privacy', {
      method: 'OPTIONS',
      headers: {
        Origin: 'https://evil.example',
        'Access-Control-Request-Method': 'GET',
      },
    }),
    env,
  );

  assert.equal(allowed.status, 204);
  assert.equal(allowed.headers.get('Access-Control-Allow-Origin'), 'https://insightflow-3e8.pages.dev');
  assert.equal(rejected.status, 403);
  assert.equal(rejected.headers.get('Access-Control-Allow-Origin'), null);
  assert.equal(calls.length, 0);
});
