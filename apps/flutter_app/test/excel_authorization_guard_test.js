const fs = require("fs");
const path = require("path");
const vm = require("vm");
const assert = require("assert");

const source = fs.readFileSync(
  path.join(__dirname, "..", "web", "excel_authorization_guard.js"),
  "utf8"
);

function createGuardHarness() {
  const requests = [];
  let status = 200;
  const context = {
    window: {},
    fetch: async (url, options) => {
      requests.push({ url, options });
      return { status };
    },
  };
  vm.createContext(context);
  vm.runInContext(source, context);
  return {
    window: context.window,
    requests,
    setStatus(value) { status = value; },
  };
}

async function main() {
  const harness = createGuardHarness();

  // No authorization context fails closed.
  assert.strictEqual(
    await harness.window.insightflowRequireMutationAuthorization(),
    false
  );
  assert.strictEqual(harness.requests.length, 0);

  // A separate report worksheet is protected by the workspace worksheet.create permission.
  harness.window.insightflowSetMutationAuthorization(
    "test-access-token",
    "workspace-1",
    "",
    "worksheet.create",
    "https://backend.example"
  );
  assert.strictEqual(
    await harness.window.insightflowRequireMutationAuthorization(),
    true
  );
  assert.strictEqual(harness.requests.length, 1);
  assert.strictEqual(
    harness.requests[0].url,
    "https://backend.example/v1/authz/check"
  );
  const workspaceHeaders = harness.requests[0].options.headers;
  assert.strictEqual(workspaceHeaders["X-InsightFlow-Workspace-ID"], "workspace-1");
  assert.strictEqual(workspaceHeaders["X-InsightFlow-Resource-ID"], undefined);
  const workspaceBody = JSON.parse(harness.requests[0].options.body);
  assert.strictEqual(workspaceBody.workspace_id, "workspace-1");
  assert.strictEqual(workspaceBody.action, "worksheet.create");
  assert.strictEqual(workspaceBody.resource_id, undefined);

  // Empty resource IDs must never authorize source mutations.
  harness.window.insightflowSetMutationAuthorization(
    "test-access-token",
    "workspace-1",
    "",
    "excel.mutate.original",
    "https://backend.example"
  );
  assert.strictEqual(
    await harness.window.insightflowRequireMutationAuthorization(),
    false
  );
  assert.strictEqual(harness.requests.length, 1);

  // Existing resource-scoped mutations retain the original request contract.
  harness.window.insightflowSetMutationAuthorization(
    "test-access-token",
    "workspace-1",
    "dataset-1",
    "excel.mutate.original",
    "https://backend.example"
  );
  assert.strictEqual(
    await harness.window.insightflowRequireMutationAuthorization(),
    true
  );
  const scopedRequest = harness.requests[1];
  assert.strictEqual(scopedRequest.options.headers["X-InsightFlow-Resource-ID"], "dataset-1");
  assert.strictEqual(
    JSON.parse(scopedRequest.options.body).resource_id,
    "dataset-1"
  );

  // Backend denial is still enforced.
  harness.setStatus(403);
  assert.strictEqual(
    await harness.window.insightflowRequireMutationAuthorization(),
    false
  );

  console.log("excel_authorization_guard_test: PASS");
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
