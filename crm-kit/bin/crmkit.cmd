@echo off
powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%~dp0..\crmkit.ps1" %*
exit /b %ERRORLEVEL%
