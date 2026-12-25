# Run-Suite.ps1 — run the HCP secondary suite (PowerShell 7).
#
# Launches W worker Rscript processes. Worker count and core mode are
# chosen by Resolve-SuiteWorkers (SuiteCommon.psm1): an interactive run
# explains physical vs logical (hyperthreading) cores and asks; otherwise
# -Workers wins, then config.json Workers (verbatim), then the default of
# physical cores - 2. Logical processors never inflate the default. Each
# worker owns a disjoint set of chunks across all arms; each chunk writes
# its own CSV on completion and is skipped if already present AND valid,
# so re-running this script after any interruption resumes where things
# stopped. Progress (per-arm and total, with ETA) is printed every
# RefreshSeconds and written to work\progress.json. When all workers
# finish and every chunk validates, results are aggregated into
# RESULTS-PC.md.
#
# Amendment A3 changes (REGISTRATION.md):
#  - RUN LOCK: the run holds work\run.lock exclusively from start to
#    finish. A second launch while a run is active exits immediately,
#    having changed nothing, and NEVER terminates the first run's
#    workers. (The pre-A3 path-based orphan reaping is retired: it could
#    kill a live run's workers. Workers started by THIS run are still
#    stopped in a finally block on every exit path.)
#  - RUN MANIFEST: at launch, work\run-manifest.json records the suite
#    version/amendment, SHA-256 of every source file, the config, and
#    the R/lmPerm/RNGkind identity. Resuming with changed sources is a
#    named refusal — chunk eras never mix.
#  - S5 MODE (config.json S5Mode): disabled (default; step 0 is skipped
#    entirely and NO HCP data is accessed), optional (step 0 attempted;
#    unavailable data is a recorded skip and S1-S4/M1 proceed), required
#    (step 0 failure is a preflight failure; nothing else runs).
#  - FAILURE PROPAGATION: worker errors, invalid chunk files, an
#    incomplete suite, or a failed aggregation all make this script
#    exit nonzero with the causes named. Exit 0 means: complete, valid,
#    aggregated.
#
# Requires a passing Setup.ps1 first (work\setup-status.json).
# -PlanOnly prints the job plan and exits without running anything.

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
    switch ($Config.S5Mode) {
        'disabled' { Write-Host '  STEP 0: skipped — S5 is disabled in config.json (S5Mode); no HCP data will be accessed.' }
        'optional' { Write-Host ('  STEP 0 (runs first, before any worker): build work\measures.csv via R\prep-s5.R from {0}; if unavailable, S5 is recorded as skipped and the other arms still run.' -f $Config.HcpPath) }
        'required' { Write-Host ('  STEP 0 (runs first, before any worker): build work\measures.csv via R\prep-s5.R from {0}; failure stops the run.' -f $Config.HcpPath) }
    }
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

