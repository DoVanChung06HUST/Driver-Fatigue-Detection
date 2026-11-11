// ============================================================================
// Testbench: tb_csv_stream
// Description:
//   Nap chuoi frame tu file sim/csv_vectors.mem (chuyen doi tu bat ky file CSV
//   nao cua AI_DoVanChung) va cho khoi phan cung ai_accelerator_top phan tich
//   tung frame qua giao dien MMIO, xuat ket qua ra sim/hw_predictions.csv.
// ============================================================================

`timescale 1ns/1ps

`ifndef NUM_FRAMES
`define NUM_FRAMES 5
`endif

module tb_csv_stream;

    localparam integer N_FRAMES = `NUM_FRAMES;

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

    // Bo nho vector: moi frame gom 4 word 32-bit (ts, ear, mar, face)
    reg [31:0] vec_mem [0 : (4 * N_FRAMES) - 1];

    integer fd;
    integer idx;
    integer wait_cycles;
    integer cnt_norm, cnt_warn, cnt_unk, cnt_sustained;

    reg [31:0]        ts_val;
    reg signed [31:0] ear_val;
    reg signed [31:0] mar_val;
    reg [31:0]        face_val;

    reg [31:0] st_reg;
    reg [31:0] lo_reg;
    reg [31:0] hi_reg;
    reg [31:0] dur_reg;
    reg signed [63:0] logit_val;
    reg [1:0] frame_st;
    reg [1:0] temp_st;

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

    initial clk = 1'b0;
    always #10 clk = ~clk;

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

    initial begin
        $dumpfile("sim/tb_csv_stream.vcd");
        $dumpvars(0, tb_csv_stream);
        $readmemh("sim/csv_vectors.mem", vec_mem);

        fd = $fopen("sim/hw_predictions.csv", "w");
        $fwrite(fd, "timestamp_ms,ear_int,mar_int,face_detected,frame_status,temporal_status,duration_ms,logit_z\n");

        rst_n         = 1'b0;
        addr          = 6'd0;
        write_en      = 1'b0;
        read_en       = 1'b0;
        write_data    = 32'd0;
        cnt_norm      = 0;
        cnt_warn      = 0;
        cnt_unk       = 0;
        cnt_sustained = 0;

        repeat (3) @(posedge clk);
        #1 rst_n = 1'b1;
        @(posedge clk);

        for (idx = 0; idx < N_FRAMES; idx = idx + 1) begin
            ts_val   = vec_mem[4 * idx + 0];
            ear_val  = $signed(vec_mem[4 * idx + 1]);
            mar_val  = $signed(vec_mem[4 * idx + 2]);
            face_val = vec_mem[4 * idx + 3];

            mmio_write(6'h00, ear_val);
            mmio_write(6'h04, mar_val);
            mmio_write(6'h08, {31'd0, face_val[0]});
            mmio_write(6'h0C, ts_val);
            mmio_write(6'h10, 32'h0000_0005); // start=1, use_temporal=1

            wait_cycles = 0;
            mmio_read(6'h14, st_reg);
            while ((st_reg[0] == 1'b0) && (wait_cycles < 20)) begin
                mmio_read(6'h14, st_reg);
                wait_cycles = wait_cycles + 1;
            end

            mmio_read(6'h1C, lo_reg);
            mmio_read(6'h20, hi_reg);
            mmio_read(6'h24, dur_reg);

            frame_st  = st_reg[3:2];
            temp_st   = st_reg[5:4];
            logit_val = $signed({hi_reg, lo_reg});

            if (frame_st == 2'd0)      cnt_norm = cnt_norm + 1;
            else if (frame_st == 2'd1) cnt_warn = cnt_warn + 1;
            else                       cnt_unk  = cnt_unk  + 1;

            if (temp_st == 2'd1) cnt_sustained = cnt_sustained + 1;

            $fwrite(fd, "%0d,%0d,%0d,%0d,%0d,%0d,%0d,%0d\n",
                    ts_val, ear_val, mar_val, face_val[0],
                    frame_st, temp_st, dur_reg, logit_val);
        end

        $fclose(fd);

        $display("============================================================");
        $display("KET QUA PHAN TICH PHAN CUNG VERILOG (%0d FRAMES)", N_FRAMES);
        $display("============================================================");
        $display("  Frame NORMAL  (0): %0d", cnt_norm);
        $display("  Frame WARNING (1): %0d", cnt_warn);
        $display("  Frame UNKNOWN (2): %0d", cnt_unk);
        $display("  Canh bao keo dai (Temporal WARNING): %0d frames", cnt_sustained);
        $display("  Da xuat chi tiet: sim/hw_predictions.csv");
        $finish;
    end

endmodule
