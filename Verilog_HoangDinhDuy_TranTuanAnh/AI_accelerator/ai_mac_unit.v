// ============================================================================
// Module: ai_mac_unit
// Description:
//   Bo tinh toan MAC (Multiply-Accumulate) 2 chieu dang so nguyen co dau
//   phuc vu mo hinh Logistic Regression tren phan cung FPGA:
//     logit_z = (W1 * ear_int) + (W2 * mar_int) + bias
//
//   Dau vao ear_int, mar_int tuan thu DATA_PROTOCOL.md (x1000 fixed-point,
//   signed 32-bit). Ket qua xuat ra signed 64-bit qua pipeline 2 chu ky
//   clock de tranh tran so va toi uu tan so hoat dong FPGA.
// ============================================================================

`timescale 1ns/1ps

module ai_mac_unit (
    input  wire               clk,
    input  wire               rst_n,
    input  wire               en,         // Xung kich hoat 1 chu ky
    input  wire signed [31:0] ear_int,    // EAR x1000
    input  wire signed [31:0] mar_int,    // MAR x1000
    input  wire signed [31:0] w1,         // Trong so W1 x1000
    input  wire signed [31:0] w2,         // Trong so W2 x1000
    input  wire signed [31:0] bias,       // He so Bias x1,000,000
    output reg  signed [63:0] logit_z,    // Gia tri Logit x1,000,000
    output reg                valid_out   // Bao hieu ket qua da san sang
);

    // Mo rong dau tuong minh len 64-bit truoc khi nhan de dam bao tinh chinh xac
    wire signed [63:0] ear_ext  = {{32{ear_int[31]}}, ear_int};
    wire signed [63:0] mar_ext  = {{32{mar_int[31]}}, mar_int};
    wire signed [63:0] w1_ext   = {{32{w1[31]}},      w1};
    wire signed [63:0] w2_ext   = {{32{w2[31]}},      w2};
    wire signed [63:0] bias_ext = {{32{bias[31]}},    bias};

    reg signed [63:0] prod1_reg;
    reg signed [63:0] prod2_reg;
    reg signed [63:0] bias_reg;
    reg               stage1_valid;

    // Tang 1: Nhan song song (W1 * EAR) va (W2 * MAR)
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            prod1_reg    <= 64'sd0;
            prod2_reg    <= 64'sd0;
            bias_reg     <= 64'sd0;
            stage1_valid <= 1'b0;
        end else begin
            stage1_valid <= en;
            if (en) begin
                prod1_reg <= ear_ext * w1_ext;
                prod2_reg <= mar_ext * w2_ext;
                bias_reg  <= bias_ext;
            end
        end
    end

    // Tang 2: Cong don tich luy tao thanh Logit Z
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            logit_z   <= 64'sd0;
            valid_out <= 1'b0;
        end else begin
            valid_out <= stage1_valid;
            if (stage1_valid) begin
                logit_z <= prod1_reg + prod2_reg + bias_reg;
            end
        end
    end

endmodule
