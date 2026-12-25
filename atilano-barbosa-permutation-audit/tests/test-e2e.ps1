# End-to-end tests for the HCP secondary suite (Linux, PowerShell 7).
# Run with the pwsh under test:
#   pwsh -NoProfile -File tests\test-e2e.ps1 -RscriptPath /path/to/Rscript
# (or set HCP_SUITE_RSCRIPT). Rscript must be R 3.6.3; Setup.ps1 compiles
# lmPerm 2.1.0 from the bundled, hash-verified tarball into the test copy.
#
# Part A — miniature FULL run through the real launcher (Setup -> Run-
#   Suite -> aggregation) on a 3-arm miniature plan, with S5Mode=disabled
#   and a BOGUS HcpPath: completion proves S5-disabled runs perform zero
#   HCP data access. Asserts the run manifest, progress completion, the
#   S1d oracle line and the M1 section in RESULTS-PC.md.
# Part B — the A3 run lock: while a first run is active (slow chunk), a
#   second launch must exit 1 with the ALREADY ACTIVE message, change no
#   run state, and leave the first run's workers untouched.
# Exits non-zero on the first failure. Takes a few minutes (lmPerm
# compile + smoke test dominate).

[CmdletBinding()]
param([string]$RscriptPath = '')

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$SuiteRoot = Split-Path $PSScriptRoot -Parent
$failures = 0
function Fail([string]$m) { Write-Host "FAIL: $m"; $script:failures++ }
function Pass([string]$m) { Write-Host "PASS: $m" }
function Assert([bool]$cond, [string]$m) { if ($cond) { Pass $m } else { Fail $m } }

if (-not $RscriptPath -and $env:HCP_SUITE_RSCRIPT) { $RscriptPath = $env:HCP_SUITE_RSCRIPT }
if (-not $RscriptPath) {
    $cmd = Get-Command Rscript -ErrorAction SilentlyContinue
    if ($cmd) { $RscriptPath = $cmd.Source }
}
if (-not $RscriptPath -or -not (Test-Path $RscriptPath)) {
    Write-Host 'FAIL: no Rscript found. Pass -RscriptPath <R 3.6.3 Rscript> or set HCP_SUITE_RSCRIPT.'
    exit 1
}
$PwshExe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
$Version = (Get-Content (Join-Path $SuiteRoot 'VERSION') -Raw).Trim()
Write-Host "e2e: pwsh=$PwshExe Rscript=$RscriptPath suite version=$Version"

function Copy-Suite([string]$Dest) {
    New-Item -ItemType Directory -Path $Dest -Force | Out-Null
    Copy-Item -Path (Join-Path $SuiteRoot '*') -Destination $Dest -Recurse -Force
    # Never carry a work/ tree or results into a test copy.
    Remove-Item (Join-Path $Dest 'work') -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item (Join-Path $Dest 'RESULTS-PC.md') -Force -ErrorAction SilentlyContinue
}
function Write-Config([string]$Root, [string]$S5Mode) {
    @{ HcpPath = '/nonexistent/bogus-hcp-path'; InstallRoot = ''; RefreshSeconds = 2
       RscriptPath = $RscriptPath; S5Mode = $S5Mode; S5Replicates = 1000000; Workers = 0 } |
        ConvertTo-Json | Set-Content (Join-Path $Root 'config.json') -Encoding utf8
}

