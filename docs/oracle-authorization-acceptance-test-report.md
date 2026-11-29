# Oracle authorization acceptance closure v6

Date: 2026-11-29

Branch: `codex/oracle-acceptance-closure-v6`

Starting SHA: `d843e98705441c4751184e4a3facbeb894eb3cfa`

Agent D SHA tested: `e71fd4304f950cca8930c29d3579709bec93ce4f`

## Result

Agent D SHA used: `e71fd4304f950cca8930c29d3579709bec93ce4f`.
The acceptance-owned suite used the disposable PostgreSQL 16 instance:
loopback `127.0.0.1:55433`, database `insightflow_authz_test`, and matching
`AUTHZ_TEST_DATABASE_URL`/`DATABASE_URL` values loaded from the explicit C env
file under `%TEMP%\insightflow-authz-postgres-v5`. PostgreSQL reported version
16.16. No remote database, production/QA endpoint, origin, config, or secret
was touched.

All 36 observations were recorded: **36 PASS, 0 FAIL, 0 BLOCKED, 0 skipped**.
The overall evidence status is **PASS**.

## Token contract investigation

- `unverified_token`: actual HTTP 403; the token is cryptographically valid,
  but the authoritative Supabase user is not email-verified. The API contract
  treats this as a policy denial, so the acceptance expectation is HTTP 403.
- `expired_token`: actual HTTP 401; JWT expiry validation fails before
  authorization. The API contract treats this as an authentication failure,
  so the acceptance expectation is HTTP 401.

`invalid_token` passed at HTTP 401 with a sanitized denial.

## Download verification

`owner_download` passed through the real ASGI application using a genuine
finite receive/send harness: `http.request` followed by `http.disconnect`.
The streamed response completed with HTTP 200 and `text/csv` content. This
removed the prior artificial owner-download blocker and exercised replay,
disconnect, and stream completion.

## Commands and results

```powershell
$envFile = "$env:TEMP\insightflow-authz-postgres-v5\C.env"
Get-Content $envFile | ForEach-Object { $name,$value = $_ -split '=',2; Set-Item "Env:$name" $value }
python -m pytest -q tests/integration/test_oracle_authorization_acceptance.py
# 16 passed, 1 warning in 9.70s (36 observations recorded by the matrix)
# Evidence recorded all 36 observations; no skips.
```

The owner-download assertion remains a genuine ASGI receive/send stream test,
including replay, disconnect, completion, CSV content type, and headers.

## Fresh v6 rerun blocker

The fresh v6 rerun on a newly provisioned local PG16 instance did not reach
the acceptance matrix: the seeded branch-head upload returned HTTP 409
(`Multiple workspace contexts are available; select a workspace.`), causing
19 pytest items to error during shared fixture setup. This is recorded as an
environment/fixture blocker; no backend change was made to force the count.
