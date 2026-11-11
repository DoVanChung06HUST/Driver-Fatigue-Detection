// ============================================================================
// Testbench: tb_ai_accelerator
// Description:
//   Kiem thu toan dien Nhom Khoi Tang Toc AI (ai_accelerator_top) su dung
//   trong so Logistic Regression da huan luyen trong file ai_weights.hex:
//     - Test 1: Kiem tra nap dung trong so tu ai_weights.hex sau Reset
//     - Test 2: 5 test vectors tu AI_DoVanChung/test_vectors.csv (Frame mode)
//     - Test 3: Cac truong hop bien theo DATA_PROTOCOL.md (-1, 0, talking, yawn)
//     - Test 4: Bo loc thoi gian (Temporal filter >= 800ms, ngat mat, gap > 300ms)
//     - Test 5: Ghi de trong so dong qua MMIO, kiem tra 64-bit, va Reset ve ROM
// ============================================================================

`timescale 1ns/1ps

module tb_ai_accelerator;

    // Tin hieu he thong (50 MHz => chu ky 20 ns)
    reg         clk;
    reg         rst_n;
    reg  [5:0]  addr;
    reg         write_en;
    reg         read_en;
    reg  [31:0] write_data;
    wire [31:0] read_data;

    wire        done_out;
    wire        busy_out;
    wire [1:0]  active_status_out;
    wire        warning_out;

    // Trang thai ma hoa
    localparam [1:0] STATUS_NORMAL  = 2'd0;
    localparam [1:0] STATUS_WARNING = 2'd1;
    localparam [1:0] STATUS_UNKNOWN = 2'd2;

    // Dia chi thanh ghi MMIO trong ai_accelerator_top
    localparam [5:0] REG_EAR_IN      = 6'h00;
    localparam [5:0] REG_MAR_IN      = 6'h04;
    localparam [5:0] REG_META_IN     = 6'h08;
    localparam [5:0] REG_TIMESTAMP   = 6'h0C;
    localparam [5:0] REG_CTRL        = 6'h10;
    localparam [5:0] REG_STATUS      = 6'h14;
    localparam [5:0] REG_RESULT      = 6'h18;
    localparam [5:0] REG_LOGIT_LO    = 6'h1C;
    localparam [5:0] REG_LOGIT_HI    = 6'h20;
    localparam [5:0] REG_DURATION_MS = 6'h24;
    localparam [5:0] REG_W1          = 6'h28;
    localparam [5:0] REG_W2          = 6'h2C;
    localparam [5:0] REG_BIAS        = 6'h30;
    localparam [5:0] REG_THRESHOLD   = 6'h34;
    localparam [5:0] REG_MIN_DUR_MS  = 6'h38;
    localparam [5:0] REG_MAX_GAP_MS  = 6'h3C;

    // Doc file trong so tu Python de doi chieu truc tiep
    reg [31:0] file_weights [0:3];
    reg signed [31:0] cur_w1;
    reg signed [31:0] cur_w2;
    reg signed [31:0] cur_bias;

    integer pass_count;
    integer fail_count;
    reg [31:0] rd_val;
    reg signed [63:0] rd_logit;

    // Khoi tao DUT
    ai_accelerator_top #(
        .WEIGHT_HEX_FILE("ai_weights.hex")
    ) dut (
        .clk               (clk),
        .rst_n             (rst_n),
        .addr              (addr),
        .write_en          (write_en),
        .read_en           (read_en),
        .write_data        (write_data),
        .read_data         (read_data),
        .done_out          (done_out),
        .busy_out          (busy_out),
        .active_status_out (active_status_out),
        .warning_out       (warning_out)
    );

    // Tao xung clock 50 MHz (chu ky 20 ns)
    initial clk = 1'b0;
    always #10 clk = ~clk;

    // ------------------------------------------------------------------------
    // Ham tinh Logit ky vong theo dung cong thuc 64-bit cua phan cung
    // ------------------------------------------------------------------------
    function signed [63:0] calc_expected_logit;
        input signed [31:0] ear_x1000;
        input signed [31:0] mar_x1000;
        input               face_det;
        input signed [31:0] w1;
        input signed [31:0] w2;
        input signed [31:0] bias;
        reg signed [63:0] ear64, mar64, w1_64, w2_64, b64;
        begin
            if (!face_det || (ear_x1000 < 32'sd0) || (mar_x1000 < 32'sd0)) begin
                calc_expected_logit = 64'sd0;
            end else begin
                ear64 = {{32{ear_x1000[31]}}, ear_x1000};
                mar64 = {{32{mar_x1000[31]}}, mar_x1000};
                w1_64 = {{32{w1[31]}}, w1};
                w2_64 = {{32{w2[31]}}, w2};
                b64   = {{32{bias[31]}}, bias};
                calc_expected_logit = (ear64 * w1_64) + (mar64 * w2_64) + b64;
            end
        end
    endfunction

    // ------------------------------------------------------------------------
    // Tasks giao tiep MMIO gia lap CPU MIPS (SW / LW)
    // ------------------------------------------------------------------------
    task mmio_write;
        input [5:0]  t_addr;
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
            addr       = 6'd0;
            write_data = 32'd0;
        end
    endtask

    task mmio_read;
        input  [5:0]  t_addr;
        output [31:0] t_data;
        begin
            @(negedge clk);
            addr     = t_addr;
            read_en  = 1'b1;
            write_en = 1'b0;
            #1;
            t_data   = read_data;
            @(posedge clk);
            read_en  = 1'b0;
            addr     = 6'd0;
        end
    endtask

    task check_eq32;
        input [255:0]       label;
        input signed [31:0] got;
        input signed [31:0] expected;
        begin
            if (got === expected) begin
                pass_count = pass_count + 1;
                $display("  [PASS] %0s | got=%0d (0x%08h)", label, got, got);
            end else begin
                fail_count = fail_count + 1;
                $display("  [FAIL] %0s | got=%0d (0x%08h), expected=%0d (0x%08h)",
                         label, got, got, expected, expected);
            end
        end
    endtask

    task check_eq64;
        input [255:0]       label;
        input signed [63:0] got;
        input signed [63:0] expected;
        begin
            if (got === expected) begin
                pass_count = pass_count + 1;
                $display("  [PASS] %0s | got=%0d", label, got);
            end else begin
                fail_count = fail_count + 1;
                $display("  [FAIL] %0s | got=%0d, expected=%0d", label, got, expected);
            end
        end
    endtask

    // Task chay tron ven 1 luot suy luan giong Firmware MIPS
    task run_inference_step;
        input [255:0]       case_name;
        input [31:0]        ts_ms;
        input signed [31:0] ear_x1000;
        input signed [31:0] mar_x1000;
        input               face_det;
        input               use_temp;
        input [1:0]         exp_status;
        input [31:0]        exp_dur_ms;
        reg [31:0] st_reg;
        reg [31:0] res_reg;
        reg [31:0] lo_reg;
        reg [31:0] hi_reg;
        reg [31:0] dur_reg;
        reg signed [63:0] exp_logit;
        integer    wait_cycles;
        begin
            $display("\n--- %0s (ts=%0d ms, ear=%0d, mar=%0d, face=%0d, temp=%0d) ---",
                     case_name, ts_ms, ear_x1000, mar_x1000, face_det, use_temp);

            exp_logit = calc_expected_logit(ear_x1000, mar_x1000, face_det, cur_w1, cur_w2, cur_bias);

            mmio_write(REG_EAR_IN,    ear_x1000);
            mmio_write(REG_MAR_IN,    mar_x1000);
            mmio_write(REG_META_IN,   {31'd0, face_det});
            mmio_write(REG_TIMESTAMP, ts_ms);
            mmio_write(REG_CTRL,      {29'd0, use_temp, 2'b01});

            wait_cycles = 0;
            mmio_read(REG_STATUS, st_reg);
            while ((st_reg[0] == 1'b0) && (wait_cycles < 20)) begin
                mmio_read(REG_STATUS, st_reg);
                wait_cycles = wait_cycles + 1;
            end

            if (st_reg[0] !== 1'b1) begin
                fail_count = fail_count + 1;
                $display("  [FAIL] Timeout cho co Done!");
            end else begin
                mmio_read(REG_RESULT,      res_reg);
                mmio_read(REG_LOGIT_LO,    lo_reg);
                mmio_read(REG_LOGIT_HI,    hi_reg);
                mmio_read(REG_DURATION_MS, dur_reg);
                rd_logit = {hi_reg, lo_reg};

                check_eq32("Status (0:NORM,1:WARN,2:UNK)", {30'd0, res_reg[1:0]}, {30'd0, exp_status});
                check_eq64("Logit Z",                      rd_logit,              exp_logit);
                if (use_temp) begin
                    check_eq32("Temporal Duration (ms)", dur_reg, exp_dur_ms);
                end
            end
        end
    endtask

    // ------------------------------------------------------------------------
    // Kich ban kiem thu chinh
    // ------------------------------------------------------------------------
    initial begin
        $dumpfile("sim/tb_ai_accelerator.vcd");
        $dumpvars(0, tb_ai_accelerator);
        $readmemh("ai_weights.hex", file_weights);

        cur_w1   = $signed(file_weights[0]);
        cur_w2   = $signed(file_weights[1]);
        cur_bias = $signed(file_weights[2]);

        pass_count = 0;
        fail_count = 0;
        rst_n      = 1'b0;
        addr       = 6'd0;
        write_en   = 1'b0;
        read_en    = 1'b0;
        write_data = 32'd0;

        repeat (3) @(posedge clk);
        #1 rst_n = 1'b1;
        @(posedge clk);

        $display("============================================================");
        $display("TEST 1: KIEM TRA NAP TRONG SO TRAINED TU ai_weights.hex");
        $display("============================================================");
        mmio_read(REG_W1,         rd_val); check_eq32("Trained W1",        rd_val, file_weights[0]);
        mmio_read(REG_W2,         rd_val); check_eq32("Trained W2",        rd_val, file_weights[1]);
        mmio_read(REG_BIAS,       rd_val); check_eq32("Trained BIAS",      rd_val, file_weights[2]);
        mmio_read(REG_THRESHOLD,  rd_val); check_eq32("Trained THRESHOLD", rd_val, file_weights[3]);
        mmio_read(REG_MIN_DUR_MS, rd_val); check_eq32("Default MIN_DUR",   rd_val, 32'd800);
        mmio_read(REG_MAX_GAP_MS, rd_val); check_eq32("Default MAX_GAP",   rd_val, 32'd300);

        $display("\n============================================================");
        $display("TEST 2: 5 VECTORS TU AI_DoVanChung/test_vectors.csv (FRAME)");
        $display("============================================================");
        run_inference_step("CSV Row 1 (Awake)",        0,    277,  27,  1, 0, STATUS_NORMAL,  0);
        run_inference_step("CSV Row 2 (Awake)",        1000, 329,  27,  1, 0, STATUS_NORMAL,  0);
        run_inference_step("CSV Row 3 (Eye Closed)",   2000, 39,   27,  1, 0, STATUS_WARNING, 0);
        run_inference_step("CSV Row 4 (Yawning)",      3000, 275,  951, 1, 0, STATUS_WARNING, 0);
        run_inference_step("CSV Row 5 (No Face)",      4000, -1,   -1,  0, 0, STATUS_UNKNOWN, 0);

        $display("\n============================================================");
        $display("TEST 3: CAC TRUONG HOP BIEN THEO DATA_PROTOCOL.md");
        $display("============================================================");
        run_inference_step("Missing EAR only (-1)",    4100, -1,   27,  1, 0, STATUS_UNKNOWN, 0);
        run_inference_step("Missing MAR only (-1)",    4200, 277,  -1,  1, 0, STATUS_UNKNOWN, 0);
        run_inference_step("Valid EAR=0 (Closed)",     4300, 0,    27,  1, 0, STATUS_WARNING, 0);
        run_inference_step("Talking (Awake)",          4400, 280,  200, 1, 0, STATUS_NORMAL,  0);
        run_inference_step("Yawn with eyes open",      4500, 280,  600, 1, 0, STATUS_WARNING, 0);

        $display("\n============================================================");
        $display("TEST 4: BO LOC THOI GIAN (TEMPORAL FILTER >= 800ms, GAP)");
        $display("============================================================");
        mmio_write(REG_CTRL, 32'h0000_0006);

        run_inference_step("Temp 0ms (Closed)",        0,    100,  30,  1, 1, STATUS_NORMAL,  0);
        run_inference_step("Temp 200ms (Closed)",      200,  100,  30,  1, 1, STATUS_NORMAL,  200);
        run_inference_step("Temp 400ms (Closed)",      400,  100,  30,  1, 1, STATUS_NORMAL,  400);
        run_inference_step("Temp 600ms (Closed)",      600,  100,  30,  1, 1, STATUS_NORMAL,  600);
        run_inference_step("Temp 800ms (>=800ms!)",    800,  100,  30,  1, 1, STATUS_WARNING, 800);
        run_inference_step("Temp 1000ms (Eye Open)",   1000, 280,  30,  1, 1, STATUS_NORMAL,  0);

        run_inference_step("Break 2000ms (Closed)",    2000, 100,  30,  1, 1, STATUS_NORMAL,  0);
        run_inference_step("Break 2200ms (Closed)",    2200, 100,  30,  1, 1, STATUS_NORMAL,  200);
        run_inference_step("Break 2400ms (No Face)",   2400, -1,   -1,  0, 1, STATUS_UNKNOWN, 0);
        run_inference_step("Break 2600ms (Reset dur)", 2600, 100,  30,  1, 1, STATUS_NORMAL,  0);
        run_inference_step("Break 2800ms (Dur=200)",   2800, 100,  30,  1, 1, STATUS_NORMAL,  200);

        run_inference_step("Gap 4000ms (Closed)",      4000, 100,  30,  1, 1, STATUS_NORMAL,  0);
        run_inference_step("Gap 4100ms (Closed)",      4100, 100,  30,  1, 1, STATUS_NORMAL,  100);
        run_inference_step("Gap 4700ms (Gap=600>300)", 4700, 100,  30,  1, 1, STATUS_NORMAL,  0);
        run_inference_step("Gap 4800ms (Dur=100)",     4800, 100,  30,  1, 1, STATUS_NORMAL,  100);

        $display("\n============================================================");
        $display("TEST 5: GHI DE TRONG SO DONG QUA MMIO, 64-BIT & RESET VE ROM");
        $display("============================================================");
        cur_w1   = 32'sd5000000;
        cur_w2   = 32'sd1000000;
        cur_bias = -32'sd1000000;
        mmio_write(REG_W1,        cur_w1);
        mmio_write(REG_W2,        cur_w2);
        mmio_write(REG_BIAS,      cur_bias);
        mmio_write(REG_THRESHOLD, 32'sd1000000);
        run_inference_step("64-bit Overflow Guard",    5000, 1000, 500, 1, 0, STATUS_WARNING, 0);

        // Kiem tra Reset phai khoi phuc lai dung trong so tu ai_weights.hex
        @(negedge clk); rst_n = 1'b0;
        repeat (2) @(posedge clk);
        #1 rst_n = 1'b1;
        @(posedge clk);
        mmio_read(REG_W1, rd_val); check_eq32("Reset restores ROM W1", rd_val, file_weights[0]);

        $display("\n============================================================");
        $display("TONG KET KIEM THU: PASS = %0d | FAIL = %0d", pass_count, fail_count);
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
