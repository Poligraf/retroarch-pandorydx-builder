@echo off
rem Builds RetroArch and/or cores for the Pandory DX (it asks what). The building is done in WSL, Windows' own Linux.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0builder\windows.ps1" %*
echo.
pause
