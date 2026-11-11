// ============================================================================
// Testbench: tb_peripherals
// Description:
//   Kiem thu toan dien Nhom Khoi Ngoai Vi (peripherals_top):
//     - Test 1: Trang thai sau Reset
//     - Test 2: UART RX nhan 1 byte (0xA5) + co rx_ready tu xoa sau khi doc
//     - Test 3: UART RX nhan 2 byte lien tiep back-to-back (0x1B, 0x5F)
//     - Test 4: Loc xung nhieu ngan, bat loi Frame Error (Stop=0) & Overrun
//     - Test 5: UART TX truyen 0xFF, 0x00, 0x5A chuan 115200 bps (50 MHz)
//     - Test 6: GPIO dieu khien coi Buzzer & 3 den LED trang thai
//     - Test 7: Full-duplex dong thoi TX + RX + GPIO khong xung dot
// ============================================================================

`timescale 1ns/1ps

module tb_peripherals;

    localparam integer CLK_FREQ     = 50_000_000;
    localparam integer BAUD_RATE    = 115_200;
    localparam integer CLKS_PER_BIT = CLK_FREQ / BAUD_RATE; // 434

    // Dia chi thanh ghi MMIO trong peripherals_top
    localparam [3:0] REG_UART_RX_DATA = 4'h0;
    localparam [3:0] REG_UART_STATUS  = 4'h4;
    localparam [3:0] REG_UART_TX_DATA = 4'h8;
    localparam [3:0] REG_GPIO_BUZZER  = 4'hC;

    reg         clk;
    reg         rst_n;
    reg  [3:0]  addr;
    reg         write_en;
    reg         read_en;
    reg  [31:0] write_data;
    wire [31:0] read_data;

    reg         uart_rx_pin;
    wire        uart_tx_pin;
    wire        buzzer_out;
    wire [2:0]  leds_out;

    integer pass_count;
    integer fail_count;
    reg [31:0] rd_val;
    reg [7:0]  tx_captured;
    reg        tx_stop_ok;

    peripherals_top #(
        .CLK_FREQ  (CLK_FREQ),
        .BAUD_RATE (BAUD_RATE)
    ) dut (
        .clk         (clk),
        .rst_n       (rst_n),
        .addr        (addr),
        .write_en    (write_en),
        .read_en     (read_en),
        .write_data  (write_data),
        .read_data   (read_data),
        .uart_rx_pin (uart_rx_pin),
        .uart_tx_pin (uart_tx_pin),
        .buzzer_out  (buzzer_out),
        .leds_out    (leds_out)
    );

    // Clock 50 MHz (chu ky 20 ns)
    initial clk = 1'b0;
    always #10 clk = ~clk;

    // ------------------------------------------------------------------------
    // Tasks giao tiep MMIO (gia lap CPU MIPS SW / LW)
    // ------------------------------------------------------------------------
    task mmio_write;
        input [3:0]  t_addr;
        input [31:0] t_data;
        begin
            @(negedge clk);
            addr       = t_addr;
            write_data = t_data;
            write_en   = 1'b1;
            read_en    = 1'b0;
            @(posedge clk);
            #1;
            write_en   = 1'b0;
            addr       = 4'd0;
            write_data = 32'd0;
        end
    endtask

    task mmio_read;
        input  [3:0]  t_addr;
        output [31:0] t_data;
        begin
            @(negedge clk);
            addr     = t_addr;
            read_en  = 1'b1;
            write_en = 1'b0;
            #1;
            t_data   = read_data;
            @(posedge clk);
            #1;
            read_en  = 1'b0;
            addr     = 4'd0;
        end
    endtask

    task check_eq32;
        input [399:0] label;
        input [31:0]  got;
        input [31:0]  expected;
        begin
            if (got === expected) begin
                pass_count = pass_count + 1;
                $display("  [PASS] %0s | got=0x%08h", label, got);
            end else begin
                fail_count = fail_count + 1;
                $display("  [FAIL] %0s | got=0x%08h, expected=0x%08h", label, got, expected);
            end
        end
    endtask

    // ------------------------------------------------------------------------
    // Task gia lap PC gui 1 byte UART 8N1 (Start=0, 8 data LSB-first, Stop)
    // ------------------------------------------------------------------------
    task pc_send_uart_byte;
        input [7:0] data_byte;
        input       stop_bit;
        integer i;
        begin
            // Bit Start (0)
            uart_rx_pin = 1'b0;
            repeat (CLKS_PER_BIT) @(posedge clk);

            // 8 bit du lieu (LSB truoc)
            for (i = 0; i < 8; i = i + 1) begin
                uart_rx_pin = data_byte[i];
                repeat (CLKS_PER_BIT) @(posedge clk);
            end

            // Bit Stop
            uart_rx_pin = stop_bit;
            repeat (CLKS_PER_BIT) @(posedge clk);

            // Tra ve trang thai Idle (1)
            uart_rx_pin = 1'b1;
        end
    endtask

    // ------------------------------------------------------------------------
    // Task gia lap PC thu va giai ma 1 byte tu chan uart_tx_pin
    // ------------------------------------------------------------------------
    task pc_receive_uart_byte;
        output [7:0] rx_byte;
        output       stop_valid;
        integer i;
        integer timeout_cnt;
        begin
            rx_byte     = 8'd0;
            stop_valid  = 1'b0;
            timeout_cnt = 0;

            // Cho canh xuong cua bit Start (uart_tx_pin == 0)
            while ((uart_tx_pin == 1'b1) && (timeout_cnt < (CLKS_PER_BIT * 5))) begin
                @(posedge clk);
                timeout_cnt = timeout_cnt + 1;
            end

            if (uart_tx_pin !== 1'b0) begin
                $display("  [FAIL] Timeout cho Start bit tren uart_tx_pin!");
                fail_count = fail_count + 1;
            end else begin
                // Nhay toi giua bit Start
                repeat (CLKS_PER_BIT / 2) @(posedge clk);
                // Lay mau 8 bit du lieu tai diem giua moi bit
                for (i = 0; i < 8; i = i + 1) begin
                    repeat (CLKS_PER_BIT) @(posedge clk);
                    rx_byte[i] = uart_tx_pin;
                end
                // Lay mau bit Stop
                repeat (CLKS_PER_BIT) @(posedge clk);
                stop_valid = (uart_tx_pin === 1'b1);
                // Cho het phan con lai cua bit Stop
                repeat (CLKS_PER_BIT / 2) @(posedge clk);
            end
        end
    endtask

    // ------------------------------------------------------------------------
    // Kich ban kiem thu chinh
    // ------------------------------------------------------------------------
    initial begin
        $dumpfile("sim/tb_peripherals.vcd");
        $dumpvars(0, tb_peripherals);

        pass_count  = 0;
        fail_count  = 0;
        rst_n       = 1'b0;
        addr        = 4'd0;
        write_en    = 1'b0;
        read_en     = 1'b0;
        write_data  = 32'd0;
        uart_rx_pin = 1'b1; // Idle = 1

        repeat (5) @(posedge clk);
        #1 rst_n = 1'b1;
        @(posedge clk);

        $display("============================================================");
        $display("TEST 1: KIEM TRA TRANG THAI SAU RESET");
        $display("============================================================");
        check_eq32("TX pin Idle = 1", {31'd0, uart_tx_pin}, 32'd1);
        check_eq32("Buzzer off = 0",  {31'd0, buzzer_out},  32'd0);
        check_eq32("LEDs off = 0",    {29'd0, leds_out},    32'd0);
        mmio_read(REG_UART_STATUS, rd_val);
        check_eq32("UART_STATUS = 0", rd_val,               32'd0);

        $display("\n============================================================");
        $display("TEST 2: UART RX NHAN 0xA5 & TU XOA CO rx_ready SAU KHI DOC");
        $display("============================================================");
        pc_send_uart_byte(8'hA5, 1'b1);
        repeat (5) @(posedge clk);

        mmio_read(REG_UART_STATUS, rd_val);
        check_eq32("rx_ready == 1 truoc khi doc", {31'd0, rd_val[0]}, 32'd1);

        mmio_read(REG_UART_RX_DATA, rd_val);
        check_eq32("Doc duoc byte 0xA5", rd_val, 32'h0000_00A5);

        // Ngay sau khi doc UART_RX_DATA, rx_ready PHAI tu ve 0
        mmio_read(REG_UART_STATUS, rd_val);
        check_eq32("rx_ready == 0 sau khi doc xong", {31'd0, rd_val[0]}, 32'd0);

        $display("\n============================================================");
        $display("TEST 3: UART RX NHAN 2 BYTE LIEN TIEP BACK-TO-BACK");
        $display("============================================================");
        fork
            begin
                // PC gui 2 byte sat nhau khong nghi
                pc_send_uart_byte(8'h1B, 1'b1);
                pc_send_uart_byte(8'h5F, 1'b1);
            end
            begin
                // CPU MIPS tham do polling va doc lan luot tung byte
                mmio_read(REG_UART_STATUS, rd_val);
                while (rd_val[0] == 1'b0) mmio_read(REG_UART_STATUS, rd_val);
                mmio_read(REG_UART_RX_DATA, rd_val);
                check_eq32("Byte 1 (0x1B)", rd_val, 32'h0000_001B);

                mmio_read(REG_UART_STATUS, rd_val);
                while (rd_val[0] == 1'b0) mmio_read(REG_UART_STATUS, rd_val);
                mmio_read(REG_UART_RX_DATA, rd_val);
                check_eq32("Byte 2 (0x5F)", rd_val, 32'h0000_005F);
            end
        join
        mmio_read(REG_UART_STATUS, rd_val);
        check_eq32("rx_ready == 0 sau 2 byte", {31'd0, rd_val[0]}, 32'd0);

        $display("\n============================================================");
        $display("TEST 4: CHONG NHIEU NGAN, FRAME ERROR & OVERRUN");
        $display("============================================================");
        // 4A. Xung nhieu muc 0 dai 60 clock (< nua bit)
        uart_rx_pin = 1'b0;
        repeat (60) @(posedge clk);
        uart_rx_pin = 1'b1;
        repeat (CLKS_PER_BIT) @(posedge clk);
        mmio_read(REG_UART_STATUS, rd_val);
        check_eq32("Bo qua xung nhieu ngan (rx_ready=0)", rd_val, 32'd0);

        // 4B. Loi Stop bit = 0 (Frame Error)
        pc_send_uart_byte(8'h77, 1'b0);
        repeat (5) @(posedge clk);
        mmio_read(REG_UART_STATUS, rd_val);
        check_eq32("Bat co rx_frame_err (bit 2 = 1)", {31'd0, rd_val[2]}, 32'd1);
        check_eq32("Frame loi khong bat rx_ready",    {31'd0, rd_val[0]}, 32'd0);
        mmio_read(REG_UART_RX_DATA, rd_val); // Xoa co loi

        // 4C. Overrun: PC gui 2 byte nhung MIPS khong doc byte 1
        pc_send_uart_byte(8'h11, 1'b1);
        pc_send_uart_byte(8'h22, 1'b1);
        repeat (5) @(posedge clk);
        mmio_read(REG_UART_STATUS, rd_val);
        check_eq32("Bat co rx_overrun (bit 3 = 1)", {31'd0, rd_val[3]}, 32'd1);
        mmio_read(REG_UART_RX_DATA, rd_val);
        check_eq32("Giu byte moi nhat (0x22)", rd_val, 32'h0000_0022);
        mmio_read(REG_UART_STATUS, rd_val);
        check_eq32("Co xoa sach sau khi doc", rd_val, 32'd0);

        $display("\n============================================================");
        $display("TEST 5: UART TX TRUYEN 0xFF, 0x00, 0x5A VE PC");
        $display("============================================================");
        fork
            begin
                mmio_write(REG_UART_TX_DATA, 32'h0000_00FF);
                @(posedge clk);
                mmio_read(REG_UART_STATUS, rd_val);
                check_eq32("tx_busy == 1 khi dang gui 0xFF", {31'd0, rd_val[1]}, 32'd1);
            end
            begin
                pc_receive_uart_byte(tx_captured, tx_stop_ok);
            end
        join
        check_eq32("TX giai ma dung 0xFF", {24'd0, tx_captured}, 32'h0000_00FF);
        check_eq32("TX Stop bit hop le",    {31'd0, tx_stop_ok},  32'd1);
        repeat (5) @(posedge clk);
        mmio_read(REG_UART_STATUS, rd_val);
        check_eq32("tx_busy == 0 sau khi gui xong", {31'd0, rd_val[1]}, 32'd0);

        // Truyen 0x00 (Ma an toan)
        fork
            mmio_write(REG_UART_TX_DATA, 32'h0000_0000);
            pc_receive_uart_byte(tx_captured, tx_stop_ok);
        join
        check_eq32("TX giai ma dung 0x00", {24'd0, tx_captured}, 32'h0000_0000);
        repeat (5) @(posedge clk);

        // Truyen 0x5A (kiem tra thu tu bit LSB -> MSB)
        fork
            mmio_write(REG_UART_TX_DATA, 32'h0000_005A);
            pc_receive_uart_byte(tx_captured, tx_stop_ok);
        join
        check_eq32("TX giai ma dung 0x5A", {24'd0, tx_captured}, 32'h0000_005A);

        $display("\n============================================================");
        $display("TEST 6: GPIO DIEU KHIEN COI BUZZER & LED CANH BAO");
        $display("============================================================");
        mmio_write(REG_GPIO_BUZZER, 32'h0000_0003); // Buzzer=1, LED Do=1
        #1;
        check_eq32("GPIO Buzzer ON",     {31'd0, buzzer_out}, 32'd1);
        check_eq32("GPIO LED Red ON",    {29'd0, leds_out},   32'b001);
        mmio_read(REG_GPIO_BUZZER, rd_val);
        check_eq32("GPIO Readback 0x03", rd_val,              32'h0000_0003);

        mmio_write(REG_GPIO_BUZZER, 32'h0000_0004); // Buzzer=0, LED Xanh=1
        #1;
        check_eq32("GPIO Buzzer OFF",    {31'd0, buzzer_out}, 32'd0);
        check_eq32("GPIO LED Green ON",  {29'd0, leds_out},   32'b010);

        mmio_write(REG_GPIO_BUZZER, 32'h0000_0000);
        #1;
        check_eq32("GPIO All OFF",       {28'd0, leds_out, buzzer_out}, 32'd0);

        $display("\n============================================================");
        $display("TEST 7: FULL-DUPLEX DONG THOI RX + TX + GPIO");
        $display("============================================================");
        fork
            begin
                // CPU bat dau gui 0xFF ra PC, dong thoi bat coi Buzzer
                mmio_write(REG_UART_TX_DATA, 32'h0000_00FF);
                mmio_write(REG_GPIO_BUZZER,  32'h0000_0001);
            end
            begin
                // PC dong thoi gui 0xC3 xuong FPGA
                pc_send_uart_byte(8'hC3, 1'b1);
            end
            begin
                // PC dong thoi thu byte tu FPGA gui ve
                pc_receive_uart_byte(tx_captured, tx_stop_ok);
            end
        join
        repeat (5) @(posedge clk);
        mmio_read(REG_UART_RX_DATA, rd_val);
        check_eq32("Full-duplex RX 0xC3",   rd_val,                 32'h0000_00C3);
        check_eq32("Full-duplex TX 0xFF",   {24'd0, tx_captured},   32'h0000_00FF);
        check_eq32("Full-duplex Buzzer=1",  {31'd0, buzzer_out},    32'd1);

        $display("\n============================================================");
        $display("TONG KET KIEM THU PERIPHERALS: PASS = %0d | FAIL = %0d", pass_count, fail_count);
        $display("============================================================");

        if (fail_count > 0) begin
            $display("KET QUA: CO LOI XAY RA!");
            $finish_and_return(1);
        end else begin
            $display("KET QUA: TAT CA CAC TEST DEU DAT 100%%!");
        end
        $finish;
    end

endmodule
