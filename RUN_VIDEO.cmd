@echo off
cd /d "%~dp0"
python AI_DoVanChung\detect.py
if errorlevel 1 pause
