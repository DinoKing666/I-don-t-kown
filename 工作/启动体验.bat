@echo off
setlocal EnableExtensions
title Particle FX Local Server

cd /d "%~dp0"

set "PY=%USERPROFILE%\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe"
if not exist "%PY%" set "PY=python"
"%PY%" --version >nul 2>&1
if errorlevel 1 (
    echo Python was not found.
    echo Install Python or edit the PY path in this file.
    pause
    exit /b 1
)

set "PORT=8000"
set "PAGE=index-fx.html"
set "URL=http://127.0.0.1:%PORT%/%PAGE%"

echo Starting Particle FX local server...
echo URL: %URL%
echo Keep this window open while using the page.
echo Press Ctrl+C or close this window to stop the server.
echo.

if /I not "%~1"=="--no-open" start "" "%URL%"
"%PY%" -m http.server %PORT% --bind 127.0.0.1

echo.
echo The server has stopped.
if errorlevel 1 echo Port %PORT% may already be in use.
if /I not "%~1"=="--no-open" pause
endlocal
