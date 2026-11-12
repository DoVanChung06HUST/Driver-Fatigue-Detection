// ============================================================================
// Module: alu_control
// Description:
//   Giai ma tin hieu dieu khien ALU (alu_ctrl) tu ALUOp va truong funct.
// ============================================================================

`timescale 1ns/1ps

module alu_control (
    input  wire [2:0] alu_op,
    input  wire [5:0] funct,
    output reg  [3:0] alu_ctrl
);

    always @(*) begin
        case (alu_op)
            3'b000: alu_ctrl = 4'b0010; // ADD (LW, SW, ADDI)
            3'b001: alu_ctrl = 4'b0110; // SUB (BEQ, BNE)
            3'b010: begin               // R-Type: dua vao funct[5:0]
                case (funct)
                    6'b100000: alu_ctrl = 4'b0010; // ADD
                    6'b100010: alu_ctrl = 4'b0110; // SUB
                    6'b100100: alu_ctrl = 4'b0000; // AND
                    6'b100101: alu_ctrl = 4'b0001; // OR
                    6'b101010: alu_ctrl = 4'b0111; // SLT
                    default:   alu_ctrl = 4'b0010; // Mac dinh ADD
                endcase
            end
            3'b011: alu_ctrl = 4'b0001; // OR (ORI)
            3'b100: alu_ctrl = 4'b0000; // AND (ANDI)
            3'b101: alu_ctrl = 4'b1111; // PASS B (LUI)
            default: alu_ctrl = 4'b0010;
        endcase
    end

endmodule
