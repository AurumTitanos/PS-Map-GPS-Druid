@echo off
setlocal
rem Policy override applies only to this process; no system policy is changed.
powershell.exe -NoLogo -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Install.ps1" %*
set "PSMAP_EXIT=%ERRORLEVEL%"
echo.
pause
exit /b %PSMAP_EXIT%
