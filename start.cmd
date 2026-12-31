@echo off
rem start.cmd       : run the server and open the app
rem start.cmd keys  : enter API keys first
setlocal
set PYTHONUTF8=1
cd /d "%~dp0kkeutgap" || exit /b 1
if "%~1"=="keys" (python keys.py || exit /b 1)
powershell -NoProfile -Command "Get-NetTCPConnection -LocalPort 8020 -State Listen -ErrorAction SilentlyContinue | ForEach-Object { Get-CimInstance Win32_Process -Filter \"ProcessId=$($_.OwningProcess)\" } | Where-Object CommandLine -like '*uvicorn*app:app*' | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }"
start "" /b cmd /c "ping -n 4 127.0.0.1 >nul & start http://localhost:8020/app/"
python -m uvicorn app:app --port 8020 --no-access-log
