# Shared helpers for the HCP secondary suite (PowerShell 7).
# Used by Setup.ps1, Run-Suite.ps1, Show-Progress.ps1, Aggregate.ps1.
# Deliberately uses only long-stable cmdlets: no Write-Progress (plain text
# status blocks instead), no New-Guid, no Export-Csv, no ThreadJob — see the
# PowerShell 7.5-7.7 changelog review in README.md.

function Get-CpuTopology {
    # Physical vs logical processor counts. Physical cores are what a worker
    # count should be based on: logical processors include hyperthreading /
    # SMT threads, which share one physical core's machinery and do NOT
    # double throughput. Returns $null when detection fails; callers fall
    # back with a warning.
    # -SysCpuRoot is injectable so tests can point at a synthetic sysfs tree.
    param([string]$SysCpuRoot = '/sys/devices/system/cpu')
    if ($IsWindows) {
        try {
            $procs = @(Get-CimInstance Win32_Processor -ErrorAction Stop)
            $phys = ($procs | Measure-Object -Property NumberOfCores -Sum).Sum
            $logi = ($procs | Measure-Object -Property NumberOfLogicalProcessors -Sum).Sum
            if ($phys -gt 0 -and $logi -gt 0) {
                return [pscustomobject]@{
                    Physical = [int]$phys
                    Logical  = [int]$logi
                    Source   = 'Win32_Processor (CIM)'
                }
            }
        } catch { }
        return $null
    }
    # Linux (and any Unix with a sysfs-style /sys): count unique
    # (physical_package_id, core_id) pairs = physical cores; the number of
    # cpu<N> directories = logical processors.
    try {
        if (Test-Path $SysCpuRoot) {
            $cpuDirs = @(Get-ChildItem -Path $SysCpuRoot -Directory -ErrorAction Stop |
                Where-Object { $_.Name -match '^cpu\d+$' })
            if ($cpuDirs.Count -gt 0) {
                $pairs = @{}
                $topoOk = $true
                foreach ($d in $cpuDirs) {
                    $pkgFile = Join-Path $d.FullName 'topology/physical_package_id'
                    $coreFile = Join-Path $d.FullName 'topology/core_id'
                    if ((Test-Path $pkgFile) -and (Test-Path $coreFile)) {
                        $p = (Get-Content $pkgFile -Raw).Trim()
                        $c = (Get-Content $coreFile -Raw).Trim()
                        $pairs["$p/$c"] = $true
                    } else { $topoOk = $false; break }
                }
                if ($topoOk -and $pairs.Count -gt 0) {
                    return [pscustomobject]@{
                        Physical = $pairs.Count
                        Logical  = $cpuDirs.Count
                        Source   = 'sysfs topology'
                    }
                }
            }
        }
    } catch { }
    # Fallback: parse lscpu (physical = sockets x cores per socket).
    try {
        $cmd = Get-Command 'lscpu' -ErrorAction Stop
        $sockets = $null; $coresPer = $null; $cpus = $null
        foreach ($line in (& $cmd.Source 2>$null)) {
            if ($line -match '^Socket\(s\):\s+(\d+)') { $sockets = [int]$Matches[1] }
            elseif ($line -match '^Core\(s\) per socket:\s+(\d+)') { $coresPer = [int]$Matches[1] }
            elseif ($line -match '^CPU\(s\):\s+(\d+)') { $cpus = [int]$Matches[1] }
        }
        if ($sockets -and $coresPer -and $cpus) {
            return [pscustomobject]@{
                Physical = [int]($sockets * $coresPer)
                Logical  = [int]$cpus
                Source   = 'lscpu'
            }
        }
    } catch { }
    return $null
}

