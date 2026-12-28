# InsightFlow Production Security Phase 32

Previous commit: `a44f7e074f2ca0bb0e4cfe23d708862502437b55`  
Branch: `codex/database-privilege-reconciliation`

## Summary

Phase 32 adds a fail-closed hosted fixture planner and documents the isolated test-environment procedure. It maps all eight existing RBAC identities without introducing roles or provisioning any hosted account. The production Supabase project is explicitly rejected, unknown projects are rejected unless allowlisted, and no mutation is performed by the tooling.

## Environment findings

- Supabase project `zfdgwnipdyrpbardqoql` remains treated as production; no isolated project was established.
- AWS has a production Lambda console session but no isolated transaction target or test workspace.
- Oracle remains blocked by console DNS/access failure.
- The 183-endpoint evidence inventory remains 5 Verified, 92 Partially Verified, 86 Unverified.

## Implementation and tests

- `scripts/security/hosted/fixtures.py`: target validation and deterministic eight-role planning; no provider calls.
- `tests/test_hosted_preflight.py`: production/unknown target rejection and complete role-plan regression tests.
- `docs/security/HOSTED_TEST_ENVIRONMENT.md`: owner setup, identity matrix and cleanup procedure.

Command:

```text
python -m pytest tests/test_hosted_preflight.py -q --tb=short
```

Result: `6 passed, 0 failed, 0 skipped, 0 errors`.

## Remaining approvals and blockers

1. Supabase owner must identify or approve an isolated non-production project and allowlist its project reference.
2. Owner must approve synthetic identity creation and cleanup in that project.
3. AWS owner must provide an isolated function/database workspace and least-privilege test identity.
4. Oracle owner must restore Console or approved SSH/VPN recovery access.

No production SQL, RLS, IAM, data, credentials, infrastructure or deployment changes were made. Full platform readiness remains **NO-GO**.
