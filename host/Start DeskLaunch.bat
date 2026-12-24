@echo off
cd /d "%~dp0"
where py >nul 2>nul
if errorlevel 1 (
    python desklaunch.py %*
) else (
    py -3 desklaunch.py %*
)
if errorlevel 1 pause
