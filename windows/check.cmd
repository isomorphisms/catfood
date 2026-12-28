@echo off
setlocal DisableDelayedExpansion
"%~dp0languages\node\node.exe" "%~dp0check.cjs"
exit /b %errorlevel%
