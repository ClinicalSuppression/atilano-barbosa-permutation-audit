# Private single-operator checkpoint handoff. Invoke only between worker batches.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('Create','Restore')][string]$Mode,
      [Parameter(Mandatory)][string]$Root,[Parameter(Mandatory)][string]$Archive,
      [string]$ExpectedSha256,[string]$PrivateCache,
      [string]$Rscript,[string]$Python='python3')
$ErrorActionPreference='Stop'
$Psh=[Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
$lock=$null
try{
 if($Mode -eq 'Create'){
   Import-Module (Join-Path $Root 'RunIdentity.psm1') -Force
   $lock=[IO.File]::Open((Join-Path $Root 'work/run.lock'),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
   if(Test-Path -LiteralPath (Join-Path $Root 'work/active-run.txt')){throw 'Active or stale worker generation; checkpoint refused'}
   $receipt=Read-SetupIdentity $Root;$Rscript=$receipt.RscriptPath
 }elseif(-not $Rscript -or $ExpectedSha256 -cnotmatch '^[0-9a-f]{64}$'){throw 'Restore requires pinned Rscript and externally retained SHA-256'}
 $args=@((Join-Path $PSScriptRoot 'checkpoint.py'),$Mode.ToLowerInvariant(),'--root',$Root,'--archive',$Archive,'--rscript',$Rscript,'--pwsh',$Psh)
 if($Mode -eq 'Restore'){$args+=@('--expected-sha256',$ExpectedSha256);if($PrivateCache){$args+=@('--private-cache',$PrivateCache)}}
 & $Python @args
 if($LASTEXITCODE -ne 0){throw 'Checkpoint operation failed; no result is approved'}
}finally{if($lock){$lock.Dispose()}}
