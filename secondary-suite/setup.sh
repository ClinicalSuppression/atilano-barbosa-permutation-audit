#!/usr/bin/env bash
# Entry point only: run the dependency phase under PowerShell 7 from bash.
exec pwsh -NoProfile -File "$(dirname "$0")/Setup.ps1" "$@"
