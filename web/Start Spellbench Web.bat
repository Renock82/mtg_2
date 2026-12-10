@echo off
rem Starts Spellbench Web's small server on this computer only, then opens it in your browser.
rem The server also saves backups to the "backups" folder and card pictures to the "cache" folder.
rem Keep this window open while you play. Close it to stop.
cd /d "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0spellbench-server.ps1"
if errorlevel 1 pause
