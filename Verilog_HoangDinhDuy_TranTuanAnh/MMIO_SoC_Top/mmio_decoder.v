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
    output wire        uart_rx_ack,

    // Giao dien UART TX
    input  wire        uart_tx_busy,
    output wire        uart_tx_start,
    output wire [7:0]  uart_tx_data,

    // Giao dien Khoi Tang Toc AI (ai_accelerator_top)
    output reg  [5:0]  ai_addr,
    output reg         ai_we,
    output reg  [31:0] ai_wdata,
    input  wire        ai_done,
    input  wire [1:0]  ai_active_status,

    // Giao dien GPIO Buzzer & LED
    output wire        buzzer_we,
    output wire [31:0] buzzer_wdata,
    input  wire [31:0] buzzer_rdata
);

    // Kiem tra vung dia chi RAM (< 4KB)
    wire is_ram = (mem_addr < 32'h0000_1000);

    assign dmem_we    = mem_write_en && is_ram;
    assign dmem_addr  = mem_addr;
    assign dmem_wdata = mem_write_data;

    // ------------------------------------------------------------------------
    // 1. Mach dieu phoi GHI cho UART TX, GPIO va UART RX ACK
    // ------------------------------------------------------------------------
    assign uart_tx_start = mem_write_en && (mem_addr == 32'hFFFF_0008) && !uart_tx_busy;
    assign uart_tx_data  = mem_write_data[7:0];
    assign uart_rx_ack   = mem_read_en  && (mem_addr == 32'hFFFF_0004);

    assign buzzer_we     = mem_write_en && (mem_addr == 32'hFFFF_0030);
    assign buzzer_wdata  = mem_write_data;

    // ------------------------------------------------------------------------
    // 2. Mach chuyen doi MMIO cho Khoi Tang Toc AI (ai_accelerator_top)
    //    Giu nguyen ban do dia chi 0xFFFF_0010..0xFFFF_0020 cua firmware.asm
    //    va tu dong bat face_detected = 1 sau reset neu firmware khong ghi 0xFFFF_0024.
    // ------------------------------------------------------------------------
    wire is_ai_ear  = (mem_addr == 32'hFFFF_0010);
    wire is_ai_mar  = (mem_addr == 32'hFFFF_0014);
    wire is_ai_ctrl = (mem_addr == 32'hFFFF_0018);
    wire is_ai_meta = (mem_addr == 32'hFFFF_0024);
    wire is_ai_hit  = mem_write_en && (is_ai_ear || is_ai_mar || is_ai_ctrl || is_ai_meta);

    reg ai_face_init;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            ai_face_init <= 1'b0;
        end else if (!ai_face_init && !is_ai_hit) begin
            ai_face_init <= 1'b1;
        end else if (mem_write_en && is_ai_meta) begin
            ai_face_init <= 1'b1;
        end
    end

    always @(*) begin
        if (is_ai_hit) begin
            ai_we    = 1'b1;
            ai_wdata = mem_write_data;
            if (is_ai_ear) begin
                ai_addr = 6'h00; // REG_EAR_IN
            end else if (is_ai_mar) begin
                ai_addr = 6'h04; // REG_MAR_IN
            end else if (is_ai_meta) begin
                ai_addr = 6'h08; // REG_META_IN (bit[0] = face_detected)
            end else begin
                ai_addr = 6'h10; // REG_CTRL (bit[0] = start)
            end
        end else if (!ai_face_init) begin
            ai_we    = 1'b1;
            ai_addr  = 6'h08;    // REG_META_IN
            ai_wdata = 32'd1;    // face_detected = 1
        end else begin
            ai_we    = 1'b0;
            ai_addr  = 6'h00;
            ai_wdata = 32'd0;
        end
    end

    // ------------------------------------------------------------------------
    // 3. Mach dieu phoi DOC (Read Multiplexer)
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
                32'hFFFF_0020: mem_read_data = {30'd0, ai_active_status};
                32'hFFFF_0030: mem_read_data = buzzer_rdata;
                default:       mem_read_data = 32'd0;
            endcase
        end
    end

endmodule
