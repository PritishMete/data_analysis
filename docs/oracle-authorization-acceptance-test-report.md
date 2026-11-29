# Oracle authorization acceptance report

Date: 2026-11-29

Branch: `codex/oracle-authorization-acceptance-tests-v2-20261128`

Starting HEAD: `a32d03d2828f53a6a73a5f341773a99e562c0980`

Pull request: #147 (not merged)

## Result

The real-stack acceptance suite ran against only a disposable local PostgreSQL
16.16 cluster at `127.0.0.1:55433`, database
`insightflow_authz_test`, plus an in-process loopback Supabase-compatible
JWKS and `/auth/v1/user` fixture. The guard requires both
`AUTHZ_TEST_DATABASE_URL` and `DATABASE_URL` to resolve to that exact local
database; non-PostgreSQL schemes, remote hosts, another database, and a
mismatched ambient URL fail closed. No production, QA, Supabase-hosted,
Oracle, Render, or remote database was contacted.

The combined focused command completed with **18 passed, 6 xfailed, 0
skipped, and 1 warning**. The five static guard tests passed. The acceptance
evidence contains **36 expected / 36 observed** observations: **28 passed and
8 BLOCKED**. A blocked observation is not reported as a pass.

## Runtime versus source-level matrix

| Contract area | Runtime result | Evidence |
|---|---|---|
| Missing bearer on managed upload/download/rows, membership, conversation, Detail Analysis, and Power BI | PASS; HTTP 401 | `missing_bearer_*` |
| Verified email and active workspace membership | PASS; HTTP 200 | `verified_membership` |
| Unverified, invalid-signature, and expired tokens | PASS; HTTP 403 | `unverified_token`, `invalid_token`, `expired_token` |
| Missing workspace context | PASS; HTTP 400 | `missing_workspace_context` |
| Suspended and revoked/removed membership | PASS; HTTP 200 state response with `workspace_authorized=false` | `suspended_membership`, `revoked_membership` |
| Missing/nonmember workspace | PASS for documented membership denial; HTTP 403 | `nonmember_denial` |
| Managed upload, original rows, and branch-head working-copy creation | PASS; HTTP 200 | `managed_upload`, `managed_original_rows`, `managed_working_copy_create` |
| Conversation planning, Detail Analysis, and Power BI allowed routes | PASS; HTTP 200, deterministic/local-only analysis | `conversation_planning`, `detail_analysis_allowed`, `power_bi_allowed` |
| Owner authorization check and grants/revocation mutations | PASS; HTTP 200 | `owner_authorization_check`, `dataset_copy_grant`, `dataset_copy_revoke` |
| Employee original denial and cross-workspace denial | BLOCKED; observed HTTP 500, expected HTTP 403 | `employee_original_denial`, `cross_workspace_denial` |
| Grant-before-copy, granted copy, and post-revocation denial | BLOCKED; observed HTTP 500, expected HTTP 403/200 | `grant_before_copy_denial`, `granted_working_copy`, `revoked_copy_denial` |
| Authorized owner download | BLOCKED; streaming response did not complete under the real TestClient stack | `owner_download` |
| Authorized working-copy rows | BLOCKED; observed HTTP 500, expected HTTP 200 | `working_copy_rows` |
| Diagnostics employee denial, anonymous session, safe event, and sensitive-payload rejection | PASS; HTTP 403/200/422 | `diagnostic_admin_employee_denial`, `diagnostic_session_visibility`, `diagnostic_safe_event`, `diagnostic_sensitive_payload_denial` |
| Diagnostics owner overview | BLOCKED; observed HTTP 500, expected HTTP 200 | `diagnostic_admin_owner_visibility` |

No required runtime coverage is labeled source-level-only or UNVERIFIED in
this run. Static inspection of the actual FastAPI middleware, provider wiring,
Supabase JWT/JWKS verifier, authorization provider, managed-dataset service,
diagnostics routes, and analysis routes was used to select assertions and
explain blockers; it was not substituted for the runtime evidence above.

## Exact commands and results

The runtime used the disposable Python environment
`C:\Users\jiban\AppData\Local\Temp\codex-authz-venv-20261129014641594`.

```powershell
$env:AUTHZ_TEST_DATABASE_URL = "postgresql+psycopg://postgres@127.0.0.1:55433/insightflow_authz_test"
$env:DATABASE_URL = $env:AUTHZ_TEST_DATABASE_URL
$env:INSIGHTFLOW_ENV = "test"
$env:PYTHONUNBUFFERED = "1"
& "C:\Users\jiban\AppData\Local\Temp\codex-authz-venv-20261129014641594\Scripts\python.exe" -m pytest -q tests/test_oracle_authorization_acceptance_guards.py tests/integration/test_oracle_authorization_acceptance.py -rs
# 18 passed, 6 xfailed, 0 skipped, 1 warning
```

The same runtime command without the static guard module produced **13 passed,
6 xfailed, 0 skipped, and 1 warning**. The guard-only command was:

```powershell
& "C:\Users\jiban\AppData\Local\Temp\codex-authz-venv-20261129014641594\Scripts\python.exe" -m pytest -q tests/test_oracle_authorization_acceptance_guards.py
# 5 passed
```

Additional checks:

```powershell
& "C:\Users\jiban\AppData\Local\Temp\codex-authz-venv-20261129014641594\Scripts\python.exe" -m py_compile tests/integration/test_oracle_authorization_acceptance.py tests/oracle_authorization_acceptance_guard.py tests/test_oracle_authorization_acceptance_guards.py
# passed

git diff --check
# passed; Git reported only its normal LF-to-CRLF working-copy notice
```

The evidence file is
`docs/oracle-authorization-acceptance-evidence.json`. Each observation stores
its test name, actual status (or BLOCKED), expected status, boolean assertions,
content type, and the local/disposable database environment is recorded at the
top level. Token values, claim secrets, and raw fixture data are not written to
the evidence.

## Blockers and risks

1. `security_hardening.RequestSizeLimitMiddleware.replay` emits a synthetic
   `http.request` instead of a terminating disconnect while a
   `StreamingResponse` is listening, so the authorized original download did
   not complete. The harness records `owner_download` as BLOCKED.
2. The real middleware catches `PermissionDenied` but not the provider's base
   `AuthzError`. Employee original-download and cross-workspace provider
   denials therefore escaped as HTTP 500 instead of the contract's sanitized
   HTTP 403.
3. The real provider's `_has_active_branch_assignment` uses an untyped
   `:role_id IS NULL OR ...` PostgreSQL predicate. Local PostgreSQL returned
   `psycopg.errors.AmbiguousParameter`; this blocked lower-role grant/copy
   denials and branch-head working-copy row reads.
4. The real diagnostics owner overview uses an untyped `:branch IS NULL OR ...`
   predicate, producing the same PostgreSQL parameter-type failure and HTTP
   500.
5. The repository dependency resolution in the first local environment exposed
   a SQLAlchemy/psycopg server-version bytes incompatibility during migration.
   The disposable test venv used SQLAlchemy 2.0.43 and psycopg 3.2.10 to run
   the actual stack; this is an environment reproducibility risk, not a
   production change.

These production/runtime defects were not changed because this workstream is
limited to backend acceptance tests and documentation. Flutter and production
infrastructure were untouched. The report and evidence should remain BLOCKED
until the application defects are fixed and the same real-stack cases are
rerun.
