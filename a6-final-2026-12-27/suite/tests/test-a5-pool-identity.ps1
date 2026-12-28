$ErrorActionPreference='Stop'
Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'RunIdentity.psm1') -Force
$tmp=Join-Path ([IO.Path]::GetTempPath()) ('a5-pool-'+[guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory $tmp)
function Check($ok,$label){if(-not $ok){throw "FAIL: $label"};Write-Output "PASS: $label"}
$names=@('subcort_gm_icv','cort_wm_icv','thalamus_l_icv','caudate_l_icv','caudate_r_icv','choroid_l_icv','mean_thickness','total_area')
$p=Join-Path $tmp 'measures.csv';$lines=@(('subject,'+($names -join ',')))
for($i=1;$i -le 400;$i++){$lines+=("fixture$i,1,NA,NA,NA,NA,NA,NA,NA")}
try{
 $lines|Set-Content -LiteralPath $p
 $c=Get-S5PoolCounts $p
 Check ($c[$names[0]] -eq 400 -and $c[$names[1]] -eq 0 -and $c.Count -eq 8) 'counts derive from exact cache'
 $lines[400]='fixture400,NA,NA,NA,NA,NA,NA,NA,NA';$lines|Set-Content -LiteralPath $p
 Check ((Get-S5PoolCounts $p)[$names[0]] -eq 399) 'counts track cache change'
 $lines[400]='fixture1,1,NA,NA,NA,NA,NA,NA,NA';$lines|Set-Content -LiteralPath $p
 try{Get-S5PoolCounts $p|Out-Null;$refused=$false}catch{$refused=$true}
 Check $refused 'duplicate subject refused'
}finally{Remove-Item -LiteralPath $tmp -Recurse -Force}
