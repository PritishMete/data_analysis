# InsightFlow Production Security Phase 36

Previous commit: `59df4a52b87f4a4c283e2050c738154c12add250`  
Branch: `codex/database-privilege-reconciliation`

## Batch 1 summary

Twenty-five high-risk registered routes were selected from management, diagnostics, identity, invitations, grants and delegation. The selection is recorded in `docs/security/phase36_batch1.json` with the real test function, current classification and explicit missing evidence for each route.

The batch deliberately reuses existing real FastAPI/PostgreSQL route tests and does not claim that a shared loop verifies every scenario for every endpoint.

## Selected endpoints

The 25 routes cover management assignments/audit/locations/overview/people/sections, location and section mutations, admin audit/export/overview/search/users/timeline, diagnostic events/sessions/claims, management overview, self identity and membership, invitation pending/revoke, resource grants and delegations. Each record has a unique method/path, test reference and gap in `phase36_batch1.json`.

## Evidence disposition

All 25 remain **Partially Verified**. Existing tests provide actual HTTP/database evidence including positive role access, anonymous denial, foreign-workspace denial, disabled/revoked membership behavior, scoped response assertions, and mutation snapshots for selected workflows. Remaining gaps are endpoint-specific employee/viewer cases, foreign branch/resource permutations, expiry/reassignment, complete transaction-failure snapshots, and hosted provider evidence.

No endpoint was promoted to Verified and no defect was reproduced. No production code, Supabase policy, IAM setting, credential, Oracle resource or deployment was changed.

## Tests

```text
python -m pytest tests/test_phase36_batch_manifest.py -q --tb=short
```

Result: `1 passed, 0 failed, 0 skipped, 0 errors`.

The existing disposable PostgreSQL route suite was not repeated; its latest Phase 35 result remains `25 passed, 0 failed, 0 skipped`. The manifest test validates traceability, not authorization behavior.

## Inventory comparison

| Classification | Phase 35 | Phase 36 |
|---|---:|---:|
| Verified | 5 | 5 |
| Partially Verified | 92 | 92 |
| Unverified | 86 | 86 |
| Confirmed Defect | 0 | 0 |
| Total | 183 | 183 |

## Remaining blockers and release decision

The other 158 endpoints still require their own endpoint-specific evidence or have explicit gaps in the authoritative inventory. Hosted Supabase authenticated RLS, deployed AWS transactions and Oracle host verification remain incomplete. Full production readiness remains **NO-GO**.
