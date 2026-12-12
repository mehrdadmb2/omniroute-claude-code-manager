@echo off
setlocal
chcp 437 >nul
title Claude Code via OmniRoute
where omniroute >nul 2>nul
if errorlevel 1 (
  echo OmniRoute CLI was not found in PATH.
  echo Run Run-Manager.cmd and use option 6 to repair PATH, or install OmniRoute first.
  pause
  exit /b 2
)
echo Starting Claude Code through OmniRoute...
omniroute run claude
set "RESULT=%ERRORLEVEL%"
echo.
echo Exit code: %RESULT%
pause
exit /b %RESULT%
