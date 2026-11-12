// ============================================================================
// Module: soc_top
// Description:
//   Top-level System-on-Chip (SoC) tong hop toan bo he thong tren FPGA.
//   Moc noi tat ca cac khoi:
//     - CPU MIPS 32-bit Single-Cycle (pc, reg_file, alu, control_unit, mips_core)
//     - Bo nho lenh imem (firmware.hex)
//     - Bo nho du lieu dmem (RAM 4KB)
//     - Mach dieu phoi Bus MMIO (mmio_decoder)
//     - Khong tang toc AI Accelerator (ai_accelerator)
//     - Ngoai vi UART RX/TX (uart_rx, uart_tx)
//     - Dieu khien GPIO Coi bao dong (gpio_controller)
//
//   Chan vat ly giao tiep ngoai chip FPGA:
//     - clk         : Xung clock he thong (50 MHz)
//     - reset       : Nut nhan reset he thong (tich cuc cao: 1 = Reset)
//     - uart_rx_pin : Chan nhan du lieu UART tu PC
//     - uart_tx_pin : Chan truyen du lieu UART ve PC
//     - buzzer_out  : Chan dau ra dieu khien coi chip keu (va den LED)
// ============================================================================

`timescale 1ns/1ps

module soc_top #(
    parameter CLKS_PER_BIT = 434, // 50 MHz / 115200 bps
    parameter HEX_FILE     = "firmware.hex"
)(
    input  wire clk,
    input  wire reset,
    input  wire uart_rx_pin,
    output wire uart_tx_pin,
    output wire buzzer_out
);

    // Tao tin hieu reset tich cuc thap cho cac khoi ben trong
    wire rst_n = ~reset;

    // ------------------------------------------------------------------------
    // Day tin hieu Bus noi bo giua CPU va MMIO
    // ------------------------------------------------------------------------
    wire [31:0] pc_to_imem;
    wire [31:0] instr_from_imem;

    wire [31:0] mem_addr;
    wire [31:0] mem_write_data;
    wire        mem_write_en;
    wire        mem_read_en;
    wire [31:0] mem_read_data;

    // Day noi dmem
    wire        dmem_we;
    wire [31:0] dmem_addr;
    wire [31:0] dmem_wdata;
    wire [31:0] dmem_rdata;

    // Day noi UART
    wire        uart_rx_ready;
    wire [7:0]  uart_rx_data;
    wire        uart_rx_ack;
    wire        uart_tx_busy;
    wire        uart_tx_start;
    wire [7:0]  uart_tx_data;

    // Day noi Khoi Tang Toc AI
    wire signed [31:0] ai_in_ear;
    wire signed [31:0] ai_in_mar;
    wire               ai_start;
    wire               ai_done;
    wire        [31:0] ai_result;

    // Day noi GPIO Buzzer
    wire buzzer_we;
    wire buzzer_wdata;
    wire buzzer_state;

    assign buzzer_out = buzzer_state;

    // ------------------------------------------------------------------------
    // 1. Bo nho lenh (Instruction Memory - ROM)
    // ------------------------------------------------------------------------
    imem #(
        .MEM_SIZE(1024),
        .HEX_FILE(HEX_FILE)
    ) u_imem (
        .addr  (pc_to_imem),
        .instr (instr_from_imem)
    );

    // ------------------------------------------------------------------------
    // 2. Loi CPU MIPS 32-bit Single-Cycle
    // ------------------------------------------------------------------------
    mips_core u_cpu (
        .clk            (clk),
        .rst_n          (rst_n),
        .pc_out         (pc_to_imem),
        .instr          (instr_from_imem),
        .mem_addr       (mem_addr),
        .mem_write_data (mem_write_data),
        .mem_write_en   (mem_write_en),
        .mem_read_en    (mem_read_en),
        .mem_read_data  (mem_read_data)
    );

    // ------------------------------------------------------------------------
    // 3. Bo nho du lieu (Data Memory - RAM 4KB)
    // ------------------------------------------------------------------------
    dmem #(
        .MEM_SIZE(1024)
    ) u_dmem (
        .clk        (clk),
        .write_en   (dmem_we),
        .addr       (dmem_addr),
        .write_data (dmem_wdata),
        .read_data  (dmem_rdata)
    );

    // ------------------------------------------------------------------------
    // 4. Mach dieu phoi Bus MMIO (Decoder & Multiplexer)
    // ------------------------------------------------------------------------
    mmio_decoder u_mmio (
        .clk            (clk),
        .rst_n          (rst_n),
        .mem_addr       (mem_addr),
        .mem_write_data (mem_write_data),
        .mem_write_en   (mem_write_en),
        .mem_read_en    (mem_read_en),
        .mem_read_data  (mem_read_data),

        // Ket noi dmem
        .dmem_we        (dmem_we),
        .dmem_addr      (dmem_addr),
        .dmem_wdata     (dmem_wdata),
        .dmem_rdata     (dmem_rdata),

        // Ket noi UART RX
        .uart_rx_ready  (uart_rx_ready),
        .uart_rx_data   (uart_rx_data),
        .uart_rx_ack    (uart_rx_ack),

        // Ket noi UART TX
        .uart_tx_busy   (uart_tx_busy),
        .uart_tx_start  (uart_tx_start),
        .uart_tx_data   (uart_tx_data),

        // Ket noi Khoi AI
        .ai_in_ear      (ai_in_ear),
        .ai_in_mar      (ai_in_mar),
        .ai_start       (ai_start),
        .ai_done        (ai_done),
        .ai_result      (ai_result),

        // Ket noi Buzzer
        .buzzer_we      (buzzer_we),
        .buzzer_wdata   (buzzer_wdata),
        .buzzer_rdata   (buzzer_state)
    );

    // ------------------------------------------------------------------------
    // 5. Khối Tăng Tốc AI (ai_accelerator)
    // ------------------------------------------------------------------------
    ai_accelerator u_ai (
        .clk    (clk),
        .rst_n  (rst_n),
        .start  (ai_start),
        .in_ear (ai_in_ear),
        .in_mar (ai_in_mar),
        .done   (ai_done),
        .result (ai_result)
    );

    // ------------------------------------------------------------------------
    // 6. Ngoại vi UART RX (Bộ nhận từ PC)
    // ------------------------------------------------------------------------
    uart_rx #(
        .CLKS_PER_BIT(CLKS_PER_BIT)
    ) u_uart_rx (
        .clk      (clk),
        .rst_n    (rst_n),
        .rx_pin   (uart_rx_pin),
        .rx_ack   (uart_rx_ack),
        .rx_ready (uart_rx_ready),
        .rx_data  (uart_rx_data)
    );

    // ------------------------------------------------------------------------
    // 7. Ngoại vi UART TX (Bộ truyền về PC)
    // ------------------------------------------------------------------------
    uart_tx #(
        .CLKS_PER_BIT(CLKS_PER_BIT)
    ) u_uart_tx (
        .clk      (clk),
        .rst_n    (rst_n),
        .tx_start (uart_tx_start),
        .tx_data  (uart_tx_data),
        .tx_pin   (uart_tx_pin),
        .tx_busy  (uart_tx_busy)
    );

    // ------------------------------------------------------------------------
    // 8. Điều khiển GPIO Buzzer
    // ------------------------------------------------------------------------
    gpio_controller u_gpio (
        .clk        (clk),
        .rst_n      (rst_n),
        .write_en   (buzzer_we),
        .write_data (buzzer_wdata),
        .buzzer_out (buzzer_state)
    );

endmodule
