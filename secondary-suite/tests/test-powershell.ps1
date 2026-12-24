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
    @{ InstallRoot = ''; HcpPath = 'E:\HCP_1200'; Workers = 2; S5Replicates = 20000; RefreshSeconds = 5 } |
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
    foreach ($c in 1..3) {
        "scenario,chunk,rstart,reps,elapsed_s,d05`ntest_a,$c,1,100,30,8" |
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
    if ([Math]::Abs($prog.EtaSeconds - 532) -gt 1) { Fail "ETA $($prog.EtaSeconds) != ~532" }
    else { Pass "ETA math ($($prog.EtaSeconds) s)" }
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
    if (-not $real) { Fail 'topology real: detection returned null on this machine' }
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

if ($failures -gt 0) { Write-Host "$failures FAILURE(S)"; exit 1 }
Write-Host 'ALL POWERSHELL TESTS PASSED'
