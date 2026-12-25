@echo off
rem Entry point only: run the suite under PowerShell 7 from cmd.exe.
rem If Windows blocks the script (execution policy), run once from
rem PowerShell:  Get-ChildItem -Recurse | Unblock-File
pwsh -NoProfile -File "%~dp0Run-Suite.ps1" %*
exit /b %ERRORLEVEL%
