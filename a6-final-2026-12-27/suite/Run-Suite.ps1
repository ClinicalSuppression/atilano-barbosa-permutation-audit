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
param([int]$Workers = 0, [string]$CoreMode = '', [switch]$PlanOnly, [switch]$ForcePrep, [switch]$ApprovedA6,[int]$MaxChunksPerBatch=0)

$ErrorActionPreference = 'Stop'
$SuiteRoot = $PSScriptRoot
Import-Module (Join-Path $SuiteRoot 'SuiteCommon.psm1') -Force
Import-Module (Join-Path $SuiteRoot 'RunIdentity.psm1') -Force

if ($CoreMode -and $CoreMode -notin @('Physical', 'Logical')) {
    Write-Host "Invalid -CoreMode '$CoreMode': use 'Physical' or 'Logical'."
    exit 1
}
$ConfigHash=Get-Hash (Join-Path $SuiteRoot "config.json")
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

# PRE-REVIEW CANDIDATE. Explicit operator approval is required, and a
# timing pilot must be completed separately before the command is used.
if (-not $ApprovedA6) { throw 'A6 review candidate: execution requires separate verification, frozen amendment, blinded timing pilot, durable restore and explicit -ApprovedA6' }
if($MaxChunksPerBatch -lt 1 -or $MaxChunksPerBatch -gt 24){throw 'Set approved bounded batch width 1..24; checkpoint after each batch'}
if ($ForcePrep) { throw 'A4 forbids in-place cache rebuilding; use a fresh private run directory' }
$Status=Read-SetupIdentity $SuiteRoot
$Rscript=[string]$Status.RscriptPath
$RLib=[string]$Status.RLibPath
$WorkDir=Join-Path $SuiteRoot 'work'
$JobsDir=Join-Path $WorkDir 'jobs'
$LogDir=Join-Path $WorkDir 'logs'
$ChunkDir=Join-Path $WorkDir 'chunks'
foreach($d in @($JobsDir,$LogDir,$ChunkDir)){[void](New-Item -ItemType Directory -Path $d -Force)}
$lockPath=Join-Path $WorkDir 'run.lock'
$leaseFile=Join-Path $WorkDir 'active-run.txt'
$controllerFile=Join-Path $WorkDir 'controller.json'
$manifestPath=Join-Path $WorkDir 'run-manifest.json'
$planCsv=Join-Path $WorkDir 'plan.csv'
$skipFlag=Join-Path $WorkDir 's5-skipped.txt'
$LockStream=$null
try {
    $LockStream=[IO.File]::Open($lockPath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
} catch { Write-Host 'ANOTHER RUN OF THIS SUITE IS ALREADY ACTIVE'; exit 1 }
$script:RunExitCode=0
$procs=@()
$lease=[Guid]::NewGuid().ToString('N')
$leaseOwned=$false
$oldEnv=@{}
foreach($name in @('R_LIBS','R_LIBS_USER','A4_PWSH','A4_RLIB','OPENBLAS_NUM_THREADS','OMP_NUM_THREADS','MKL_NUM_THREADS')) {
    $oldEnv[$name]=[Environment]::GetEnvironmentVariable($name,'Process')
}
try {
    if((Get-Hash (Join-Path $SuiteRoot "config.json")) -cne $ConfigHash){throw "Configuration changed before lock acquisition"}
    if((Test-Path -LiteralPath $leaseFile) -or (Test-Path -LiteralPath $controllerFile)) { throw 'Stale active-run marker: verify every prior owned worker has exited before manual recovery; never clear automatically' }
    Set-Content -LiteralPath $leaseFile -Value $lease -Encoding ascii
    $leaseOwned=$true
    if(Test-Path -LiteralPath (Join-Path $SuiteRoot "AGGREGATION-STATUS.md")) { Move-Item -LiteralPath (Join-Path $SuiteRoot "AGGREGATION-STATUS.md") -Destination (Join-Path $WorkDir ("previous-status-"+$lease+".md")) }
    if(Test-Path -LiteralPath (Join-Path $SuiteRoot "RESULTS-PC.md")) { Move-Item -LiteralPath (Join-Path $SuiteRoot "RESULTS-PC.md") -Destination (Join-Path $WorkDir ("previous-report-"+$lease+".md")) }
    $env:R_LIBS=$RLib
    $env:R_LIBS_USER=$RLib
    $env:A4_RLIB=$RLib
    $env:A4_PWSH=[Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    $env:OPENBLAS_NUM_THREADS='1'; $env:OMP_NUM_THREADS='1'; $env:MKL_NUM_THREADS='1'
    if($W -gt [Environment]::ProcessorCount){throw 'Requested workers exceed available logical CPU budget; measure pilot before changing concurrency'}
    if(Test-Path -LiteralPath $manifestPath) {
        # Verify BEFORE touching plan, cache, jobs or any existing chunk.
        $man=Confirm-RunManifest $SuiteRoot
        $Plan=Get-ScenarioPlan -SuiteRoot $SuiteRoot -Config $Config
    } else {
        if(@(Get-ChildItem -LiteralPath $ChunkDir -Force).Count -gt 0){throw 'Orphan chunks without verified manifest'}
        if(Test-Path -LiteralPath $planCsv){throw 'Existing orphan plan without manifest'}
        if(Test-Path -LiteralPath $skipFlag){throw 'Stale skip flag without manifest; use a fresh run directory'}
        $measuresFile=Join-Path $WorkDir 'measures.csv'
        if($Config.S5Mode -eq 'disabled') {
            Write-Host 'S5 is disabled; no participant input access'
        } else {
            if(Test-Path -LiteralPath $measuresFile){throw 'Orphan measures cache without manifest; use a fresh run directory'}
            # Distinguish known missing data (exit 2) from malformed/cache
            # errors (all other nonzero codes). No stale cache reuse.
            if(-not (Test-Path -LiteralPath $Config.HcpPath -PathType Container)) {
                $prepCode=2
            } else {
                & $Rscript --vanilla (Join-Path $SuiteRoot 'R/prep-s5.R') $Config.HcpPath $measuresFile (Join-Path $LogDir 'prep-s5.log')
                $prepCode=$LASTEXITCODE
            }
            if($prepCode -eq 2 -and $Config.S5Mode -eq 'optional') {
                Set-Content -LiteralPath $skipFlag -Value 'S5 optional: input absent' -Encoding utf8
            } elseif($prepCode -ne 0) {throw "S5 preflight failed (exit $prepCode); no workers launched"}
        }
        $Plan=Get-ScenarioPlan -SuiteRoot $SuiteRoot -Config $Config
        $planLines=@('id,total_reps,chunk_reps')
        foreach($s in $Plan){$planLines+="$( $s.Id),$( $s.TotalReps),$( $s.ChunkReps)"}
        Set-Content -LiteralPath $planCsv -Value $planLines -Encoding utf8
        # The R manifest is the registered design; verify canonical shape
        # against it before assigning any work.
        & $Rscript --vanilla (Join-Path $SuiteRoot 'R/preflight.R') $SuiteRoot
        if($LASTEXITCODE -ne 0){throw 'Canonical plan/cache preflight failed'}
        $man=New-RunManifest $SuiteRoot
    }

    foreach($s in $Plan){$s | Add-Member -NotePropertyName RunId -NotePropertyValue $man.run_id -Force; if($s.Id -eq 's5_real' -and $s.TotalReps -gt 0){$s | Add-Member -NotePropertyName S5PoolCounts -NotePropertyValue $man.identity.s5_pool_counts -Force}}
    $s5 = $Plan | Where-Object Id -eq 's5_real'
    $runS5 = [bool]($s5 -and $s5.TotalReps -gt 0)

# Before launching workers, reject off-plan CSVs and orphan receipts, not
# just the expected filenames checked below. The owned lease excludes writers.
$beforeFiles=@(Get-ChildItem -LiteralPath $ChunkDir -Force -File)
$inventoryProblems=@(Get-ChunkInventoryProblems -Files $beforeFiles -Plan $Plan)
if($inventoryProblems.Count){throw ("Invalid existing chunk inventory: "+($inventoryProblems -join '; '))}

# ------------------------------------------------------------ build job list
# Interleave chunks across arms (chunk 1 of every arm, then chunk 2, ...) so
# every arm progresses in parallel; assign round-robin to workers.
$jobs = [Collections.Generic.List[object]]::new()
$maxChunks = ($Plan | Measure-Object -Property Chunks -Maximum).Maximum
for ($c = 1; $c -le $maxChunks; $c++) {
    foreach ($s in $Plan) {
        if ($s.Id -eq 's5_real' -and -not $runS5) { continue }
        if ($c -le $s.Chunks) {
            $file=Join-Path $ChunkDir ('{0}__c{1:d4}.csv' -f $s.Id,$c)
            if(Test-Path -LiteralPath $file) {
                $check=Test-ChunkFile -Path $file -PlanEntry $s -ChunkIndex $c -ExpectedVersion '1.4.1'
                if(-not $check.Valid){throw 'Existing chunk invalid; recover from verified checkpoint before continuing'}
            } elseif(Test-Path -LiteralPath "$file.sha256"){throw 'Orphan receipt; recover from checkpoint'}
            else {$jobs.Add([pscustomobject]@{ scenario = $s.Id; chunk = $c; reps = $s.ChunkReps })}
        }
    }
}
$batchPending=$jobs.Count -gt $MaxChunksPerBatch
if($batchPending){$jobs=[Collections.Generic.List[object]]::new([object[]]@($jobs|Select-Object -First $MaxChunksPerBatch))}
# A successful process exit alone cannot prove all selected jobs landed.
$expectedAfter=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
foreach($f in $beforeFiles){if($f.Extension -ieq '.csv'){[void]$expectedAfter.Add($f.Name)}}
foreach($job in $jobs){[void]$expectedAfter.Add(('{0}__c{1:d4}.csv' -f $job.scenario,$job.chunk))}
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

$assign=[ordered]@{}
for($k=0;$k -lt $jobFiles.Count;$k++){$assign[[string]($k+1)]=Get-Hash $jobFiles[$k]}
$pidRecord=[Diagnostics.Process]::GetCurrentProcess()
[ordered]@{lease=$lease;pid=$PID;started_ticks=Get-ProcessStamp $PID;jobs=$assign} |
    ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $controllerFile -Encoding utf8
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
    $argList = @("--vanilla", "`"$workerScript`"", "`"$SuiteRoot`"", "$wid", "`"$($jobFiles[$k])`"", "$lease")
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

# ------------------------------------------------------------------ monitor
$progressPath = Join-Path $WorkDir 'progress.json'
while ($true) {
    $alive = @($procs | Where-Object { -not $_.HasExited }).Count
    $prog = Get-SuiteProgress -SuiteRoot $SuiteRoot -Plan $Plan -Workers $W -CoreMode $choice.CoreMode
    $prog | ConvertTo-Json -Depth 6 | Set-Content $progressPath -Encoding utf8
    Write-Host ''
    Write-Host (Format-SuiteProgress $prog)
    if($alive -gt 0){Write-Host "Live snapshot: incomplete CSV/receipt publication is not credited; final check occurs after workers stop."}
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
    $actualAfter=@(Get-ChildItem -LiteralPath $ChunkDir -Force -File | Where-Object Extension -ieq '.csv' | ForEach-Object Name)
    if(-not $expectedAfter.SetEquals([string[]]$actualAfter)){
        Write-Host 'RUN FAILED: actual completed chunk inventory differs from the exact assigned batch; checkpoint only after investigation.'
        $script:RunExitCode=1
    } elseif ($final.InvalidFiles -and $final.InvalidFiles.Count -gt 0) {
        Write-Host 'RUN FAILED: invalid chunk file(s) present:'
        foreach ($badFile in $final.InvalidFiles) { Write-Host "  $badFile" }
        Write-Host 'Aggregation was NOT run. Invalid files are preserved for investigation; remove one deliberately to re-run its chunk.'
        $script:RunExitCode = 1
    } elseif (-not $final.IsComplete) {
        Write-Host "RUN INCOMPLETE: $($final.CompletedReps)/$($final.TotalReps) validated replicates. Re-run Run-Suite.ps1 to resume."
        $script:RunExitCode = if($batchPending){2}else{1}
        if($batchPending){Write-Host 'BATCH COMPLETE: create and verify durable checkpoint before next batch (exit 2).'}
    } else {
        Write-Host 'All chunks complete and valid. Aggregating ...'
        & $Rscript --vanilla (Join-Path $SuiteRoot 'R/aggregate.R') $SuiteRoot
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
    $allStopped=$true
    foreach ($p in $procs) {
        if ($p -and -not $p.HasExited) {
            try { $p.Kill(); if(-not $p.WaitForExit(30000)){$allStopped=$false} }
            catch { if(-not $p.HasExited){$allStopped=$false} }
        }
    }
    if ($leaseOwned -and $allStopped) { if(Test-Path -LiteralPath $controllerFile){Remove-Item -LiteralPath $controllerFile -Force}; Remove-Item -LiteralPath $leaseFile -Force }
    elseif($leaseOwned){Write-Host 'Owned worker shutdown unconfirmed; active marker retained'; $script:RunExitCode=1}
    foreach($name in $oldEnv.Keys){[Environment]::SetEnvironmentVariable($name,$oldEnv[$name],'Process')}
    if ($LockStream) { $LockStream.Dispose() }
}
exit $script:RunExitCode
