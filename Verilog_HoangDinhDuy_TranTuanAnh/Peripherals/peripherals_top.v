// ============================================================================
// Module: peripherals_top
// Description:
//   Top-level cua Nhom Khoi Ngoai Vi (UART RX/TX + GPIO) tich hop giao dien
//   thanh ghi MMIO san sang noi vao Bus cua CPU MIPS 32-bit.
//
//   Ban do thanh ghi noi bo (offset theo addr[3:0]):
//     0x0 (RO) UART_RX_DATA : [7:0]=rx_data. Doc thanh ghi nay tu dong xoa
//                             co rx_ready ve 0 de khong doc trung du lieu cu.
//     0x4 (RO) UART_STATUS  : [0]=rx_ready, [1]=tx_busy,
//                             [2]=rx_frame_err, [3]=rx_overrun
//     0x8 (WO) UART_TX_DATA : Ghi [7:0] vao day de truyen byte ve PC (vd: 0xFF/0x00)
//     0xC (RW) GPIO_BUZZER  : [0]=buzzer_out, [3:1]=leds_out (Do/Xanh/Vang)
// ============================================================================

`timescale 1ns/1ps

module peripherals_top #(
    parameter integer CLK_FREQ  = 50_000_000,
    parameter integer BAUD_RATE = 115_200
)(
    input  wire        clk,
    input  wire        rst_n,

    // Giao dien Bus MMIO ket noi CPU MIPS
    input  wire [3:0]  addr,        // Offset byte trong khoi Ngoai vi (0x0, 0x4, 0x8, 0xC)
    input  wire        write_en,
    input  wire        read_en,
    input  wire [31:0] write_data,
    output reg  [31:0] read_data,

    // Chan vat ly ra ngoai bo mach FPGA / Testbench
    input  wire        uart_rx_pin,
    output wire        uart_tx_pin,
    output wire        buzzer_out,
    output wire [2:0]  leds_out
);

    wire [7:0] rx_data;
    wire       rx_ready;
    wire       rx_frame_err;
    wire       rx_overrun;
    wire       rx_done_pulse;

    wire       tx_busy;
    wire       tx_done_pulse;
    wire [31:0] gpio_reg;
    reg  [7:0]  last_tx_data;

    // Giai ma tin hieu doc/ghi tung thanh ghi MMIO
    wire rx_read_ack   = read_en  && (addr == 4'h0);
    wire tx_write_hit  = write_en && (addr == 4'h8) && !tx_busy;
    wire gpio_write_hit = write_en && (addr == 4'hC);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            last_tx_data <= 8'd0;
        end else if (tx_write_hit) begin
            last_tx_data <= write_data[7:0];
        end
    end

    // Khoi 1: Bo nhan UART tu PC
    uart_rx #(
        .CLK_FREQ  (CLK_FREQ),
        .BAUD_RATE (BAUD_RATE)
    ) u_uart_rx (
        .clk           (clk),
        .rst_n         (rst_n),
        .uart_rx_pin   (uart_rx_pin),
        .rx_read_ack   (rx_read_ack),
        .rx_data       (rx_data),
        .rx_ready      (rx_ready),
        .rx_frame_err  (rx_frame_err),
        .rx_overrun    (rx_overrun),
        .rx_done_pulse (rx_done_pulse)
    );

    // Khoi 2: Bo truyen UART ve PC
    uart_tx #(
        .CLK_FREQ  (CLK_FREQ),
        .BAUD_RATE (BAUD_RATE)
    ) u_uart_tx (
        .clk           (clk),
        .rst_n         (rst_n),
        .tx_start      (tx_write_hit),
        .tx_data       (write_data[7:0]),
        .uart_tx_pin   (uart_tx_pin),
        .tx_busy       (tx_busy),
        .tx_done_pulse (tx_done_pulse)
    );

    // Khoi 3: Bo dieu khien GPIO (Coi Buzzer + LED canh bao)
    gpio_controller u_gpio (
        .clk        (clk),
        .rst_n      (rst_n),
        .write_en   (gpio_write_hit),
        .write_data (write_data),
        .gpio_reg   (gpio_reg),
        .buzzer_out (buzzer_out),
        .leds_out   (leds_out)
    );

    // Logic doc thanh ghi MMIO (combinational cho Single-Cycle MIPS LW)
    always @(*) begin
        if (!read_en) begin
            read_data = 32'd0;
        end else begin
            case (addr)
                4'h0: read_data = {24'd0, rx_data};
                4'h4: read_data = {28'd0, rx_overrun, rx_frame_err, tx_busy, rx_ready};
                4'h8: read_data = {24'd0, last_tx_data};
                4'hC: read_data = gpio_reg;
                default: read_data = 32'd0;
            endcase
        end
    end

endmodule
