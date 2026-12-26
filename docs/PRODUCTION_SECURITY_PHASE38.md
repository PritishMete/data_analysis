# InsightFlow Production Security Phase 38

Previous commit: `a7b26b400dd8774b3dd375f04e0bb181f44a590b`  
Branch: `codex/database-privilege-reconciliation`

## Objective and selected endpoints

Five endpoints were selected from the original Phase 36 batch because they are sensitive management reads with organization/branch scope and membership-state enforcement:

- `GET /v1/authz/management/locations`
- `GET /v1/authz/management/sections`
- `GET /v1/authz/management/people`
- `GET /v1/authz/management/assignments`
- `GET /v1/authz/management/overview`

These are actual registered FastAPI routes in `firebase_authz.management_routes`, not inventory-only entries.

## Endpoint-specific runtime harness

Added `tests/test_phase38_endpoint_runtime.py`. It creates the real FastAPI router and `TestClient`, binds the existing disposable PostgreSQL fixture, uses the actual Supabase token dependency hook used by the application, seeds synthetic assignments, and independently invokes each of the five routes.

Each route test asserts:

- anonymous request returns 401;
- active scoped identity returns 200 with the expected payload key/content;
- foreign workspace returns 403;
- suspended membership returns 403;
- audit-event count is unchanged by all read/denied requests.

These tests are endpoint-specific because each parameterized case invokes its own exact route path and checks its own response payload. They do not prove cross-branch resource ownership, every role, expired JWT behavior, or hosted RLS behavior; those remain explicit gaps.

## Test command and result

```text
python -m pytest tests/test_phase38_endpoint_runtime.py -q --tb=short
```

Result: `5 passed, 0 failed, 0 skipped, 0 errors` against a fresh disposable PostgreSQL 16 database. The container was removed after execution. No production or hosted resource was changed.

The first attempt exposed two test-harness-only issues before valid route results were available: pytest did not register the imported `postgres_engine` fixture, and unclosed SQLAlchemy connections exhausted the disposable pool. The fixture was registered through the existing module plugin and all database reads were changed to context-managed connections. A subsequent clean run passed all five cases; these setup issues were not authorization findings.

## Classification

The five endpoints remain **Partially Verified**. The tests add genuine endpoint-specific positive and negative runtime evidence, but complete applicable verification still requires role matrix expansion, branch/resource ownership permutations, invalid/expired credentials, and hosted provider evidence.

| Classification | Phase 37 | Phase 38 |
|---|---:|---:|
| Verified | 5 | 5 |
| Partially Verified | 92 | 92 |
| Unverified | 86 | 86 |
| Confirmed Defect | 0 | 0 |
| Total | 183 | 183 |

## Defects and release assessment

No authorization defect was reproduced. No production code, RLS policy, credentials, IAM settings, Oracle resource or deployment was changed. Hosted Supabase, AWS authenticated transaction and Oracle verification remain incomplete. Full platform production readiness remains **NO-GO**.
