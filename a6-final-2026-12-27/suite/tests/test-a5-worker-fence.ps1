$ErrorActionPreference='Stop'
Import-Module (Join-Path (Split-Path $PSScriptRoot -Parent) "RunIdentity.psm1") -Force
$src=Join-Path (Split-Path $PSScriptRoot -Parent) 'Verify-Worker.ps1'
$tmp=Join-Path ([IO.Path]::GetTempPath()) ('a5-fence-'+[guid]::NewGuid().ToString('N'))
$w=Join-Path $tmp 'work';$j=Join-Path $w 'jobs';[void](New-Item -ItemType Directory -Path $j -Force)
$jf=Join-Path $j 'worker-1.csv';$lease='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
Set-Content -LiteralPath $jf "scenario,chunk,reps`ns4_f51_null,1,250"
Set-Content -LiteralPath (Join-Path $w 'active-run.txt') $lease
$p=[Diagnostics.Process]::GetCurrentProcess();$c=[ordered]@{lease=$lease;pid=$PID;started_ticks=(Get-ProcessStamp $PID);jobs=[ordered]@{'1'=(Get-FileHash -LiteralPath $jf -Algorithm SHA256).Hash.ToLowerInvariant()}}
$cf=Join-Path $w 'controller.json';function Save {$c|ConvertTo-Json -Depth 5 |Set-Content -LiteralPath $cf}
function Check($ok,$label){if(-not $ok){throw "FAIL: $label"};Write-Output "PASS: $label"}
function Run { $x=& ([Diagnostics.Process]::GetCurrentProcess().MainModule.FileName) -NoProfile -File $src -Root $tmp -Lease $lease -WorkerId 1 -JobsPath $jf 2>$null; ($LASTEXITCODE -eq 0 -and $x -ceq $lease) }
try {
 Save;Check (Run) 'live generation and assignment accepted'
 $c.started_ticks='1';Save;Check (-not (Run)) 'reused or wrong controller identity rejected'
 $c.started_ticks=(Get-ProcessStamp $PID);Save
 Add-Content -LiteralPath $jf 's4_f51_null,3,250';Check (-not (Run)) 'changed assignment rejected'
 $c.jobs['1']=(Get-FileHash -LiteralPath $jf -Algorithm SHA256).Hash.ToLowerInvariant();Save
 Set-Content -LiteralPath (Join-Path $w 'active-run.txt') 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb'
 Check (-not (Run)) 'revoked lease rejected'
} finally {Remove-Item -LiteralPath $tmp -Recurse -Force}
