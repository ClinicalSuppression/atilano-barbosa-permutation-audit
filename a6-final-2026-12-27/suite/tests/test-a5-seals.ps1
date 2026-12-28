$ErrorActionPreference='Stop'
Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'SuiteCommon.psm1') -Force
$v=(Get-Content (Join-Path (Split-Path $PSScriptRoot -Parent) 'VERSION') -Raw).Trim()
$root=Join-Path ([IO.Path]::GetTempPath()) ('a5-seals-'+[guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory $root)
function Check($ok,$label){if(-not $ok){throw "FAIL: $label"};Write-Output "PASS: $label"}
$run='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';$plan=[pscustomobject]@{Id='s4_f51_null';TotalReps=250;ChunkReps=250;Profile='s4cells';RunId=$run}
$p=Join-Path $root 's4_f51_null__c0001.csv'
$rows=@()
foreach($rho in @(0.3,0.45,0.6)){foreach($proc in @('aovp','honest')){
 $rows+= [pscustomobject]@{scenario='s4_f51_null';chunk=1;rstart=1;reps=250;elapsed_s=1;suite_version=$v;rho=$rho;procedure=$proc;fwer_reps=0;false_holm_sum=0;planted_disc_sum=0;total_disc_sum=0;n_null=51;n_planted=0;run_id=$run}
}}
function Valid { (Test-ChunkFile -Path $p -PlanEntry $plan -ChunkIndex 1 -ExpectedVersion $v).Valid }
try{
 $rows|Export-Csv -LiteralPath $p -NoTypeInformation
 Check (-not (Valid)) 'unsealed production chunk refused'
 (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant() | Set-Content -LiteralPath "$p.sha256" -Encoding ascii
 Check (Valid) 'matching sealed production chunk'
 $rows[0].fwer_reps=$rows[0].false_holm_sum=$rows[0].total_disc_sum=250
 $rows|Export-Csv -LiteralPath $p -NoTypeInformation
 Check (-not (Valid)) 'feasible changed chunk refused'
}finally {Remove-Item -LiteralPath $root -Recurse -Force}
