// ============================================================================
// Module: uart_tx
// Description:
//   Bo truyen UART 8N1 (1 Start bit = 0, 8 Data bits LSB-first, 1 Stop bit = 1)
//   toc do mac dinh 115200 bps tai xung nhip 50 MHz (~434 chu ky/bit).
//   Khi CPU MIPS ghi du lieu (0xFF canh bao / 0x00 an toan) va kich hoat
//   tx_start, FSM lan luot day cac bit ra chan vat ly uart_tx_pin.
// ============================================================================

`timescale 1ns/1ps

module uart_tx #(
    parameter integer CLK_FREQ  = 50_000_000,
    parameter integer BAUD_RATE = 115_200
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire       tx_start,      // Xung kich hoat truyen 1 byte
    input  wire [7:0] tx_data,       // Byte can truyen ve PC
    output reg        uart_tx_pin,   // Chan vat ly TX ra PC (Idle = 1)
    output reg        tx_busy,       // 1 khi dang truyen, 0 khi ranh
    output reg        tx_done_pulse  // Xung 1 chu ky khi truyen xong bit Stop
);

    localparam integer CLKS_PER_BIT = CLK_FREQ / BAUD_RATE;
    localparam integer FULL_BIT_CNT = CLKS_PER_BIT - 1;

    localparam [1:0] ST_IDLE  = 2'd0;
    localparam [1:0] ST_START = 2'd1;
    localparam [1:0] ST_DATA  = 2'd2;
    localparam [1:0] ST_STOP  = 2'd3;

    reg [1:0]  state;
    reg [15:0] clk_cnt;
    reg [2:0]  bit_idx;
    reg [7:0]  tx_shift;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state         <= ST_IDLE;
            clk_cnt       <= 16'd0;
            bit_idx       <= 3'd0;
            tx_shift      <= 8'd0;
            uart_tx_pin   <= 1'b1; // Trang thai nghi cua UART luon la muc 1
            tx_busy       <= 1'b0;
            tx_done_pulse <= 1'b0;
        end else begin
            tx_done_pulse <= 1'b0;

            case (state)
                ST_IDLE: begin
                    uart_tx_pin <= 1'b1;
                    clk_cnt     <= 16'd0;
                    bit_idx     <= 3'd0;
                    if (tx_start) begin
                        tx_shift <= tx_data;
                        tx_busy  <= 1'b1;
                        state    <= ST_START;
                    end else begin
                        tx_busy  <= 1'b0;
                    end
                end

                ST_START: begin
                    uart_tx_pin <= 1'b0; // Bit Start muc 0
                    if (clk_cnt == FULL_BIT_CNT[15:0]) begin
                        clk_cnt <= 16'd0;
                        bit_idx <= 3'd0;
                        state   <= ST_DATA;
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end

                ST_DATA: begin
                    uart_tx_pin <= tx_shift[bit_idx]; // Truyen LSB truoc
                    if (clk_cnt == FULL_BIT_CNT[15:0]) begin
                        clk_cnt <= 16'd0;
                        if (bit_idx == 3'd7) begin
                            state <= ST_STOP;
                        end else begin
                            bit_idx <= bit_idx + 3'd1;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end

                ST_STOP: begin
                    uart_tx_pin <= 1'b1; // Bit Stop muc 1
                    if (clk_cnt == FULL_BIT_CNT[15:0]) begin
                        clk_cnt       <= 16'd0;
                        tx_busy       <= 1'b0;
                        tx_done_pulse <= 1'b1;
                        state         <= ST_IDLE;
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end

                default: begin
                    uart_tx_pin <= 1'b1;
                    tx_busy     <= 1'b0;
                    state       <= ST_IDLE;
                end
            endcase
        end
    end

endmodule
