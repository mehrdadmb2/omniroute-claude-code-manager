@echo off
setlocal
chcp 437 >nul
title OmniRoute + Claude Code Advanced Manager
call "%~dp0Run-Manager.cmd"
exit /b %ERRORLEVEL%
