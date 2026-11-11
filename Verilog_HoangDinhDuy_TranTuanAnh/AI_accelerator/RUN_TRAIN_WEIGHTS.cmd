@echo off
cd /d "%~dp0"
python train_weights.py %*
if errorlevel 1 pause
