# A4 production provenance. A manifest is a consistency receipt, not a
# signature: private run directories and independent replay remain necessary.
$ErrorActionPreference='Stop'
# Linux procfs start ticks are stable across processes; .NET StartTime
# estimates can differ by milliseconds on Linux. Include boot identity.
function Get-ProcessStamp([int]$ProcessId) {
    if($IsLinux){
        $stat=Get-Content -LiteralPath "/proc/$ProcessId/stat" -Raw
        $end=$stat.LastIndexOf(')')
        if($end -lt 0){throw 'invalid process stat'}
        $fields=$stat.Substring($end+1).Trim() -split '\s+'
        if($fields.Count -lt 20 -or $fields[19] -notmatch '^\d+$'){throw 'invalid process start time'}
        $boot=(Get-Content -LiteralPath '/proc/sys/kernel/random/boot_id' -Raw).Trim()
        return "$boot/$($fields[19])"
    }
    return (Get-Process -Id $ProcessId -ErrorAction Stop).StartTime.ToUniversalTime().Ticks.ToString()
}
function Get-Hash([string]$Path) {
    if(-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw "Missing identity input: $Path" }
    (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}
function Get-SourceIdentity([string]$Root) {
    $paths=@('VERSION','REGISTRATION.md','scenarios.json','README.md',
        'Aggregate.ps1','Run-Suite.ps1','Setup.ps1','Show-Progress.ps1','SuiteCommon.psm1',
        'RunIdentity.psm1','Verify-Run.ps1','Verify-Worker.ps1','Pilot.ps1','checkpoint.py','Checkpoint.ps1','setup.sh','run-suite.sh','setup.bat','run-suite.bat',
        'reference/bench-1000-counts.txt')
    $paths+=@(Get-ChildItem -LiteralPath (Join-Path $Root 'R') -File -Filter '*.R' | ForEach-Object { "R/$($_.Name)" })
    $paths | Sort-Object | ForEach-Object { [pscustomobject]@{path=$_; sha256=Get-Hash (Join-Path $Root $_)} }
}
function Get-PackageIdentity([string]$PackageRoot) {
    if(-not (Test-Path -LiteralPath $PackageRoot -PathType Container)){throw 'Missing package tree'}
    @(Get-ChildItem -LiteralPath $PackageRoot -File -Recurse | Sort-Object FullName | ForEach-Object {
      [pscustomobject]@{path=[IO.Path]::GetRelativePath($PackageRoot,$_.FullName).Replace('\','/');sha256=Get-Hash $_.FullName}
    })
}
function Read-SetupIdentity([string]$Root) {
    $file=Join-Path $Root 'work/setup-status.json'
    $s=Get-Content -LiteralPath $file -Raw | ConvertFrom-Json
    $expected=(Get-Content -LiteralPath (Join-Path $Root 'reference/bench-1000-counts.txt') -Raw).Trim()
    if ($s.SmokeTest -cne 'pass' -or $s.SmokeCounts -cne $expected -or $s.RVersion -cne '3.6.3' -or
        $s.LmPermVersion -cne '2.1.0' -or $s.SuiteVersion -cne '1.4.1' -or
        $s.RngKind -cne 'Mersenne-Twister/Inversion/Rejection') { throw 'Missing or invalid pinned setup receipt' }
    if ($s.RscriptSha256 -cne (Get-Hash $s.RscriptPath) -or $s.REngineSha256 -cne (Get-Hash $s.REnginePath) -or $s.LmPermDllSha256 -cne (Get-Hash $s.LmPermDllPath) -or
        $s.SmokeScriptSha256 -cne (Get-Hash (Join-Path $Root 'R/bench-smoke.R'))) { throw 'Pinned runtime or smoke script changed since setup' }
    if (-not $s.LmPermFiles) {throw 'Missing package-tree receipt'}
    $actual=@(Get-PackageIdentity (Join-Path $s.RLibPath 'lmPerm'))
    if (($actual|ConvertTo-Json -Depth 5 -Compress) -cne ($s.LmPermFiles|ConvertTo-Json -Depth 5 -Compress)) {throw 'lmPerm installed package changed'}
    $s
}
# Independent strict cache count parser. No raw participant paths read.
function Get-S5PoolCounts([string]$Path) {
    $names=@('subcort_gm_icv','cort_wm_icv','thalamus_l_icv','caudate_l_icv','caudate_r_icv','choroid_l_icv','mean_thickness','total_area')
    $counts=[ordered]@{};foreach($name in $names){$counts[$name]=0}
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $parser=[Microsoft.VisualBasic.FileIO.TextFieldParser]::new($Path)
    try {
        $parser.TextFieldType=[Microsoft.VisualBasic.FileIO.FieldType]::Delimited
        $parser.SetDelimiters(',');$parser.HasFieldsEnclosedInQuotes=$true;$parser.TrimWhiteSpace=$false
        $header=$parser.ReadFields()
        if(($header -join '|') -cne ((@('subject')+$names) -join '|')){throw 'Invalid S5 cache schema'}
        while(-not $parser.EndOfData){
            $v=$parser.ReadFields()
            if($v.Count -ne 9 -or [string]::IsNullOrWhiteSpace($v[0]) -or $v[0] -cne $v[0].Trim() -or -not $seen.Add($v[0])){throw 'Invalid S5 cache row or subject identity'}
            for($i=0;$i -lt 8;$i++){
                if($v[$i+1] -ceq 'NA'){continue}
                $x=0.0
                if(-not [double]::TryParse($v[$i+1],[Globalization.NumberStyles]::Float,[Globalization.CultureInfo]::InvariantCulture,[ref]$x) -or -not [double]::IsFinite($x) -or $x -lt 0){throw 'Invalid S5 cache numeric value'}
                $counts[$names[$i]]++
            }
        }
    } finally {$parser.Dispose()}
    if(-not @($counts.Values | Where-Object {$_ -ge 391}).Count){throw 'No eligible S5 measure'}
    return ,$counts
}
function Get-RunIdentity([string]$Root) {
    $cfg=Get-Content -LiteralPath (Join-Path $Root 'config.json') -Raw | ConvertFrom-Json
    $mode=if($null -eq $cfg.S5Mode){'disabled'}else{([string]$cfg.S5Mode).ToLowerInvariant()}
    if($mode -notin @('disabled','optional','required')){throw 'Invalid S5Mode'}
    $planPath=Join-Path $Root 'work/plan.csv'
    $plan=@(Import-Csv -LiteralPath $planPath)
    $scenarios=@(Get-Content -LiteralPath (Join-Path $Root 'scenarios.json') -Raw | ConvertFrom-Json)
    if($plan.Count -ne $scenarios.Count -or $plan.Count -ne 19) {throw 'Plan must cover exactly the 19 registered arms'}
    $seen=@{}
    foreach ($p in $plan) {
        if ($seen.ContainsKey($p.id)) {throw 'Duplicate arm in plan'}
        $seen[$p.id]=$true
        $row=@($scenarios | Where-Object {$_.id -ceq $p.id})
        if($row.Count -ne 1){throw 'Unregistered arm in plan'}
        if($p.total_reps -notmatch '^\d+$' -or $p.chunk_reps -notmatch '^\d+$' -or
            [int]$p.chunk_reps -ne [int]$row[0].chunkReps -or [int]$p.chunk_reps -le 0 -or
            ([int]$p.total_reps % [int]$p.chunk_reps) -ne 0){throw 'Invalid plan width or total'}
        if($p.id -cne 's5_real' -and [int]$p.total_reps -ne [int]$row[0].totalReps){throw 'Non-S5 plan differs from frozen design'}
    }
    $s5=@($plan | Where-Object id -ceq 's5_real')
    if($s5.Count -ne 1){throw 'Missing S5 plan row'}
    $n=[int]$s5[0].total_reps
    if(($mode -eq 'disabled' -and $n -ne 0) -or ($mode -eq 'required' -and $n -eq 0)){throw 'S5 plan contradicts configuration'}
    if($mode -ne 'disabled' -and ($cfg.S5Replicates -is [string] -or $cfg.S5Replicates -is [bool] -or
        $cfg.S5Replicates -lt 10000 -or $cfg.S5Replicates -gt 1000000 -or
        $cfg.S5Replicates % 10000 -ne 0)){throw 'S5 count out of registered bounds'}
    if($n -gt 0 -and $n -ne $cfg.S5Replicates){throw 'S5 plan/config mismatch'}
    $skipExists=Test-Path -LiteralPath (Join-Path $Root 'work/s5-skipped.txt') -PathType Leaf
    if($mode -eq 'optional' -and $n -eq 0 -and -not $skipExists){throw 'Optional S5 absence not recorded'}
    if($skipExists -and -not ($mode -eq 'optional' -and $n -eq 0)){throw 'Unexpected stale S5 skip flag'}
    $receipt=Read-SetupIdentity $Root
    [ordered]@{
        suite_version=(Get-Content -LiteralPath (Join-Path $Root 'VERSION') -Raw).Trim()
        amendment='A6'
        files=@(Get-SourceIdentity $Root)
        plan_sha256=Get-Hash $planPath
        s5_mode=$mode
        s5_reps=$n
        s5_input_sha256=if($n -gt 0){Get-Hash (Join-Path $Root 'work/measures.csv')}else{''}
        s5_pool_counts=if($n -gt 0){Get-S5PoolCounts (Join-Path $Root 'work/measures.csv')}else{[ordered]@{}}
        s5_skip_sha256=if($mode -eq 'optional' -and $n -eq 0){Get-Hash (Join-Path $Root 'work/s5-skipped.txt')}else{''}
        setup_sha256=Get-Hash (Join-Path $Root 'work/setup-status.json')
        rscript_sha256=$receipt.RscriptSha256
        rengine_sha256=$receipt.REngineSha256
        lmperm_dll_sha256=$receipt.LmPermDllSha256
        rngkind=$receipt.RngKind
    }
}
function Get-IdentityJson($Identity) { $Identity | ConvertTo-Json -Depth 12 -Compress }
function New-RunManifest([string]$Root) {
    $w=Join-Path $Root 'work'; $p=Join-Path $w 'run-manifest.json'
    if(Test-Path -LiteralPath $p){throw 'Run manifest already present'}
    if(@(Get-ChildItem -LiteralPath (Join-Path $w 'chunks') -Force -ErrorAction SilentlyContinue).Count -gt 0) {
        throw 'Orphan chunks or temporary files; do not adopt them into a new manifest'
    }
    $id=Get-RunIdentity $Root
    if($id.suite_version -cne '1.4.1'){throw 'Invalid candidate version'}
    $obj=[ordered]@{run_id=[Guid]::NewGuid().ToString('N'); created_utc=[DateTime]::UtcNow.ToString('o'); identity=$id}
    $tmp=Join-Path $w ('manifest.tmp.'+[Guid]::NewGuid().ToString('N'))
    $obj | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $tmp -Encoding utf8
    [IO.File]::Move($tmp,$p)
    $obj
}
function Confirm-RunManifest([string]$Root) {
    $p=Join-Path $Root 'work/run-manifest.json'
    if(-not (Test-Path -LiteralPath $p -PathType Leaf)){throw 'Missing production manifest'}
    $m=Get-Content -LiteralPath $p -Raw | ConvertFrom-Json -AsHashtable
    if($m.Count -ne 3 -or -not $m.Contains('created_utc') -or -not $m.Contains('identity') -or -not $m.Contains('run_id')){throw 'Invalid manifest schema'}
    if($m.run_id -cnotmatch '^[0-9a-f]{32}$' -or $m.identity.suite_version -cne '1.4.1' -or $m.identity.amendment -cne 'A6'){throw 'Invalid/wrong-era manifest'}
    $now=Get-RunIdentity $Root
    if((Get-IdentityJson $m.identity) -cne (Get-IdentityJson $now)){throw 'Scientific identity changed: source, plan, setup, S5 configuration or private cache differs'}
    $m
}
Export-ModuleMember -Function Get-Hash,Get-PackageIdentity,Get-SourceIdentity,Read-SetupIdentity,Get-RunIdentity,New-RunManifest,Confirm-RunManifest,Get-S5PoolCounts,Get-ProcessStamp
