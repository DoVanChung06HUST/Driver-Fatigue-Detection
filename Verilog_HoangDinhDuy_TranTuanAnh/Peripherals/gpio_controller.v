// ============================================================================
// Module: gpio_controller
// Description:
//   Thanh ghi chot (Flip-Flop) dieu khien ngoai vi vat ly (coi Buzzer + LED):
//     - bit[0] -> buzzer_out      (1: bat coi bao dong, 0: tat coi)
//     - bit[1] -> leds_out[0]     (LED do canh bao WARNING)
//     - bit[2] -> leds_out[1]     (LED xanh trang thai an toan NORMAL)
//     - bit[3] -> leds_out[2]     (LED vang mat khuon mat UNKNOWN)
//   CPU MIPS chi can ghi 1 (0x01) vao thanh ghi nay la buzzer_out xuat muc cao.
// ============================================================================

`timescale 1ns/1ps

module gpio_controller (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        write_en,
    input  wire [31:0] write_data,
    output reg  [31:0] gpio_reg,
    output wire        buzzer_out,
    output wire [2:0]  leds_out
);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            gpio_reg <= 32'd0;
        end else if (write_en) begin
            gpio_reg <= write_data;
        end
    end

    assign buzzer_out = gpio_reg[0];
    assign leds_out   = gpio_reg[3:1];

endmodule
