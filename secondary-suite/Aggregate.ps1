# Aggregate.ps1 — pool all chunk CSVs into RESULTS-PC.md.
# Can be run at any time (interim results are marked INCOMPLETE per arm).
# Uses the Rscript recorded by Setup.ps1 in work\setup-status.json.

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$SuiteRoot = $PSScriptRoot

$statusPath = Join-Path $SuiteRoot 'work/setup-status.json'
if (-not (Test-Path $statusPath)) {
    Write-Host 'work\setup-status.json is missing. Run .\Setup.ps1 first (aggregation needs its Rscript).'
    exit 1
}
$Status = Get-Content $statusPath -Raw | ConvertFrom-Json
$Rscript = [string]$Status.RscriptPath
$env:R_LIBS = [string]$Status.RLibPath
& $Rscript (Join-Path $SuiteRoot 'R/aggregate.R') $SuiteRoot
$code = $LASTEXITCODE
Remove-Item Env:\R_LIBS -ErrorAction SilentlyContinue
if ($code -ne 0) { Write-Host "aggregate.R exited with code $code"; exit $code }
Write-Host "Results written to $(Join-Path $SuiteRoot 'RESULTS-PC.md')"
