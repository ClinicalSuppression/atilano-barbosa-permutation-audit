# Setup.ps1 — dependency phase for the HCP secondary suite (PowerShell 7).
#
# This script runs BEFORE anything else. What it does depends on the
# platform, but the gate is the same on both:
#   * PowerShell 7 check (prints the exact detected version; 7.7.1 expected,
#     any other 7.x warns but proceeds; non-7 fails)
#   * WINDOWS: R 3.6.3 and Rtools 3.5 are downloaded (SHA256-verified) and
#     silently installed into the package's own folder, then lmPerm 2.1.0 is
#     compiled from source with Rtools into the package's own R library.
#   * LINUX: nothing is installed. Setup looks for an existing R 3.6.3
#     (config.json "RscriptPath" if set, else Rscript on PATH) and for
#     lmPerm 2.1.0 in the package R library; if lmPerm is missing it tries
#     to compile it from the SHA256-verified tarball with the system
#     toolchain. If the prerequisites are absent it stops and says exactly
#     what to install.
#   * Fidelity smoke test (BOTH platforms, hard gate): 1,000 ideal-null
#     benchmark replicates must EXACTLY reproduce the reference counts
#     generated on the reference VM build.
# If any step fails, Setup stops, prints exactly what failed, and nothing
# else runs. Run-Suite.ps1 refuses to start without a passing setup status.
#
# A system R installation, if any, is never modified: on Windows everything
# is installed under the package folder and invoked by full path; on Linux
# the existing R is only ever invoked, and lmPerm goes into the package's
# own library folder.

[CmdletBinding()]
param([string]$ConfigPath)

$ErrorActionPreference = 'Stop'
$SuiteRoot = $PSScriptRoot
Import-Module (Join-Path $SuiteRoot 'SuiteCommon.psm1') -Force
Import-Module (Join-Path $SuiteRoot 'RunIdentity.psm1') -Force
if(Test-Path -LiteralPath (Join-Path $SuiteRoot 'work/run-manifest.json')) { throw 'Do not rerun setup over a manifested run; use fresh isolated candidate' }
if(Test-Path -LiteralPath (Join-Path $SuiteRoot 'work/active-run.txt')) { throw 'Active or stale run marker; setup refused' }
$oldReceipt=Join-Path $SuiteRoot 'work/setup-status.json'
if(Test-Path -LiteralPath $oldReceipt){Remove-Item -LiteralPath $oldReceipt -Force}

function Fail-Step {
    param([string]$What)
    Write-Host ''
    Write-Host "SETUP FAILED: $What"
    Write-Host 'Nothing else was run. Fix the problem above and run Setup.ps1 again; completed steps are skipped on re-run.'
    exit 1
}
function Ok-Step { param([string]$What) Write-Host "[OK] $What" }

# ---------------------------------------------------------------- check phase
Write-Host '=== HCP secondary suite — dependency check ==='
$psVer = $PSVersionTable.PSVersion
Write-Host "PowerShell version: $($psVer.ToString())"
if ($psVer.Major -ne 7) {
    Fail-Step "PowerShell 7 is required; detected $($psVer.ToString()). Install PowerShell 7.7.1 and run this script with pwsh."
}
if ($psVer.ToString() -ne '7.7.1') {
    Write-Host "WARNING: this package was verified against PowerShell 7.7.1; detected $($psVer.ToString()). Proceeding — no known incompatibility in 7.x for the cmdlets used."
}
Ok-Step "PowerShell $($psVer.ToString())"

if ($IsWindows) { $Platform = 'Windows' }
elseif ($IsLinux) { $Platform = 'Linux' }
else { Fail-Step "unsupported platform: this package supports Windows and Linux PowerShell 7 hosts only (detected neither `$IsWindows nor `$IsLinux)." }
Ok-Step "$Platform host"

try { $Config = Read-SuiteConfig -SuiteRoot $SuiteRoot }
catch { Fail-Step "config.json could not be read: $($_.Exception.Message)" }
$InstallRoot = $Config.InstallRoot
Write-Host "Install root: $InstallRoot"
Write-Host "S5 mode: $($Config.S5Mode)"