# ---------------------------------------------------------------- Part A
$tmpA = Join-Path ([System.IO.Path]::GetTempPath()) ("suite-e2e-a-" + [System.IO.Path]::GetRandomFileName())
try {
    Copy-Suite $tmpA
    @'
[
    {"id": "s2_x1", "suite": "S2", "totalReps": 100, "chunkReps": 100, "profile": "tally5x5"},
    {"id": "s1d", "suite": "S1", "totalReps": 100, "chunkReps": 100, "profile": "tally5x5_oracle"},
    {"id": "m1_mech", "suite": "M1", "totalReps": 100, "chunkReps": 100, "profile": "mech"},
    {"id": "s5_real", "suite": "S5", "totalReps": 1000000, "chunkReps": 10000, "profile": "s5measures"}
]
'@ | Set-Content (Join-Path $tmpA 'scenarios.json') -Encoding utf8
    Write-Config $tmpA 'disabled'

    $setupOut = & $PwshExe -NoProfile -File (Join-Path $tmpA 'Setup.ps1') 2>&1 | Out-String
    Assert ($LASTEXITCODE -eq 0 -and (Test-Path (Join-Path $tmpA 'work/setup-status.json'))) `
        'Part A: Setup.ps1 passes on Linux (lmPerm compiled, smoke exact)'
    if ($LASTEXITCODE -ne 0) { Write-Host $setupOut }

    $runOut = & $PwshExe -NoProfile -File (Join-Path $tmpA 'Run-Suite.ps1') -Workers 2 2>&1 | Out-String
    Assert ($LASTEXITCODE -eq 0) 'Part A: miniature Run-Suite exits 0'
    if ($LASTEXITCODE -ne 0) { Write-Host $runOut }
    Assert ($runOut -match 'S5 is disabled') 'Part A: step 0 reports S5 disabled'
    Assert (-not (Test-Path (Join-Path $tmpA 'work/measures.csv'))) `
        'Part A: no measures.csv created (zero HCP access with bogus HcpPath + S5 disabled)'
    $manifestPath = Join-Path $tmpA 'work/run-manifest.json'
    Assert (Test-Path $manifestPath) 'Part A: run manifest written'
    if (Test-Path $manifestPath) {
        $man = Get-Content $manifestPath -Raw | ConvertFrom-Json
        Assert ([string]$man.suite_version -eq $Version -and [string]$man.amendment -eq 'A3' -and
                @($man.files).Count -ge 20 -and [string]$man.rngkind -match 'Mersenne') `
            'Part A: manifest records version/amendment/source hashes/RNGkind'
    }
    $prog = Get-Content (Join-Path $tmpA 'work/progress.json') -Raw | ConvertFrom-Json
    Assert ($prog.IsComplete -eq $true -and $prog.CompletedReps -eq 300) `
        'Part A: progress.json IsComplete with 300 validated reps'
    $resPath = Join-Path $tmpA 'RESULTS-PC.md'
    Assert (Test-Path $resPath) 'Part A: RESULTS-PC.md written'
    if (Test-Path $resPath) {
        $res = Get-Content $resPath -Raw
        Assert ($res -match 'known-covariance oracle') 'Part A: RESULTS contains the S1d oracle line'
        Assert ($res -match 'm1_mech' -and $res -match 'Paired discordance') `
            'Part A: RESULTS contains the M1 mechanism section'
        Assert ($res -notmatch 'cleared') 'Part A: RESULTS uses no ''cleared'' verdict language'
    }
    $chunks = @(Get-ChildItem (Join-Path $tmpA 'work/chunks') -Filter '*.csv' -File)
    Assert ($chunks.Count -eq 3) 'Part A: exactly 3 chunk files (s5 produced none while disabled)'
} finally {
    Remove-Item $tmpA -Recurse -Force -ErrorAction SilentlyContinue
}

# ---------------------------------------------------------------- Part B
$tmpB = Join-Path ([System.IO.Path]::GetTempPath()) ("suite-e2e-b-" + [System.IO.Path]::GetRandomFileName())
try {
    Copy-Suite $tmpB
    @'
[
    {"id": "s3_d08", "suite": "S3", "totalReps": 10000, "chunkReps": 10000, "profile": "tally5x5"}
]
'@ | Set-Content (Join-Path $tmpB 'scenarios.json') -Encoding utf8
    Write-Config $tmpB 'disabled'
    $setupOut = & $PwshExe -NoProfile -File (Join-Path $tmpB 'Setup.ps1') 2>&1 | Out-String
    Assert ($LASTEXITCODE -eq 0) 'Part B: Setup.ps1 passes'
    if ($LASTEXITCODE -ne 0) { Write-Host $setupOut }

    $log1 = Join-Path $tmpB 'run1.out.log'; $log1e = Join-Path $tmpB 'run1.err.log'
    $p1 = Start-Process -FilePath $PwshExe -PassThru `
        -ArgumentList @('-NoProfile', '-File', "`"$(Join-Path $tmpB 'Run-Suite.ps1')`"", '-Workers', '1') `
        -RedirectStandardOutput $log1 -RedirectStandardError $log1e
    # Wait until run 1 holds the lock, has a manifest, and its worker lives.
    $workerPids = @()
    $deadline = (Get-Date).AddSeconds(120)
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Seconds 2
        $found = @(pgrep -f "$tmpB/R/worker.R" 2>$null)
        if ((Test-Path (Join-Path $tmpB 'work/run-manifest.json')) -and $found.Count -ge 1) {
            $workerPids = @($found | ForEach-Object { [int]$_ })
            break
        }
        if ($p1.HasExited) { break }
    }
    Assert ($workerPids.Count -ge 1) 'Part B: first run launched a live worker'
    if ($workerPids.Count -ge 1) {
        $snap = @{}
        foreach ($f in @('work/run-manifest.json', 'work/plan.csv', 'work/jobs/worker-1.csv')) {
            $fp = Join-Path $tmpB $f
            if (Test-Path $fp) { $snap[$f] = (Get-FileHash $fp -Algorithm MD5).Hash }
        }
        $chunkSnap = @(Get-ChildItem (Join-Path $tmpB 'work/chunks') -File -ErrorAction SilentlyContinue).Count

        $out2 = & $PwshExe -NoProfile -File (Join-Path $tmpB 'Run-Suite.ps1') -Workers 1 2>&1 | Out-String
        Assert ($LASTEXITCODE -eq 1) 'Part B: second launch exits 1 while the first run is active'
        Assert ($out2 -match 'ALREADY ACTIVE') 'Part B: second launch names the active run'
        $unchanged = $true
        foreach ($k in $snap.Keys) {
            $fp = Join-Path $tmpB $k
            if (-not (Test-Path $fp) -or (Get-FileHash $fp -Algorithm MD5).Hash -ne $snap[$k]) {
                $unchanged = $false
            }
        }
        $chunkSnap2 = @(Get-ChildItem (Join-Path $tmpB 'work/chunks') -File -ErrorAction SilentlyContinue).Count
        Assert ($unchanged -and $chunkSnap2 -eq $chunkSnap) `
            'Part B: second launch changed no run state (manifest/plan/jobs/chunks identical)'
        $alive = @($workerPids | Where-Object { Get-Process -Id $_ -ErrorAction SilentlyContinue })
        Assert ($alive.Count -eq $workerPids.Count) `
            'Part B: first run''s worker(s) untouched by the second launch'
    }
} finally {
    # Test cleanup only: kill anything whose command line names the test
    # copy (the run's pwsh + its Rscript worker), then remove the copy.
    pkill -f $tmpB 2>$null | Out-Null
    Start-Sleep -Seconds 2
    Remove-Item $tmpB -Recurse -Force -ErrorAction SilentlyContinue
}

if ($failures -gt 0) { Write-Host "$failures FAILURE(S)"; exit 1 }
Write-Host 'ALL E2E TESTS PASSED'
