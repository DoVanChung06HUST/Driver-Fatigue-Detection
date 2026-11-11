// ============================================================================
// Module: uart_rx
// Description:
//   Bo nhan UART 8N1 (1 Start bit = 0, 8 Data bits LSB-first, 1 Stop bit = 1)
//   toc do mac dinh 115200 bps tai xung nhip 50 MHz (~434 chu ky/bit).
//
//   Co che dong bo & chong nhieu:
//     - Bo dong bo 2 tang Flip-Flop tren chan uart_rx_pin.
//     - Lay mau tai giua bit Start (CLKS_PER_BIT / 2) de loc xung nhieu ngan.
//     - Khi nhan xong byte hop le: luu vao rx_data va bat rx_ready = 1.
//     - Khi CPU MIPS doc thanh ghi UART_RX_DATA (rx_read_ack = 1), co rx_ready
//       se tu dong xoa ve 0 o canh len clock de tranh CPU doc lap lai so cu.
// ============================================================================

`timescale 1ns/1ps

module uart_rx #(
    parameter integer CLK_FREQ  = 50_000_000,
    parameter integer BAUD_RATE = 115_200
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire       uart_rx_pin,   // Chan vat ly RX tu PC (Idle = 1)
    input  wire       rx_read_ack,   // Xung/tin hieu bao CPU vua doc rx_data
    output reg  [7:0] rx_data,       // Byte du lieu nhan duoc
    output reg        rx_ready,      // Co bao co byte moi (1: san sang, 0: rong)
    output reg        rx_frame_err,  // Co loi Stop bit khong bang 1
    output reg        rx_overrun,    // Co tran du lieu (byte moi den truoc khi doc)
    output reg        rx_done_pulse  // Xung 1 chu ky bao vua nhan xong 1 byte
);

    localparam integer CLKS_PER_BIT = CLK_FREQ / BAUD_RATE;
    localparam integer HALF_BIT_CNT = (CLKS_PER_BIT / 2) - 1;
    localparam integer FULL_BIT_CNT = CLKS_PER_BIT - 1;

    localparam [1:0] ST_IDLE  = 2'd0;
    localparam [1:0] ST_START = 2'd1;
    localparam [1:0] ST_DATA  = 2'd2;
    localparam [1:0] ST_STOP  = 2'd3;

    // Bo dong bo 2 tang tranh metastable cho tin hieu bat dong bo uart_rx_pin
    reg rx_sync_ff1;
    reg rx_sync_ff2;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_sync_ff1 <= 1'b1;
            rx_sync_ff2 <= 1'b1;
        end else begin
            rx_sync_ff1 <= uart_rx_pin;
            rx_sync_ff2 <= rx_sync_ff1;
        end
    end
    wire rx_in = rx_sync_ff2;

    reg [1:0]  state;
    reg [15:0] clk_cnt;
    reg [2:0]  bit_idx;
    reg [7:0]  shift_reg;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state         <= ST_IDLE;
            clk_cnt       <= 16'd0;
            bit_idx       <= 3'd0;
            shift_reg     <= 8'd0;
            rx_data       <= 8'd0;
            rx_ready      <= 1'b0;
            rx_frame_err  <= 1'b0;
            rx_overrun    <= 1'b0;
            rx_done_pulse <= 1'b0;
        end else begin
            rx_done_pulse <= 1'b0;

            // Xoa co rx_ready va cac co trang thai khi CPU doc xong UART_RX_DATA
            if (rx_read_ack) begin
                rx_ready     <= 1'b0;
                rx_frame_err <= 1'b0;
                rx_overrun   <= 1'b0;
            end

            case (state)
                ST_IDLE: begin
                    clk_cnt <= 16'd0;
                    bit_idx <= 3'd0;
                    if (rx_in == 1'b0) begin
                        state <= ST_START;
                    end
                end

                ST_START: begin
                    // Doi toi diem giua bit Start de lay mau chinh xac
                    if (clk_cnt == HALF_BIT_CNT[15:0]) begin
                        clk_cnt <= 16'd0;
                        if (rx_in == 1'b0) begin
                            bit_idx <= 3'd0;
                            state   <= ST_DATA;
                        end else begin
                            // Nhieu gia, khong phai bit Start that
                            state   <= ST_IDLE;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end

                ST_DATA: begin
                    if (clk_cnt == FULL_BIT_CNT[15:0]) begin
                        clk_cnt            <= 16'd0;
                        shift_reg[bit_idx] <= rx_in; // Nhan LSB truoc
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
                    if (clk_cnt == FULL_BIT_CNT[15:0]) begin
                        clk_cnt <= 16'd0;
                        state   <= ST_IDLE;
                        if (rx_in == 1'b1) begin
                            // Bit Stop hop le => chot du lieu va bat co rx_ready
                            if (rx_ready && !rx_read_ack) begin
                                rx_overrun <= 1'b1;
                            end
                            rx_data       <= shift_reg;
                            rx_ready      <= 1'b1;
                            rx_frame_err  <= 1'b0;
                            rx_done_pulse <= 1'b1;
                        end else begin
                            rx_frame_err  <= 1'b1;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 16'd1;
                    end
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule
