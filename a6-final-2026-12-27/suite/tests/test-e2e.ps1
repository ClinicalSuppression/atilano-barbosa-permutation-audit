# Safe end-to-end provenance fixtures. No production launcher or R/participant
# data is executed; the fabricated setup receipt is deliberately synthetic.
# A real pinned runtime/setup/worker interruption drill is a separate gate.
$ErrorActionPreference='Stop'
$SuiteRoot=Split-Path $PSScriptRoot -Parent
Import-Module (Join-Path $SuiteRoot 'RunIdentity.psm1') -Force
$tmp=Join-Path ([IO.Path]::GetTempPath()) ('a4-provenance-'+[Guid]::NewGuid().ToString('N'))
function Assert($condition,[string]$label){if(-not $condition){throw "FAIL: $label"};Write-Output "PASS: $label"}
function Refused([scriptblock]$op){try { & $op | Out-Null; return $false } catch { return $true }}
try {
    [void](New-Item -ItemType Directory -Path $tmp)
    # Explicit allowlist: never copy work, cache, results, credentials or logs.
    foreach($f in @(Get-SourceIdentity $SuiteRoot)){
        $dst=Join-Path $tmp $f.path
        [void](New-Item -ItemType Directory -Path (Split-Path $dst -Parent) -Force)
        Copy-Item -LiteralPath (Join-Path $SuiteRoot $f.path) -Destination $dst
    }
    [void](New-Item -ItemType Directory -Path (Join-Path $tmp 'work/chunks') -Force)
    @{S5Mode='disabled';S5Replicates=1000000;Workers=0;HcpPath='SYNTHETIC_ACCESS_SENTINEL'} |
        ConvertTo-Json | Set-Content -LiteralPath (Join-Path $tmp 'config.json')
    $fakeExe=Join-Path $tmp 'fake-r-executable';Set-Content -LiteralPath $fakeExe 'synthetic'
    [void](New-Item -ItemType Directory -Path (Join-Path $tmp 'lmPerm'))
    $fakeDll=Join-Path $tmp 'lmPerm/fake-lmperm-binary';Set-Content -LiteralPath $fakeDll 'synthetic'
    $scenarios=@(Get-Content -LiteralPath (Join-Path $tmp 'scenarios.json') -Raw|ConvertFrom-Json)
    $plan=@('id,total_reps,chunk_reps')
    foreach($r in $scenarios){
        $n=if($r.id -eq 's5_real'){0}else{$r.totalReps}
        $plan+="$($r.id),$n,$($r.chunkReps)"
    }
    $plan | Set-Content -LiteralPath (Join-Path $tmp 'work/plan.csv') -Encoding utf8
    $receipt=@{SmokeTest='pass';SmokeCounts=(Get-Content -LiteralPath (Join-Path $tmp 'reference/bench-1000-counts.txt') -Raw).Trim()
        RVersion='3.6.3';LmPermVersion='2.1.0';SuiteVersion='1.4.1';RngKind='Mersenne-Twister/Inversion/Rejection'
        RscriptPath=$fakeExe;REnginePath=$fakeExe;REngineSha256=Get-Hash $fakeExe;LmPermDllPath=$fakeDll;RLibPath=$tmp
        RscriptSha256=Get-Hash $fakeExe;LmPermDllSha256=Get-Hash $fakeDll;LmPermFiles=@(Get-PackageIdentity (Join-Path $tmp "lmPerm"));SmokeScriptSha256=Get-Hash (Join-Path $tmp 'R/bench-smoke.R')}
    $receipt|ConvertTo-Json|Set-Content -LiteralPath (Join-Path $tmp 'work/setup-status.json')
    Assert (Refused {Confirm-RunManifest $tmp}) 'missing manifest refused'
    Set-Content -LiteralPath (Join-Path $tmp 'work/chunks/orphan.csv') 'synthetic'
    Assert (Refused {New-RunManifest $tmp}) 'orphan chunk refused'
    Remove-Item -LiteralPath (Join-Path $tmp 'work/chunks/orphan.csv')
    $m=New-RunManifest $tmp
    Assert ((Confirm-RunManifest $tmp).run_id -eq $m.run_id) 'manifest roundtrip'
    Set-Content -LiteralPath (Join-Path $tmp 'RESULTS-PC.md') 'interim synthetic report'
    Assert ((Confirm-RunManifest $tmp).run_id -eq $m.run_id) 'interim result excluded from identity'
    $cfg=Get-Content -LiteralPath (Join-Path $tmp 'config.json') -Raw|ConvertFrom-Json
    $cfg.Workers=6; $cfg|ConvertTo-Json|Set-Content -LiteralPath (Join-Path $tmp 'config.json')
    Assert ((Confirm-RunManifest $tmp).run_id -eq $m.run_id) 'worker count excluded from scientific identity'
    $cfg.S5Mode='required'; $cfg|ConvertTo-Json|Set-Content -LiteralPath (Join-Path $tmp 'config.json')
    Assert (Refused {Confirm-RunManifest $tmp}) 'S5 mode change refused before cache access'
    $cfg.S5Mode='disabled';$cfg|ConvertTo-Json|Set-Content -LiteralPath (Join-Path $tmp 'config.json')
    $old=[IO.File]::ReadAllBytes((Join-Path $tmp 'work/plan.csv'))
    Add-Content -LiteralPath (Join-Path $tmp 'work/plan.csv') 'unexpected,1,1'
    Assert (Refused {Confirm-RunManifest $tmp}) 'modified plan refused'
    [IO.File]::WriteAllBytes((Join-Path $tmp 'work/plan.csv'),$old)
    Add-Content -LiteralPath (Join-Path $tmp 'scenarios.json') ' '
    Assert (Refused {Confirm-RunManifest $tmp}) 'modified scenario file refused'
    Assert (-not (Test-Path -LiteralPath (Join-Path $tmp 'work/measures.csv'))) 'disabled mode did not create cache'
} finally { Remove-Item -LiteralPath $tmp -Recurse -Force }
