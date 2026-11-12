// ============================================================================
// Module: mips_core
// Description:
//   Loi CPU MIPS 32-bit Single-Cycle theo chuan kien truc KTMT.
//   Tich hop: PC, Register File, Control Unit, ALU Control, ALU, va
//   mach mo rong hang so (Sign / Zero / LUI Extension).
//
//   Giao dien ket noi bo nho ngoai / Bus MMIO:
//     - pc_out         : Dia chi lenh can fetch tu imem
//     - instr          : Ma lenh 32-bit tra ve tu imem
//     - mem_addr       : Dia chi bo nho du lieu / MMIO can truy xuat
//     - mem_write_data : Du lieu can ghi ra bo nho / thanh ghi ngoai vi
//     - mem_write_en   : Tin hieu cho phep ghi bo nho (SW)
//     - mem_read_en    : Tin hieu cho phep doc bo nho (LW)
//     - mem_read_data  : Du lieu doc tu dmem hoac thanh ghi MMIO tra ve CPU
// ============================================================================

`timescale 1ns/1ps

module mips_core (
    input  wire        clk,
    input  wire        rst_n,

    // Giao dien bo nho lenh (imem)
    output wire [31:0] pc_out,
    input  wire [31:0] instr,

    // Giao dien Bus du lieu / MMIO
    output wire [31:0] mem_addr,
    output wire [31:0] mem_write_data,
    output wire        mem_write_en,
    output wire        mem_read_en,
    input  wire [31:0] mem_read_data
);

    // ------------------------------------------------------------------------
    // Day tin hieu noi bo
    // ------------------------------------------------------------------------
    wire [31:0] pc_current;
    wire [31:0] pc_next;
    wire [31:0] pc_plus_4;
    wire [31:0] branch_target;
    wire [31:0] jump_target;
    wire [31:0] pc_branch;
    wire        branch_taken;

    // Tin hieu dieu khien
    wire        reg_dst;
    wire        alu_src;
    wire        mem_to_reg;
    wire        reg_write;
    wire        mem_read;
    wire        mem_write;
    wire        branch;
    wire        branch_bne;
    wire        jump;
    wire [2:0]  alu_op;
    wire [1:0]  imm_ext_type;
    wire [3:0]  alu_ctrl;

    // Tin hieu tap thanh ghi & ALU
    wire [4:0]  write_reg;
    wire [31:0] reg_write_data;
    wire [31:0] reg_read_data1;
    wire [31:0] reg_read_data2;
    reg  [31:0] ext_imm;
    wire [31:0] alu_operand_b;
    wire [31:0] alu_result;
    wire        alu_zero;

    // ------------------------------------------------------------------------
    // 1. Khoi Program Counter (PC) & Mach tinh dia chi tiep theo
    // ------------------------------------------------------------------------
    assign pc_plus_4     = pc_current + 32'd4;
    assign branch_target = pc_plus_4 + (ext_imm << 2);
    assign jump_target   = {pc_plus_4[31:28], instr[25:0], 2'b00};

    assign branch_taken  = (branch && alu_zero) || (branch_bne && !alu_zero);
    assign pc_branch     = branch_taken ? branch_target : pc_plus_4;
    assign pc_next       = jump ? jump_target : pc_branch;

    pc u_pc (
        .clk     (clk),
        .rst_n   (rst_n),
        .pc_next (pc_next),
        .pc_out  (pc_current)
    );

    assign pc_out = pc_current;

    // ------------------------------------------------------------------------
    // 2. Khoi Giai ma lenh & Dieu khien (Control Unit)
    // ------------------------------------------------------------------------
    control_unit u_control (
        .opcode       (instr[31:26]),
        .reg_dst      (reg_dst),
        .alu_src      (alu_src),
        .mem_to_reg   (mem_to_reg),
        .reg_write    (reg_write),
        .mem_read     (mem_read),
        .mem_write    (mem_write),
        .branch       (branch),
        .branch_bne   (branch_bne),
        .jump         (jump),
        .alu_op       (alu_op),
        .imm_ext_type (imm_ext_type)
    );

    // ------------------------------------------------------------------------
    // 3. Khoi Mo rong hang so (Immediate Extension: Sign / Zero / LUI)
    // ------------------------------------------------------------------------
    always @(*) begin
        case (imm_ext_type)
            2'b00:   ext_imm = {{16{instr[15]}}, instr[15:0]}; // Sign-extend (ADDI, LW, SW, BEQ, BNE)
            2'b01:   ext_imm = {16'h0000, instr[15:0]};        // Zero-extend (ANDI, ORI)
            2'b10:   ext_imm = {instr[15:0], 16'h0000};        // LUI (imm << 16)
            default: ext_imm = {{16{instr[15]}}, instr[15:0]};
        endcase
    end

    // ------------------------------------------------------------------------
    // 4. Tap thanh ghi (Register File)
    // ------------------------------------------------------------------------
    assign write_reg      = reg_dst ? instr[15:11] : instr[20:16];
    assign reg_write_data = mem_to_reg ? mem_read_data : alu_result;

    reg_file u_reg_file (
        .clk        (clk),
        .rst_n      (rst_n),
        .reg_write  (reg_write),
        .read_reg1  (instr[25:21]), // rs
        .read_reg2  (instr[20:16]), // rt
        .write_reg  (write_reg),
        .write_data (reg_write_data),
        .read_data1 (reg_read_data1),
        .read_data2 (reg_read_data2)
    );

    // ------------------------------------------------------------------------
    // 5. Khoi ALU & ALU Control
    // ------------------------------------------------------------------------
    alu_control u_alu_control (
        .alu_op   (alu_op),
        .funct    (instr[5:0]),
        .alu_ctrl (alu_ctrl)
    );

    assign alu_operand_b = alu_src ? ext_imm : reg_read_data2;

    alu u_alu (
        .a        (reg_read_data1),
        .b        (alu_operand_b),
        .alu_ctrl (alu_ctrl),
        .result   (alu_result),
        .zero     (alu_zero)
    );

    // ------------------------------------------------------------------------
    // 6. Giao dien Bus du lieu xuat ra ngoai (Ket noi dmem va MMIO)
    // ------------------------------------------------------------------------
    assign mem_addr       = alu_result;
    assign mem_write_data = reg_read_data2;
    assign mem_write_en   = mem_write;
    assign mem_read_en    = mem_read;

endmodule
