@echo off
setlocal DisableDelayedExpansion
if defined ITHON_PYTHON goto explicit
where.exe /q py.exe
if not errorlevel 1 goto launcher
where.exe /q python.exe
if errorlevel 1 goto missing
python.exe -B -X utf8 "%~dp0ithon_host.py" %*
exit /b %errorlevel%
:launcher
py.exe -3 -B -X utf8 "%~dp0ithon_host.py" %*
exit /b %errorlevel%
:explicit
if not exist "%ITHON_PYTHON%" goto missing
"%ITHON_PYTHON%" -B -X utf8 "%~dp0ithon_host.py" %*
exit /b %errorlevel%
:missing
echo Ithon needs Python 3. Set ITHON_PYTHON to the full path to python.exe. 1>&2
exit /b 2
