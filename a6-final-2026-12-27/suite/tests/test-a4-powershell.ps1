# Common synthetic mutation corpus, independent of R or HCP.
$ErrorActionPreference='Stop'
Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) 'SuiteCommon.psm1') -Force
$root=Join-Path ([IO.Path]::GetTempPath()) ('a4-fixtures-'+[Guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory -Path $root)
function Check($condition,[string]$label){if(-not $condition){throw "FAIL: $label"};Write-Output "PASS: $label"}
function Row([string]$id,[int]$n) {
    [ordered]@{scenario=$id;chunk=1;rstart=1;reps=$n;elapsed_s=1;suite_version='1.4.1'}
}
function Test-Row($rows,$id,$n,$profile) {
    $path=Join-Path $root "${id}__c0001.csv"
    @($rows | ForEach-Object {[pscustomobject]$_}) | ConvertTo-Csv -NoTypeInformation | Set-Content -LiteralPath $path -Encoding utf8
    $plan=[pscustomobject]@{Id=$id;TotalReps=$n;ChunkReps=$n;Profile=$profile}
    (Test-ChunkFile -Path $path -PlanEntry $plan -ChunkIndex 1 -ExpectedVersion '1.4.1').Valid
}
try {
    $rows=@()
    foreach($rho in @(0.3,0.45,0.6)){foreach($proc in @('aovp','honest')){
        $r=Row 's4_f51_null' 250
        $r.rho=$rho;$r.procedure=$proc;$r.fwer_reps=250;$r.false_holm_sum=0;$r.planted_disc_sum=0;$r.total_disc_sum=0;$r.n_null=51;$r.n_planted=0;$rows+=,$r
    }}
    Check (-not (Test-Row $rows 's4_f51_null' 250 's4cells')) 'impossible full S4 profile'
    foreach($r in $rows){$r.false_holm_sum=250;$r.total_disc_sum=250}
    Check (Test-Row $rows 's4_f51_null' 250 's4cells') 'feasible S4 accepted'
    foreach($r in $rows){$r.subject='SYNTHETIC_CANARY'}
    Check (-not (Test-Row $rows 's4_f51_null' 250 's4cells')) 'surplus columns rejected'
    foreach($r in $rows){$r.Remove('subject')}
    $m=Row 'm1_mech' 10000
    foreach($p in @('a','b','c','e','f')){foreach($q in @('05','001','51','68','zero')){$m["$p$q"]=0}}
    foreach($q in @('05','001')){$m["pb$q"]=0;$m["pi$q"]=0;$m["pv$q"]=0;$m["pn$q"]=10000}
    Check (Test-Row @($m) 'm1_mech' 10000 'mech') 'feasible M1 accepted'
    $m.pb05=-1;$m.pi05=1;$m.pv05=1;$m.pn05=9999
    Check (-not (Test-Row @($m) 'm1_mech' 10000 'mech')) 'negative paired cells rejected'
    $m.pb05=0;$m.pi05=0;$m.pv05=0;$m.pn05=10000
    foreach($q in @('05','001','51','68','zero')){$m["e$q"]=1}
    foreach($q in @('05','001')){$m["pv$q"]=1;$m["pn$q"]=9999}
    Check (-not (Test-Row @($m) 'm1_mech' 10000 'mech')) 'M1 shared-draw impossible zero rejected'
    $rows=@()
    foreach($mn in @('subcort_gm_icv','cort_wm_icv','thalamus_l_icv','caudate_l_icv','caudate_r_icv','choroid_l_icv','mean_thickness','total_area')){
        $r=Row 's5_real' 10000
        $r.measure=$mn;$r.n_subj=400;$r.d05=0;$r.d001=0;$r.dzero=0;$r.paired_n=0
        foreach($q in @('05','001')){foreach($k in @('both','aovp_only','ref_only','neither')){$r["pr${q}_$k"]=0}}
        $rows+=,$r
    }
    Check (-not (Test-Row $rows 's5_real' 10000 's5measures')) 'eligible S5 requires paired subset'
    foreach($r in $rows){$r.paired_n=1000;$r.pr05_neither=1000;$r.pr001_neither=1000}
    Check (Test-Row $rows 's5_real' 10000 's5measures') 'feasible S5 accepted'
    foreach($r in $rows){$r.d05=1;$r.d001=1;$r.pr001_aovp_only=1;$r.pr001_neither=999}
    Check (-not (Test-Row $rows 's5_real' 10000 's5measures')) 'stricter cutoff not subset'
    foreach($r in $rows){$r.dz=-1;$r.Remove('dz');$r.dzero=-1}
    Check (-not (Test-Row $rows 's5_real' 10000 's5measures')) 'negative S5 zeros rejected'
} finally { Remove-Item -LiteralPath $root -Recurse -Force }
