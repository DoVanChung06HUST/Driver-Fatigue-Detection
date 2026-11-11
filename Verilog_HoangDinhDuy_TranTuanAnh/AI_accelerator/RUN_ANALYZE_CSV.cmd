@echo off
cd /d "%~dp0"
python analyze_csv_hw.py %*
if errorlevel 1 pause
