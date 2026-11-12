// ============================================================================
// Module: pc
// Description:
//   Program Counter (PC) 32-bit cho CPU MIPS Single-Cycle.
//   Luu dia chi lenh hien tai, cap nhat o canh len posedge clk.
//   Ho tro: Tang PC+4, nhay Branch (BEQ/BNE), hoac nhay Jump (J).
// ============================================================================

`timescale 1ns/1ps

module pc (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [31:0] pc_next,
    output reg  [31:0] pc_out
);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            pc_out <= 32'h00000000;
        end else begin
            pc_out <= pc_next;
        end
    end

endmodule
