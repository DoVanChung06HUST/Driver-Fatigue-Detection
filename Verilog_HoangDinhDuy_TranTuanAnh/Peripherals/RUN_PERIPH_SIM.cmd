@echo off
cd /d "%~dp0"
if not exist sim mkdir sim

echo [1/3] Bien dich Nhom Khoi Ngoai Vi (UART RX/TX + GPIO) bang Icarus Verilog...
iverilog -Wall -g2001 -o sim\periph_sim.vvp ^
    uart_rx.v ^
    uart_tx.v ^
    gpio_controller.v ^
    peripherals_top.v ^
    tb_peripherals.v

if errorlevel 1 (
    echo [LOI] Bien dich Verilog that bai!
    pause
    exit /b 1
)

echo [2/3] Chay mo phong (vvp)...
vvp sim\periph_sim.vvp
if errorlevel 1 (
    echo [LOI] Mo phong co test case that bai!
    pause
    exit /b 1
)

echo [3/3] Mo song GTKWave (dong cua so GTKWave de ket thuc)...
if "%~1"=="--no-gui" goto :done
start "" gtkwave sim\tb_peripherals.vcd

:done
echo Hoan tat!
