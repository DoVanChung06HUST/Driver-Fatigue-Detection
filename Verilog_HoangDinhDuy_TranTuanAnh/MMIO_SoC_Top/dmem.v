// ============================================================================
// Module: dmem
// Description:
//   Data Memory (RAM noi bo) danh cho CPU MIPS luu bien tam.
//   Dung luong: 1024 word 32-bit (4 KB) tai dai dia chi thap:
//     0x0000_0000 - 0x0000_0FFF.
//   - Ghi dong bo (Synchronous write) tai posedge clk khi write_en = 1.
//   - Doc bat dong bo (Combinational read) dua theo word index addr[11:2].
// ============================================================================

`timescale 1ns/1ps

module dmem #(
    parameter MEM_SIZE = 1024
)(
    input  wire        clk,
    input  wire        write_en,
    input  wire [31:0] addr,
    input  wire [31:0] write_data,
    output wire [31:0] read_data
);

    reg [31:0] ram [0:MEM_SIZE-1];
    integer i;

    initial begin
        for (i = 0; i < MEM_SIZE; i = i + 1) begin
            ram[i] = 32'd0;
        end
    end

    wire [9:0] word_idx = addr[11:2];

    // Ghi dong bo tai posedge clk
    always @(posedge clk) begin
        if (write_en && (addr < (MEM_SIZE * 4))) begin
            ram[word_idx] <= write_data;
        end
    end

    // Doc combinational
    assign read_data = (addr < (MEM_SIZE * 4)) ? ram[word_idx] : 32'd0;

endmodule
