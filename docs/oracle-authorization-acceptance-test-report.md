# Oracle authorization acceptance retest v5

Date: 2026-11-29

Branch: `codex/oracle-authorization-acceptance-retest-v5`

Starting SHA: `5959010d026fee59a254338b7aec018278931797`

Agent D SHA tested: `e71fd4304f950cca8930c29d3579709bec93ce4f`

## Result

The exact Agent D SHA was tested with the C disposable PostgreSQL 16 instance:
loopback `127.0.0.1:55433`, database `insightflow_authz_test`, and matching
`AUTHZ_TEST_DATABASE_URL`/`DATABASE_URL` values loaded from the explicit C env
file under `%TEMP%\insightflow-authz-postgres-v5`. PostgreSQL reported version
16.16. No remote database, production/QA endpoint, origin, config, or secret
was touched.

All 36 observations were recorded: **34 PASS, 2 FAIL, 0 BLOCKED, 0 skipped**.
The overall evidence status is **BLOCKED** because the two required token
status expectations did not pass.

## FAIL observations

- `unverified_token`: actual HTTP 403; expected HTTP 401. The denial was
  sanitized and contained no token, claim secret, dataset identifier, or
  fixture data.
- `expired_token`: actual HTTP 401; expected HTTP 403. The denial was
  sanitized and contained no token, claim secret, dataset identifier, or
  fixture data.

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
# 3 failed, 16 passed, 1 warning in 9.70s
# Evidence recorded all 36 observations; no skips.
```

An initial collection attempt was blocked because Agent D deleted the
acceptance guard module. The guard was restored as an acceptance-owned file;
the subsequent run collected and executed the suite normally.
