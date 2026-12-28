# PowerShell-side tests for the HCP secondary suite package.
# Run with the pwsh under test:
#   pwsh -NoProfile -File tests\test-powershell.ps1
# 1) AST-parses every .ps1/.psm1 in the package (must be zero errors).
# 2) Exercises the progress math (SuiteCommon) on a synthetic suite root
#    with fabricated chunk CSVs and asserts the percentages / ETA values.
# 3) CPU topology detection (synthetic 8C/16T sysfs fixture + the real
#    machine) and the Resolve-SuiteWorkers choice flow (prompt cases,
#    defaults, -Workers bypass, non-interactive fallback).
# Exits non-zero on the first failure.

$ErrorActionPreference = 'Stop'
$SuiteRoot = Split-Path $PSScriptRoot -Parent
$failures = 0
function Fail([string]$m) { Write-Host "FAIL: $m"; $script:failures++ }
function Pass([string]$m) { Write-Host "PASS: $m" }

Write-Host "pwsh under test: $($PSVersionTable.PSVersion.ToString())"

# ---- 1) AST parse ---------------------------------------------------------
$scripts = Get-ChildItem -Path $SuiteRoot -Recurse -Include '*.ps1', '*.psm1' -File |
    Where-Object { $_.FullName -notmatch 'test-powershell' }
foreach ($f in $scripts) {
    $tokens = $null; $errors = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile(
        $f.FullName, [ref]$tokens, [ref]$errors)
    if ($errors -and $errors.Count -gt 0) {
        Fail "AST parse $($f.Name): $($errors.Count) error(s), first: $($errors[0].Message)"
    } else { Pass "AST parse $($f.Name) (0 errors)" }
}

