param(
    [Parameter(Mandatory=$true)][string]$DataDirectory,
    [int]$Port = 55432
)

$ErrorActionPreference = 'Stop'
$pgCtl = 'C:\Program Files\PostgreSQL\16\bin\pg_ctl.exe'
if (-not (Test-Path $pgCtl)) { throw 'PostgreSQL 16 pg_ctl.exe was not found.' }
if ($Port -eq 5432) { throw 'The default PostgreSQL port 5432 is not permitted for acceptance teardown.' }
if ([string]::IsNullOrWhiteSpace($DataDirectory) -or $DataDirectory -notlike "$env:TEMP\insightflow-authz-postgres-*") {
    throw 'Refusing teardown outside the disposable insightflow-authz temp-directory prefix.'
}
if (-not (Test-Path $DataDirectory)) { Write-Output 'Already absent; nothing to tear down.'; exit 0 }
& $pgCtl -D $DataDirectory stop -m fast | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'pg_ctl stop failed; data directory was preserved.' }
Remove-Item -LiteralPath $DataDirectory -Recurse -Force
Write-Output "Removed disposable PostgreSQL test cluster on port $Port."
