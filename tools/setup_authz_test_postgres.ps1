param(
    [int]$Port = 55432,
    [string]$DataDirectory = (Join-Path $env:TEMP ("insightflow-authz-postgres-16-{0}" -f [guid]::NewGuid().ToString('N'))),
    [string]$EnvironmentFile = (Join-Path $env:TEMP 'insightflow-authz-postgres-16.env')
)

$ErrorActionPreference = 'Stop'
$pgBin = 'C:\Program Files\PostgreSQL\16\bin'
$pgCtl = Join-Path $pgBin 'pg_ctl.exe'
$initDb = Join-Path $pgBin 'initdb.exe'
$psql = Join-Path $pgBin 'psql.exe'
$createdb = Join-Path $pgBin 'createdb.exe'

if (-not (Test-Path $pgCtl) -or -not (Test-Path $initDb) -or -not (Test-Path $psql) -or -not (Test-Path $createdb)) {
    throw 'PostgreSQL 16 client/server binaries were not found at the expected path.'
}
if ($Port -lt 1024 -or $Port -gt 65535) { throw 'Port must be between 1024 and 65535.' }
if ($Port -eq 5432) { throw 'The default PostgreSQL port 5432 is not permitted for acceptance.' }
if (Get-NetTCPConnection -State Listen -LocalPort $Port -ErrorAction SilentlyContinue) {
    throw "Refusing to use already-listening port $Port. Existing services are not modified."
}
if (Test-Path $DataDirectory) { throw "Data directory already exists; refusing to reuse it: $DataDirectory" }

$database = 'insightflow_authz_test'
$role = 'insightflow_authz_test'
$adminPassword = [guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N')
$testPassword = [guid]::NewGuid().ToString('N') + [guid]::NewGuid().ToString('N')
$passwordFile = Join-Path $env:TEMP ("pg-init-{0}.txt" -f [guid]::NewGuid())
$oldPgPassword = $env:PGPASSWORD
$oldPgConnectTimeout = $env:PGCONNECT_TIMEOUT

try {
    New-Item -ItemType Directory -Path $DataDirectory -Force | Out-Null
    Set-Content -LiteralPath $passwordFile -Value $adminPassword -NoNewline
    & $initDb -D $DataDirectory -U postgres --pwfile=$passwordFile --auth-host=scram-sha-256 --auth-local=scram-sha-256 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'initdb failed.' }

    $serverLog = Join-Path $DataDirectory 'server.log'
    & $pgCtl -D $DataDirectory -l $serverLog -o "-h 127.0.0.1 -p $Port" -w -t 10 start
    if ($LASTEXITCODE -ne 0) { throw 'pg_ctl start failed.' }

    $env:PGPASSWORD = $adminPassword
    $env:PGCONNECT_TIMEOUT = '5'
    & $psql -h 127.0.0.1 -p $Port -U postgres -d postgres -v ON_ERROR_STOP=1 -c "CREATE ROLE $role LOGIN CREATEDB CREATEROLE PASSWORD '$testPassword';" | Out-Null
    & $createdb -h 127.0.0.1 -p $Port -U postgres -O $role $database | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Database creation failed.' }

    $env:PGPASSWORD = $testPassword
    $probe = & $psql -h 127.0.0.1 -p $Port -U $role -d $database -At -c "SELECT current_database() || '|' || current_user || '|' || current_setting('server_version_num') || '|' || inet_server_addr() || '|' || inet_server_port();"
    if ($LASTEXITCODE -ne 0) { throw 'Test-account verification failed.' }
    $parts = $probe.Trim().Split('|') | ForEach-Object { $_.Trim() }
    if ($parts.Count -ne 5 -or $parts[0] -ne $database -or $parts[1] -ne $role -or $parts[2] -notlike '16*' -or $parts[3] -notlike '127.0.0.1*' -or [int]$parts[4] -ne $Port) {
        throw ("PostgreSQL verification did not match the requested loopback-only test target: {0}" -f ($parts -join '|'))
    }

    $url = "postgresql://$role`:$testPassword@127.0.0.1`:$Port/$database"
    Set-Content -LiteralPath $EnvironmentFile -Value @("AUTHZ_TEST_DATABASE_URL=$url", "DATABASE_URL=$url", "AUTHZ_TEST_POSTGRES_DATA_DIRECTORY=$DataDirectory", "AUTHZ_TEST_POSTGRES_PORT=$Port")
    Write-Output "Environment file: $EnvironmentFile"
    Write-Output "Data directory: $DataDirectory"
    Write-Output "Verified: PostgreSQL 16, 127.0.0.1:$Port, $database, dedicated test role"
}
catch {
    if (Test-Path $DataDirectory) { & $pgCtl -D $DataDirectory stop -m immediate 2>$null | Out-Null; Remove-Item -LiteralPath $DataDirectory -Recurse -Force -ErrorAction SilentlyContinue }
    throw
}
finally {
    Remove-Item -LiteralPath $passwordFile -Force -ErrorAction SilentlyContinue
    $env:PGPASSWORD = $oldPgPassword
    $env:PGCONNECT_TIMEOUT = $oldPgConnectTimeout
}