# ------------------------------------------------------------ run lock (A3)
# Held exclusively for the whole run. A second launch fails HERE, before
# any job file, manifest, log or chunk is touched, and it never signals
# this run's processes. The OS releases the lock when the holding
# process ends, so a crashed run does not deadlock future runs.
$lockPath = Join-Path $WorkDir 'run.lock'
$LockStream = $null
try {
    $LockStream = [System.IO.File]::Open($lockPath, [System.IO.FileMode]::OpenOrCreate,
        [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
} catch {
    Write-Host "ANOTHER RUN OF THIS SUITE IS ALREADY ACTIVE (run lock is held: $lockPath)."
    Write-Host 'This launch changed nothing and is exiting. Wait for the active run to finish; do not start a second one.'
    exit 1
}

$script:RunExitCode = 0
$procs = @()
try {

# ------------------------------------------------------- run manifest (A3)
$SuiteVersion = (Get-Content (Join-Path $SuiteRoot 'VERSION') -Raw).Trim()
function Get-SuiteSourceHashes {
    $rels = [Collections.Generic.List[string]]::new()
    foreach ($f in Get-ChildItem -Path $SuiteRoot -File) {
        if ($f.Extension -in @('.ps1', '.psm1', '.bat', '.sh', '.md') -or
            $f.Name -eq 'VERSION') { $rels.Add($f.Name) }
    }
    foreach ($f in Get-ChildItem -Path (Join-Path $SuiteRoot 'R') -File) {
        $rels.Add("R/$($f.Name)")
    }
    $rels.Add('reference/bench-1000-counts.txt')
    $out = [Collections.Generic.List[object]]::new()
    foreach ($rel in ($rels | Sort-Object)) {
        $full = Join-Path $SuiteRoot ($rel -replace '/', [IO.Path]::DirectorySeparatorChar)
        $out.Add([pscustomobject]@{
            path   = $rel
            sha256 = (Get-FileHash -Path $full -Algorithm SHA256).Hash.ToLowerInvariant()
        })
    }
    @($out)
}
$manifestPath = Join-Path $WorkDir 'run-manifest.json'
$currentHashes = Get-SuiteSourceHashes
if (Test-Path $manifestPath) {
    $old = Get-Content $manifestPath -Raw | ConvertFrom-Json
    if ([string]$old.suite_version -ne $SuiteVersion -or [string]$old.amendment -ne 'A3') {
        throw "work\run-manifest.json belongs to suite version $($old.suite_version) (amendment $($old.amendment)); this code is $SuiteVersion (A3). Results from different suite eras must not mix: move the work folder aside and start a fresh run."
    }
    $oldMap = @{}
    foreach ($e in $old.files) { $oldMap[[string]$e.path] = [string]$e.sha256 }
    $changed = @()
    foreach ($e in $currentHashes) {
        if (-not $oldMap.ContainsKey($e.path) -or $oldMap[$e.path] -ne $e.sha256) {
            $changed += $e.path
        }
    }
    foreach ($k in $oldMap.Keys) {
        if ($k -notin @($currentHashes | ForEach-Object { $_.path })) { $changed += $k }
    }
    if ($changed.Count -gt 0) {
        throw "suite source files changed since this run started ($($changed -join ', ')). Resuming would mix code versions: restore the original files, or move the work folder aside and start a fresh run."
    }
    Write-Host "Run manifest: resuming the run recorded at $($old.created_utc) (suite $SuiteVersion, amendment A3; all source hashes match)."
} else {
    $env:R_LIBS = $RLib
    $rVersionLine = (& $Rscript --version 2>&1 | Select-Object -First 1).ToString()
    $rngKind = (& $Rscript --vanilla -e "cat(paste(RNGkind(), collapse='/'))" 2>$null)
    $lmpermVersion = (& $Rscript --vanilla -e "cat(as.character(packageVersion('lmPerm')))" 2>$null)
    Remove-Item Env:\R_LIBS -ErrorAction SilentlyContinue
    $manifest = [ordered]@{
        suite         = 'Atilano-Barbosa Permutation Audit'
        suite_version = $SuiteVersion
        amendment     = 'A3'
        created_utc   = [DateTime]::UtcNow.ToString('o')
        machine       = [Environment]::MachineName
        os            = [Environment]::OSVersion.ToString()
        powershell    = $PSVersionTable.PSVersion.ToString()
        rscript       = $Rscript
        r_version     = $rVersionLine
        lmperm        = [string]$lmpermVersion
        rngkind       = [string]$rngKind
        config        = [ordered]@{
            HcpPath      = $Config.HcpPath
            S5Mode       = $Config.S5Mode
            S5Replicates = $Config.S5Replicates
        }
        files         = $currentHashes
    }
    $tmpManifest = "$manifestPath.tmp.$PID"
    $manifest | ConvertTo-Json -Depth 6 | Set-Content $tmpManifest -Encoding utf8
    Move-Item -Path $tmpManifest -Destination $manifestPath -Force
    Write-Host "Run manifest written: $manifestPath (suite $SuiteVersion, amendment A3, $($currentHashes.Count) source files hashed)."
}

# ------------------------------------- STEP 0: S5 measures file (A3 modes)
# Participant-level measurements stay on this machine: measures.csv is
# an input cache for S5 only, never a deliverable (see README).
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
$skipFlag = Join-Path $WorkDir 's5-skipped.txt'
$s5StatusFile = Join-Path $WorkDir 's5-status.txt'
if ($Config.S5Mode -eq 'disabled') {
    Write-Host 'STEP 0: S5 is disabled (config.json S5Mode = disabled) — step 0 skipped; no HCP data is accessed by this run.'
    Set-Content $s5StatusFile "disabled: S5Mode=disabled; no HCP data accessed by this run."
} else {
    # optional / required: build (or keep) the measures file first.
    $subjectCount = Get-MeasuresSubjectCount -Path $measuresFile
    $prepFailed = $false
    if ($subjectCount -ge 1 -and -not $ForcePrep) {
        Write-Host "STEP 0: measures file already complete: $measuresFile ($subjectCount subjects) — keeping it (pass -ForcePrep to rebuild)."
    } else {
        if (-not (Test-Path $Config.HcpPath)) {
            $prepFailed = $true
            $prepReason = "HCP data path not found or unreadable: $($Config.HcpPath) (config.json HcpPath)"
        } else {
            Write-Host "STEP 0: building measures file from $($Config.HcpPath) (before any test runs) ..."
            $prepLog = Join-Path $LogDir 'prep-s5.log'
            & $Rscript (Join-Path $SuiteRoot 'R/prep-s5.R') $Config.HcpPath $measuresFile $prepLog
            $prepCode = $LASTEXITCODE
            $subjectCount = Get-MeasuresSubjectCount -Path $measuresFile
            if ($prepCode -ne 0 -or $subjectCount -lt 1) {
                $prepFailed = $true
                $prepReason = "prep-s5 exited $prepCode and no complete measures file was produced; see work\logs\prep-s5.log"
            } else {
                Write-Host "STEP 0: measures file created: $measuresFile ($subjectCount subjects). It stays on this machine (participant-level data)."
            }
        }
    }
    if ($prepFailed) {
        if ($Config.S5Mode -eq 'required') {
            throw "STEP 0 FAILED (S5Mode=required): $prepReason. Nothing else was run."
        }
        Write-Host "STEP 0: S5 data unavailable ($prepReason). S5Mode=optional: recording a skip; the other arms still run."
        Set-Content $skipFlag "S5 skipped at $([DateTime]::UtcNow.ToString('o')): $prepReason"
        Set-Content $s5StatusFile "skipped (S5Mode=optional): $prepReason"
        $Plan = Get-ScenarioPlan -SuiteRoot $SuiteRoot -Config $Config
    } else {
        if (Test-Path $skipFlag) { Remove-Item $skipFlag -Force }
        Set-Content $s5StatusFile 'prepared: work\measures.csv'
        $Plan = Get-ScenarioPlan -SuiteRoot $SuiteRoot -Config $Config
    }
}

$s5 = $Plan | Where-Object { $_.Id -eq 's5_real' }
$runS5 = [bool]($s5 -and $s5.TotalReps -gt 0)

# Record the exact plan for the R side (worker skip validation and the
# aggregator read work\plan.csv when present — amendment A3), so every
# component validates against the plan this launch is using.
$planCsv = Join-Path $WorkDir 'plan.csv'
$planLines = [Collections.Generic.List[string]]::new()
$planLines.Add('id,total_reps,chunk_reps')
foreach ($s in $Plan) { $planLines.Add("$($s.Id),$($s.TotalReps),$($s.ChunkReps)") }
Set-Content -Path $planCsv -Value $planLines -Encoding utf8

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
Write-Host "Launching $($jobFiles.Count) workers for $($jobs.Count) chunks ($W workers configured) ..."
# Workers are tracked in $procs and stopped in the finally block below on
# EVERY exit path (completion, error, Ctrl-C), so a stopped run never
# leaves unmonitored workers behind. (A3: no other mechanism touches
# worker processes — in particular there is no orphan reaping; the run
# lock above is what prevents two runs from colliding.)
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
    Write-Host "RUN FAILED: $($bad.Count) worker(s) exited with errors. See work\logs\worker-*.log for the named causes. Aggregation was NOT run. Fix the cause and re-run Run-Suite.ps1 to resume."
    $script:RunExitCode = 1
} else {
    $final = Get-SuiteProgress -SuiteRoot $SuiteRoot -Plan $Plan -Workers $W -CoreMode $choice.CoreMode
    $final | ConvertTo-Json -Depth 6 | Set-Content $progressPath -Encoding utf8
    if ($final.InvalidFiles -and $final.InvalidFiles.Count -gt 0) {
        Write-Host 'RUN FAILED: invalid chunk file(s) present:'
        foreach ($badFile in $final.InvalidFiles) { Write-Host "  $badFile" }
        Write-Host 'Aggregation was NOT run. Invalid files are preserved for investigation; remove one deliberately to re-run its chunk.'
        $script:RunExitCode = 1
    } elseif (-not $final.IsComplete) {
        Write-Host "RUN INCOMPLETE: $($final.CompletedReps)/$($final.TotalReps) validated replicates. Re-run Run-Suite.ps1 to resume."
        $script:RunExitCode = 1
    } else {
        Write-Host 'All chunks complete and valid. Aggregating ...'
        & (Join-Path $SuiteRoot 'Aggregate.ps1')
        if ($LASTEXITCODE -ne 0) {
            Write-Host "RUN FAILED: aggregation exited with code $LASTEXITCODE."
            $script:RunExitCode = 1
        }
    }
}
}
catch {
    Write-Host "RUN FAILED: $($_.Exception.Message)"
    $script:RunExitCode = 1
}
finally {
    # Stop every worker this run started that is still running, whatever
    # happened above (normal completion reaches here with none alive),
    # then release the run lock.
    foreach ($p in $procs) {
        if ($p -and -not $p.HasExited) {
            try { Stop-Process -Id $p.Id -Force -ErrorAction Stop } catch { }
        }
    }
    if ($LockStream) { $LockStream.Dispose() }
}
exit $script:RunExitCode
