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
    # S5 mode (amendment A3): disabled | optional | required. Absent key
    # defaults to 'disabled' — S5 ships disabled by default (cloud runs
    # have no HCP data; participant-level measurements stay on the
    # machine that holds them). An unrecognised value is a hard error:
    # S5's data-access behaviour must never be ambiguous.
    $s5Mode = 'disabled'
    if ($cfg.PSObject.Properties.Name -contains 'S5Mode') {
        $s5Mode = ([string]$cfg.S5Mode).ToLowerInvariant()
    }
    if ($s5Mode -notin @('disabled', 'optional', 'required')) {
        throw "config.json S5Mode must be 'disabled', 'optional' or 'required', got '$($cfg.S5Mode)'."
    }
    $s5Raw = $cfg.S5Replicates
    if ($s5Mode -ne 'disabled' -and ($null -eq $s5Raw -or
        $s5Raw -is [string] -or $s5Raw -is [bool] -or
        $s5Raw -ne [Math]::Floor([double]$s5Raw) -or $s5Raw -lt 10000 -or
        $s5Raw -gt 1000000 -or ($s5Raw % 10000) -ne 0)) {
        throw 'Enabled S5Replicates must be a whole multiple of 10,000 in 10,000..1,000,000; change by registered amendment only.'
    }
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
        S5Mode         = $s5Mode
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
    # Amendment A3: with S5Mode 'optional', Run-Suite.ps1 writes
    # work/s5-skipped.txt when the HCP data is unavailable; the plan then
    # carries S5 as zero-work (recorded skip) instead of pending forever.
    $s5Skipped = $Config.S5Mode -eq 'optional' -and (Test-Path (Join-Path $SuiteRoot 'work/s5-skipped.txt'))
    $plan = foreach ($s in $scen) {
        $total = [int]$s.totalReps
        $profile = if ($s.PSObject.Properties.Name -contains 'profile') { [string]$s.profile } else { 'generic' }
        if ($s.id -eq 's5_real') {
            if ($Config.S5Mode -eq 'disabled' -or $s5Skipped) {
                # Disabled (or recorded skip): S5 is not part of this
                # run's work at all. Any s5 chunk files present are
                # unexpected and the validator will flag them.
                $total = 0
            } else {
                if ($Config.S5Replicates -lt 10000 -or $Config.S5Replicates -gt 1000000 -or
                    ($Config.S5Replicates % [int]$s.chunkReps) -ne 0) { throw 'S5 scale is outside the registered envelope or has partial chunks' }
                $total = $Config.S5Replicates
            }
        }
        [pscustomobject]@{
            Id        = [string]$s.id
            Suite     = [string]$s.suite
            TotalReps = [int]$total
            ChunkReps = [int]$s.chunkReps
            Chunks    = [int]($total / [int]$s.chunkReps)
            Profile   = $profile
        }
    }
    @($plan)
}

function ConvertTo-DoubleInvariant {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return [double]::NaN }
    $v=0.0
    if (-not [double]::TryParse($Text,[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$v)) { return [double]::NaN }
    return $v
}

# ---------------------------------------------------------------------------
# Chunk validation contract (amendment A3). This is the PowerShell mirror
# of R/validate.R: ONE contract, two implementations, tested against the
# same fixtures (tests/test-powershell.ps1 and tests/test-a3.R). A chunk
# counts toward progress ONLY if Test-ChunkFile validates it: exact
# filename, era (suite_version column equals the VERSION file), exact
# scenario/chunk/rstart/reps, exact profile row set, integer tallies in
# range with the registered nesting. Invalid and unexpected files are
# reported by name and make IsComplete false; they never count as reps.
# The 'generic' profile (hand-written test plans without a profile field)
# enforces the structural checks only.
# ---------------------------------------------------------------------------

$S5MeasureNames = @('subcort_gm_icv', 'cort_wm_icv', 'thalamus_l_icv',
    'caudate_l_icv', 'caudate_r_icv', 'choroid_l_icv',
    'mean_thickness', 'total_area')

function ConvertTo-CountOrNull {
    param([AllowNull()][string]$Text)
    if ($null -eq $Text) { return $null }
    $t = $Text
    if($t -cnotmatch '^(0|[1-9][0-9]*)$'){ return $null }
    $v=ConvertTo-DoubleInvariant $t
    if (-not [double]::IsFinite($v) -or $v -ne [Math]::Floor($v)) { return $null }
    return $v
}