function Read-SuiteConfig {
    param([Parameter(Mandatory)][string]$SuiteRoot,
          [string]$SysCpuRoot = '/sys/devices/system/cpu')
    $cfgPath = Join-Path $SuiteRoot 'config.json'
    if (-not (Test-Path $cfgPath)) { throw "config.json not found at $cfgPath" }
    $cfg = Get-Content $cfgPath -Raw | ConvertFrom-Json
    $installRoot = [string]$cfg.InstallRoot
    if ([string]::IsNullOrWhiteSpace($installRoot)) { $installRoot = $SuiteRoot }
    $rawWorkers = [int]$cfg.Workers
    $topo = Get-CpuTopology -SysCpuRoot $SysCpuRoot
    $physical = if ($topo) { [int]$topo.Physical } else { $null }
    $logical  = if ($topo) { [int]$topo.Logical } else { $null }
    if ($rawWorkers -gt 0) {
        # A Workers value set in config.json is used verbatim.
        $workers = $rawWorkers
    } elseif ($physical) {
        # Default leaves two PHYSICAL cores free. Logical processors
        # (hyperthreading) must not inflate this.
        $workers = [Math]::Max(1, $physical - 2)
    } else {
        Write-Warning 'CPU topology detection failed; default worker count falls back to logical processors - 2.'
        $workers = [Math]::Max(1, [Environment]::ProcessorCount - 2)
    }
    [pscustomobject]@{
        SuiteRoot      = $SuiteRoot
        InstallRoot    = $installRoot
        HcpPath        = [string]$cfg.HcpPath
        RscriptPath    = if ($cfg.PSObject.Properties.Name -contains 'RscriptPath') { [string]$cfg.RscriptPath } else { '' }
        Workers        = $workers
        ConfigWorkers  = $rawWorkers
        PhysicalCores  = $physical
        LogicalCores   = $logical
        S5Replicates   = [int]$cfg.S5Replicates
        RefreshSeconds = if ($cfg.RefreshSeconds) { [int]$cfg.RefreshSeconds } else { 15 }
        ConfigPath     = $cfgPath
    }
}

function Read-SuiteAnswer {
    # Next prompt answer: from the injectable queue when one is supplied
    # (tests), otherwise a real Read-Host.
    param([System.Collections.Queue]$Answers, [Parameter(Mandatory)][string]$Prompt)
    if ($Answers -and $Answers.Count -gt 0) { return [string]$Answers.Dequeue() }
    return [string](Read-Host $Prompt)
}

function Resolve-SuiteWorkers {
    # My worker-choice flow. Decides how many parallel Rscript
    # workers to launch and whether the cap is physical cores only or
    # includes logical (hyperthreading/SMT) processors.
    #
    # Precedence: -Workers parameter > interactive prompt > config.json
    # Workers (verbatim) > default (physical cores - 2). The returned
    # object carries Workers, CoreMode ('Physical'|'Logical'), Source
    # ('parameter'|'prompt'|'config'|'default'), Physical, Logical.
    param([Parameter(Mandatory)]$Config,
          [int]$WorkersParam = 0,
          [string]$CoreModeParam = '',
          [bool]$Interactive = $true,
          [System.Collections.Queue]$Answers)
    if ($CoreModeParam -and $CoreModeParam -notin @('Physical', 'Logical')) {
        throw "CoreMode must be 'Physical' or 'Logical', got '$CoreModeParam'."
    }
    $physical = $Config.PhysicalCores
    $logical  = $Config.LogicalCores
    if (-not $physical) { $physical = [Environment]::ProcessorCount }
    if (-not $logical)  { $logical  = [Environment]::ProcessorCount }
    $physical = [int]$physical; $logical = [int]$logical
    if ($logical -lt $physical) { $logical = $physical }

    # 1) Explicit -Workers wins outright; no prompting, ever.
    if ($WorkersParam -gt 0) {
        $mode = if ($CoreModeParam) { $CoreModeParam } else { 'Physical' }
        return [pscustomobject]@{ Workers = $WorkersParam; CoreMode = $mode
            Source = 'parameter'; Physical = $physical; Logical = $logical }
    }

    # 2) Non-interactive: config (verbatim) or the physical default.
    if (-not $Interactive) {
        $mode = if ($CoreModeParam) { $CoreModeParam } else { 'Physical' }
        $cap = if ($mode -eq 'Logical') { $logical } else { $physical }
        $w = [int]$Config.Workers
        $src = if ([int]$Config.ConfigWorkers -gt 0) { 'config' } else { 'default' }
        if ($w -gt $cap) {
            Write-Host "NOTE: worker count $w exceeds the $mode cap ($cap detected cores); clamping to $cap."
            $w = $cap
        }
        if ($w -lt 1) { $w = 1 }
        return [pscustomobject]@{ Workers = $w; CoreMode = $mode
            Source = $src; Physical = $physical; Logical = $logical }
    }

    # 3) Interactive: explain, ask mode, ask count.
    Write-Host "Detected: $physical physical cores, $logical logical processors."
    Write-Host ''
    Write-Host 'How should the workers be spread across the CPU?'
    Write-Host '  Physical cores only: each worker gets a real core to itself. This is'
    Write-Host '    the fastest speed per worker, and the coolest and quietest option.'
    Write-Host '  Logical cores too (hyperthreading / SMT): each physical core appears'
    Write-Host '    as two processors, but the two share one core''s machinery. For this'
    Write-Host '    suite''s number-crunching that typically adds about 10-30% total'
    Write-Host '    speed, never double. The cost is higher sustained CPU temperatures'
    Write-Host '    and more fan noise, and each individual worker runs slower.'
    Write-Host ''
    if ($CoreModeParam) {
        $mode = $CoreModeParam
    } else {
        $a = Read-SuiteAnswer -Answers $Answers -Prompt 'Use physical cores only, or logical cores too? [P]hysical / [L]ogical (default Physical)'
        $mode = if ($a -match '^\s*(l|logical)') { 'Logical' } else { 'Physical' }
    }
    $cap = if ($mode -eq 'Logical') { $logical } else { $physical }
    if ([int]$Config.ConfigWorkers -gt 0) { $default = [int]$Config.ConfigWorkers }
    elseif ($mode -eq 'Logical') { $default = $physical }
    else { $default = [Math]::Max(1, $physical - 2) }
    if ($default -gt $cap) { $default = $cap }
    if ($default -lt 1) { $default = 1 }
    $w = $null; $lastN = $null
    for ($attempt = 1; $attempt -le 2 -and -not $w; $attempt++) {
        $a = Read-SuiteAnswer -Answers $Answers -Prompt "How many workers? (1-$cap, default $default)"
        if ([string]::IsNullOrWhiteSpace($a)) { $w = $default; break }
        $n = 0
        if ([int]::TryParse($a.Trim(), [ref]$n)) {
            $lastN = $n
            if ($n -ge 1 -and $n -le $cap) { $w = $n }
            else { Write-Host "That is outside 1-$cap (the $mode cap for this machine)." }
        } else {
            Write-Host 'Please enter a whole number.'
        }
    }
    if (-not $w) {
        # One re-prompt already happened; clamp whatever was last entered.
        $w = if ($null -ne $lastN) { [Math]::Min([Math]::Max(1, $lastN), $cap) } else { $default }
    }
    return [pscustomobject]@{ Workers = $w; CoreMode = $mode
        Source = 'prompt'; Physical = $physical; Logical = $logical }
}