$fsRoot = [System.IO.Path]::GetPathRoot($InstallRoot)
if ([string]::IsNullOrEmpty($fsRoot)) { $fsRoot = [System.IO.Path]::GetPathRoot((Get-Location).Path) }
try {
    $drive = [System.IO.DriveInfo]::new($fsRoot)
    $freeGb = [Math]::Round($drive.AvailableFreeSpace / 1GB, 1)
    Write-Host "Free space at $fsRoot : $freeGb GB"
    if ($drive.AvailableFreeSpace -lt 3GB) { Fail-Step "less than 3 GB free at $fsRoot; R + Rtools + library need about 1.5 GB." }
} catch { Fail-Step "could not check free disk space: $($_.Exception.Message)" }
Ok-Step 'disk space'

$LmPermUrl  = 'https://cran.r-project.org/src/contrib/Archive/lmPerm/lmPerm_2.1.0.tar.gz'
$LmPermHash = 'c3b6382932a364ed15d7ea77af6ef2eb2a60c195675f0f8d25d86ddc1d8342eb'

if ($Config.S5Mode -ne 'disabled' -and -not (Test-Path $Config.HcpPath)) {
    Write-Host "WARNING: HCP data path $($Config.HcpPath) not found. Run-Suite.ps1 step 0 (measures file) will fail until HcpPath points at the FreeSurfer data."
}

$DlDir = Join-Path $InstallRoot 'downloads'
$RLib  = Join-Path $InstallRoot 'R-library'
$WorkDir = Join-Path $SuiteRoot 'work'
foreach ($d in @($InstallRoot, $DlDir, $RLib, $WorkDir)) {
    if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
}

function Get-VerifiedDownload {
    param([string]$Url, [string]$OutFile, [string]$Sha256)
    if (Test-Path $OutFile) {
        $h = (Get-FileHash $OutFile -Algorithm SHA256).Hash.ToLower()
        if ($h -eq $Sha256) { Write-Host "Already downloaded and verified: $OutFile"; return }
        Write-Host 'Existing file has wrong hash; downloading again.'
        Remove-Item $OutFile -Force
    }
    Write-Host "Downloading $Url ..."
    Invoke-WebRequest -Uri $Url -OutFile $OutFile -UseBasicParsing
    $h = (Get-FileHash $OutFile -Algorithm SHA256).Hash.ToLower()
    if ($h -ne $Sha256) { Fail-Step "SHA256 mismatch for $OutFile (got $h, expected $Sha256). Refusing to install it." }
    Ok-Step "downloaded and SHA256-verified: $(Split-Path $OutFile -Leaf)"
}

$Rscript = $null
$RtoolsDir = ''

