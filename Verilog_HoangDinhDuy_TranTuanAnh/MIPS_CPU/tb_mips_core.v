// ============================================================================
// Testbench: tb_mips_core
// Description:
//   Kiem thu doc lap loi CPU MIPS 32-bit Single-Cycle:
//     - Phep toan R-Type: ADD, SUB, AND, OR, SLT
//     - Phep toan I-Type: ADDI, ANDI, ORI, LUI, LW, SW, BEQ, BNE
//     - Lenh nhay: J
// ============================================================================

`timescale 1ns/1ps

module tb_mips_core;

    reg         clk;
    reg         rst_n;
    wire [31:0] pc_out;
    reg  [31:0] instr;
    wire [31:0] mem_addr;
    wire [31:0] mem_write_data;
    wire        mem_write_en;
    wire        mem_read_en;
    reg  [31:0] mem_read_data;

    integer pass_count = 0;
    integer fail_count = 0;

    mips_core dut (
        .clk            (clk),
        .rst_n          (rst_n),
        .pc_out         (pc_out),
        .instr          (instr),
        .mem_addr       (mem_addr),
        .mem_write_data (mem_write_data),
        .mem_write_en   (mem_write_en),
        .mem_read_en    (mem_read_en),
        .mem_read_data  (mem_read_data)
    );

    initial clk = 1'b0;
    always #10 clk = ~clk;

    task check;
        input [255:0] name;
        input cond;
        begin
            if (cond) begin
                $display("[PASS] %0s", name);
                pass_count = pass_count + 1;
            end else begin
                $display("[FAIL] %0s", name);
                fail_count = fail_count + 1;
            end
        end
    endtask

    initial begin
        rst_n = 1'b0;
        instr = 32'd0;
        mem_read_data = 32'd0;

        #100;
        @(negedge clk);
        rst_n = 1'b1;

        $display("============================================================================");
        $display("  KIEM THU DOC LAP LOI CPU MIPS 32-BIT (ISA VERIFICATION)");
        $display("============================================================================");

        // 1. ADDI $t1, $0, 100 => $t1 (reg 9) = 100
        @(negedge clk);
        instr = 32'h20090064; // addi $t1, $0, 100
        @(posedge clk);
        #1;
        check("ADDI: $t1 = 100", (dut.u_reg_file.registers[9] == 32'd100));

        // 2. ADDI $t2, $0, 40 => $t2 (reg 10) = 40
        @(negedge clk);
        instr = 32'h200a0028; // addi $t2, $0, 40
        @(posedge clk);
        #1;
        check("ADDI: $t2 = 40", (dut.u_reg_file.registers[10] == 32'd40));

        // 3. ADD $t3, $t1, $t2 => $t3 (reg 11) = 140
        @(negedge clk);
        instr = 32'h012a5820; // add $t3, $t1, $t2
        @(posedge clk);
        #1;
        check("ADD: $t3 = 100 + 40 = 140", (dut.u_reg_file.registers[11] == 32'd140));

        // 4. SUB $t4, $t1, $t2 => $t4 (reg 12) = 60
        @(negedge clk);
        instr = 32'h012a6022; // sub $t4, $t1, $t2
        @(posedge clk);
        #1;
        check("SUB: $t4 = 100 - 40 = 60", (dut.u_reg_file.registers[12] == 32'd60));

        // 5. AND $t5, $t1, $t2 => 100 & 40 = 32
        @(negedge clk);
        instr = 32'h012a6824; // and $t5, $t1, $t2
        @(posedge clk);
        #1;
        check("AND: $t5 = 100 & 40 = 32", (dut.u_reg_file.registers[13] == (100 & 40)));

        // 6. OR $t6, $t1, $t2 => 100 | 40 = 108
        @(negedge clk);
        instr = 32'h012a7025; // or $t6, $t1, $t2
        @(posedge clk);
        #1;
        check("OR: $t6 = 100 | 40 = 108", (dut.u_reg_file.registers[14] == (100 | 40)));

        // 7. SLT $t7, $t2, $t1 => 40 < 100 => 1
        @(negedge clk);
        instr = 32'h0149782a; // slt $t7, $t2, $t1
        @(posedge clk);
        #1;
        check("SLT: $t7 = (40 < 100) = 1", (dut.u_reg_file.registers[15] == 32'd1));

        // 8. LUI $s0, 0xFFFF => $s0 (reg 16) = 0xFFFF0000
        @(negedge clk);
        instr = 32'h3c10ffff; // lui $s0, 0xffff
        @(posedge clk);
        #1;
        check("LUI: $s0 = 0xFFFF0000", (dut.u_reg_file.registers[16] == 32'hFFFF0000));

        // 9. SW $t1, 16($s0) => Bus mem_addr = 0xFFFF0010, mem_write_data = 100, mem_write_en = 1
        @(negedge clk);
        instr = 32'hae090010; // sw $t1, 16($s0)
        #1;
        check("SW Bus signals: addr=0xFFFF0010, data=100, we=1",
              (mem_addr == 32'hFFFF0010) && (mem_write_data == 32'd100) && (mem_write_en == 1'b1));

        // 10. LW $s1, 16($s0)
        @(negedge clk);
        instr = 32'h8e110010; // lw $s1, 16($s0)
        mem_read_data = 32'hCAFE1234;
        @(posedge clk);
        #1;
        check("LW: $s1 nap gia tri mem_read_data 0xCAFE1234", (dut.u_reg_file.registers[17] == 32'hCAFE1234));

        // 11. ANDI $t8, $t1, 0x000F => 100 & 15 = 4 ($t8 = reg 24)
        @(negedge clk);
        instr = 32'h3138000f; // andi $t8, $t1, 0x000f
        @(posedge clk);
        #1;
        check("ANDI: $t8 = 100 & 0xF = 4", (dut.u_reg_file.registers[24] == 32'd4));

        // 12. ORI $t9, $t2, 0x0003 => 40 | 3 = 43 ($t9 = reg 25)
        @(negedge clk);
        instr = 32'h35590003; // ori $t9, $t2, 0x0003
        @(posedge clk);
        #1;
        check("ORI: $t9 = 40 | 3 = 43", (dut.u_reg_file.registers[25] == 32'd43));

        // 13. BEQ $t1, $t1, +2 (nhay +12 byte tu pc_out)
        @(negedge clk);
        instr = 32'h11290002; // beq $t1, $t1, 2
        #1;
        check("BEQ (taken): pc_next = pc_out + 12", (dut.pc_next == (pc_out + 32'd12)));

        // 14. BNE $t1, $t2, +3 (100 != 40 => nhay +16 byte tu pc_out)
        @(negedge clk);
        instr = 32'h152a0003; // bne $t1, $t2, 3
        #1;
        check("BNE (taken): pc_next = pc_out + 16", (dut.pc_next == (pc_out + 32'd16)));

        // 15. J 0x00000100 (word index 0x40)
        @(negedge clk);
        instr = 32'h08000040; // j 0x40
        #1;
        check("J: pc_next = 0x00000100", (dut.pc_next == 32'h00000100));

        $display("============================================================================");
        $display("  KET QUA MIPS CORE: %0d PASSED, %0d FAILED", pass_count, fail_count);
        $display("============================================================================");

        $finish;
    end

endmodule
