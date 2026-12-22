@echo off
cd /d "%~dp0"

set "PY_CMD="
if exist "%USERPROFILE%\.platformio\penv\Scripts\python.exe" (
    set "PY_CMD="%USERPROFILE%\.platformio\penv\Scripts\python.exe""
)
if not defined PY_CMD (
    where py >nul 2>&1 && (
        py -3 -V >nul 2>&1 && set "PY_CMD=py -3"
    )
)
if not defined PY_CMD (
    for /d %%D in ("%LOCALAPPDATA%\Programs\Python\Python*") do (
        if exist "%%~D\python.exe" set "PY_CMD="%%~D\python.exe""
    )
)
if not defined PY_CMD (
    python -c "import sys" >nul 2>&1 && set "PY_CMD=python"
)

if not defined PY_CMD (
    echo [ERROR] Python tidak ditemukan di PATH, Launcher py, maupun PlatformIO.
    pause
    exit /b 1
)

echo Menggunakan: %PY_CMD%
echo Starting Color Memory Console UI on http://127.0.0.1:8765 ...
start "" "http://127.0.0.1:8765/index.html"
%PY_CMD% -m http.server 8765 --bind 127.0.0.1
pause
