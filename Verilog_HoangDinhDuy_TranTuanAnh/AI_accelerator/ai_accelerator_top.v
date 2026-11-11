// ============================================================================
// Module: ai_accelerator_top
// Description:
//   Top-level cua Nhom Khoi Tang Toc AI (Logistic Regression + Temporal Filter)
//   tich hop giao dien thanh ghi MMIO san sang ket noi voi CPU MIPS 32-bit.
//
//   Ban do thanh ghi noi bo (offset theo addr[5:0]):
//     0x00 (RW) REG_EAR_IN      : signed 32-bit (EAR x1000, -1 neu thieu)
//     0x04 (RW) REG_MAR_IN      : signed 32-bit (MAR x1000, -1 neu thieu)
//     0x08 (RW) REG_META_IN     : bit[0] = face_detected (0/1)
//     0x0C (RW) REG_TIMESTAMP   : uint32 timestamp_ms
//     0x10 (RW) REG_CTRL        : [0]=start (self-clear), [1]=clear_temporal,
//                                 [2]=use_temporal (0: theo frame, 1: theo thoi gian)
//     0x14 (RO) REG_STATUS      : [0]=done, [1]=busy, [3:2]=frame_status,
//                                 [5:4]=temporal_status
//     0x18 (RO) REG_RESULT      : [1:0]=active_status (0:NORMAL,1:WARNING,2:UNKNOWN),
//                                 [8]=is_warning, [9]=is_unknown
//     0x1C (RO) REG_LOGIT_LO    : logit_z[31:0]  (signed)
//     0x20 (RO) REG_LOGIT_HI    : logit_z[63:32] (signed)
//     0x24 (RO) REG_DURATION_MS : thoi luong chuoi WARNING hien tai (ms)
//     0x28 (RW) REG_W1          : trong so W1 (nap tu ai_weights.hex, ghi de MMIO)
//     0x2C (RW) REG_W2          : trong so W2 (nap tu ai_weights.hex, ghi de MMIO)
//     0x30 (RW) REG_BIAS        : he so Bias (nap tu ai_weights.hex, ghi de MMIO)
//     0x34 (RW) REG_THRESHOLD   : nguong Logit (nap tu ai_weights.hex, ghi de MMIO)
//     0x38 (RW) REG_MIN_DUR_MS  : min_duration_ms (mac dinh 800 ms)
//     0x3C (RW) REG_MAX_GAP_MS  : max_gap_ms (mac dinh 300 ms)
// ============================================================================

