// ============================================================================
// Module: alu
// Description:
//   Khoi Arithmetic Logic Unit (ALU) 32-bit cho CPU MIPS.
//   Ho tro:
//     - Phep toan so hoc: ADD, SUB, SLT (Set on Less Than - co dau)
//     - Phep toan logic: AND, OR, PASS_B (phuc vu LUI)
//     - Xuat co zero (zero flag) phuc vu lenh re nhanh BEQ / BNE.
// ============================================================================

`timescale 1ns/1ps

module alu (
    input  wire [31:0] a,
    input  wire [31:0] b,
    input  wire [3:0]  alu_ctrl,
    output reg  [31:0] result,
    output wire        zero
);

    wire signed [31:0] signed_a = a;
    wire signed [31:0] signed_b = b;

    always @(*) begin
        case (alu_ctrl)
            4'b0000: result = a & b;                                // AND / ANDI
            4'b0001: result = a | b;                                // OR / ORI
            4'b0010: result = a + b;                                // ADD / ADDI / LW / SW
            4'b0110: result = a - b;                                // SUB / BEQ / BNE
            4'b0111: result = (signed_a < signed_b) ? 32'd1 : 32'd0;// SLT (signed)
            4'b1111: result = b;                                    // PASS B (LUI: imm << 16)
            default: result = 32'd0;
        endcase
    end

    // Co zero bat khi ket qua phep tinh bang 0
    assign zero = (result == 32'd0);

endmodule
