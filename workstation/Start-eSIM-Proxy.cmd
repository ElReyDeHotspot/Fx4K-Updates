@echo off
setlocal enabledelayedexpansion
cd /d "%~dp0"
title QManager eSIM workstation proxy
set "ADB="
for %%P in (
  "%~dp0adb.exe"
  "%USERPROFILE%\Desktop\inseego\Step2-Inseego-Tool-16-01-2026\tools\adb.exe"
) do if not defined ADB if exist "%%~P" set "ADB=%%~P"
if not defined ADB (
  where adb >nul 2>&1 && set "ADB=adb"
)
if not defined ADB (
  echo ADB not found. Install Android platform-tools or put adb.exe and its DLLs here.
  pause
  exit /b 1
)
set "SERIAL=%~1"
if not defined SERIAL (
  set /a COUNT=0
  for /f "skip=1 tokens=1,2" %%a in ('""%ADB%" devices"') do if "%%b"=="device" (
    set /a COUNT+=1
    set "SERIAL=%%a"
  )
  if not "!COUNT!"=="1" (
    "%ADB%" devices
    echo Connect one ADB device, or run Start-eSIM-Proxy.cmd SERIAL.
    pause
    exit /b 1
  )
)
set "PY="
where py >nul 2>&1 && set "PY=py -3"
if not defined PY (
  where python >nul 2>&1 && set "PY=python"
)
if not defined PY (
  echo Python 3 is required on this workstation.
  pause
  exit /b 1
)
%PY% -c "import sys; sys.exit(0 if sys.version_info.major == 3 else 1)" || exit /b 1
"%ADB%" -s "%SERIAL%" reverse tcp:8888 tcp:8888
if errorlevel 1 (
  echo Could not forward the proxy. Check the USB cable and ADB authorization.
  pause
  exit /b 1
)
echo In QManager select Workstation USB proxy, then Check proxy.
echo Keep this window open while downloading. Press Ctrl-C to stop.
%PY% "%~dp0connect_proxy.py"
"%ADB%" -s "%SERIAL%" reverse --remove tcp:8888 >nul 2>&1
endlocal
