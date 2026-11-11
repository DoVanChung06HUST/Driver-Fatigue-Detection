// ============================================================================
// Module: ai_temporal_filter
// Description:
//   Bo loc thoi gian (Temporal Persistence Filter) bam sat quy tac trong
//   DATA_PROTOCOL.md & AI_DoVanChung/metrics.py:
//     - Chi bat canh bao sustained_alert khi frame_status == WARNING keo dai
//       lien tuc >= min_duration_ms (dựa theo timestamp_ms thuc te).
//     - Tu dong ngat chuoi khi mat khuon mat (STATUS_UNKNOWN) hoac khi khoang
//       cach giua 2 lan do vuot qua max_gap_ms (khong suy dien xuyen gap).
// ============================================================================

`timescale 1ns/1ps

module ai_temporal_filter (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        clear,               // Xoa trang thai chuoi ve ban dau
    input  wire        update_en,           // Xung 1 chu ky khi co khung hinh moi
    input  wire [1:0]  frame_status,        // 0: NORMAL, 1: WARNING, 2: UNKNOWN
    input  wire [31:0] timestamp_ms,        // Thoi diem khung hinh (ms)
    input  wire [31:0] min_duration_ms,     // Nguong thoi gian canh bao (vd: 800 ms)
    input  wire [31:0] max_gap_ms,          // Khoang ngat toi da cho phep (vd: 300 ms)
    output reg         sustained_alert,     // 1 neu da vuot min_duration_ms
    output reg  [1:0]  temporal_status,     // 0: NORMAL, 1: WARNING, 2: UNKNOWN
    output reg  [31:0] current_duration_ms  // Thoi luong cua chuoi WARNING hien tai
);

    localparam [1:0] STATUS_NORMAL  = 2'd0;
    localparam [1:0] STATUS_WARNING = 2'd1;
    localparam [1:0] STATUS_UNKNOWN = 2'd2;

    reg        has_last_valid;
    reg [31:0] last_valid_ms;
    reg        streak_active;
    reg [31:0] start_ms;

    wire non_monotonic = has_last_valid && (timestamp_ms <= last_valid_ms);
    wire [31:0] delta_ms = timestamp_ms - last_valid_ms;
    wire gap_too_large = has_last_valid && !non_monotonic && (delta_ms > max_gap_ms);
    wire [31:0] next_dur = timestamp_ms - start_ms;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            has_last_valid      <= 1'b0;
            last_valid_ms       <= 32'd0;
            streak_active       <= 1'b0;
            start_ms            <= 32'd0;
            sustained_alert     <= 1'b0;
            temporal_status     <= STATUS_NORMAL;
            current_duration_ms <= 32'd0;
        end else if (clear) begin
            has_last_valid      <= 1'b0;
            last_valid_ms       <= 32'd0;
            streak_active       <= 1'b0;
            start_ms            <= 32'd0;
            sustained_alert     <= 1'b0;
            temporal_status     <= STATUS_NORMAL;
            current_duration_ms <= 32'd0;
        end else if (update_en) begin
            case (frame_status)
                STATUS_UNKNOWN: begin
                    // Mat mat hoac -1: ngat chuoi ngay lap tuc, tra ve UNKNOWN
                    has_last_valid      <= 1'b0;
                    streak_active       <= 1'b0;
                    current_duration_ms <= 32'd0;
                    sustained_alert     <= 1'b0;
                    temporal_status     <= STATUS_UNKNOWN;
                end

                STATUS_NORMAL: begin
                    has_last_valid      <= 1'b1;
                    last_valid_ms       <= timestamp_ms;
                    streak_active       <= 1'b0;
                    current_duration_ms <= 32'd0;
                    sustained_alert     <= 1'b0;
                    temporal_status     <= STATUS_NORMAL;
                end

                STATUS_WARNING: begin
                    has_last_valid <= 1'b1;
                    last_valid_ms  <= timestamp_ms;

                    if (!streak_active || gap_too_large || non_monotonic) begin
                        // Bat dau chuoi canh bao moi tai timestamp hien tai
                        streak_active       <= 1'b1;
                        start_ms            <= timestamp_ms;
                        current_duration_ms <= 32'd0;
                        if (min_duration_ms == 32'd0) begin
                            sustained_alert <= 1'b1;
                            temporal_status <= STATUS_WARNING;
                        end else begin
                            sustained_alert <= 1'b0;
                            temporal_status <= STATUS_NORMAL;
                        end
                    end else begin
                        // Tiep tuc chuoi canh bao hien tai
                        current_duration_ms <= next_dur;
                        if (next_dur >= min_duration_ms) begin
                            sustained_alert <= 1'b1;
                            temporal_status <= STATUS_WARNING;
                        end else begin
                            sustained_alert <= 1'b0;
                            temporal_status <= STATUS_NORMAL;
                        end
                    end
                end

                default: begin
                    has_last_valid      <= 1'b0;
                    streak_active       <= 1'b0;
                    current_duration_ms <= 32'd0;
                    sustained_alert     <= 1'b0;
                    temporal_status     <= STATUS_UNKNOWN;
                end
            endcase
        end
    end

endmodule
