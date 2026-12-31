@echo off
setlocal
set PYTHONUTF8=1
cd /d "%~dp0kkeutgap" || exit /b 1
python -m ruff check -q . || exit /b 1
python -m ruff format -q --check . || exit /b 1
python -m mypy --no-error-summary || exit /b 1
python -m pytest -q --tb=short --maxfail=3 || exit /b 1
python tests\screens.py || exit /b 1
