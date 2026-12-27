# Called by both raw R entry points. No HCP source paths are opened; only
# the enabled, local prepared cache is hashed. Stdout is one run ID.
[CmdletBinding()]
param([Parameter(Mandatory)][string]$SuiteRoot,[switch]$RuntimeInfo)
$ErrorActionPreference='Stop'
try {
    Import-Module (Join-Path $PSScriptRoot 'RunIdentity.psm1') -Force
    $m=Confirm-RunManifest $SuiteRoot
    Write-Output $m.run_id
    if($RuntimeInfo){$s=Read-SetupIdentity $SuiteRoot; Write-Output $s.REngineSha256;Write-Output $s.LmPermDllSha256;Write-Output $s.RLibPath}
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
