$ErrorActionPreference='Stop'
Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'SuiteCommon.psm1') -Force
$v=(Get-Content (Join-Path (Split-Path $PSScriptRoot -Parent) 'VERSION') -Raw).Trim()
$root=Join-Path ([IO.Path]::GetTempPath()) ('a5-s5-'+[Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $root)
function Check($ok,$label){if(-not $ok){throw "FAIL: $label"}; Write-Output "PASS: $label"}
$measures=@('subcort_gm_icv','cort_wm_icv','thalamus_l_icv','caudate_l_icv','caudate_r_icv','choroid_l_icv','mean_thickness','total_area')
$counts=@{};$rows=@();$runid='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
for($i=0;$i -lt 8;$i++){
  $mn=$measures[$i];$ct=if($i -eq 0){400}elseif($i -eq 1){0}else{390}
  $counts[$mn]=$ct;$pn=if($ct -ge 391){1000}else{0}
  $r=[ordered]@{scenario='s5_real';chunk=1;rstart=1;reps=10000;elapsed_s=1;suite_version=$v;measure=$mn;n_subj=$ct;d05=0;d001=0;dzero=0;paired_n=$pn;run_id=$runid}
  foreach($q in @('05','001')){foreach($k in @('both','aovp_only','ref_only','neither')){$r["pr${q}_$k"]=if($k -eq 'neither'){$pn}else{0}}}
  $rows+=,$r
}
$plan=[pscustomobject]@{Id='s5_real';TotalReps=10000;ChunkReps=10000;Profile='s5measures';RunId=$runid;S5PoolCounts=$counts}
function Valid {
 $p=Join-Path $root 's5_real__c0001.csv';$rows|ForEach-Object{[pscustomobject]$_}|Export-Csv -LiteralPath $p -NoTypeInformation
 (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()|Set-Content -LiteralPath "$p.sha256" -Encoding ascii
 (Test-ChunkFile -Path $p -PlanEntry $plan -ChunkIndex 1 -ExpectedVersion $v).Valid
}
try{
 Check (Valid) 'matching mixed eligible/ineligible counts'
 $rows[0].n_subj=0;$rows[0].paired_n=0;$rows[0].pr05_neither=0;$rows[0].pr001_neither=0
 Check (-not (Valid)) 'forged empty eligible measure rejected'
 $rows[0].n_subj=400;$rows[0].paired_n=1000;$rows[0].pr05_neither=1000;$rows[0].pr001_neither=1000
 $rows[1].n_subj=400;$rows[1].paired_n=1000;$rows[1].pr05_neither=1000;$rows[1].pr001_neither=1000
 Check (-not (Valid)) 'forged eligibility rejected'
}finally{Remove-Item -LiteralPath $root -Recurse -Force}
