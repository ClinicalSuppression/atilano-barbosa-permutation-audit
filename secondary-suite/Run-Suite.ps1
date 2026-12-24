# Run-Suite.ps1 — run the HCP secondary suite (PowerShell 7).
#
# Launches W worker Rscript processes. Worker count and core mode are
# chosen by Resolve-SuiteWorkers (SuiteCommon.psm1): an interactive run
# explains physical vs logical (hyperthreading) cores and asks; otherwise
# -Workers wins, then config.json Workers (verbatim), then the default of
# physical cores - 2. Logical processors never inflate the default. Each worker owns a disjoint
# set of chunks across all arms; each chunk writes its own CSV on completion
# and is skipped if already present, so re-running this script after any
# interruption resumes where things stopped. Progress (per-arm and total,
# with ETA) is printed every RefreshSeconds and written to work\progress.json.
# When all workers finish, results are aggregated into RESULTS-PC.md.
#
# Requires a passing Setup.ps1 first (work\setup-status.json).
# -PlanOnly prints the job plan and exits without running anything.
#
# STEP 0 (before any worker or chunk): the per-subject measures table
# work\measures.csv is built from the HCP data via R\prep-s5.R, so it can be
# copied out immediately without waiting for the suite. If a complete
# measures.csv already exists it is kept; -ForcePrep rebuilds it.

[CmdletBinding()]
param([int]$Workers = 0, [string]$CoreMode = '', [switch]$PlanOnly, [switch]$ForcePrep)

$ErrorActionPreference = 'Stop'
$SuiteRoot = $PSScriptRoot
Import-Module (Join-Path $SuiteRoot 'SuiteCommon.psm1') -Force

