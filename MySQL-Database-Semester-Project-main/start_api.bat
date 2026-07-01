@echo off
setlocal
cd /d "%~dp0"

where python >nul 2>nul
if errorlevel 1 (
  echo [ERROR] Python was not found in PATH.
  echo Please run install.bat first or install Python 3.10+.
  pause
  exit /b 1
)

python -m uvicorn student_grade_backend:app --reload --host 0.0.0.0 --port 8000