# ---- 2) progress math ------------------------------------------------------
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("suite-ps-test-" + [System.IO.Path]::GetRandomFileName())
New-Item -ItemType Directory -Path $tmp -Force | Out-Null
try {
    Copy-Item (Join-Path $SuiteRoot 'SuiteCommon.psm1') $tmp
    @'
[
    {"id": "test_a", "suite": "S1", "totalReps": 1000, "chunkReps": 100},
    {"id": "test_b", "suite": "S1", "totalReps": 2000, "chunkReps": 100},
    {"id": "s5_real", "suite": "S5", "totalReps": 1000000, "chunkReps": 10000}
]
'@ | Set-Content (Join-Path $tmp 'scenarios.json') -Encoding utf8
    @{ InstallRoot = ''; HcpPath = 'E:\HCP_1200'; Workers = 2; S5Mode = 'optional'; S5Replicates = 20000; RefreshSeconds = 5 } |
        ConvertTo-Json | Set-Content (Join-Path $tmp 'config.json') -Encoding utf8
    Import-Module (Join-Path $tmp 'SuiteCommon.psm1') -Force
    $cfg = Read-SuiteConfig -SuiteRoot $tmp
    if ($cfg.Workers -ne 2) { Fail "config Workers: got $($cfg.Workers)" } else { Pass 'config read' }
    $plan = Get-ScenarioPlan -SuiteRoot $tmp -Config $cfg
    $s5 = $plan | Where-Object { $_.Id -eq 's5_real' }
    if ($s5.TotalReps -ne 20000 -or $s5.Chunks -ne 2) { Fail "S5 config override: total $($s5.TotalReps) chunks $($s5.Chunks)" }
    else { Pass 'S5 replicate override from config' }

    $cdir = Join-Path $tmp 'work/chunks'
    New-Item -ItemType Directory -Path $cdir -Force | Out-Null
    # test_a: 3 chunks done of 10, 100 reps each, 30 s each -> 300 reps, 90 s
    # (rstart is (chunk-1)*chunkReps+1 per the A3 contract — the pre-A3
    # fixture repeated rstart=1 for every chunk, which the validator now
    # correctly rejects.)
    foreach ($c in 1..3) {
        $rs = ($c - 1) * 100 + 1
        "scenario,chunk,rstart,reps,elapsed_s,d05`ntest_a,$c,$rs,100,30,8" |
            Set-Content (Join-Path $cdir ("test_a__c{0:d4}.csv" -f $c)) -Encoding utf8
    }
    # test_b: nothing done. s5_real: one chunk, multi-row (first row counts)
    @("scenario,chunk,rstart,reps,elapsed_s,measure,n_subj,d05",
      "s5_real,1,1,10000,700,subcort_gm_icv,500,800",
      "s5_real,1,1,10000,700,mean_thickness,500,810") -join "`n" |
        Set-Content (Join-Path $cdir 's5_real__c0001.csv') -Encoding utf8

    $prog = Get-SuiteProgress -SuiteRoot $tmp -Plan $plan -Workers 2
    $a = $prog.Scenarios | Where-Object { $_.Id -eq 'test_a' }
    if ($a.CompletedReps -ne 300) { Fail "test_a completed reps $($a.CompletedReps) != 300" }
    elseif ([Math]::Abs($a.PctComplete - 30.0) -gt 0.001) { Fail "test_a pct $($a.PctComplete) != 30" }
    elseif ([Math]::Abs($a.SecPerRep - 0.3) -gt 1e-9) { Fail "test_a sec/rep $($a.SecPerRep) != 0.3" }
    else { Pass 'per-scenario progress (test_a: 300/1000, 30%, 0.3 s/rep)' }
    $s5p = $prog.Scenarios | Where-Object { $_.Id -eq 's5_real' }
    if ($s5p.CompletedReps -ne 10000) { Fail "s5 completed reps $($s5p.CompletedReps) != 10000 (multi-row chunk double-counted)" }
    else { Pass 'S5 multi-row chunk counted once' }
    # totals: 300 + 0 + 10000 = 10300 of 1000+2000+20000 = 23000
    if ($prog.CompletedReps -ne 10300 -or $prog.TotalReps -ne 23000) {
        Fail "totals: $($prog.CompletedReps)/$($prog.TotalReps) != 10300/23000"
    } else { Pass 'overall totals (10300/23000)' }
    # ETA: remaining work = a: 700*0.3=210; b: 2000*global; s5: 10000*(700/10000)=700
    # global sec/rep = (90+700)/10300 = 0.076699...; b: 2000*0.076699=153.4
    # total work = 210+153.4+700 = 1063.4; /2 workers = 531.7 -> 532
    if ($null -ne $prog.EtaSeconds) { Fail "ETA should be unavailable until every class has timing" }
    else { Pass "ETA suppressed for untimed class" }
    $txt = Format-SuiteProgress $prog
    if ($txt -notmatch 'TOTAL') { Fail 'formatted progress missing TOTAL line' }
    else { Pass 'progress formatting' }
    if ($prog.IsComplete) { Fail 'IsComplete should be false' } else { Pass 'IsComplete false' }
} finally {
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

# ---- 3) CPU topology + worker-choice flow ----------------------------------
$tmp2 = Join-Path ([System.IO.Path]::GetTempPath()) ("suite-ps-test2-" + [System.IO.Path]::GetRandomFileName())
New-Item -ItemType Directory -Path $tmp2 -Force | Out-Null
try {
    Copy-Item (Join-Path $SuiteRoot 'SuiteCommon.psm1') $tmp2
    # Synthetic sysfs: 16 logical CPUs, 2 threads per core, 1 package
    # -> 8 physical cores / 16 logical processors.
    $sysRoot = Join-Path $tmp2 'syscpu'
    foreach ($i in 0..15) {
        $td = Join-Path $sysRoot ("cpu$i/topology")
        New-Item -ItemType Directory -Path $td -Force | Out-Null
        '0' | Set-Content (Join-Path $td 'physical_package_id') -Encoding ascii
        ([string][Math]::Floor($i / 2)) | Set-Content (Join-Path $td 'core_id') -Encoding ascii
    }
    $topo = Get-CpuTopology -SysCpuRoot $sysRoot
    if (-not $topo) { Fail 'topology fixture: detection returned null' }
    elseif ($topo.Physical -ne 8 -or $topo.Logical -ne 16) {
        Fail "topology fixture: got $($topo.Physical) physical / $($topo.Logical) logical, expected 8/16"
    } else { Pass 'topology fixture (8 physical / 16 logical from 16 threads)' }
    $real = Get-CpuTopology
    if (-not $real) { Pass 'topology unavailable; production uses ProcessorCount fallback' }
    elseif ($real.Logical -lt $real.Physical -or $real.Physical -lt 1) {
        Fail "topology real: implausible $($real.Physical)/$($real.Logical)"
    } else { Pass "topology real machine ($($real.Physical) physical / $($real.Logical) logical via $($real.Source))" }

    # Config with Workers unset (0): default must come from PHYSICAL cores.
    @{ InstallRoot = ''; HcpPath = 'E:\HCP_1200'; Workers = 0; S5Replicates = 1000; RefreshSeconds = 5 } |
        ConvertTo-Json | Set-Content (Join-Path $tmp2 'config.json') -Encoding utf8
    $cfg0 = Read-SuiteConfig -SuiteRoot $tmp2 -SysCpuRoot $sysRoot
    if ($cfg0.ConfigWorkers -ne 0) { Fail "ConfigWorkers raw: got $($cfg0.ConfigWorkers)" }
    elseif ($cfg0.PhysicalCores -ne 8 -or $cfg0.LogicalCores -ne 16) {
        Fail "config topology exposure: $($cfg0.PhysicalCores)/$($cfg0.LogicalCores)"
    } elseif ($cfg0.Workers -ne 6) { Fail "unset-Workers default: got $($cfg0.Workers), expected 6 (8 physical - 2)" }
    else { Pass 'unset Workers default = physical cores - 2 (logical ignored)' }

    function New-Queue([string[]]$Items) {
        $q = [System.Collections.Queue]::new()
        foreach ($i in $Items) { $q.Enqueue($i) }
        $q
    }
    # Case A: interactive, Physical + "6"
    $cA = Resolve-SuiteWorkers -Config $cfg0 -Interactive $true -Answers (New-Queue @('P', '6'))
    if ($cA.Workers -ne 6 -or $cA.CoreMode -ne 'Physical' -or $cA.Source -ne 'prompt') {
        Fail "prompt case A: $($cA.Workers)/$($cA.CoreMode)/$($cA.Source)"
    } else { Pass 'prompt flow: Physical + 6' }
    # Case B: interactive, Logical + "12" (above the physical cap of 8)
    $cB = Resolve-SuiteWorkers -Config $cfg0 -Interactive $true -Answers (New-Queue @('L', '12'))
    if ($cB.Workers -ne 12 -or $cB.CoreMode -ne 'Logical' -or $cB.Source -ne 'prompt') {
        Fail "prompt case B: $($cB.Workers)/$($cB.CoreMode)/$($cB.Source)"
    } else { Pass 'prompt flow: Logical + 12' }
    # Case C: interactive, empty answers -> defaults (Physical, physical - 2)
    $cC = Resolve-SuiteWorkers -Config $cfg0 -Interactive $true -Answers (New-Queue @('', ''))
    if ($cC.Workers -ne 6 -or $cC.CoreMode -ne 'Physical' -or $cC.Source -ne 'prompt') {
        Fail "prompt case C: $($cC.Workers)/$($cC.CoreMode)/$($cC.Source)"
    } else { Pass 'prompt flow: defaults on empty answers' }
    # Case D: -Workers parameter -> no prompt, source 'parameter'
    $cD = Resolve-SuiteWorkers -Config $cfg0 -WorkersParam 2 -Interactive $true -Answers (New-Queue @())
    if ($cD.Workers -ne 2 -or $cD.Source -ne 'parameter') {
        Fail "prompt case D: $($cD.Workers)/$($cD.Source)"
    } else { Pass 'prompt flow: -Workers 2 bypasses prompting' }
    # Case E: non-interactive, config unset -> source 'default', physical cap
    $cE = Resolve-SuiteWorkers -Config $cfg0 -Interactive $false
    if ($cE.Workers -ne 6 -or $cE.Source -ne 'default' -or $cE.CoreMode -ne 'Physical') {
        Fail "non-interactive default: $($cE.Workers)/$($cE.CoreMode)/$($cE.Source)"
    } else { Pass 'non-interactive: physical default, source default' }
    # Progress object carries CoreMode when given one.
    $plan0 = @([pscustomobject]@{ Id = 'x'; Suite = 'S1'; TotalReps = 10; ChunkReps = 10; Chunks = 1 })
    $prog0 = Get-SuiteProgress -SuiteRoot $tmp2 -Plan $plan0 -Workers 2 -CoreMode 'Logical'
    if ($prog0.CoreMode -ne 'Logical') { Fail "progress CoreMode: got '$($prog0.CoreMode)'" }
    else { Pass 'progress.json CoreMode field' }
} finally {
    Remove-Item $tmp2 -Recurse -Force -ErrorAction SilentlyContinue
}

# ---- 4) A3 chunk validator (PowerShell mirror of R/validate.R) -------------
$tmp3 = Join-Path ([System.IO.Path]::GetTempPath()) ("suite-ps-test3-" + [System.IO.Path]::GetRandomFileName())
New-Item -ItemType Directory -Path $tmp3 -Force | Out-Null
try {
    Copy-Item (Join-Path $SuiteRoot 'SuiteCommon.psm1') $tmp3
    Copy-Item (Join-Path $SuiteRoot 'VERSION') $tmp3
    $ver = (Get-Content (Join-Path $SuiteRoot 'VERSION') -Raw).Trim()
    @'
[
    {"id": "s2_x1", "suite": "S2", "totalReps": 20000, "chunkReps": 10000, "profile": "tally5x5"},
    {"id": "s4_f51_null", "suite": "S4", "totalReps": 250, "chunkReps": 250, "profile": "s4cells"}
]
'@ | Set-Content (Join-Path $tmp3 'scenarios.json') -Encoding utf8
    @{ InstallRoot = ''; HcpPath = 'E:\HCP_1200'; Workers = 1; S5Mode = 'disabled'; S5Replicates = 1000000; RefreshSeconds = 5 } |
        ConvertTo-Json | Set-Content (Join-Path $tmp3 'config.json') -Encoding utf8
    Import-Module (Join-Path $tmp3 'SuiteCommon.psm1') -Force
    $cfg3 = Read-SuiteConfig -SuiteRoot $tmp3
    if ($cfg3.S5Mode -ne 'disabled') { Fail "S5Mode read: got $($cfg3.S5Mode)" } else { Pass 'config S5Mode' }
    $plan3 = Get-ScenarioPlan -SuiteRoot $tmp3 -Config $cfg3
    $cdir3 = Join-Path $tmp3 'work/chunks'
    New-Item -ItemType Directory -Path $cdir3 -Force | Out-Null
    $hdr3 = 'scenario,chunk,rstart,reps,elapsed_s,suite_version,d05,d001,d51,d68,dzero,t05,t001,t51,t68,tzero,p05,p001,p51,p68,pzero,w05,w001,w51,w68,wzero'
    "$hdr3`ns2_x1,1,1,10000,90,$ver,770,90,90,85,70,670,88,88,84,68,496,10,10,8,0,500,11,11,9,0" |
        Set-Content (Join-Path $cdir3 's2_x1__c0001.csv') -Encoding utf8
    "$hdr3`ns2_x1,2,10001,10000,90,$ver,771,90,90,85,70,671,88,88,84,68,496,10,10,8,0,500,11,11,9,0" |
        Set-Content (Join-Path $cdir3 's2_x1__c0002.csv') -Encoding utf8
    # the deliberately malformed one-row S4 file (the v1.1.0 false-completion
    # reproduction): one row, wrong scenario, chunk 99, reps 10000.
    @('scenario,chunk,rstart,reps,elapsed_s,suite_version,rho,procedure,fwer_reps,false_holm_sum,planted_disc_sum,total_disc_sum,n_null,n_planted',
      "wrong,99,1,10000,1,$ver,0.3,aovp,1000,51,0,51,51,0") -join "`n" |
        Set-Content (Join-Path $cdir3 's4_f51_null__c0001.csv') -Encoding utf8
    $prog3 = Get-SuiteProgress -SuiteRoot $tmp3 -Plan $plan3 -Workers 1
    $s2 = $prog3.Scenarios | Where-Object { $_.Id -eq 's2_x1' }
    if (-not $s2.ArmComplete -or $s2.CompletedReps -ne 20000) {
        Fail "validator: genuine s2 chunks not complete ($($s2.CompletedReps) reps)"
    } else { Pass 'validator accepts genuine chunks (PS mirror)' }
    $s4 = $prog3.Scenarios | Where-Object { $_.Id -eq 's4_f51_null' }
    if ($s4.ArmComplete) { Fail 'validator accepted the deliberately malformed S4 file (PS mirror)' }
    elseif ($prog3.IsComplete) { Fail 'IsComplete true despite fabricated S4 file' }
    elseif (@($prog3.InvalidFiles | Where-Object { $_ -like 's4_f51_null*' }).Count -ne 1) {
        Fail "fabricated S4 file not named in InvalidFiles: $($prog3.InvalidFiles -join ' | ')"
    } else { Pass 'validator rejects the deliberately malformed S4 file by name (PS mirror)' }
    # Replace it with a genuine 6-row S4 chunk -> the whole plan completes.
    $s4hdr = 'scenario,chunk,rstart,reps,elapsed_s,suite_version,rho,procedure,fwer_reps,false_holm_sum,planted_disc_sum,total_disc_sum,n_null,n_planted'
    $s4rows = @($s4hdr)
    foreach ($cell in @(@('0.3', 'aovp', 20, 25), @('0.3', 'honest', 2, 2),
                        @('0.45', 'aovp', 21, 26), @('0.45', 'honest', 3, 3),
                        @('0.6', 'aovp', 22, 27), @('0.6', 'honest', 2, 2))) {
        $s4rows += "s4_f51_null,1,1,250,150,$ver,$($cell[0]),$($cell[1]),$($cell[2]),$($cell[3]),0,$($cell[3]),51,0"
    }
    ($s4rows -join "`n") | Set-Content (Join-Path $cdir3 's4_f51_null__c0001.csv') -Encoding utf8
    $prog3 = Get-SuiteProgress -SuiteRoot $tmp3 -Plan $plan3 -Workers 1
    if (-not $prog3.IsComplete) { Fail "complete miniature plan not IsComplete (invalid: $($prog3.InvalidFiles -join ' | '))" }
    else { Pass 'validator accepts a complete miniature plan (PS mirror)' }
    # Era rejection: stamp chunk 1 as version 1.1.0 -> invalid again.
    (Get-Content (Join-Path $cdir3 's2_x1__c0001.csv') -Raw) -replace [regex]::Escape($ver), '1.1.0' |
        Set-Content (Join-Path $cdir3 's2_x1__c0001.csv') -Encoding utf8 -NoNewline
    $prog3 = Get-SuiteProgress -SuiteRoot $tmp3 -Plan $plan3 -Workers 1
    if ($prog3.IsComplete) { Fail 'era-mismatched (1.1.0) chunk accepted (PS mirror)' }
    else { Pass 'validator rejects pre-A3 era chunk (PS mirror)' }
} finally {
    Remove-Item $tmp3 -Recurse -Force -ErrorAction SilentlyContinue
}

if ($failures -gt 0) { Write-Host "$failures FAILURE(S)"; exit 1 }
Write-Host 'ALL POWERSHELL TESTS PASSED'