if ($CoreMode -and $CoreMode -notin @('Physical', 'Logical')) {
    Write-Host "Invalid -CoreMode '$CoreMode': use 'Physical' or 'Logical'."
    exit 1
}
$Config = Read-SuiteConfig -SuiteRoot $SuiteRoot
# -PlanOnly never prompts: it resolves the choice the way an unattended
# run would and prints it.
$interactive = (-not [Console]::IsInputRedirected) -and (-not $PlanOnly)
$choice = Resolve-SuiteWorkers -Config $Config -WorkersParam $Workers `
    -CoreModeParam $CoreMode -Interactive ([bool]$interactive)
$W = $choice.Workers
$Plan = Get-ScenarioPlan -SuiteRoot $SuiteRoot -Config $Config

if ($PlanOnly) {
    Write-Host 'Job plan (nothing will be run):'
    $totR = 0; $totC = 0
    foreach ($s in $Plan) {
        Write-Host ('  {0,-16} {1,7:N0} reps in {2,3} chunks of {3:N0}' -f $s.Id, $s.TotalReps, $s.Chunks, $s.ChunkReps)
        $totR += $s.TotalReps; $totC += $s.Chunks
    }
    Write-Host ('  TOTAL            {0,7:N0} reps in {1,3} chunks; workers: {2}' -f $totR, $totC, $W)
    Write-Host ('  Worker choice: {0} workers, {1} mode (source: {2}); detected {3} physical / {4} logical cores' -f $choice.Workers, $choice.CoreMode, $choice.Source, $choice.Physical, $choice.Logical)
    Write-Host ('  STEP 0 (runs first, before any worker): build work\measures.csv via R\prep-s5.R from {0}' -f $Config.HcpPath)
    Write-Host '         (skipped if a complete work\measures.csv already exists, unless -ForcePrep is given)'
    return
}

$statusPath = Join-Path $SuiteRoot 'work/setup-status.json'
if (-not (Test-Path $statusPath)) {
    Write-Host 'SETUP HAS NOT PASSED: work\setup-status.json is missing. Run .\Setup.ps1 first.'
    exit 1
}
$Status = Get-Content $statusPath -Raw | ConvertFrom-Json
if ($Status.SmokeTest -ne 'pass') {
    Write-Host 'SETUP HAS NOT PASSED: smoke test status is not ''pass''. Run .\Setup.ps1 first.'
    exit 1
}
$Rscript = [string]$Status.RscriptPath
$RLib = [string]$Status.RLibPath
if (-not (Test-Path $Rscript)) { Write-Host "Rscript not found at $Rscript — re-run Setup.ps1."; exit 1 }

$WorkDir = Join-Path $SuiteRoot 'work'
$JobsDir = Join-Path $WorkDir 'jobs'
$LogDir = Join-Path $WorkDir 'logs'
foreach ($d in @($JobsDir, $LogDir, (Join-Path $WorkDir 'chunks'))) {
    if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
}

# ------------------------------------- STEP 0: measures file, before all else
# Build work\measures.csv FIRST — before any worker launches and before any
# test chunk runs — so the file can be copied out immediately (e.g. handed
# over for the public repository) without waiting for the suite. A complete
# existing measures.csv is kept as-is (resume); -ForcePrep rebuilds it.
# Failure here stops the suite with a named error: nothing runs without it.
function Get-MeasuresSubjectCount {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path $Path)) { return -1 }
    try {
        $rows = @(Import-Csv $Path)
        if ($rows.Count -lt 1) { return -1 }
        if (-not ($rows[0].PSObject.Properties.Name -contains 'subject')) { return -1 }
        return $rows.Count
    } catch { return -1 }
}

$measuresFile = Join-Path $WorkDir 'measures.csv'
$subjectCount = Get-MeasuresSubjectCount -Path $measuresFile
if ($subjectCount -ge 1 -and -not $ForcePrep) {
    Write-Host "STEP 0: measures file already complete: $measuresFile ($subjectCount subjects) — keeping it (pass -ForcePrep to rebuild)."
} else {
    if (-not (Test-Path $Config.HcpPath)) {
        Write-Host "STEP 0 FAILED: HCP data path not found or unreadable: $($Config.HcpPath) (config.json HcpPath). The measures file must be created before anything else runs. Fix HcpPath and re-run Run-Suite.ps1."
        exit 1
    }
    Write-Host "STEP 0: building measures file from $($Config.HcpPath) (before any test runs) ..."
    $prepLog = Join-Path $LogDir 'prep-s5.log'
    & $Rscript (Join-Path $SuiteRoot 'R/prep-s5.R') $Config.HcpPath $measuresFile $prepLog
    $prepCode = $LASTEXITCODE
    $subjectCount = Get-MeasuresSubjectCount -Path $measuresFile
    if ($prepCode -ne 0 -or $subjectCount -lt 1) {
        Write-Host "STEP 0 FAILED: prep-s5 exited $prepCode and no complete measures file was produced; see work\logs\prep-s5.log. Nothing else was run."
        exit 1
    }
    Write-Host "STEP 0: measures file created: $measuresFile ($subjectCount subjects). You can copy this file out now; the suite continues below."
}

$s5 = $Plan | Where-Object { $_.Id -eq 's5_real' }
$runS5 = [bool]($s5 -and $s5.TotalReps -gt 0)
if ($runS5) { Set-Content (Join-Path $WorkDir 's5-status.txt') 'prepared: work\measures.csv' }

# ------------------------------------------------------------ build job list
# Interleave chunks across arms (chunk 1 of every arm, then chunk 2, ...) so
# every arm progresses in parallel; assign round-robin to workers.
$jobs = [Collections.Generic.List[object]]::new()
$maxChunks = ($Plan | Measure-Object -Property Chunks -Maximum).Maximum
for ($c = 1; $c -le $maxChunks; $c++) {
    foreach ($s in $Plan) {
        if ($s.Id -eq 's5_real' -and -not $runS5) { continue }
        if ($c -le $s.Chunks) {
            $jobs.Add([pscustomobject]@{ scenario = $s.Id; chunk = $c; reps = $s.ChunkReps })
        }
    }
}
$workerJobs = @{}
for ($k = 0; $k -lt $W; $k++) { $workerJobs[$k] = [Collections.Generic.List[object]]::new() }
for ($i = 0; $i -lt $jobs.Count; $i++) { $workerJobs[$i % $W].Add($jobs[$i]) }

$jobFiles = @()
for ($k = 0; $k -lt $W; $k++) {
    if ($workerJobs[$k].Count -eq 0) { continue }
    $jf = Join-Path $JobsDir "worker-$($k + 1).csv"
    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add('scenario,chunk,reps')
    foreach ($j in $workerJobs[$k]) { $lines.Add("$($j.scenario),$($j.chunk),$($j.reps)") }
    Set-Content -Path $jf -Value $lines -Encoding utf8
    $jobFiles += $jf
}

Write-Host "Worker choice: $W workers, $($choice.CoreMode) mode (source: $($choice.Source)); detected $($choice.Physical) physical / $($choice.Logical) logical cores"

# ------------------------------------- reap orphaned workers from prior runs
# A previous run whose console was closed (or which crashed) can leave its
# Rscript workers running with nobody monitoring them. Before launching new
# workers, stop any Rscript process whose command line names THIS suite's
# worker script; other R processes on the machine are not touched.
$workerScriptPath = Join-Path $SuiteRoot 'R/worker.R'
$orphans = @(Get-CimInstance Win32_Process -Filter "Name = 'Rscript.exe'" -ErrorAction SilentlyContinue |
    Where-Object { $_.CommandLine -and $_.CommandLine.Contains($workerScriptPath) })
foreach ($o in $orphans) {
    try { Stop-Process -Id $o.ProcessId -Force -ErrorAction Stop } catch { }
}
if ($orphans.Count -gt 0) {
    Write-Host "Reaped $($orphans.Count) orphaned worker process(es) left over from a previous run of this suite."
}

Write-Host "Launching $($jobFiles.Count) workers for $($jobs.Count) chunks ($W workers configured) ..."
# Workers are tracked in $procs and stopped in the finally block below on
# EVERY exit path (completion, error, Ctrl-C), so a stopped run never
# leaves unmonitored workers behind.
$procs = @()
try {
$env:R_LIBS = $RLib
for ($k = 0; $k -lt $jobFiles.Count; $k++) {
    $wid = $k + 1
    $workerScript = Join-Path $SuiteRoot 'R/worker.R'
    $argList = @("`"$workerScript`"", "`"$SuiteRoot`"", "$wid", "`"$($jobFiles[$k])`"")
    $startArgs = @{
        FilePath               = $Rscript
        ArgumentList           = $argList
        RedirectStandardOutput = (Join-Path $LogDir "worker-$wid.out.log")
        RedirectStandardError  = (Join-Path $LogDir "worker-$wid.err.log")
        PassThru               = $true
    }
    if ($IsWindows) { $startArgs.WindowStyle = 'Hidden' }
    $procs += Start-Process @startArgs
}
Remove-Item Env:\R_LIBS -ErrorAction SilentlyContinue

# ------------------------------------------------------------------ monitor
$progressPath = Join-Path $WorkDir 'progress.json'
while ($true) {
    $alive = @($procs | Where-Object { -not $_.HasExited }).Count
    $prog = Get-SuiteProgress -SuiteRoot $SuiteRoot -Plan $Plan -Workers $W -CoreMode $choice.CoreMode
    $prog | ConvertTo-Json -Depth 6 | Set-Content $progressPath -Encoding utf8
    Write-Host ''
    Write-Host (Format-SuiteProgress $prog)
    Write-Host "Workers still running: $alive"
    if ($alive -eq 0) { break }
    Start-Sleep -Seconds $Config.RefreshSeconds
}
$bad = @($procs | Where-Object { $_.ExitCode -ne 0 })
if ($bad.Count -gt 0) {
    Write-Host "WARNING: $($bad.Count) worker(s) exited with errors. See work\logs\worker-*.log. Re-running Run-Suite.ps1 resumes the missing chunks."
}
$final = Get-SuiteProgress -SuiteRoot $SuiteRoot -Plan $Plan -Workers $W -CoreMode $choice.CoreMode
if ($final.IsComplete) {
    Write-Host 'All chunks complete. Aggregating ...'
    & (Join-Path $SuiteRoot 'Aggregate.ps1')
} else {
    Write-Host "Suite not complete: $($final.CompletedReps)/$($final.TotalReps) replicates. Re-run Run-Suite.ps1 to resume."
}
}
finally {
    # Stop every worker this run started that is still running, whatever
    # happened above (normal completion reaches here with none alive).
    foreach ($p in $procs) {
        if ($p -and -not $p.HasExited) {
            try { Stop-Process -Id $p.Id -Force -ErrorAction Stop } catch { }
        }
    }
}
