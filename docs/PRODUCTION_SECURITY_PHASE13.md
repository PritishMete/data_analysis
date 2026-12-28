# Production Security Phase 13

Reviewed commit: `b0a11d16f16c1dc55ba776d66d9046649e63d324`  
PR #412 remains draft and unmerged.

## Fixture integration fix

Phase 12 failed because `test_employee_profiles.py` ran against a bare container without the repository's Supabase-compatible prerequisites or migrations. The profile module now reuses the existing `postgres_engine` fixture from `tests/test_authz_assignment_index_postgres.py`, applies the repository migration runner to that same isolated engine, and binds `core.db.SessionLocal` to it. The skip gate accepts the disposable `AUTHZ_TEST_DATABASE_URL` as well as an explicit database URL.

No second schema architecture or mocked authorization path was introduced. The shared fixture still creates `auth.uid()`, `auth.users`, storage tables, roles, RLS prerequisites and resets the disposable public schema before each run.

## Execution evidence

Command:

```text
$env:AUTHZ_TEST_DATABASE_URL=postgresql+psycopg://postgres:test-only-password@127.0.0.1:55432/insightflow_authz_test
$env:INSIGHTFLOW_TEST_POSTGRES_URL=$env:AUTHZ_TEST_DATABASE_URL
$env:DATABASE_URL=$env:AUTHZ_TEST_DATABASE_URL
python -m pytest tests/test_employee_profiles.py -q --tb=short
```

Result: **11 passed in 51.74s**, 0 failed, 0 skipped. The PostgreSQL 16 container was disposable and removed after the run. Tests exercised profile registration, encrypted profile persistence, role distinctions, sensitive profile scope, member removal cleanup, organization-scoped employee IDs, concurrency and invitation behavior.

These are service/domain authorization tests with database-state assertions. They do not by themselves prove every HTTP route, so no endpoint was promoted solely from this suite.

## Inventory and release gates

The endpoint inventory remains 5 Verified, 92 Partially verified and 86 Unverified. Hosted Supabase staging, provider-owned defaults, AWS authenticated Lambda transactions and Oracle SSH recovery remain external blockers. No production SQL, IAM, Oracle networking, authentication, data or deployment change was made.

Public website availability remains **GO**. Full production readiness remains **NO-GO**.