function Test-Tally5Row {
    # Returns '' when the row's 5-tally set for $Prefix is valid, else a
    # reason string. Nesting: 05 >= 001 >= 51 >= 68 >= zero, all in
    # [0, Reps].
    param([Parameter(Mandatory)]$Row, [Parameter(Mandatory)][string]$Prefix,
          [Parameter(Mandatory)][int]$Reps, [Parameter(Mandatory)][string[]]$Cols)
    $vals = @()
    foreach ($suffix in @('05', '001', '51', '68', 'zero')) {
        $cl = "$Prefix$suffix"
        if ($Cols -notcontains $cl) { return "missing column $cl" }
        $n = ConvertTo-CountOrNull ([string]$Row.$cl)
        if ($null -eq $n) { return "tally $cl is not an integer" }
        $vals += $n
    }
    if (@($vals | Where-Object { $_ -lt 0 -or $_ -gt $Reps }).Count -gt 0) {
        return "tally $Prefix counts out of [0, reps]"
    }
    if (-not ($vals[0] -ge $vals[1] -and $vals[1] -ge $vals[2] -and
              $vals[2] -ge $vals[3] -and $vals[4] -le $vals[3])) {
        return "tally $Prefix nesting 05>=001>=51>=68>=zero violated"
    }
    return ''
}

