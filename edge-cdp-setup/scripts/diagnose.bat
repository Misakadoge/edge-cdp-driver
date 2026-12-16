@echo off
REM Edge CDP one-click diagnostic. Just double-click this file.
REM It runs diagnose.ps1 (same folder) and keeps the window open so you can read the result.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0diagnose.ps1"
echo.
pause