function Get-ScenarioPlan {
    param([Parameter(Mandatory)][string]$SuiteRoot,
          [Parameter(Mandatory)]$Config)
    $jsonPath = Join-Path $SuiteRoot 'scenarios.json'
    if (-not (Test-Path $jsonPath)) { throw "scenarios.json not found at $jsonPath" }
    $scen = Get-Content $jsonPath -Raw | ConvertFrom-Json
    $plan = foreach ($s in $scen) {
        $total = [int]$s.totalReps
        if ($s.id -eq 's5_real') {
            # Config knob: scale only, rounded down to whole chunks.
            $total = [Math]::Floor($Config.S5Replicates / [int]$s.chunkReps) * [int]$s.chunkReps
        }
        [pscustomobject]@{
            Id        = [string]$s.id
            Suite     = [string]$s.suite
            TotalReps = [int]$total
            ChunkReps = [int]$s.chunkReps
            Chunks    = [int]($total / [int]$s.chunkReps)
        }
    }
    @($plan)
}

function ConvertTo-DoubleInvariant {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return 0.0 }
    [double]::Parse($Text, [Globalization.CultureInfo]::InvariantCulture)
}

function Get-SuiteProgress {
    param([Parameter(Mandatory)][string]$SuiteRoot,
          [Parameter(Mandatory)][array]$Plan,
          [Parameter(Mandatory)][int]$Workers,
          [string]$CoreMode = '')
    $chunkDir = Join-Path $SuiteRoot 'work/chunks'
    $files = @()
    if (Test-Path $chunkDir) {
        $files = @(Get-ChildItem -Path $chunkDir -Filter '*.csv' -File)
    }
    $perScenario = foreach ($s in $Plan) {
        $mine = @($files | Where-Object { $_.Name -like "$($s.Id)__c*.csv" })
        $doneReps = 0; $elapsed = 0.0
        foreach ($f in $mine) {
            try {
                $first = Import-Csv $f.FullName | Select-Object -First 1
                if ($first) {
                    $doneReps += [int]$first.reps
                    $elapsed += ConvertTo-DoubleInvariant ([string]$first.elapsed_s)
                }
            } catch { }
        }
        $secPerRep = if ($doneReps -gt 0) { $elapsed / $doneReps } else { $null }
        [pscustomobject]@{
            Id             = $s.Id
            Suite          = $s.Suite
            TotalReps      = $s.TotalReps
            CompletedReps  = $doneReps
            CompletedChunks = $mine.Count
            TotalChunks    = $s.Chunks
            ElapsedSeconds = [Math]::Round($elapsed, 1)
            SecPerRep      = $secPerRep
            PctComplete    = if ($s.TotalReps -gt 0) { [Math]::Round(100.0 * $doneReps / $s.TotalReps, 2) } else { 100.0 }
        }
    }
    $totalReps = ($Plan | Measure-Object -Property TotalReps -Sum).Sum
    $doneTotal = ($perScenario | Measure-Object -Property CompletedReps -Sum).Sum
    $elapsedTotal = ($perScenario | Measure-Object -Property ElapsedSeconds -Sum).Sum
    # Wall-clock elapsed: chunk CSVs are written on completion, so the
    # earliest chunk file's creation time is the run's start plus at most
    # one chunk's duration. ElapsedSeconds above is summed WORKER time
    # (every worker's chunk runtimes added together), which runs about
    # Workers x the clock time — do not present it as elapsed time.
    $wallElapsed = $null
    if ($files.Count -gt 0) {
        $earliest = ($files | Measure-Object -Property CreationTime -Minimum).Minimum
        if ($earliest) { $wallElapsed = [Math]::Round(((Get-Date) - $earliest).TotalSeconds, 0) }
    }
    $globalSecPerRep = if ($doneTotal -gt 0) { $elapsedTotal / $doneTotal } else { $null }
    # ETA: sum of remaining work (in single-worker seconds) / workers.
    $eta = $null
    if ($globalSecPerRep) {
        $remainingWork = 0.0
        foreach ($p in $perScenario) {
            $spr = if ($null -ne $p.SecPerRep) { $p.SecPerRep } else { $globalSecPerRep }
            $remainingWork += ($p.TotalReps - $p.CompletedReps) * $spr
        }
        $eta = [Math]::Round($remainingWork / [Math]::Max(1, $Workers), 0)
    }
    [pscustomobject]@{
        Scenarios      = @($perScenario)
        TotalReps      = [int]$totalReps
        CompletedReps  = [int]$doneTotal
        PctComplete    = if ($totalReps -gt 0) { [Math]::Round(100.0 * $doneTotal / $totalReps, 2) } else { 100.0 }
        ElapsedSeconds = [Math]::Round($elapsedTotal, 1)
        WallElapsedSeconds = $wallElapsed
        EtaSeconds     = $eta
        Workers        = $Workers
        CoreMode       = $CoreMode
        IsComplete     = ($doneTotal -ge $totalReps)
    }
}

