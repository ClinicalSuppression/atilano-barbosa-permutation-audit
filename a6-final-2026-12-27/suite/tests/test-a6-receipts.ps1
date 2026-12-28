$ErrorActionPreference='Stop'
$src=Split-Path $PSScriptRoot -Parent
Import-Module (Join-Path $src 'SuiteCommon.psm1') -Force
$root=Join-Path ([IO.Path]::GetTempPath()) ('a6-receipts-'+[guid]::NewGuid().ToString('N'))
$dir=Join-Path $root 'work/chunks';[void](New-Item -ItemType Directory $dir -Force)
Copy-Item (Join-Path $src 'VERSION') $root
$plan=@([pscustomobject]@{Id='s4_f51_null';Suite='S4';TotalReps=250;ChunkReps=250;Chunks=1;Profile='s4cells';RunId='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'})
function Check($ok,$label){if(-not $ok){throw "FAIL: $label"};Write-Output "PASS: $label"}
try {
  Set-Content -LiteralPath (Join-Path $dir 's4_f51_null__c0001.csv.sha256') ('0'*64)
  Set-Content -LiteralPath (Join-Path $dir 'off_plan__c0001.csv.sha256') ('0'*64)
  Set-Content -LiteralPath (Join-Path $dir 'OFF_PLAN.CSV.SHA256') ('0'*64)
  $p=Get-SuiteProgress -SuiteRoot $root -Plan $plan -Workers 6
  Check ($p.InvalidFiles.Count -eq 3) 'expected and unexpected case-varied orphan receipts are rejected'
  Check (-not $p.IsComplete -and $p.CompletedReps -eq 0) 'orphan receipts do not count as completed chunks'
}finally{Remove-Item -LiteralPath $root -Recurse -Force}
