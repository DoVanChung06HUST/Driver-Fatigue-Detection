@echo off
cd /d "%~dp0"
python -m unittest discover -s AI_DoVanChung\tests -v
pause
