// ============================================================================
// Module: imem
// Description:
//   Instruction Memory (ROM) chua ma may MIPS Assembly.
//   Nap ma chuong trinh qua $readmemh("firmware.hex", rom).
//   Kich thuoc: 1024 word 32-bit (4 KB).
//   Giai ma dia chi byte sang word address (addr[11:2]).
// ============================================================================

`timescale 1ns/1ps

module imem #(
    parameter MEM_SIZE = 1024,
    parameter HEX_FILE = "firmware.hex"
)(
    input  wire [31:0] addr,
    output wire [31:0] instr
);

    reg [31:0] rom [0:MEM_SIZE-1];
    integer i;

    initial begin
        // Khoi tao NOP (sll $0, $0, 0 = 0x00000000)
        for (i = 0; i < MEM_SIZE; i = i + 1) begin
            rom[i] = 32'h00000000;
        end
        $readmemh(HEX_FILE, rom);
    end

    // Dia chi byte sang word index
    wire [9:0] word_idx = addr[11:2];

    assign instr = (addr < (MEM_SIZE * 4)) ? rom[word_idx] : 32'h00000000;

endmodule
