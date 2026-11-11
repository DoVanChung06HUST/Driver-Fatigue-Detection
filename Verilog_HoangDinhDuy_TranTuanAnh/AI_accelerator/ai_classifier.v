// ============================================================================
// Module: ai_classifier
// Description:
//   Khoi phan loai khung hinh dua tren:
//     1) Kiem tra tinh hop le du lieu theo DATA_PROTOCOL.md:
//        Neu face_detected == 0 hoac ear_int < 0 hoac mar_int < 0 (-1)
//        => Tra ve STATUS_UNKNOWN (2), tuyet doi khong coi la nham mat.
//     2) Toi uu ham Sigmoid cua Logistic Regression tren phan cung:
//        sigma(z) >= P_thresh <=> logit_z >= threshold.
//        - logit_z >= threshold => STATUS_WARNING (1)
//        - logit_z <  threshold => STATUS_NORMAL  (0)
// ============================================================================

`timescale 1ns/1ps

module ai_classifier (
    input  wire               face_detected,
    input  wire signed [31:0] ear_int,
    input  wire signed [31:0] mar_int,
    input  wire signed [63:0] logit_z,
    input  wire signed [31:0] threshold,
    output reg  [1:0]         frame_status, // 0: NORMAL, 1: WARNING, 2: UNKNOWN
    output wire               input_valid,
    output wire               is_warning,
    output wire               is_unknown
);

    localparam [1:0] STATUS_NORMAL  = 2'd0;
    localparam [1:0] STATUS_WARNING = 2'd1;
    localparam [1:0] STATUS_UNKNOWN = 2'd2;

    wire signed [63:0] threshold_ext = {{32{threshold[31]}}, threshold};

    // Gia tri hop le khi co khuon mat va ca EAR, MAR khong am (khong phai -1)
    assign input_valid = face_detected && (ear_int >= 32'sd0) && (mar_int >= 32'sd0);

    always @(*) begin
        if (!input_valid) begin
            frame_status = STATUS_UNKNOWN;
        end else if (logit_z >= threshold_ext) begin
            frame_status = STATUS_WARNING;
        end else begin
            frame_status = STATUS_NORMAL;
        end
    end

    assign is_warning = (frame_status == STATUS_WARNING);
    assign is_unknown = (frame_status == STATUS_UNKNOWN);

endmodule
