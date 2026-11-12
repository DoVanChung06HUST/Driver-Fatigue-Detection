// ============================================================================
// Module: control_unit
// Description:
//   Khoi dieu khien chinh (Main Control Unit) cua CPU MIPS Single-Cycle.
//   Giai ma 6-bit opcode (instr[31:26]) de xuat cac tin hieu dieu khien:
//     - reg_dst      : 1 = Ghi vao rd (R-type), 0 = Ghi vao rt (I-type)
//     - alu_src      : 1 = Toan hang 2 tu immediate, 0 = tu thanh ghi read_data2
//     - mem_to_reg   : 1 = Lay du lieu tu bo nho (LW), 0 = tu ALU result
//     - reg_write    : 1 = Cho phep ghi vao tap thanh ghi
//     - mem_read     : 1 = Cho phep doc bo nho (LW)
//     - mem_write    : 1 = Cho phep ghi vao bo nho (SW)
//     - branch       : 1 = Lenh re nhanh khi bang nhau (BEQ)
//     - branch_bne   : 1 = Lenh re nhanh khi khac nhau (BNE)
//     - jump         : 1 = Lenh nhay khong dieu kien (J)
//     - alu_op       : Ma thao tac cho alu_control
//     - imm_ext_type : 00 = Sign-extend, 01 = Zero-extend (ANDI/ORI), 10 = LUI
// ============================================================================

`timescale 1ns/1ps

module control_unit (
    input  wire [5:0] opcode,
    output reg        reg_dst,
    output reg        alu_src,
    output reg        mem_to_reg,
    output reg        reg_write,
    output reg        mem_read,
    output reg        mem_write,
    output reg        branch,
    output reg        branch_bne,
    output reg        jump,
    output reg  [2:0] alu_op,
    output reg  [1:0] imm_ext_type
);

    always @(*) begin
        // Gia tri mac dinh (NOP / lenh khong xac dinh)
        reg_dst      = 1'b0;
        alu_src      = 1'b0;
        mem_to_reg   = 1'b0;
        reg_write    = 1'b0;
        mem_read     = 1'b0;
        mem_write    = 1'b0;
        branch       = 1'b0;
        branch_bne   = 1'b0;
        jump         = 1'b0;
        alu_op       = 3'b000;
        imm_ext_type = 2'b00;

        case (opcode)
            // ----------------------------------------------------------------
            // R-type: ADD, SUB, AND, OR, SLT (opcode = 0x00)
            // ----------------------------------------------------------------
            6'b000000: begin
                reg_dst    = 1'b1;     // Ghi vao rd
                alu_src    = 1'b0;     // Toan hang 2 la read_data2
                mem_to_reg = 1'b0;     // Ket qua tu ALU
                reg_write  = 1'b1;     // Ghi thanh ghi
                alu_op     = 3'b010;   // Xem xet funct
            end

            // ----------------------------------------------------------------
            // ADDI: Add Immediate (opcode = 0x08)
            // ----------------------------------------------------------------
            6'b001000: begin
                reg_dst      = 1'b0;   // Ghi vao rt
                alu_src      = 1'b1;   // Toan hang 2 la immediate
                mem_to_reg   = 1'b0;
                reg_write    = 1'b1;
                alu_op       = 3'b000; // ADD
                imm_ext_type = 2'b00;  // Sign-extend
            end

            // ----------------------------------------------------------------
            // ANDI: AND Immediate (opcode = 0x0C)
            // ----------------------------------------------------------------
            6'b001100: begin
                reg_dst      = 1'b0;
                alu_src      = 1'b1;
                mem_to_reg   = 1'b0;
                reg_write    = 1'b1;
                alu_op       = 3'b100; // AND
                imm_ext_type = 2'b01;  // Zero-extend
            end

            // ----------------------------------------------------------------
            // ORI: OR Immediate (opcode = 0x0D)
            // ----------------------------------------------------------------
            6'b001101: begin
                reg_dst      = 1'b0;
                alu_src      = 1'b1;
                mem_to_reg   = 1'b0;
                reg_write    = 1'b1;
                alu_op       = 3'b011; // OR
                imm_ext_type = 2'b01;  // Zero-extend
            end

            // ----------------------------------------------------------------
            // LUI: Load Upper Immediate (opcode = 0x0F)
            // ----------------------------------------------------------------
            6'b001111: begin
                reg_dst      = 1'b0;
                alu_src      = 1'b1;
                mem_to_reg   = 1'b0;
                reg_write    = 1'b1;
                alu_op       = 3'b101; // PASS B
                imm_ext_type = 2'b10;  // {imm, 16'h0000}
            end

            // ----------------------------------------------------------------
            // LW: Load Word (opcode = 0x23)
            // ----------------------------------------------------------------
            6'b100011: begin
                reg_dst      = 1'b0;
                alu_src      = 1'b1;
                mem_to_reg   = 1'b1;   // Ket qua tu bo nho
                reg_write    = 1'b1;
                mem_read     = 1'b1;
                alu_op       = 3'b000; // ADD de tinh address = base + offset
                imm_ext_type = 2'b00;  // Sign-extend
            end

            // ----------------------------------------------------------------
            // SW: Store Word (opcode = 0x2B)
            // ----------------------------------------------------------------
            6'b101011: begin
                alu_src      = 1'b1;
                mem_write    = 1'b1;
                alu_op       = 3'b000; // ADD de tinh address = base + offset
                imm_ext_type = 2'b00;  // Sign-extend
            end

            // ----------------------------------------------------------------
            // BEQ: Branch on Equal (opcode = 0x04)
            // ----------------------------------------------------------------
            6'b000100: begin
                branch       = 1'b1;
                alu_op       = 3'b001; // SUB
                imm_ext_type = 2'b00;  // Sign-extend
            end

            // ----------------------------------------------------------------
            // BNE: Branch on Not Equal (opcode = 0x05)
            // ----------------------------------------------------------------
            6'b000101: begin
                branch_bne   = 1'b1;
                alu_op       = 3'b001; // SUB
                imm_ext_type = 2'b00;  // Sign-extend
            end

            // ----------------------------------------------------------------
            // J: Jump (opcode = 0x02)
            // ----------------------------------------------------------------
            6'b000010: begin
                jump = 1'b1;
            end

            default: ;
        endcase
    end

endmodule
