@echo off
setlocal
cd /d "%~dp0"

where py >nul 2>&1 && py -3 -c "import sys; sys.exit(sys.version_info < (3, 8))" >nul 2>&1 && goto run_py
where python >nul 2>&1 && python -c "import sys; sys.exit(sys.version_info < (3, 8))" >nul 2>&1 && goto run_python

echo Python 3.8+ is required. Install it, then reopen START_WINDOWS.cmd.
pause
exit /b 1

:run_py
py -3 "%~dp0run-school-demo.py" %*
goto result

:run_python
python "%~dp0run-school-demo.py" %*
goto result

:result
set "SUVDDENT_EXIT_CODE=%errorlevel%"
if not "%SUVDDENT_EXIT_CODE%"=="0" pause
exit /b %SUVDDENT_EXIT_CODE%
