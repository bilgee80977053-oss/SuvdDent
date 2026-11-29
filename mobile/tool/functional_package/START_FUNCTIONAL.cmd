@echo off
setlocal
cd /d "%~dp0"

where dotnet >nul 2>&1
if errorlevel 1 (
  echo Install .NET 10 ASP.NET Core Runtime or .NET 10 SDK, then reopen this file.
  pause
  exit /b 1
)
dotnet "%~dp0launcher\SuvdDent.FunctionalLauncher.dll" %*
set "SUVDDENT_STATUS=%errorlevel%"
if not "%SUVDDENT_STATUS%"=="0" pause
exit /b %SUVDDENT_STATUS%
