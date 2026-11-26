// ============================================================================
// Testbench: tb_soc_top
// Description:
//   Kiem thu toan dien He thong SoC Driver Fatigue Detection (Top-Level):
//     - Chay firmware MIPS (firmware.hex) tren CPU Single-Cycle
//     - Ghi tham so in_ear, in_mar qua MMIO (0xFFFF0010, 0xFFFF0014)
//     - Phat xung ai_start qua MMIO 0xFFFF0018
//     - Polling co ai_done tai MMIO 0xFFFF001C
//     - Doc ket qua ai_result tai MMIO 0xFFFF0020
//     - Kiem tra dieu khien coi Buzzer (0xFFFF0030) bat khi phat hien ngu gat
//     - Kiem tra truyen byte canh bao 0xFF qua UART TX (0xFFFF0008)
// ============================================================================

`timescale 1ns/1ps

module tb_soc_top;

    // Tin hieu he thong (Xung clock 50 MHz => Chu ky 20 ns)
    reg  clk;
    reg  reset;
    reg  uart_rx_pin;
    wire uart_tx_pin;
    wire buzzer_out;

    integer pass_count = 0;
    integer fail_count = 0;

    reg [7:0] uart_tx_captured;
    reg       uart_tx_received;
    reg       uart_tx_stop_ok;
    integer   bit_i;

    // Khoi tao SoC Top-Level
    // De mo phong nhanh UART, su dung CLKS_PER_BIT = 16 trong testbench
    soc_top #(
        .CLKS_PER_BIT(16),
        .HEX_FILE("firmware.hex")
    ) dut (
        .clk         (clk),
        .reset       (reset),
        .uart_rx_pin (uart_rx_pin),
        .uart_tx_pin (uart_tx_pin),
        .buzzer_out  (buzzer_out)
    );

    // Tao xung clock 50 MHz (20 ns chu ky)
    initial clk = 1'b0;
    always #10 clk = ~clk;

    // Nhiem vu kiem tra assert
    task check;
        input [511:0] test_name;
        input condition;
        begin
            if (condition) begin
                $display("[PASS] %0s", test_name);
                pass_count = pass_count + 1;
            end else begin
                $display("[FAIL] %0s", test_name);
                fail_count = fail_count + 1;
            end
        end
    endtask

    initial begin
        $dumpfile("sim/tb_soc_top.vcd");
        $dumpvars(0, tb_soc_top);

        $display("============================================================================");
        $display("  KIEM THU HE THONG SOC MIPS 32-BIT + AI ACCELERATOR + MMIO PERIPHERALS");
        $display("============================================================================");

        // Khoi tao tin hieu
        reset       = 1'b1;
        uart_rx_pin = 1'b1;

        // Giu reset trong 5 chu ky clock (100 ns)
        #100;
        @(negedge clk);
        reset = 1'b0;
        $display("[INFO] Da giai phong Reset. CPU MIPS bat dau thuc thi tu dia chi 0x00000000...");

        // Cho CPU thuc thi xong Test Case 1 (PC toi 0x002C ngay sau sw buzzer=0)
        repeat (200) begin
            if (dut.u_cpu.pc_out < 32'h0000_002C) @(posedge clk);
        end
        #1;

        // Kiem tra ket qua sau Test Case 1: Buzzer van bang 0 (Tinh tao)
        check("Test Case 1 (Awake: EAR=277, MAR=27) -> Buzzer van bang 0", (buzzer_out == 1'b0));

        // Cho tiep CPU thuc thi Test Case 2 (Tai xe ngu gat: EAR=39, MAR=27)
        // Cho them 2000 ns
        #2000;

        // Kiem tra Buzzer phai bat len 1
        check("Test Case 2 (Drowsy: EAR=39, MAR=27)  -> Buzzer bat len 1", (buzzer_out == 1'b1));

        // Cho UART TX truyen xong byte canh bao 0xFF
        #4000;

        // Kiem tra ket qua tap thanh ghi MIPS ben trong CPU
        check("Thanh ghi $s1 nhan ket qua AI = 0 (Tinh tao)", (dut.u_cpu.u_reg_file.registers[17] == 32'd0));
        check("Thanh ghi $s2 nhan ket qua AI = 1 (Ngu gat)",  (dut.u_cpu.u_reg_file.registers[18] == 32'd1));
        check("UART TX gui dung byte canh bao 0xFF", (uart_tx_received && uart_tx_stop_ok && (uart_tx_captured == 8'hFF)));

        $display("============================================================================");
        $display("  KET QUA KIEM THU SOC: %0d PASSED, %0d FAILED", pass_count, fail_count);
        $display("============================================================================");

        if (fail_count == 0) begin
            $display("[SUCCESS] TOAN BO CAC PHEP THU CHAY DUNG 100%%!");
        end else begin
            $display("[ERROR] CO TEST CASE THAT BAI!");
        end

        $finish;
    end

    // Giam sat va giai ma khung UART TX (8N1, CLKS_PER_BIT = 16)
    initial begin
        uart_tx_captured = 8'h00;
        uart_tx_received = 1'b0;
        uart_tx_stop_ok  = 1'b0;
        @(negedge reset);
        @(negedge uart_tx_pin);
        repeat (8) @(posedge clk);
        if (uart_tx_pin == 1'b0) begin
            for (bit_i = 0; bit_i < 8; bit_i = bit_i + 1) begin
                repeat (16) @(posedge clk);
                uart_tx_captured[bit_i] = uart_tx_pin;
            end
            repeat (16) @(posedge clk);
            uart_tx_stop_ok  = (uart_tx_pin == 1'b1);
            uart_tx_received = 1'b1;
        end
    end

endmodule
