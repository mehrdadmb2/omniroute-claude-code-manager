@echo off
setlocal
chcp 437 >nul
mode con: cols=150 lines=48 >nul 2>nul
title OmniRoute + Claude Code Manager
set "MANAGER=%~dp0OmniRoute-ClaudeCode-Manager.ps1"
set "TESTSCRIPT=%~dp0Test-Manager.ps1"
set "POWERSHELL=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%MANAGER%" (echo ERROR: Manager script not found.& pause & exit /b 2)
if not exist "%TESTSCRIPT%" (echo ERROR: Test script not found.& pause & exit /b 3)
if not exist "%POWERSHELL%" set "POWERSHELL=powershell.exe"
"%POWERSHELL%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%TESTSCRIPT%"
if errorlevel 1 (echo ERROR: Preflight failed. No changes were made.& pause & exit /b 4)
"%POWERSHELL%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%MANAGER%"
set "RESULT=%ERRORLEVEL%"
echo.
echo Manager exit code: %RESULT%
pause
exit /b %RESULT%
