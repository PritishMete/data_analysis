# Oracle authorization acceptance retest v4

Date: 2026-11-29
Branch: `codex/oracle-authorization-acceptance-retest-v4`
Start SHA: `62641340598bca75de90e254c0cac2f2a2abde7c`
Agent D SHA tested: `b5f4873f0ce8cd94cc08e68b9e0523e6a9792b04`

## Result

The exact Agent D SHA was tested in a separate detached integration worktree using the
provided disposable PostgreSQL 16 setup on `127.0.0.1:55432`, database
`insightflow_authz_test`. `AUTHZ_TEST_DATABASE_URL` and `DATABASE_URL` matched
exactly. No port 5432 or remote database was used.

All 36 observations were recorded: **30 PASS, 5 FAIL, 1 BLOCKED, 0 skipped**.

## FAIL observations

- `unverified_token`: actual HTTP 401; expected HTTP 403.
- `invalid_token`: actual HTTP 401; expected HTTP 403.
- `expired_token`: actual HTTP 401; expected HTTP 403.
- `grant_before_copy_denial`: actual HTTP 403, but the expected sanitized denial assertion failed.
- `revoked_copy_denial`: actual HTTP 403, but the expected sanitized denial assertion failed.

## BLOCKED observation

- `owner_download`: authorization reached the real route, but TestClient streaming did
  not complete within 10 seconds because the request replay middleware continuously emitted
  synthetic `http.request` messages, preventing disconnect detection.

## Commands and real results

```powershell
.\tools\setup_authz_test_postgres.ps1 -Port 55432 -EnvironmentFile $envFile
# Verified PostgreSQL 16, 127.0.0.1:55432, insightflow_authz_test

python -m pytest -q tests/test_oracle_authorization_acceptance_guards.py tests/integration/test_oracle_authorization_acceptance.py
# 19 passed, 3 failed, 3 xfailed, 1 warning in 9.82s
# Evidence file recorded all 36 observations; no skips.

.\tools\teardown_authz_test_postgres.ps1 -DataDirectory $data -Port 55432
# The test process had already stopped the cluster; script reported missing postmaster.pid
# and preserved the disposable directory. Port 55432 was verified not listening afterward.
```

The evidence contains no token values or claim secrets. Backend files were not changed.

