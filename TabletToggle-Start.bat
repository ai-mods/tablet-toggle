@echo off
:: Launches TabletToggle.ps1 as Administrator with hidden window
:: Place this .bat and the .ps1 in the same folder

set "SCRIPT_DIR=%~dp0"
powershell -Command "Start-Process powershell -ArgumentList '-ExecutionPolicy Bypass -WindowStyle Hidden -File \"%SCRIPT_DIR%TabletToggle.ps1\"' -Verb RunAs"