function Format-TimeSpanShort {
    param([Nullable[double]]$Seconds)
    if ($null -eq $Seconds) { return 'unknown' }
    $ts = [TimeSpan]::FromSeconds([double]$Seconds)
    if ($ts.TotalDays -ge 1) { return ('{0}d {1}h {2}m' -f [int]$ts.TotalDays, $ts.Hours, $ts.Minutes) }
    if ($ts.TotalHours -ge 1) { return ('{0}h {1}m' -f [int]$ts.TotalHours, $ts.Minutes) }
    if ($ts.TotalMinutes -ge 1) { return ('{0}m {1}s' -f [int]$ts.TotalMinutes, $ts.Seconds) }
    return ('{0}s' -f [int]$ts.TotalSeconds)
}

function Format-SuiteProgress {
    param([Parameter(Mandatory)]$Progress)
    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add('--- HCP secondary suite progress ---')
    foreach ($p in $Progress.Scenarios) {
        $lines.Add(('{0,-16} {1,6:N0}/{2,7:N0} reps  {3,6:F1}%  ({4}/{5} chunks)' -f
            $p.Id, $p.CompletedReps, $p.TotalReps, $p.PctComplete,
            $p.CompletedChunks, $p.TotalChunks))
    }
    $lines.Add(('{0,-16} {1,6:N0}/{2,7:N0} reps  {3,6:F1}%  elapsed {4}  ETA {5}' -f
        'TOTAL', $Progress.CompletedReps, $Progress.TotalReps, $Progress.PctComplete,
        (Format-TimeSpanShort $Progress.WallElapsedSeconds),
        (Format-TimeSpanShort $Progress.EtaSeconds)))
    $lines -join [Environment]::NewLine
}

Export-ModuleMember -Function Read-SuiteConfig, Get-ScenarioPlan, Get-SuiteProgress,
    Format-SuiteProgress, Format-TimeSpanShort, ConvertTo-DoubleInvariant,
    Get-CpuTopology, Resolve-SuiteWorkers
