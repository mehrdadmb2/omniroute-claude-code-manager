@echo off
setlocal
chcp 437 >nul
title OmniRoute + Claude Code - One-Click Smart Setup
set "MANAGER=%~dp0OmniRoute-ClaudeCode-Manager.ps1"
set "TESTSCRIPT=%~dp0Test-Manager.ps1"
set "POWERSHELL=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%MANAGER%" (echo ERROR: Manager script not found.& pause & exit /b 2)
if not exist "%TESTSCRIPT%" (echo ERROR: Test script not found.& pause & exit /b 3)
if not exist "%POWERSHELL%" set "POWERSHELL=powershell.exe"
"%POWERSHELL%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%TESTSCRIPT%"
if errorlevel 1 (echo ERROR: Preflight failed. No changes were made.& pause & exit /b 4)
"%POWERSHELL%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%MANAGER%" -OneClick -NoPause
set "RESULT=%ERRORLEVEL%"
echo.
if "%RESULT%"=="0" (echo One-click setup completed successfully.) else (echo Setup completed with warnings or errors. Review the report and logs.)
pause
exit /b %RESULT%