if ($IsWindows) {
    # ============================================================ WINDOWS =====
    # Download, verify and silently install R 3.6.3 + Rtools 3.5 into the
    # package folder. A system R, if any, is never touched.
    $RUrl       = 'https://cran-archive.r-project.org/bin/windows/base/old/3.6.3/R-3.6.3-win.exe'
    $RtoolsUrl  = 'https://cran-archive.r-project.org/bin/windows/Rtools/Rtools35.exe'
    $RHash      = '881ace1f1a7dd550845283a65f4597456877ef3c3e129e2c3cbb92a67be7892c'
    $RtoolsHash = '18fd63bb9c903e1f9bfce5c9a2600bd24213295760592dbc130b73a61e9d9414'

    foreach ($u in @($RUrl, $RtoolsUrl, $LmPermUrl)) {
        try {
            $resp = Invoke-WebRequest -Uri $u -Method Head -TimeoutSec 30 -UseBasicParsing
            if ($resp.StatusCode -ne 200) { Fail-Step "download check failed for $u (HTTP $($resp.StatusCode))" }
        } catch { Fail-Step "download check failed for $u : $($_.Exception.Message)" }
    }
    Ok-Step 'all download URLs reachable'

    # ------------------------------------------------------------ R 3.6.3
    $RHome = Join-Path $InstallRoot 'R-3.6.3'
    $Rscript = @((Join-Path $RHome 'bin/x64/Rscript.exe'),
                 (Join-Path $RHome 'bin/Rscript.exe')) |
               Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $Rscript) {
        $exe = Join-Path $DlDir 'R-3.6.3-win.exe'
        Get-VerifiedDownload -Url $RUrl -OutFile $exe -Sha256 $RHash
        Write-Host "Installing R 3.6.3 into $RHome (silent) ..."
        $p = Start-Process -FilePath $exe -ArgumentList @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART',
                                                          "/DIR=`"$RHome`"", '/COMPONENTS=main,x64') -Wait -PassThru
        if ($p.ExitCode -ne 0) { Fail-Step "R installer exited with code $($p.ExitCode)" }
        $Rscript = @((Join-Path $RHome 'bin/x64/Rscript.exe'),
                     (Join-Path $RHome 'bin/Rscript.exe')) |
                   Where-Object { Test-Path $_ } | Select-Object -First 1
        if (-not $Rscript) { Fail-Step "R installer finished but Rscript.exe was not found under $RHome" }
    }

    # ----------------------------------------------------------- Rtools 3.5
    $RtoolsDir = Join-Path $InstallRoot 'Rtools'
    $gcc = @((Join-Path $RtoolsDir 'mingw_64/bin/gcc.exe'),
             (Join-Path $RtoolsDir 'bin/gcc.exe')) |
           Where-Object { Test-Path $_ } | Select-Object -First 1
    if (-not $gcc) {
        $exe = Join-Path $DlDir 'Rtools35.exe'
        Get-VerifiedDownload -Url $RtoolsUrl -OutFile $exe -Sha256 $RtoolsHash
        Write-Host "Installing Rtools 3.5 into $RtoolsDir (silent) ..."
        $p = Start-Process -FilePath $exe -ArgumentList @('/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART',
                                                          "/DIR=`"$RtoolsDir`"") -Wait -PassThru
        if ($p.ExitCode -ne 0) { Fail-Step "Rtools installer exited with code $($p.ExitCode)" }
        $gcc = @((Join-Path $RtoolsDir 'mingw_64/bin/gcc.exe'),
                 (Join-Path $RtoolsDir 'bin/gcc.exe')) |
               Where-Object { Test-Path $_ } | Select-Object -First 1
        if (-not $gcc) { Fail-Step "Rtools installer finished but gcc.exe was not found under $RtoolsDir" }
    }
    Ok-Step "Rtools 3.5 (gcc at $gcc)"
} else {
    # ============================================================== LINUX =====
    # No installers are run. Find an existing R: config.json "RscriptPath"
    # first (a full path to the Rscript executable, or its bin directory),
    # then Rscript on PATH.
    $rsNote = 'config.json "RscriptPath" is unset and Rscript is not on PATH'
    if (-not [string]::IsNullOrWhiteSpace($Config.RscriptPath)) {
        $cand = $Config.RscriptPath
        if (Test-Path $cand -PathType Leaf) { $Rscript = $cand }
        elseif (Test-Path (Join-Path $cand 'Rscript')) { $Rscript = Join-Path $cand 'Rscript' }
        else { $rsNote = "config.json `"RscriptPath`" points at '$cand', which is not an Rscript executable or a folder containing one, and Rscript is not on PATH" }
    }
    if (-not $Rscript) {
        $cmd = Get-Command 'Rscript' -ErrorAction SilentlyContinue
        if ($cmd) { $Rscript = $cmd.Source }
    }
    if (-not $Rscript) {
        Fail-Step "Linux prerequisites missing: no Rscript was found ($rsNote). Install R 3.6.3 (CRAN archive: https://cran-archive.r-project.org/ — or your distribution's r-base 3.6.3), then either put Rscript on PATH or set `"RscriptPath`" in config.json to the full path of the R 3.6.3 Rscript, and run Setup.ps1 again. Nothing was installed or changed."
    }
    Ok-Step "found existing Rscript at $Rscript (Linux: using it as-is, nothing installed)"
}

$verOut = (& $Rscript --version 2>&1 | Out-String)
if ($verOut -notmatch '3\.6\.3') { Fail-Step "Rscript at $Rscript is not R 3.6.3 (reported: $($verOut.Trim()))" }
Ok-Step "R 3.6.3 at $Rscript"

# ----------------------------------------------------------------- lmPerm 2.1.0
$tarball = Join-Path $DlDir 'lmPerm_2.1.0.tar.gz'
$bundled = Join-Path $SuiteRoot 'reference/lmPerm_2.1.0.tar.gz'
if (-not (Test-Path $tarball) -and (Test-Path -LiteralPath $bundled)) { Copy-Item -LiteralPath $bundled -Destination $tarball }
if (-not (Test-Path $tarball)) {
    try {
        Get-VerifiedDownload -Url $LmPermUrl -OutFile $tarball -Sha256 $LmPermHash
    } catch {
        Write-Host 'CRAN download of lmPerm failed; falling back to the copy bundled in reference/ (same file, hash-verified).'
        if (-not (Test-Path $bundled)) { Fail-Step 'lmPerm tarball could not be downloaded and no bundled copy exists.' }
        Copy-Item $bundled $tarball
    }
}
$h = (Get-FileHash $tarball -Algorithm SHA256).Hash.ToLower()
if ($h -ne $LmPermHash) { Fail-Step "lmPerm tarball hash mismatch (got $h). Refusing to compile it." }
Ok-Step 'lmPerm 2.1.0 source tarball verified'

$libFwd = $RLib -replace '\\', '/'
$tarFwd = $tarball -replace '\\', '/'
$checkExpr = ".libPaths(c('$libFwd', .libPaths())); if (requireNamespace('lmPerm', lib.loc='$libFwd', quietly=TRUE)) cat(as.character(packageVersion('lmPerm', lib.loc='$libFwd'))) else cat('MISSING')"
$installed = (& $Rscript --vanilla -e $checkExpr 2>$null | Out-String).Trim()
if ($installed -ne '2.1.0') {
    $logFile = Join-Path $WorkDir 'lmperm-install.log'
    $expr = ".libPaths(c('$libFwd', .libPaths())); install.packages('$tarFwd', repos=NULL, type='source', lib='$libFwd')"
    if ($IsWindows) {
        Write-Host 'Compiling lmPerm 2.1.0 from source with Rtools (this takes a minute or two) ...'
        $oldPath = $env:PATH
        $env:PATH = "$RtoolsDir\bin;$RtoolsDir\mingw_64\bin;$env:PATH"
        $env:BINPREF = ($RtoolsDir -replace '\\', '/') + '/mingw_64/bin/'
        & $Rscript --vanilla -e $expr *> $logFile
        $code = $LASTEXITCODE
        $env:PATH = $oldPath
        Remove-Item Env:\BINPREF -ErrorAction SilentlyContinue
    } else {
        Write-Host 'Compiling lmPerm 2.1.0 from source with the system toolchain (this takes a minute or two) ...'
        & $Rscript --vanilla -e $expr *> $logFile
        $code = $LASTEXITCODE
    }
    $installed = (& $Rscript --vanilla -e $checkExpr 2>$null | Out-String).Trim()
    if ($code -ne 0 -or $installed -ne '2.1.0') {
        if ($IsWindows) {
            Fail-Step "lmPerm compilation/install failed (Rscript exit $code, version check reported '$installed'). See $logFile for the compiler output."
        } else {
            Fail-Step "lmPerm compilation/install failed (Rscript exit $code, version check reported '$installed'). See $logFile for the compiler output. On Linux this needs a working C and Fortran toolchain (gcc, gfortran, make — e.g. 'sudo apt install gcc gfortran make' on Debian/Ubuntu, using the toolchain your R 3.6.3 was built for), or pre-install lmPerm 2.1.0 into $RLib yourself, then run Setup.ps1 again."
        }
    }
}
Ok-Step "lmPerm 2.1.0 compiled and installed into $RLib"

# ------------------------------------------------------------------ smoke test
Write-Host 'Running fidelity smoke test: 1,000 ideal-null benchmark replicates ...'
$oldLib=$env:R_LIBS
$oldUserLib=$env:R_LIBS_USER
$env:R_LIBS = $RLib
$env:R_LIBS_USER = $RLib
try {
    $probe = (& $Rscript --vanilla -e "suppressMessages(library(lmPerm,lib.loc='$libFwd')); cat(as.character(getRversion()),as.character(packageVersion('lmPerm')),paste(RNGkind(),collapse='/'),getLoadedDLLs()[['lmPerm']][['path']],if(.Platform[['OS.type']]=='windows') file.path(R.home('bin'),'R.dll') else file.path(R.home(),'lib','libR.so'),sep='|')" | Out-String).Trim()
    if($LASTEXITCODE -ne 0){Fail-Step 'runtime provenance probe failed'}
    $parts=$probe.Split('|')
    if($parts.Count -ne 5 -or $parts[0] -cne '3.6.3' -or $parts[1] -cne '2.1.0' -or
        $parts[2] -cne 'Mersenne-Twister/Inversion/Rejection'){Fail-Step 'wrong R/lmPerm/RNGkind'}
    $dll=$parts[3];$engine=$parts[4]
    if(-not [IO.Path]::GetFullPath($dll).StartsWith([IO.Path]::GetFullPath((Join-Path $RLib 'lmPerm'))+[IO.Path]::DirectorySeparatorChar)){Fail-Step 'lmPerm did not load from dedicated library'}
    $smokeOut = (& $Rscript --vanilla (Join-Path $SuiteRoot 'R/bench-smoke.R') 1000 | Out-String)
    if($LASTEXITCODE -ne 0){Fail-Step 'smoke test process failed'}
} finally {
    [Environment]::SetEnvironmentVariable('R_LIBS',$oldLib,'Process')
    [Environment]::SetEnvironmentVariable('R_LIBS_USER',$oldUserLib,'Process')
}
$records = [regex]::Matches($smokeOut, '(?m)^COUNTS ([0-9,]+)\s*$')
if ($records.Count -ne 1) { Fail-Step "smoke test produced no COUNTS line. Output was: $smokeOut" }
$got = $records[0].Groups[1].Value
$expected = (Get-Content (Join-Path $SuiteRoot 'reference/bench-1000-counts.txt') -Raw).Trim()
if ($got -ne $expected) {
    Fail-Step "smoke test counts do not match the reference build (got $got, expected $expected). The compiled lmPerm/R on this machine does not reproduce the registered environment; the suite must not run here."
}
Ok-Step "smoke test EXACT match: $got"

# ---------------------------------------------------------------------- status
$status = [pscustomobject]@{
    PsVersion      = $psVer.ToString()
    Platform       = $Platform
    RVersion       = '3.6.3'
    RscriptPath    = $Rscript
    RLibPath       = $RLib
    RtoolsDir      = $RtoolsDir
    LmPermVersion  = '2.1.0'
    SuiteVersion   = '1.4.1'
    RngKind        = $parts[2]
    LmPermDllPath  = $dll
    LmPermDllSha256 = Get-Hash $dll
    LmPermFiles     = @(Get-PackageIdentity (Join-Path $RLib 'lmPerm'))
    RscriptSha256 = Get-Hash $Rscript
    REnginePath = $engine
    REngineSha256 = Get-Hash $engine
    SmokeScriptSha256 = Get-Hash (Join-Path $SuiteRoot 'R/bench-smoke.R')
    SmokeTest      = 'pass'
    SmokeCounts    = $got
    CompletedUtc   = [DateTime]::UtcNow.ToString('o')
}
$status | ConvertTo-Json | Set-Content (Join-Path $WorkDir 'setup-status.json') -Encoding utf8
Write-Host ''
Write-Host 'SETUP COMPLETE. All dependencies verified. You can now run ./Run-Suite.ps1'
