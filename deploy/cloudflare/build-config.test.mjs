import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';

const readme = await readFile(new URL('./README.md', import.meta.url), 'utf8');
const wrangler = await readFile(new URL('./wrangler.toml', import.meta.url), 'utf8');

function documentedBuildCommand() {
  const match = readme.match(/```sh\r?\n([^\r\n]+)\r?\n```/);
  assert.ok(match, 'README must document the Cloudflare build command');
  return match[1];
}

test('documented build command copies the configured Wrangler entry point', async () => {
  const entryPoint = wrangler.match(/^main\s*=\s*"([^"]+)"$/m)?.[1];
  assert.ok(entryPoint, 'wrangler.toml must define a main entry point');

  const command = documentedBuildCommand();
  assert.match(
    command,
    new RegExp(`cp deploy/cloudflare/insightflow-api\\.js ${entryPoint}\\b`),
  );
  assert.match(command, /cp deploy\/cloudflare\/wrangler\.toml wrangler\.toml/);
  const localEntry = await readFile(new URL(entryPoint, import.meta.url), 'utf8');
  assert.match(localEntry, /export\s*\{\s*default\s*\}\s*from\s*['"]\.\/insightflow-api\.js['"]/);
});

test('repository-root entrypoint resolves the canonical gateway when a preview stages the alternate filename', async () => {
  const entryPoint = wrangler.match(/^main\s*=\s*"([^"]+)"$/m)?.[1];
  assert.ok(entryPoint);
  const rootEntry = await readFile(new URL('../../' + entryPoint, import.meta.url), 'utf8');
  assert.match(rootEntry, /export\s*\{\s*default\s*\}\s*from\s*['"]\.\/deploy\/cloudflare\/insightflow-api\.js['"]/);
});
