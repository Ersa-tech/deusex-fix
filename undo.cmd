@echo off
setlocal
cd /d "%~dp0"
echo %cmdcmdline% | find /i "%~f0" >nul
set DOUBLECLICK=%ERRORLEVEL%
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0deusex-fix.ps1" -Undo %*
set ERR=%ERRORLEVEL%
if "%DOUBLECLICK%"=="0" pause
exit /b %ERR%
