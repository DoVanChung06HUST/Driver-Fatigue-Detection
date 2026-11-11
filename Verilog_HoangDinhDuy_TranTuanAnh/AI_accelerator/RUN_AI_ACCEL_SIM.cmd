@echo off
cd /d "%~dp0"
if not exist sim mkdir sim

if not exist ai_weights.hex (
    echo [0/3] Chua co ai_weights.hex, dang chay train_weights.py...
    python train_weights.py
    if errorlevel 1 (
        echo [LOI] Khong tao duoc ai_weights.hex!
        pause
        exit /b 1
    )
)

echo [1/3] Bien dich cac module Nhom Khoi Tang Toc AI bang Icarus Verilog...
iverilog -Wall -g2001 -o sim\ai_accel_sim.vvp ^
    ai_mac_unit.v ^
    ai_classifier.v ^
    ai_temporal_filter.v ^
    ai_accelerator_top.v ^
    tb_ai_accelerator.v

if errorlevel 1 (
    echo [LOI] Bien dich Verilog that bai!
    pause
    exit /b 1
)

echo [2/3] Chay mo phong (vvp)...
vvp sim\ai_accel_sim.vvp
if errorlevel 1 (
    echo [LOI] Mo phong co test case that bai!
    pause
    exit /b 1
)

echo [3/3] Mo song GTKWave (dong cua so GTKWave de ket thuc)...
if "%~1"=="--no-gui" goto :done
start "" gtkwave sim\tb_ai_accelerator.vcd

:done
echo Hoan tat!
