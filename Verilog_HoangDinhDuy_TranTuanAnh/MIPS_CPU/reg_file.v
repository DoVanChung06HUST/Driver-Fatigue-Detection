// ============================================================================
// Module: reg_file
// Description:
//   Tap thanh ghi (Register File) gom 32 thanh ghi 32-bit ($0..$31).
//   - Thanh ghi $0 luon co gia tri cung bang 0 (hardwired to 0).
//   - 2 cong doc bat dong bo (combinational read): read_data1, read_data2.
//   - 1 cong ghi dong bo canh len clock: write_data tai posedge clk.
// ============================================================================

`timescale 1ns/1ps

module reg_file (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        reg_write,
    input  wire [4:0]  read_reg1,
    input  wire [4:0]  read_reg2,
    input  wire [4:0]  write_reg,
    input  wire [31:0] write_data,
    output wire [31:0] read_data1,
    output wire [31:0] read_data2
);

    reg [31:0] registers [0:31];
    integer i;

    // Doc bat dong bo (combinational): neu dia chi la $0 thi luon tra ve 0
    assign read_data1 = (read_reg1 == 5'd0) ? 32'd0 : registers[read_reg1];
    assign read_data2 = (read_reg2 == 5'd0) ? 32'd0 : registers[read_reg2];

    // Ghi dong bo theo posedge clk (khong ghi vao thanh ghi $0)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 0; i < 32; i = i + 1) begin
                registers[i] <= 32'd0;
            end
        end else if (reg_write && (write_reg != 5'd0)) begin
            registers[write_reg] <= write_data;
        end
    end

endmodule
