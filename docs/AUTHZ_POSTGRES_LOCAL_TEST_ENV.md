# Disposable authz PostgreSQL test environment

The scripts in `tools/` create a PostgreSQL 16 cluster for local tests only. The cluster is bound to `127.0.0.1` on port `55432` by default, uses database and role `insightflow_authz_test`, and never changes an existing PostgreSQL service.

```powershell
$envFile = Join-Path $env:TEMP 'insightflow-authz-postgres-16.env'
& .\tools\setup_authz_test_postgres.ps1 -EnvironmentFile $envFile
$envLines = Get-Content -LiteralPath $envFile
foreach ($line in $envLines) { $name, $value = $line -split '=', 2; Set-Item -Path "Env:$name" -Value $value }
python -m pytest -q tests/test_authz_assignment_index_postgres.py
& .\tools\teardown_authz_test_postgres.ps1 -DataDirectory (Get-Item Env:AUTHZ_TEST_POSTGRES_DATA_DIRECTORY).Value
Remove-Item -LiteralPath $envFile -Force
```

The generated environment file and database files live outside the repository and are not committed. Do not print or persist its connection URL.
