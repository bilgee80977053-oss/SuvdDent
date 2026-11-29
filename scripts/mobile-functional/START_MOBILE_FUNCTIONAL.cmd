@echo off
setlocal
set "START_SCRIPT=%~dp0scripts\mobile-functional\Start-Mobile-Functional.ps1"
if not exist "%START_SCRIPT%" set "START_SCRIPT=%~dp0Start-Mobile-Functional.ps1"
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -File "%START_SCRIPT%" %*
set "SUVDDENT_STATUS=%errorlevel%"
if not "%SUVDDENT_STATUS%"=="0" pause
exit /b %SUVDDENT_STATUS%
