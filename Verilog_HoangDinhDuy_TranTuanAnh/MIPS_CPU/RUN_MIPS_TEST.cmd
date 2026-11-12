@echo off
cd /d "%~dp0"
if not exist sim mkdir sim

echo ============================================================================
echo [1/2] Bien dich Loi CPU MIPS 32-bit (tb_mips_core)...
echo ============================================================================
iverilog -Wall -g2001 -o sim\mips_core_sim.vvp ^
    pc.v ^
    reg_file.v ^
    alu.v ^
    alu_control.v ^
    control_unit.v ^
    mips_core.v ^
    tb_mips_core.v

if errorlevel 1 (
    echo [LOI] Bien dich that bai!
    pause
    exit /b 1
)

echo.
echo ============================================================================
echo [2/2] Chay kiem thu tap lenh MIPS ISA (vvp)...
echo ============================================================================
vvp sim\mips_core_sim.vvp
if errorlevel 1 (
    echo [LOI] Co test case that bai!
    pause
    exit /b 1
)

echo.
echo Hoan tat kiem thu MIPS Core!
pause