function Test-ChunkFile {
    param([Parameter(Mandatory)][string]$Path,
          [Parameter(Mandatory)]$PlanEntry,
          [Parameter(Mandatory)][int]$ChunkIndex,
          [string]$ExpectedVersion = '')
    $result = [pscustomobject]@{ Valid = $false; Reason = ''; Reps = 0; Elapsed = 0.0 }
    $id = [string]$PlanEntry.Id
    $wantName = '{0}__c{1:d4}.csv' -f $id, $ChunkIndex
    if ([IO.Path]::GetFileName($Path) -cne $wantName) {
        $result.Reason = "filename is not $wantName"; return $result
    }
    $rows = $null
    $requiresSeal = $PlanEntry.PSObject.Properties.Name -contains 'RunId'
    $seal=$null
    if($requiresSeal){
        try {
            $seal=Get-Content -LiteralPath "$Path.sha256" -Raw
            if($seal -cnotmatch '\A[0-9a-f]{64}\r?\n?\z'){throw 'invalid receipt'}
            $seal=$seal.Trim()
            if($seal -cne (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()){throw 'checksum mismatch'}
        }catch{$result.Reason='missing, malformed or mismatched chunk receipt';return $result}
    }
    # Parse shape explicitly; Import-Csv alone ignores surplus fields.
    $parser=$null
    try {
        Add-Type -AssemblyName Microsoft.VisualBasic
        $parser=[Microsoft.VisualBasic.FileIO.TextFieldParser]::new($Path)
        $parser.SetDelimiters(',')
        $parser.HasFieldsEnclosedInQuotes=$true
        $header=$parser.ReadFields()
        if($header.Count -ne @($header|Sort-Object -CaseSensitive -Unique).Count){throw 'duplicate header'}
        while(-not $parser.EndOfData){
            $fields=$parser.ReadFields()
            if($fields.Count -ne $header.Count){throw 'row width mismatch'}
        }
        $rows=@(Import-Csv -LiteralPath $Path)
    } catch { $result.Reason='unreadable or malformed CSV'; return $result }
    finally {if($parser){$parser.Dispose()}}
    if ($rows.Count -eq 0) { $result.Reason = 'no rows'; return $result }
    $cols = @($rows[0].PSObject.Properties.Name)
    $chunkReps = [int]$PlanEntry.ChunkReps
    $reps = [Math]::Min($chunkReps, [int]$PlanEntry.TotalReps - ($ChunkIndex - 1) * $chunkReps)
    if ($ChunkIndex -lt 1 -or $reps -le 0 -or $reps -ne $chunkReps) { $result.Reason = 'chunk outside full-width plan'; return $result }
    $rstart = ($ChunkIndex - 1) * $chunkReps + 1
    $profile = if ($PlanEntry.PSObject.Properties.Name -contains 'Profile') {
        [string]$PlanEntry.Profile } else { 'generic' }
    if ($profile -ne 'generic') {
        $want = @('scenario','chunk','rstart','reps','elapsed_s','suite_version')
        $prefixes = @()
        switch ($profile) {
            'tally5x5' { $prefixes=@('d','t','p','w') }
            'tally5x5_oracle' { $prefixes=@('d','t','p','w','o') }
            's4cells' { $want+=@('rho','procedure','fwer_reps','false_holm_sum','planted_disc_sum','total_disc_sum','n_null','n_planted') }
            's5measures' {
                $want+=@('measure','n_subj','d05','d001','dzero','paired_n')
                foreach ($q in @('05','001')) { foreach($k in @('both','aovp_only','ref_only','neither')) { $want+="pr${q}_$k" } }
            }
            'mech' { $prefixes=@('a','b','c','e','f'); $want+=@('pb05','pi05','pv05','pn05','pb001','pi001','pv001','pn001') }
            default { $result.Reason='unknown profile'; return $result }
        }
        foreach($p in $prefixes) { foreach($q in @('05','001','51','68','zero')) { $want+="$p$q" } }
        $bound = $PlanEntry.PSObject.Properties.Name -contains 'RunId'
        if ($bound) { $want+='run_id' }
        if ($cols.Count -ne $want.Count -or @(Compare-Object $cols $want -CaseSensitive).Count -ne 0) {
            $result.Reason='chunk columns differ from exact registered schema'; return $result
        }
        foreach($rr in $rows) {
            if ($bound -and [string]$rr.run_id -cne [string]$PlanEntry.RunId) { $result.Reason='run_id mismatch'; return $result }
            foreach($cl in $want) {
                if ([string]::IsNullOrWhiteSpace([string]$rr.$cl)) { $result.Reason="missing value in $cl"; return $result }
            }
        }
        if ($cols -notcontains 'suite_version') {
            $result.Reason = 'missing suite_version column (pre-A3 chunk file; era mismatch)'
            return $result
        }
        foreach ($r in $rows) {
            if ([string]$r.suite_version -cne $ExpectedVersion) {
                $result.Reason = "suite_version is not $ExpectedVersion (era mismatch)"
                return $result
            }
        }
    }
    foreach ($cl in @('scenario', 'chunk', 'rstart', 'reps', 'elapsed_s')) {
        if ($cols -notcontains $cl) { $result.Reason = "missing column $cl"; return $result }
    }
    foreach ($r in $rows) {
        if ([string]$r.scenario -cne $id) { $result.Reason = 'scenario column does not match arm'; return $result }
        $cv = ConvertTo-CountOrNull ([string]$r.chunk)
        if ($null -eq $cv -or $cv -ne $ChunkIndex) { $result.Reason = 'chunk column does not match filename'; return $result }
        $rv = ConvertTo-CountOrNull ([string]$r.rstart)
        if ($null -eq $rv -or $rv -ne $rstart) { $result.Reason = "rstart must be $rstart"; return $result }
        $pv = ConvertTo-CountOrNull ([string]$r.reps)
        if ($null -eq $pv -or $pv -ne $reps) { $result.Reason = "reps must be $reps"; return $result }
    }
    $el = ConvertTo-DoubleInvariant ([string]$rows[0].elapsed_s)
    foreach ($r in $rows) {
        if ((ConvertTo-DoubleInvariant ([string]$r.elapsed_s)) -ne $el) {
            $result.Reason = 'elapsed_s differs across rows'; return $result
        }
    }
    if (-not [double]::IsFinite($el) -or $el -lt 0) { $result.Reason = 'elapsed_s negative'; return $result }

    switch ($profile) {
        'generic' { }
        { $_ -in @('tally5x5', 'tally5x5_oracle') } {
            if ($rows.Count -ne 1) { $result.Reason = 'expected exactly 1 row'; return $result }
            $prefixes = @('d', 't', 'p', 'w')
            if ($profile -eq 'tally5x5_oracle') { $prefixes += 'o' }
            foreach ($p in $prefixes) {
                $why = Test-Tally5Row -Row $rows[0] -Prefix $p -Reps $reps -Cols $cols
                if ($why) { $result.Reason = $why; return $result }
            }
        }
        's4cells' {
            if ($rows.Count -ne 6) { $result.Reason = 'expected exactly 6 rows (3 rho x 2 procedures)'; return $result }
            $m = if ($id -match 'f51') { 51 } else { 68 }
            $nPlanted = if ($id -match 'sparse') { [Math]::Floor(0.1 * $m) } else { 0 }
            $nNull = $m - $nPlanted
            $keys = @{}
            foreach ($r in $rows) {
                $rhoVal=ConvertTo-DoubleInvariant ([string]$r.rho)
                if([string]$r.rho -cnotin @('0.3','0.45','0.6') -or $rhoVal -notin @(0.3,0.45,0.6) -or $r.procedure -cnotin @('aovp','honest')){$result.Reason='invalid S4 cell';return $result}
                $key = "$($rhoVal.ToString([Globalization.CultureInfo]::InvariantCulture))|$($r.procedure)"
                if ($keys.ContainsKey($key)) { $result.Reason = "duplicate cell $key"; return $result }
                $keys[$key] = $true
                $fw = ConvertTo-CountOrNull ([string]$r.fwer_reps)
                $fa = ConvertTo-CountOrNull ([string]$r.false_holm_sum)
                $pl = ConvertTo-CountOrNull ([string]$r.planted_disc_sum)
                $to = ConvertTo-CountOrNull ([string]$r.total_disc_sum)
                $nn = ConvertTo-CountOrNull ([string]$r.n_null)
                $np = ConvertTo-CountOrNull ([string]$r.n_planted)
                if ($null -eq $fw -or $fw -lt 0 -or $fw -gt $reps) { $result.Reason = 'fwer_reps out of [0, reps]'; return $result }
                if ($null -eq $fa -or $fa -lt 0 -or $fa -gt $reps * $nNull) { $result.Reason = 'false_holm_sum out of range'; return $result }
                if ($fa -lt $fw -or $fa -gt $fw*$nNull) { $result.Reason='FWER/false discovery invariant violated'; return $result }
                if ($null -eq $pl -or $pl -lt 0 -or $pl -gt $reps * $nPlanted) { $result.Reason = 'planted_disc_sum out of range'; return $result }
                if ($null -eq $to -or $to -ne $fa + $pl) { $result.Reason = 'total_disc_sum != false + planted'; return $result }
                if ($nn -ne $nNull -or $np -ne $nPlanted) { $result.Reason = 'n_null/n_planted do not match the arm'; return $result }
            }
            foreach ($rho in @('0.3', '0.45', '0.6')) {
                foreach ($pr in @('aovp', 'honest')) {
                    if (-not $keys.ContainsKey("$rho|$pr")) {
                        $result.Reason = "missing cell rho=$rho procedure=$pr"; return $result
                    }
                }
            }
        }
        's5measures' {
            if ($rows.Count -ne 8) { $result.Reason = 'expected exactly 8 rows (one per registered measure)'; return $result }
            $seen = @{}
            foreach ($r in $rows) {
                $mn = [string]$r.measure
                if ($script:S5MeasureNames -cnotcontains $mn) { $result.Reason = "unknown measure $mn"; return $result }
                if ($seen.ContainsKey($mn)) { $result.Reason = "duplicate measure $mn"; return $result }
                $seen[$mn] = $true
                $ns = ConvertTo-CountOrNull ([string]$r.n_subj)
                $d05 = ConvertTo-CountOrNull ([string]$r.d05)
                $d001 = ConvertTo-CountOrNull ([string]$r.d001)
                $dz = ConvertTo-CountOrNull ([string]$r.dzero)
                if ($null -eq $ns -or $ns -lt 0 -or $ns -gt [int]::MaxValue) { $result.Reason = 'n_subj invalid'; return $result }
                if($bound) {
                    if ($PlanEntry.PSObject.Properties.Name -cnotcontains 'S5PoolCounts' -or
                        $null -eq $PlanEntry.S5PoolCounts -or
                        -not $PlanEntry.S5PoolCounts.Contains($mn) -or
                        $ns -ne $PlanEntry.S5PoolCounts[$mn]) {
                        $result.Reason='S5 pool counts contradict validated cache or missing binding'; return $result
                    }
                }
                if ($null -eq $d05 -or $null -eq $d001 -or $null -eq $dz -or
                    $d05 -lt 0 -or $dz -lt 0 -or $d05 -gt $reps -or -not ($dz -le $d001 -and $d001 -le $d05)) {
                    $result.Reason = 'S5 counts violate 0<=zero<=001<=05<=reps'; return $result
                }
                if ($ns -lt 391 -and ($d05 -ne 0 -or $d001 -ne 0 -or $dz -ne 0)) {
                    $result.Reason = 'pool below 391 but counts are nonzero'; return $result
                }
                $pn = ConvertTo-CountOrNull ([string]$r.paired_n)
                if ($null -eq $pn -or $pn -lt 0 -or $pn -gt $reps) { $result.Reason = 'paired_n out of [0, reps]'; return $result }
                $sum5 = 0.0; $sum1 = 0.0; $b5 = $null; $r5 = $null; $b1 = $null; $r1 = $null; $a5v = $null; $a1v = $null
                foreach ($lvl in @('05', '001')) {
                    $b = ConvertTo-CountOrNull ([string]$r."pr${lvl}_both")
                    $a = ConvertTo-CountOrNull ([string]$r."pr${lvl}_aovp_only")
                    $o = ConvertTo-CountOrNull ([string]$r."pr${lvl}_ref_only")
                    $n = ConvertTo-CountOrNull ([string]$r."pr${lvl}_neither")
                    if ($null -eq $b -or $null -eq $a -or $null -eq $o -or $null -eq $n -or
                        $b -lt 0 -or $a -lt 0 -or $o -lt 0 -or $n -lt 0) {
                        $result.Reason = "paired four-way counts invalid at .$lvl"; return $result
                    }
                    if ($b + $a + $o + $n -ne $pn) {
                        $result.Reason = "paired four-way counts do not sum to paired_n at .$lvl"; return $result
                    }
                    if ($lvl -eq '05') { $sum5 = $b + $a; $b5 = $b; $r5 = $o; $a5v = $a }
                    else { $sum1 = $b + $a; $b1 = $b; $r1 = $o; $a1v = $a }
                }
                if ($sum5 -gt $d05 -or $sum1 -gt $d001) {
                    $result.Reason = 'paired aovp rejections exceed the chunk aovp totals'; return $result
                }
                $expectPn = if ($ns -ge 391) { [Math]::Min(1000,$reps) } else { 0 }
                if ($pn -ne $expectPn -or ($d05-$sum5) -gt ($reps-$pn) -or
                    ($d001-$sum1) -gt ($d05-$sum5)) {
                    $result.Reason='paired subset or unpaired remainder invalid'; return $result
                }
                if ($b1 -gt $b5 -or ($b1 + $r1) -gt ($b5 + $r5) -or $sum1 -gt $sum5 -or
                    ($sum1+$r1) -gt ($sum5+$r5)) {
                    $result.Reason = 'paired .001 margins exceed .05 margins'; return $result
                }
                if ($ns -lt 391 -and $pn -ne 0) {
                    $result.Reason = 'pool below 391 but paired_n is nonzero'; return $result
                }
            }
        }
        'mech' {
            if ($rows.Count -ne 1) { $result.Reason = 'expected exactly 1 row'; return $result }
            foreach ($p in @('a', 'b', 'c', 'e', 'f')) {
                $why = Test-Tally5Row -Row $rows[0] -Prefix $p -Reps $reps -Cols $cols
                if ($why) { $result.Reason = $why; return $result }
            }
            $mr=$rows[0]
            if ([double]$mr.c05 -ne [double]$mr.e05 -or [double]$mr.c001 -ne [double]$mr.e001 -or
                [double]$mr.c001 -ne [double]$mr.c51 -or [double]$mr.e51 -ne [double]$mr.c68 -or
                [double]$mr.ezero -ne 0 -or [double]$mr.e68 -lt [double]$mr.czero) {
                $result.Reason='M1 shared-draw counting identities violated'; return $result
            }
            $pair=@{}
            foreach ($lvl in @('05', '001')) {
                $pb = ConvertTo-CountOrNull ([string]$rows[0]."pb$lvl")
                $pi = ConvertTo-CountOrNull ([string]$rows[0]."pi$lvl")
                $pv = ConvertTo-CountOrNull ([string]$rows[0]."pv$lvl")
                $pn2 = ConvertTo-CountOrNull ([string]$rows[0]."pn$lvl")
                $ac = ConvertTo-CountOrNull ([string]$rows[0]."a$lvl")
                $ec = ConvertTo-CountOrNull ([string]$rows[0]."e$lvl")
                if ($null -eq $pb -or $null -eq $pi -or $null -eq $pv -or $null -eq $pn2 -or $pb -lt 0 -or $pi -lt 0 -or $pv -lt 0 -or $pn2 -lt 0) {
                    $result.Reason = "paired discordance columns invalid at .$lvl"; return $result
                }
                if ($pb + $pi + $pv + $pn2 -ne $reps) { $result.Reason = "paired discordance does not sum to reps at .$lvl"; return $result }
                if ($pb + $pi -ne $ac) { $result.Reason = "paired margins != method (i) at .$lvl"; return $result }
                if ($pb + $pv -ne $ec) { $result.Reason = "paired margins != method (iv) at .$lvl"; return $result }
                $pair[$lvl]=@($pb,($pb+$pi),($pb+$pv),($pb+$pi+$pv))
            }
            for($i=0;$i -lt 4;$i++) { if($pair['001'][$i] -gt $pair['05'][$i]) { $result.Reason='M1 paired thresholds not nested'; return $result } }
        }
        default { $result.Reason = "unknown profile $profile"; return $result }
    }
    if($profile -eq 's5measures') {
        $signature=(@($rows|Sort-Object measure|ForEach-Object{"$($_.measure)=$($_.n_subj)"})) -join ';'
        $result|Add-Member -NotePropertyName PoolSignature -NotePropertyValue $signature
    }
    if($requiresSeal){
        try {
            if($seal -cne (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() -or
                $seal -cne (Get-Content -LiteralPath "$Path.sha256" -Raw).Trim()){throw 'changed chunk'}
        }catch{$result.Reason='chunk or receipt changed during validation';return $result}
    }
    $result.Valid = $true; $result.Reps = $reps; $result.Elapsed = $el
    return $result
}

# Compare names ordinally, like the R validator. A receipt is only allowed
# alongside its exact registered CSV; no receipt alone earns progress.
function Get-ChunkInventoryProblems {
    param([Parameter(Mandatory)][AllowEmptyCollection()][array]$Files,[Parameter(Mandatory)][array]$Plan)
    $expected=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach($s in $Plan){for($c=1;$c -le $s.Chunks;$c++){[void]$expected.Add(('{0}__c{1:d4}.csv' -f $s.Id,$c))}}
    $csv=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach($f in $Files){if($f.Name -imatch '\.csv$'){[void]$csv.Add($f.Name)}}
    foreach($f in $Files){
        if($f.Name -imatch '\.csv$' -and -not $expected.Contains($f.Name)){"$($f.Name): unexpected file"}
        elseif($f.Name -imatch '\.csv\.sha256$'){
            $base=$f.Name.Substring(0,$f.Name.Length-7)
            if($f.Name -cnotlike '*.csv.sha256' -or -not $expected.Contains($base) -or -not $csv.Contains($base)){
                "$($f.Name): orphan or unexpected receipt"
            }
        }
    }
}

function Get-SuiteProgress {
    param([Parameter(Mandatory)][string]$SuiteRoot,
          [Parameter(Mandatory)][array]$Plan,
          [Parameter(Mandatory)][int]$Workers,
          [string]$CoreMode = '')
    $chunkDir = Join-Path $SuiteRoot 'work/chunks'
    $versionPath = Join-Path $SuiteRoot 'VERSION'
    $expectedVersion = if (Test-Path $versionPath) {
        (Get-Content $versionPath -Raw).Trim() } else { '' }
    $allFiles = @()
    if (Test-Path $chunkDir) {
        $allFiles = @(Get-ChildItem -LiteralPath $chunkDir -Force -File)
    }
    $files = @($allFiles | Where-Object { $_.Extension -ieq '.csv' })
    $byName = [Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    foreach ($f in $files) { $byName[$f.Name] = $f }
    $invalidFiles = [Collections.Generic.List[string]]::new()
    # Amendment A3: only VALIDATED chunks count. (The pre-A3 version
    # summed the first row's reps of any file with a matching name and
    # declared completion on a global >= comparison — one fabricated CSV
    # could complete an arm; see prior regression finding §2 P0.)
    $perScenario = foreach ($s in $Plan) {
        $doneReps = 0; $elapsed = 0.0; $validChunks = 0; $missing = 0
        $invalid = [Collections.Generic.List[string]]::new()
        $poolSignature=$null
        for ($c = 1; $c -le $s.Chunks; $c++) {
            $name = '{0}__c{1:d4}.csv' -f $s.Id, $c
            if (-not $byName.ContainsKey($name)) { $missing++; continue }
            $t = Test-ChunkFile -Path $byName[$name].FullName -PlanEntry $s `
                -ChunkIndex $c -ExpectedVersion $expectedVersion
            if($t.Valid -and $s.Id -eq 's5_real' -and $t.PSObject.Properties.Name -contains 'PoolSignature'){
                if($null -ne $poolSignature -and $poolSignature -cne $t.PoolSignature){$t.Valid=$false;$t.Reason='S5 pool sizes changed across chunks'}
                else {$poolSignature=$t.PoolSignature}
            }
            if ($t.Valid) {
                $validChunks++; $doneReps += $t.Reps; $elapsed += $t.Elapsed
            } else {
                $invalid.Add("${name}: $($t.Reason)")
                $invalidFiles.Add("${name}: $($t.Reason)")
            }
        }
        $secPerRep = if ($doneReps -gt 0) { $elapsed / $doneReps } else { $null }
        [pscustomobject]@{
            Id             = $s.Id
            Suite          = $s.Suite
            TotalReps      = $s.TotalReps
            CompletedReps  = $doneReps
            CompletedChunks = $validChunks
            TotalChunks    = $s.Chunks
            InvalidChunks  = @($invalid)
            MissingChunks  = $missing
            ArmComplete    = ($validChunks -eq $s.Chunks -and $invalid.Count -eq 0)
            ElapsedSeconds = [Math]::Round($elapsed, 1)
            SecPerRep      = $secPerRep
            PctComplete    = if ($s.TotalReps -gt 0) { [Math]::Round(100.0 * $doneReps / $s.TotalReps, 2) } else { 100.0 }
        }
    }
    foreach ($problem in @(Get-ChunkInventoryProblems -Files $allFiles -Plan $Plan)) {
        $invalidFiles.Add($problem)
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
    if ($globalSecPerRep -and @($perScenario | Where-Object { $_.TotalReps -gt $_.CompletedReps -and $null -eq $_.SecPerRep }).Count -eq 0) {
        $remainingWork = 0.0
        foreach ($p in $perScenario) {
            $spr = if ($null -ne $p.SecPerRep) { $p.SecPerRep } else { $globalSecPerRep }
            $remainingWork += ($p.TotalReps - $p.CompletedReps) * $spr
        }
        $eta = [Math]::Round($remainingWork / [Math]::Max(1, $Workers), 0)
    }
    $allArmsComplete = @($perScenario | Where-Object { -not $_.ArmComplete }).Count -eq 0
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
        InvalidFiles   = @($invalidFiles)
        IsComplete     = ($allArmsComplete -and $invalidFiles.Count -eq 0)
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
    if ($Progress.PSObject.Properties.Name -contains 'InvalidFiles' -and
        $Progress.InvalidFiles -and $Progress.InvalidFiles.Count -gt 0) {
        $lines.Add("INVALID chunk file(s) present — the suite cannot complete until these are resolved:")
        foreach ($bad in $Progress.InvalidFiles) { $lines.Add("  $bad") }
    }
    $lines -join [Environment]::NewLine
}

Export-ModuleMember -Function Read-SuiteConfig, Get-ScenarioPlan, Get-SuiteProgress,
    Format-SuiteProgress, Format-TimeSpanShort, ConvertTo-DoubleInvariant,
    Get-CpuTopology, Resolve-SuiteWorkers, Test-ChunkFile, ConvertTo-CountOrNull, Get-ChunkInventoryProblems
