@echo off
setlocal
for /f "usebackq delims=" %%i in (`powershell -NoProfile -Command "[Environment]::GetFolderPath('Desktop')"`) do set "DESKTOP=%%i"
set "GODOT=%DESKTOP%\Godot_v4.8-stable_win64.exe"
if not exist "%GODOT%" (
  echo Godot 4.8 not found on Desktop.
  echo Expected: %GODOT%
  pause
  exit /b 1
)
start "" "%GODOT%" --path "%~dp0."
