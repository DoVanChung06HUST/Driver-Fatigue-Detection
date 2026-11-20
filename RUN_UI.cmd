@echo off
setlocal
cd /d "%~dp0" || goto :failed
set "VENV_DIR=.venv-ui-standard"
set "VENV_PY=%VENV_DIR%\Scripts\python.exe"
set "CHECK_PYTHON=import struct, sys, sysconfig, tkinter, venv; sys.exit(0 if sys.version_info[:2] in ((3, 12), (3, 13)) and struct.calcsize('P') == 8 and not sysconfig.get_config_var('Py_GIL_DISABLED') else 1)"

if not exist "UI_PhamAnhTu\requirements-ui.txt" (
    echo [LOI] Hay giai nen toan bo ZIP va mo RUN_UI.cmd trong thu muc du an.
    goto :failed
)

if exist "%VENV_PY%" (
    "%VENV_PY%" -c "import pip; %CHECK_PYTHON%" >nul 2>&1
    if not errorlevel 1 goto :setup
)

call :make_env "py" "-3.12"
if not errorlevel 1 goto :setup
call :make_env "py" "-3.13"
if not errorlevel 1 goto :setup
call :make_env "python" ""
if not errorlevel 1 goto :setup
for %%P in (
    "%LocalAppData%\Programs\Python\Python312\python.exe"
    "%LocalAppData%\Programs\Python\Python313\python.exe"
    "%ProgramFiles%\Python312\python.exe"
    "%ProgramFiles%\Python313\python.exe"
) do (
    if exist "%%~P" (
        call :make_env "%%~P" ""
        if not errorlevel 1 goto :setup
    )
)

echo [LOI] Chua tim thay Python 3.12 hoac 3.13 ban chuan 64 bit co Tcl/Tk.
echo Cai Python 3.12 64 bit, chon Add python.exe to PATH, roi chay lai file nay.
echo https://www.python.org/downloads/release/python-31210/
goto :failed

:setup
"%VENV_PY%" -c "import cv2, mediapipe, numpy, PIL.ImageTk, serial" >nul 2>&1
if errorlevel 1 (
    echo Dang cai thu vien cho giao dien vao %VENV_DIR% ...
    "%VENV_PY%" -m pip install --disable-pip-version-check --only-binary=:all: -r "UI_PhamAnhTu\requirements-ui.txt"
    if errorlevel 1 goto :failed
)
"%VENV_PY%" -m UI_PhamAnhTu
if errorlevel 1 goto :failed
exit /b 0

:make_env
"%~1" %~2 -c "%CHECK_PYTHON%" >nul 2>&1
if errorlevel 1 exit /b 1
echo Dang tao moi truong Python rieng cho UI ...
"%~1" %~2 -m venv "%VENV_DIR%"
exit /b %errorlevel%

:failed
pause
exit /b 1
