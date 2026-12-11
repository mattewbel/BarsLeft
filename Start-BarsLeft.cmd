@echo off
setlocal DisableDelayedExpansion
rem Bars Left: starts the tray icon without a console window
start "" "%SystemRoot%\System32\conhost.exe" --headless "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0usage-tray.ps1"
