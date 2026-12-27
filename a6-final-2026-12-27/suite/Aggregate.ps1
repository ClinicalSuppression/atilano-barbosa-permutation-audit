[CmdletBinding()]
param()
$ErrorActionPreference='Stop'
$SuiteRoot=$PSScriptRoot
Import-Module (Join-Path $SuiteRoot 'RunIdentity.psm1') -Force
$lock=$null
$old=@{}
foreach($name in @('R_LIBS','R_LIBS_USER','A4_PWSH')){
    $old[$name]=[Environment]::GetEnvironmentVariable($name,'Process')
}
try {
    $lock=[IO.File]::Open((Join-Path $SuiteRoot "work/run.lock"),[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
    if(Test-Path -LiteralPath (Join-Path $SuiteRoot "work/active-run.txt")){throw "Active or stale worker marker; aggregate refused"}
    $prior=Join-Path $SuiteRoot "RESULTS-PC.md"
    if(Test-Path -LiteralPath $prior){Move-Item -LiteralPath $prior -Destination (Join-Path $SuiteRoot (".previous-report-"+[Guid]::NewGuid().ToString("N")+".md"))}
    $Status=Read-SetupIdentity $SuiteRoot
    $env:R_LIBS=[string]$Status.RLibPath
    $env:R_LIBS_USER=$env:R_LIBS
    $env:A4_PWSH=[Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    & $Status.RscriptPath --vanilla (Join-Path $SuiteRoot 'R/aggregate.R') $SuiteRoot
    exit $LASTEXITCODE
} finally {
    if($lock){$lock.Dispose()}
    foreach($name in $old.Keys){[Environment]::SetEnvironmentVariable($name,$old[$name],'Process')}
}
