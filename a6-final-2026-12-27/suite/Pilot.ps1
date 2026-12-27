# Timing-only entry point; no pilot is authorized or run during A4 review.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('s1a','s1c','s1d','s2_x1','s3_d05','m1_mech','s4_f51_null','s4_f51_sparse','s4_f68a_null','s4_f68b_sparse','s5_real')][string]$Arm,
    [Parameter(Mandatory)][string]$RecordPath,[switch]$ApprovedPilot,[switch]$ApprovePrivateS5,[string]$PrivateCachePath)
$ErrorActionPreference='Stop'
if(-not $ApprovedPilot){throw 'A6 timing-only pilot must be approved after separate verification and a frozen plan'}
Import-Module (Join-Path $PSScriptRoot 'RunIdentity.psm1') -Force
$receipt=Read-SetupIdentity $PSScriptRoot
if(Test-Path -LiteralPath $RecordPath){throw 'Refusing to overwrite timing record'}
if($Arm -eq 's5_real' -and (-not $ApprovePrivateS5 -or -not $PrivateCachePath)){throw 'S5 pilot requires separately approved private cache'}
if($Arm -ne 's5_real' -and ($ApprovePrivateS5 -or $PrivateCachePath)){throw 'Synthetic pilot may not accept a participant cache'}
$oldLib=$env:R_LIBS
$oldUser=$env:R_LIBS_USER
$oldApproval=$env:A4_PRIVATE_S5_PILOT
$oldEnv=@{};foreach($n in @("A5_PILOT_APPROVED","OPENBLAS_NUM_THREADS","OMP_NUM_THREADS","MKL_NUM_THREADS")){$oldEnv[$n]=[Environment]::GetEnvironmentVariable($n,"Process")}
try {
    $env:A5_PILOT_APPROVED="approved";$env:OPENBLAS_NUM_THREADS="1";$env:OMP_NUM_THREADS="1";$env:MKL_NUM_THREADS="1"
    $env:R_LIBS_USER=$receipt.RLibPath
    $env:R_LIBS=$receipt.RLibPath
    if($Arm -eq 's5_real'){
        $env:A4_PRIVATE_S5_PILOT='approved'
        $out=& $receipt.RscriptPath --vanilla (Join-Path $PSScriptRoot 'R/pilot.R') $PSScriptRoot $Arm $PrivateCachePath
        $pattern='^TIMING_ONLY s5_real paired_seconds=([0-9]+\.[0-9]{3}) remainder_seconds=([0-9]+\.[0-9]{3}) total_seconds=([0-9]+\.[0-9]{3})$'
    }else{
        $out=& $receipt.RscriptPath --vanilla (Join-Path $PSScriptRoot 'R/pilot.R') $PSScriptRoot $Arm
        $pattern='^TIMING_ONLY '+[regex]::Escape($Arm)+' ([0-9]+\.[0-9]{3})$'
    }
    if($LASTEXITCODE -ne 0 -or @($out).Count -ne 1 -or $out -notmatch $pattern){throw 'Timing pilot failed; no result emitted'}
    $match=[regex]::Match([string]$out,$pattern)
    $times=@($match.Groups|Select-Object -Skip 1|ForEach-Object {[double]::Parse($_.Value,[Globalization.CultureInfo]::InvariantCulture)})
    if(@($times|Where-Object{-not [double]::IsFinite($_) -or $_ -lt 0}).Count){throw 'Invalid timing'}
    if($Arm -eq 's5_real' -and [Math]::Abs($times[0]+$times[1]-$times[2]) -gt 0.002){throw 'Timing blocks do not sum'}
    $fs=[IO.File]::Open($RecordPath,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
    try{$b=[Text.Encoding]::ASCII.GetBytes([string]$out+[Environment]::NewLine);$fs.Write($b,0,$b.Length);$fs.Flush($true)}finally{$fs.Dispose()}
    Write-Output $out
} finally {
    [Environment]::SetEnvironmentVariable('R_LIBS_USER',$oldUser,'Process')
    [Environment]::SetEnvironmentVariable('R_LIBS',$oldLib,'Process')
    [Environment]::SetEnvironmentVariable('A4_PRIVATE_S5_PILOT',$oldApproval,'Process')
    foreach($n in $oldEnv.Keys){[Environment]::SetEnvironmentVariable($n,$oldEnv[$n],'Process')}
}
