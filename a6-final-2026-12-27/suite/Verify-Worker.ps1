# Trusted single-operator generation/assignment fence (not an external signature).
param([string]$Root,[string]$Lease,[string]$WorkerId,[string]$JobsPath)
$ErrorActionPreference='Stop'
try{
 Import-Module (Join-Path $PSScriptRoot "RunIdentity.psm1") -Force
 if($Lease -cnotmatch '^[0-9a-f]{32}$' -or $WorkerId -cnotmatch '^[1-9][0-9]*$'){throw 'invalid worker identity'}
 $w=Join-Path $Root 'work'
 if((Get-Content -LiteralPath (Join-Path $w 'active-run.txt') -Raw).Trim() -cne $Lease){throw 'worker generation revoked'}
 $c=Get-Content -LiteralPath (Join-Path $w 'controller.json') -Raw|ConvertFrom-Json -AsHashtable
 if($c.lease -cne $Lease){throw 'controller generation mismatch'}
 if((Get-ProcessStamp ([int]$c.pid)) -cne [string]$c.started_ticks){throw 'controller process identity changed'}
 $expected=[IO.Path]::GetFullPath((Join-Path $w "jobs/worker-$WorkerId.csv"))
 if([IO.Path]::GetFullPath($JobsPath) -cne $expected -or -not $c.jobs.Contains($WorkerId)){throw 'assignment not authorized'}
 if((Get-FileHash -LiteralPath $expected -Algorithm SHA256).Hash.ToLowerInvariant() -cne $c.jobs[$WorkerId]){throw 'assignment changed'}
 Write-Output $Lease
}catch{[Console]::Error.WriteLine('worker ownership or assignment verification failed');exit 1}