`timescale 1ns/1ps

module ai_accelerator_top #(
    parameter        WEIGHT_HEX_FILE = "ai_weights.hex",
    parameter [31:0] DEFAULT_MIN_DUR = 32'd800,
    parameter [31:0] DEFAULT_MAX_GAP = 32'd300
)(
    input  wire        clk,
    input  wire        rst_n,

    // Giao dien Bus MMIO ket noi CPU MIPS
    input  wire [5:0]  addr,        // Offset byte trong khoi AI (0x00 .. 0x3C)
    input  wire        write_en,
    input  wire        read_en,
    input  wire [31:0] write_data,
    output reg  [31:0] read_data,

    // Cong xuat truc tiep de quan sat / noi LED hoac Waveform
    output wire        done_out,
    output wire        busy_out,
    output wire [1:0]  active_status_out,
    output wire        warning_out
);

    // Trang thai ma hoa theo DATA_PROTOCOL.md
    localparam [1:0] STATUS_NORMAL  = 2'd0;
    localparam [1:0] STATUS_WARNING = 2'd1;
    localparam [1:0] STATUS_UNKNOWN = 2'd2;

    // Trang thai FSM dieu khien
    localparam [1:0] FSM_IDLE     = 2'd0;
    localparam [1:0] FSM_WAIT_MAC = 2'd1;

    // ROM chua trong so da train tu Python (ai_weights.hex):
    // [0]=W1, [1]=W2, [2]=BIAS, [3]=THRESHOLD
    reg [31:0] weight_rom [0:3];
    initial begin
        $readmemh(WEIGHT_HEX_FILE, weight_rom);
    end

    // Thanh ghi cau hinh & du lieu dau vao (MMIO writable)
    reg signed [31:0] reg_ear_in;
    reg signed [31:0] reg_mar_in;
    reg               reg_face_detected;
    reg        [31:0] reg_timestamp_ms;
    reg               reg_use_temporal;
    reg               w1_custom;
    reg               w2_custom;
    reg               bias_custom;
    reg               thresh_custom;
    reg signed [31:0] reg_w1_mmio;
    reg signed [31:0] reg_w2_mmio;
    reg signed [31:0] reg_bias_mmio;
    reg signed [31:0] reg_thresh_mmio;
    reg        [31:0] reg_min_dur_ms;
    reg        [31:0] reg_max_gap_ms;

    // Neu chua ghi de qua MMIO thi dung truc tiep trong so train tu file .hex
    wire signed [31:0] active_w1        = w1_custom     ? reg_w1_mmio     : $signed(weight_rom[0]);
    wire signed [31:0] active_w2        = w2_custom     ? reg_w2_mmio     : $signed(weight_rom[1]);
    wire signed [31:0] active_bias      = bias_custom   ? reg_bias_mmio   : $signed(weight_rom[2]);
    wire signed [31:0] active_threshold = thresh_custom ? reg_thresh_mmio : $signed(weight_rom[3]);

    // Thanh ghi trang thai & ket qua
    reg        [1:0]  fsm_state;
    reg               reg_done;
    reg               reg_busy;
    reg               mac_start_pulse;
    reg               temporal_clear_pulse;
    reg        [1:0]  reg_frame_status;
    reg signed [63:0] reg_logit_z;

    // Day noi noi bo giua cac khoi con
    wire signed [63:0] mac_logit_z;
    wire               mac_valid_out;
    wire        [1:0]  cls_frame_status;
    wire               cls_input_valid;
    wire               cls_is_warning;
    wire               cls_is_unknown;
    wire               temporal_update_en;
    wire               temporal_sustained_alert;
    wire        [1:0]  temporal_status;
    wire        [31:0] temporal_duration_ms;

    // Khoi tao va ghi thanh ghi MMIO + FSM dieu khien
    wire ctrl_write_hit = write_en && (addr == 6'h10);
    wire start_cmd      = ctrl_write_hit && write_data[0] && (fsm_state == FSM_IDLE);
    wire clear_temp_cmd = ctrl_write_hit && write_data[1];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            reg_ear_in           <= 32'sd0;
            reg_mar_in           <= 32'sd0;
            reg_face_detected    <= 1'b0;
            reg_timestamp_ms     <= 32'd0;
            reg_use_temporal     <= 1'b0; // Mac dinh xuat ket qua Logistic tung frame
            w1_custom            <= 1'b0;
            w2_custom            <= 1'b0;
            bias_custom          <= 1'b0;
            thresh_custom        <= 1'b0;
            reg_w1_mmio          <= 32'sd0;
            reg_w2_mmio          <= 32'sd0;
            reg_bias_mmio        <= 32'sd0;
            reg_thresh_mmio      <= 32'sd0;
            reg_min_dur_ms       <= DEFAULT_MIN_DUR;
            reg_max_gap_ms       <= DEFAULT_MAX_GAP;

            fsm_state            <= FSM_IDLE;
            reg_done             <= 1'b0;
            reg_busy             <= 1'b0;
            mac_start_pulse      <= 1'b0;
            temporal_clear_pulse <= 1'b0;
            reg_frame_status     <= STATUS_NORMAL;
            reg_logit_z          <= 64'sd0;
        end else begin
            // Mac dinh xung kich hoat chi keo dai 1 chu ky
            mac_start_pulse      <= 1'b0;
            temporal_clear_pulse <= clear_temp_cmd;

            // Xu ly ghi thanh ghi MMIO tu MIPS
            if (write_en) begin
                case (addr)
                    6'h00: reg_ear_in        <= write_data;
                    6'h04: reg_mar_in        <= write_data;
                    6'h08: reg_face_detected <= write_data[0];
                    6'h0C: reg_timestamp_ms  <= write_data;
                    6'h10: reg_use_temporal  <= write_data[2];
                    6'h28: begin reg_w1_mmio     <= write_data; w1_custom     <= 1'b1; end
                    6'h2C: begin reg_w2_mmio     <= write_data; w2_custom     <= 1'b1; end
                    6'h30: begin reg_bias_mmio   <= write_data; bias_custom   <= 1'b1; end
                    6'h34: begin reg_thresh_mmio <= write_data; thresh_custom <= 1'b1; end
                    6'h38: reg_min_dur_ms    <= write_data;
                    6'h3C: reg_max_gap_ms    <= write_data;
                    default: ;
                endcase
            end

            // FSM dieu phoi suy luan
            case (fsm_state)
                FSM_IDLE: begin
                    if (start_cmd) begin
                        reg_done        <= 1'b0;
                        reg_busy        <= 1'b1;
                        mac_start_pulse <= 1'b1;
                        fsm_state       <= FSM_WAIT_MAC;
                    end
                end

                FSM_WAIT_MAC: begin
                    if (mac_valid_out) begin
                        // Neu input khong hop le (-1 hoac face_detected=0),
                        // xoa logit_z chot de tranh hieu nham gia tri cu/rac
                        reg_logit_z      <= cls_input_valid ? mac_logit_z : 64'sd0;
                        reg_frame_status <= cls_frame_status;
                        reg_done         <= 1'b1;
                        reg_busy         <= 1'b0;
                        fsm_state        <= FSM_IDLE;
                    end
                end

                default: begin
                    reg_busy  <= 1'b0;
                    fsm_state <= FSM_IDLE;
                end
            endcase
        end
    end

    // Khoi 1: Mach tinh toan MAC song song
    ai_mac_unit u_mac (
        .clk       (clk),
        .rst_n     (rst_n),
        .en        (mac_start_pulse),
        .ear_int   (reg_ear_in),
        .mar_int   (reg_mar_in),
        .w1        (active_w1),
        .w2        (active_w2),
        .bias      (active_bias),
        .logit_z   (mac_logit_z),
        .valid_out (mac_valid_out)
    );

    // Khoi 2: Kiem tra du lieu hop le & so sanh nguong Logistic
    ai_classifier u_classifier (
        .face_detected (reg_face_detected),
        .ear_int       (reg_ear_in),
        .mar_int       (reg_mar_in),
        .logit_z       (mac_logit_z),
        .threshold     (active_threshold),
        .frame_status  (cls_frame_status),
        .input_valid   (cls_input_valid),
        .is_warning    (cls_is_warning),
        .is_unknown    (cls_is_unknown)
    );

    // Khoi 3: Bo loc thoi gian (Temporal Filter)
    assign temporal_update_en = (fsm_state == FSM_WAIT_MAC) && mac_valid_out;

    ai_temporal_filter u_temporal (
        .clk                 (clk),
        .rst_n               (rst_n),
        .clear               (temporal_clear_pulse),
        .update_en           (temporal_update_en),
        .frame_status        (cls_frame_status),
        .timestamp_ms        (reg_timestamp_ms),
        .min_duration_ms     (reg_min_dur_ms),
        .max_gap_ms          (reg_max_gap_ms),
        .sustained_alert     (temporal_sustained_alert),
        .temporal_status     (temporal_status),
        .current_duration_ms (temporal_duration_ms)
    );

    // Chon nguon trang thai xuat ra (theo frame hoac theo thoi gian lien tuc)
    wire [1:0] active_status = reg_use_temporal ? temporal_status : reg_frame_status;
    wire       active_warn   = (active_status == STATUS_WARNING);
    wire       active_unk    = (active_status == STATUS_UNKNOWN);

    assign done_out          = reg_done;
    assign busy_out          = reg_busy;
    assign active_status_out = active_status;
    assign warning_out       = active_warn;

    // Logic doc thanh ghi MMIO (combinational de CPU MIPS LW trong 1 chu ky)
    always @(*) begin
        if (!read_en) begin
            read_data = 32'd0;
        end else begin
            case (addr)
                6'h00: read_data = reg_ear_in;
                6'h04: read_data = reg_mar_in;
                6'h08: read_data = {31'd0, reg_face_detected};
                6'h0C: read_data = reg_timestamp_ms;
                6'h10: read_data = {29'd0, reg_use_temporal, 2'b00};
                6'h14: read_data = {26'd0, temporal_status, reg_frame_status, reg_busy, reg_done};
                6'h18: read_data = {22'd0, active_unk, active_warn, 6'd0, active_status};
                6'h1C: read_data = reg_logit_z[31:0];
                6'h20: read_data = reg_logit_z[63:32];
                6'h24: read_data = temporal_duration_ms;
                6'h28: read_data = active_w1;
                6'h2C: read_data = active_w2;
                6'h30: read_data = active_bias;
                6'h34: read_data = active_threshold;
                6'h38: read_data = reg_min_dur_ms;
                6'h3C: read_data = reg_max_gap_ms;
                default: read_data = 32'd0;
            endcase
        end
    end

endmodule
