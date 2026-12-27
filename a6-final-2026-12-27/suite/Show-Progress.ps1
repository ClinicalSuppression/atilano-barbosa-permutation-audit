# Show-Progress.ps1 — per-arm and total progress for the HCP secondary suite.
# One-shot by default; -Watch refreshes every RefreshSeconds (config.json)
# until the suite is complete or you press Ctrl+C. Reads only the chunk
# CSVs under work\chunks, so it works while Run-Suite.ps1 is running, after
# an interruption, or after completion.

[CmdletBinding()]
param([switch]$Watch, [int]$IntervalSeconds = 0)

$ErrorActionPreference = 'Stop'
$SuiteRoot = $PSScriptRoot
Import-Module (Join-Path $SuiteRoot 'SuiteCommon.psm1') -Force
Import-Module (Join-Path $SuiteRoot 'RunIdentity.psm1') -Force
$man=Confirm-RunManifest $SuiteRoot

$Config = Read-SuiteConfig -SuiteRoot $SuiteRoot
$Plan = Get-ScenarioPlan -SuiteRoot $SuiteRoot -Config $Config
foreach($s in $Plan){$s | Add-Member -NotePropertyName RunId -NotePropertyValue $man.run_id -Force; if($s.Id -eq 's5_real' -and $s.TotalReps -gt 0){$s | Add-Member -NotePropertyName S5PoolCounts -NotePropertyValue $man.identity.s5_pool_counts -Force}}
$interval = if ($IntervalSeconds -gt 0) { $IntervalSeconds } else { $Config.RefreshSeconds }

while ($true) {
    if((Confirm-RunManifest $SuiteRoot).run_id -cne $man.run_id){throw 'Run identity changed'}
    $observedWorkers=0
    try { $active=Get-Content -LiteralPath (Join-Path $SuiteRoot 'work/progress.json') -Raw | ConvertFrom-Json; $observedWorkers=[int]$active.Workers } catch {}
    $prog = Get-SuiteProgress -SuiteRoot $SuiteRoot -Plan $Plan -Workers ([Math]::Max(1,$observedWorkers))
    if($observedWorkers -le 0){$prog.EtaSeconds=$null}
    # Plain scrolling output on every platform/terminal: no Clear-Host or
    # cursor positioning (those fail when output is redirected on Linux).
    if ($Watch) { Write-Host ''; Write-Host '---' }
    Write-Host (Format-SuiteProgress $prog)
    if (-not $Watch -or $prog.IsComplete) { break }
    Start-Sleep -Seconds $interval
}
