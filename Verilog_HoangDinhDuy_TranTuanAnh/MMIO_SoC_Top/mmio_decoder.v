// ============================================================================
// Module: mmio_decoder
// Description:
//   Mach dieu phoi Bus MMIO (Memory-Mapped I/O Decoder & Read Multiplexer)
//   theo dung dac ta trong tai lieu:
//
//   Ban do dia chi MMIO:
//     0x0000_0000 - 0x0000_0FFF : Vung RAM noi bo (dmem 4KB)
//     0xFFFF_0000 (RO) : uart_rx_ready (bit[0]=1 khi co byte moi tu PC)
//     0xFFFF_0004 (RO) : uart_rx_data (Doc 8-bit data; tu dong xoa rx_ready)
//     0xFFFF_0008 (RW) : Ghi -> uart_tx_data (gui byte ve PC)
//                        Doc -> uart_tx_busy (bit[0]=1 khi dang ban truyen)
//     0xFFFF_0010 (WO) : in_ear cua khoi AI (signed 32-bit fixed-point)
//     0xFFFF_0014 (WO) : in_mar cua khoi AI (signed 32-bit fixed-point)
//     0xFFFF_0018 (WO) : Bat xung start cho khoi AI (bit[0]=1)
//     0xFFFF_001C (RO) : ai_done (bit[0]=1 khi AI tinh xong)
//     0xFFFF_0020 (RO) : ai_result (bit[0]: 1 = Ngu gat/Warning, 0 = Tinh tao)
//     0xFFFF_0030 (RW) : GPIO Buzzer (bit[0]: 1 = Bat coi, 0 = Tat coi)
// ============================================================================

`timescale 1ns/1ps

module mmio_decoder (
    input  wire        clk,
    input  wire        rst_n,

    // Giao dien Bus CPU MIPS
    input  wire [31:0] mem_addr,
    input  wire [31:0] mem_write_data,
    input  wire        mem_write_en,
    input  wire        mem_read_en,
    output reg  [31:0] mem_read_data,

    // Giao dien dmem
    output wire        dmem_we,
    output wire [31:0] dmem_addr,
    output wire [31:0] dmem_wdata,
    input  wire [31:0] dmem_rdata,

    // Giao dien UART RX
    input  wire        uart_rx_ready,
    input  wire [7:0]  uart_rx_data,
    output reg         uart_rx_ack,

    // Giao dien UART TX
    input  wire        uart_tx_busy,
    output reg         uart_tx_start,
    output reg  [7:0]  uart_tx_data,

    // Giao dien Khoi Tang Toc AI (ai_accelerator)
    output reg  signed [31:0] ai_in_ear,
    output reg  signed [31:0] ai_in_mar,
    output reg                ai_start,
    input  wire               ai_done,
    input  wire        [31:0] ai_result,

    // Giao dien GPIO Buzzer
    output reg         buzzer_we,
    output reg         buzzer_wdata,
    input  wire        buzzer_rdata
);

    // Kiem tra vung dia chi RAM (< 4KB)
    wire is_ram = (mem_addr < 32'h0000_1000);

    assign dmem_we    = mem_write_en && is_ram;
    assign dmem_addr  = mem_addr;
    assign dmem_wdata = mem_write_data;

    // ------------------------------------------------------------------------
    // 1. Mach dieu phoi GHI (Write Decoder)
    // ------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            uart_tx_start <= 1'b0;
            uart_tx_data  <= 8'h00;
            ai_in_ear     <= 32'sd0;
            ai_in_mar     <= 32'sd0;
            ai_start      <= 1'b0;
            buzzer_we     <= 1'b0;
            buzzer_wdata  <= 1'b0;
        end else begin
            // Cac tin hieu xung tu dong reset ve 0 sau 1 chu ky
            uart_tx_start <= 1'b0;
            ai_start      <= 1'b0;
            buzzer_we     <= 1'b0;

            if (mem_write_en) begin
                case (mem_addr)
                    32'hFFFF_0008: begin // Kich hoat UART TX gui byte
                        uart_tx_data  <= mem_write_data[7:0];
                        uart_tx_start <= 1'b1;
                    end
                    32'hFFFF_0010: begin // Chot in_ear vao khoi AI
                        ai_in_ear     <= mem_write_data;
                    end
                    32'hFFFF_0014: begin // Chot in_mar vao khoi AI
                        ai_in_mar     <= mem_write_data;
                    end
                    32'hFFFF_0018: begin // Bat xung start cho khoi AI
                        ai_start      <= mem_write_data[0];
                    end
                    32'hFFFF_0030: begin // Chot bit [0] ra buzzer
                        buzzer_we     <= 1'b1;
                        buzzer_wdata  <= mem_write_data[0];
                    end
                    default: ;
                endcase
            end
        end
    end

    // ------------------------------------------------------------------------
    // 2. Mach dieu phoi DOC (Read Multiplexer)
    // ------------------------------------------------------------------------
    always @(*) begin
        if (is_ram) begin
            mem_read_data = dmem_rdata;
        end else begin
            case (mem_addr)
                32'hFFFF_0000: mem_read_data = {31'd0, uart_rx_ready};
                32'hFFFF_0004: mem_read_data = {24'd0, uart_rx_data};
                32'hFFFF_0008: mem_read_data = {31'd0, uart_tx_busy};
                32'hFFFF_001C: mem_read_data = {31'd0, ai_done};
                32'hFFFF_0020: mem_read_data = ai_result;
                32'hFFFF_0030: mem_read_data = {31'd0, buzzer_rdata};
                default:       mem_read_data = 32'd0;
            endcase
        end
    end

    // Tu dong xoa co uart_rx_ready ngay khi CPU doc dia chi 0xFFFF_0004
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            uart_rx_ack <= 1'b0;
        end else begin
            if (mem_read_en && (mem_addr == 32'hFFFF_0004)) begin
                uart_rx_ack <= 1'b1;
            end else begin
                uart_rx_ack <= 1'b0;
            end
        end
    end

endmodule
