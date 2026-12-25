#!/usr/bin/env bash
# Entry point only: run the suite under PowerShell 7 from bash.
exec pwsh -NoProfile -File "$(dirname "$0")/Run-Suite.ps1" "$@"
