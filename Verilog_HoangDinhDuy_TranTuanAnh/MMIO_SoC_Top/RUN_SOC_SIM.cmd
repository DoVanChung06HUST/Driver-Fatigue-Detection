@echo off
cd /d "%~dp0"
if not exist sim mkdir sim

echo ============================================================================
echo [1/3] Bien dich firmware.asm thanh firmware.hex...
echo ============================================================================
python ..\MIPS_CPU\assemble.py
if errorlevel 1 (
    echo [LOI] Khong assemble duoc firmware.asm!
    pause
    exit /b 1
)
copy /y ..\MIPS_CPU\firmware.hex . >nul

if not exist ..\AI_accelerator\ai_weights.hex (
    echo [1b/3] Chua co ai_weights.hex, dang chay train_weights.py...
    pushd ..\AI_accelerator
    python train_weights.py
    if errorlevel 1 (
        popd
        echo [LOI] Khong tao duoc ai_weights.hex!
        pause
        exit /b 1
    )
    popd
)
copy /y ..\AI_accelerator\ai_weights.hex . >nul

echo.
echo ============================================================================
echo [2/3] Bien dich SoC Top-Level bang Icarus Verilog...
echo ============================================================================
iverilog -Wall -g2001 -o sim\soc_top_sim.vvp ^
    ..\MIPS_CPU\pc.v ^
    ..\MIPS_CPU\imem.v ^
    ..\MIPS_CPU\reg_file.v ^
    ..\MIPS_CPU\alu.v ^
    ..\MIPS_CPU\alu_control.v ^
    ..\MIPS_CPU\control_unit.v ^
    ..\MIPS_CPU\mips_core.v ^
    dmem.v ^
    mmio_decoder.v ^
    ..\AI_accelerator\ai_mac_unit.v ^
    ..\AI_accelerator\ai_classifier.v ^
    ..\AI_accelerator\ai_temporal_filter.v ^
    ..\AI_accelerator\ai_accelerator_top.v ^
    ..\Peripherals\uart_rx.v ^
    ..\Peripherals\uart_tx.v ^
    ..\Peripherals\gpio_controller.v ^
    soc_top.v ^
    tb_soc_top.v

if errorlevel 1 (
    echo [LOI] Bien dich Verilog that bai!
    pause
    exit /b 1
)

echo.
echo ============================================================================
echo [3/3] Chay mo phong (vvp)...
echo ============================================================================
vvp sim\soc_top_sim.vvp
if errorlevel 1 (
    echo [LOI] Mo phong co test case that bai!
    pause
    exit /b 1
)

echo.
if "%~1"=="--no-gui" goto :done
where gtkwave >nul 2>nul
if %errorlevel% equ 0 (
    echo Dang mo song GTKWave...
    start "" gtkwave sim\tb_soc_top.vcd
) else (
    echo [CHU Y] May chua cai gtkwave trong PATH. File VCD da duoc luu tai sim\tb_soc_top.vcd
)

:done
echo.
echo Hoan tat!
pause
