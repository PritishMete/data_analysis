# InsightFlow Production Security Phase 46

Starting commit: `1e53d345c0eeae81f0230d1e0f0db57bdf70e55e`  
Branch: `codex/database-privilege-reconciliation`

## Priority 0 assessment

The residual Priority 0 scenarios were mapped to the existing route tests: membership revocation and rollback, branch/organization scope, invitation role and organization boundaries, delegation issuer/recipient scope, diagnostic admin/export scope, dataset grant/publication transitions and deterministic concurrent diagnostic claim redemption.

## Runtime execution

Command:

```text
python -m pytest tests/test_phase42_endpoint_runtime.py tests/test_phase43_diagnostic_endpoints.py tests/test_authz_assignment_index_postgres.py -q --tb=short
```

Result: **33 passed, 0 failed, 0 skipped, 0 errors** in 80.95 seconds against a disposable PostgreSQL 16.16 container. The container was removed after testing.

The run included these endpoint-specific nodes among the existing suite:

- `test_diagnostic_http_endpoints_use_disposable_postgres`
- `test_diagnostic_http_claim_is_single_winner_under_concurrency`
- `test_directory_http_role_transitions_and_scope`
- `test_diagnostic_owner_http_scope_and_export`
- Phase 43 export and diagnostic-session tests
- Phase 42 management, identity and membership tests

Database assertions covered persisted sessions/events, organization and branch scope, denied foreign access, role transitions, revocation rollback, grant/delegation state and concurrent claim single-winner behavior.

## Findings

No reproducible Priority 0 bypass was found. No runtime code changes were made. Existing tests demonstrate local enforcement for the exercised scenarios, but they do not close every inventory row or prove hosted behavior.

Remaining Priority 0 gaps:

- Endpoint-specific reassignment and stale-token tests for every affected management/resource route.
- Support-admin branch reassignment and revoked support-access permutations.
- Concurrent role/grant/publication races beyond the existing diagnostic claim test.
- Full endpoint-level mutation coverage across the remaining inventory.

## Inventory

No classifications changed:

| Classification | Count |
|---|---:|
| Verified | 5 |
| Partially Verified | 92 |
| Unverified | 86 |
| Total | 183 |

Priority 1–3 work remains: broader RLS/grant review, endpoint coverage expansion, hosted Supabase and AWS transaction testing, and Oracle verification. Production readiness remains **NO-GO**.
