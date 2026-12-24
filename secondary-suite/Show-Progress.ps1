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

$Config = Read-SuiteConfig -SuiteRoot $SuiteRoot
$Plan = Get-ScenarioPlan -SuiteRoot $SuiteRoot -Config $Config
$interval = if ($IntervalSeconds -gt 0) { $IntervalSeconds } else { $Config.RefreshSeconds }

while ($true) {
    $prog = Get-SuiteProgress -SuiteRoot $SuiteRoot -Plan $Plan -Workers $Config.Workers
    # Plain scrolling output on every platform/terminal: no Clear-Host or
    # cursor positioning (those fail when output is redirected on Linux).
    if ($Watch) { Write-Host ''; Write-Host '---' }
    Write-Host (Format-SuiteProgress $prog)
    if (-not $Watch -or $prog.IsComplete) { break }
    Start-Sleep -Seconds $interval
}
