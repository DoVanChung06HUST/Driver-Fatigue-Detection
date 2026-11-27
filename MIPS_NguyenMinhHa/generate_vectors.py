#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
generate_vectors.py
Module: MIPS Assembly
Dự án: Driver Fatigue Detection - Kien truc may tinh

Mô tả:
  Script đọc file CSV 6 cột từ module AI (hoặc tạo bộ 34 Golden Test Frames),
  đọc trọng số Logistic Regression từ ai_weights.hex của khối Verilog AI Accelerator,
  xử lý giá trị trống / -1, tự động tính expected_state khớp 1:1 với Verilog RTL
  (ai_classifier.v + ai_temporal_filter.v), và xuất ra mảng .word cho MARS 4.5.

Cột CSV đầu vào (theo AI_DoVanChung/DATA_PROTOCOL.md):
  timestamp_ms, ear, mar, ear_int, mar_int, face_detected

Định dạng MIPS xuất ra:
  WEIGHT_W1, WEIGHT_W2, WEIGHT_BIAS, WEIGHT_THRESHOLD
  NUM_FRAMES
  TEST_VECTORS: .word timestamp_ms, ear_int, mar_int, face_detected, expected_state
"""

from __future__ import annotations
import argparse
import csv
import sys
from pathlib import Path

# Tham số mặc định khớp với AI_accelerator/ai_weights.hex & ai_temporal_filter.v
DEFAULT_WEIGHTS_HEX = (
    Path(__file__).resolve().parent.parent
    / "Verilog_HoangDinhDuy_TranTuanAnh"
    / "AI_accelerator"
    / "ai_weights.hex"
)
DEFAULT_W1 = -92581
DEFAULT_W2 = 22119
DEFAULT_BIAS = 17402455
DEFAULT_THRESHOLD = 0

MIN_DURATION_MS = 800
MAX_GAP_MS = 300

STATUS_NORMAL = 0
STATUS_WARNING = 1
STATUS_UNKNOWN = 2

# 34 Frames kiểm thử chuẩn (Golden Vectors) - Khớp 1:1 với Verilog AI Accelerator
GOLDEN_FRAMES_RAW = [
    # Case 1: Khởi tạo ban đầu, bình thường
    (0, 277, 27, 1, "Case 1: Khoi tao ban dau, tinh tao (z=-7645269 < 0) -> NORMAL"),
    # Case 2: Kiểm tra ranh giới Logistic Regression khi mar=27 (ear=195 NORMAL vs ear=194 WARNING candidate)
    (100, 195, 27, 1, "Case 2: Bien Logistic NORMAL (ear=195, mar=27, z=-53627 < 0) -> NORMAL"),
    (200, 194, 27, 1, "Case 2: Chop mat tai bien WARNING (ear=194, mar=27, z=38954 >= 0, dur=0ms) -> NORMAL"),
    (300, 280, 27, 1, "Case 2: Ket thuc chop mat (ear=280) -> Reset ve NORMAL"),
    # Case 3: Kiểm tra kết hợp EAR=200, MAR=500 (Logistic z=9945755 >= 0) rồi reset nhanh
    (400, 200, 500, 1, "Case 3: Ket hop EAR=200, MAR=500 (z=9945755 >= 0, dur=0ms) -> NORMAL"),
    (450, 280, 27, 1, "Case 3: Mo mat/ngam mieng tro lai -> Reset ve NORMAL"),
    # Case 4: Nhắm mắt kéo dài >= 800ms và mở mắt trở lại
    (500, 39, 27, 1, "Case 4: Bat dau nham mat (dur=0ms) -> NORMAL"),
    (700, 39, 27, 1, "Case 4: Nham mat lien tuc (dur=200ms) -> NORMAL"),
    (900, 39, 27, 1, "Case 4: Nham mat lien tuc (dur=400ms) -> NORMAL"),
    (1100, 39, 27, 1, "Case 4: Nham mat lien tuc (dur=600ms) -> NORMAL"),
    (1299, 39, 27, 1, "Case 4: Bien thoi luong (dur=799ms < 800) -> NORMAL"),
    (1300, 39, 27, 1, "Case 4: Kich hoat WARNING (dur=800ms >= 800)"),
    (1400, 39, 27, 1, "Case 4: Duy tri WARNING (dur=900ms)"),
    (1500, 275, 27, 1, "Case 4: Mat mo lai -> Reset ve NORMAL"),
    # Case 5: Ngáp kéo dài >= 800ms & Cả EAR+MAR cùng vi phạm
    (3000, 275, 501, 1, "Case 5: Bat dau ngap (mar=501, z=3024299 >= 0, dur=0ms) -> NORMAL"),
    (3200, 275, 501, 1, "Case 5: Ngap lien tuc (dur=200ms) -> NORMAL"),
    (3400, 275, 501, 1, "Case 5: Ngap lien tuc (dur=400ms) -> NORMAL"),
    (3600, 275, 501, 1, "Case 5: Ngap lien tuc (dur=600ms) -> NORMAL"),
    (3800, 275, 950, 1, "Case 5: Kich hoat WARNING do ngap (dur=800ms)"),
    (3900, 39, 950, 1, "Case 5: Ca EAR va MAR cung vi pham (z=34804846) -> Duy tri WARNING"),
    # Case 6: Mất khuôn mặt và dữ liệu thiếu (-1)
    (4000, -1, -1, 0, "Case 6: Mat khuon mat (face=0, -1/-1) -> UNKNOWN"),
    (4100, -1, 27, 1, "Case 6: Du lieu thieu (face=1, ear=-1) -> UNKNOWN"),
    (4150, 277, -1, 1, "Case 6: Du lieu thieu (face=1, mar=-1) -> UNKNOWN"),
    # Case 7: Vi phạm lại sau UNKNOWN & Timestamp lùi (non-monotonic <) khớp ai_temporal_filter.v
    (4200, 39, 27, 1, "Case 7: Vi pham sau UNKNOWN (chuoi moi start=4200, dur=0ms) -> NORMAL"),
    (4400, 39, 27, 1, "Case 7: Tiep tuc chuoi (dur=200ms) -> NORMAL"),
    (4350, 39, 27, 1, "Case 7: Non-monotonic (4350 < 4400) -> Reset chuoi cu, bat dau lai tai 4350 (dur=0ms) -> NORMAL"),
    (4650, 39, 27, 1, "Case 7: Tiep tuc chuoi moi tu 4350 (gap=300ms <= 300, dur=300ms) -> NORMAL"),
    (4950, 39, 27, 1, "Case 7: Tiep tuc chuoi moi tu 4350 (gap=300ms <= 300, dur=600ms) -> NORMAL"),
    (5000, 39, 27, 1, "Case 7: Chung minh da reset o 4350 (dur=650ms < 800, khong tinh tu 4200) -> NORMAL"),
    (5150, 39, 27, 1, "Case 7: Chuoi moi tu 4350 dat 800ms -> Kich hoat WARNING"),
    # Case 8: Biên Gap (300ms vs 301ms) & Timestamp trùng nhau (==)
    (6000, 39, 27, 1, "Case 8: Gap lon (850ms > 300) -> Huy cu, bat dau lai tai 6000 (dur=0ms) -> NORMAL"),
    (6300, 39, 27, 1, "Case 8: Bien Gap hop le (delta=300ms <= 300, dur=300ms) -> NORMAL"),
    (6601, 39, 27, 1, "Case 8: Bien Gap vi pham (delta=301ms > 300) -> Huy cu, bat dau lai tai 6601 (dur=0ms) -> NORMAL"),
    (6601, 39, 27, 1, "Case 8: Non-monotonic trung timestamp (6601 == 6601) -> Reset chuoi, bat dau lai (dur=0ms) -> NORMAL"),
]


def hex32_to_signed(hex_str: str) -> int:
    """Chuyển chuỗi hex 32-bit sang số nguyên có dấu."""
    val = int(hex_str.strip(), 16)
    return val - 0x100000000 if (val & 0x80000000) else val


def load_weights_from_hex(hex_path: Path | None) -> tuple[int, int, int, int, str]:
    """Đọc 4 trọng số (W1, W2, BIAS, THRESHOLD) từ ai_weights.hex của Verilog."""
    if hex_path is not None and hex_path.is_file():
        lines = [ln.strip() for ln in hex_path.read_text(encoding="utf-8").splitlines() if ln.strip()]
        if len(lines) >= 4:
            w1, w2, bias, thresh = (hex32_to_signed(lines[i]) for i in range(4))
            return w1, w2, bias, thresh, hex_path.name
    return DEFAULT_W1, DEFAULT_W2, DEFAULT_BIAS, DEFAULT_THRESHOLD, "default (ai_weights.hex calibration)"


class ProtocolEvaluator:
    """Mô phỏng máy trạng thái khớp 1:1 với Verilog ai_classifier.v + ai_temporal_filter.v."""

    def __init__(
        self,
        w1: int | None = None,
        w2: int | None = None,
        bias: int | None = None,
        threshold: int | None = None,
    ):
        if None in (w1, w2, bias, threshold):
            dw1, dw2, dbias, dthresh, _ = load_weights_from_hex(DEFAULT_WEIGHTS_HEX)
            w1 = dw1 if w1 is None else w1
            w2 = dw2 if w2 is None else w2
            bias = dbias if bias is None else bias
            threshold = dthresh if threshold is None else threshold
        self.w1 = w1
        self.w2 = w2
        self.bias = bias
        self.threshold = threshold
        self.streak_active = False
        self.start_ms = 0
        self.last_valid_ms = 0
        self.has_last_valid = False

    def evaluate(self, timestamp_ms: int, ear_int: int, mar_int: int, face_detected: int) -> int:
        # 1. Kiểm tra tính hợp lệ dữ liệu / mất mặt (ai_classifier.v)
        if face_detected <= 0 or ear_int < 0 or mar_int < 0:
            self.streak_active = False
            self.has_last_valid = False
            return STATUS_UNKNOWN

        # 2. Phân loại từng frame bằng Logistic Regression (ai_mac_unit.v + ai_classifier.v)
        logit_z = (self.w1 * ear_int) + (self.w2 * mar_int) + self.bias
        frame_warning = logit_z >= self.threshold

        # 3. Bộ lọc thời gian thực (ai_temporal_filter.v)
        non_monotonic = self.has_last_valid and (timestamp_ms <= self.last_valid_ms)
        gap_too_large = self.has_last_valid and (not non_monotonic) and ((timestamp_ms - self.last_valid_ms) > MAX_GAP_MS)

        if not frame_warning:
            self.has_last_valid = True
            self.last_valid_ms = timestamp_ms
            self.streak_active = False
            return STATUS_NORMAL

        self.has_last_valid = True
        self.last_valid_ms = timestamp_ms

        if (not self.streak_active) or gap_too_large or non_monotonic:
            self.streak_active = True
            self.start_ms = timestamp_ms
            return STATUS_WARNING if MIN_DURATION_MS == 0 else STATUS_NORMAL

        duration = timestamp_ms - self.start_ms
        return STATUS_WARNING if duration >= MIN_DURATION_MS else STATUS_NORMAL


def parse_int_field(val: str, default: int = -1) -> int:
    """Chuyển đổi chuỗi CSV sang số nguyên an toàn, hỗ trợ ô rỗng."""
    s = val.strip()
    if not s:
        return default
    try:
        return int(float(s))
    except ValueError:
        return default


def build_golden_vectors(
    weights: tuple[int, int, int, int] | None = None,
) -> list[tuple[int, int, int, int, int, str]]:
    if weights is None:
        weights = load_weights_from_hex(DEFAULT_WEIGHTS_HEX)[:4]
    evaluator = ProtocolEvaluator(*weights)
    vectors = []
    for ts, ear_i, mar_i, face_d, cmt in GOLDEN_FRAMES_RAW:
        exp_st = evaluator.evaluate(ts, ear_i, mar_i, face_d)
        vectors.append((ts, ear_i, mar_i, face_d, exp_st, cmt))
    return vectors


def convert_csv_to_vectors(
    csv_path: Path | str,
    weights: tuple[int, int, int, int] | None = None,
) -> list[tuple[int, int, int, int, int, str]]:
    """Đọc CSV 6 cột và tính expected_state cho từng frame theo đúng logic Verilog."""
    if weights is None:
        weights = load_weights_from_hex(DEFAULT_WEIGHTS_HEX)[:4]
    evaluator = ProtocolEvaluator(*weights)
    vectors = []

    with open(csv_path, mode="r", encoding="utf-8") as f:
        reader = csv.reader(f)
        header = next(reader, None)
        if not header:
            return []

        frame_idx = 0
        for row in reader:
            if not row or len(row) < 6:
                continue

            t_ms = parse_int_field(row[0], default=0)
            ear_i = parse_int_field(row[3], default=-1)
            mar_i = parse_int_field(row[4], default=-1)
            face_d = parse_int_field(row[5], default=0)

            exp_st = evaluator.evaluate(t_ms, ear_i, mar_i, face_d)
            st_name = "NORMAL" if exp_st == 0 else ("WARNING" if exp_st == 1 else "UNKNOWN")
            comment = f"Frame {frame_idx}: Time={t_ms}ms, EAR={ear_i}, MAR={mar_i}, Face={face_d} => {st_name}"

            vectors.append((t_ms, ear_i, mar_i, face_d, exp_st, comment))
            frame_idx += 1

    return vectors


def export_mips_asm(
    vectors: list[tuple[int, int, int, int, int, str]],
    out_path: Path | str,
    title: str = "HOST APPLICATION VECTORS",
    weights: tuple[int, int, int, int] | None = None,
    weight_src: str | None = None,
):
    """Xuất trọng số và mảng vector sang định dạng MIPS Assembly .data."""
    if weights is None or weight_src is None:
        dw1, dw2, dbias, dthresh, dsrc = load_weights_from_hex(DEFAULT_WEIGHTS_HEX)
        if weights is None:
            weights = (dw1, dw2, dbias, dthresh)
        if weight_src is None:
            weight_src = dsrc

    w1, w2, bias, thresh = weights
    num_frames = len(vectors)
    out_file = Path(out_path)
    lines = [
        "# ============================================================================",
        f"# {title}",
        "# Tu dong tao boi generate_vectors.py (Module MIPS - Driver Fatigue Detection)",
        f"# Nguon trong so: {weight_src}",
        f"# Trong so Logistic: W1={w1}, W2={w2}, BIAS={bias}, THRESHOLD={thresh}",
        f"# Tong so frames: {num_frames}",
        "# Dinh dang moi frame: timestamp_ms, ear_int, mar_int, face_detected, expected_state",
        "# ============================================================================",
        "",
        ".data",
        ".globl WEIGHT_W1",
        ".globl WEIGHT_W2",
        ".globl WEIGHT_BIAS",
        ".globl WEIGHT_THRESHOLD",
        ".globl NUM_FRAMES",
        ".globl TEST_VECTORS",
        "",
        f"WEIGHT_W1:        .word {w1}",
        f"WEIGHT_W2:        .word {w2}",
        f"WEIGHT_BIAS:      .word {bias}",
        f"WEIGHT_THRESHOLD: .word {thresh}",
        f"NUM_FRAMES:       .word {num_frames}",
        "",
        "TEST_VECTORS:",
    ]

    for idx, (t, ear, mar, face, exp, cmt) in enumerate(vectors):
        lines.append(f"    # [{idx:02d}] {cmt}")
        lines.append(f"    .word {t:8d}, {ear:6d}, {mar:6d}, {face:2d}, {exp:2d}")

    lines.append("")
    out_file.write_text("\n".join(lines), encoding="utf-8")
    print(f"[OK] Da xuat {num_frames} frames va trong so ({w1}, {w2}, {bias}, {thresh}) vao: {out_file}")


def main():
    base_dir = Path(__file__).resolve().parent
    default_hex = DEFAULT_WEIGHTS_HEX

    parser = argparse.ArgumentParser(description="Chuyen doi CSV AI sang test vector MIPS Assembly (khop Verilog)")
    parser.add_argument("--csv", type=str, help="Duong dan toi file CSV 6 cot cua AI")
    parser.add_argument("--weights", type=str, default=str(default_hex), help="Duong dan toi ai_weights.hex")
    parser.add_argument("--out", type=str, default="test_vectors_mips.asm", help="Duong dan file .asm dau ra")
    parser.add_argument("--golden", action="store_true", help="Xuat bo 34 Golden Frames kiem thu chuan")

    args = parser.parse_args()
    w1, w2, bias, thresh, weight_src = load_weights_from_hex(Path(args.weights))
    weights = (w1, w2, bias, thresh)

    if args.golden or not args.csv:
        out_file = (base_dir / args.out) if args.out == "test_vectors_mips.asm" else Path(args.out).resolve()
        print("[INFO] Dang tao bo 34 Golden Frames kiem thu chuan (khop Verilog AI Accelerator)...")
        vectors = build_golden_vectors(weights)
        export_mips_asm(
            vectors,
            out_file,
            "BO 34 GOLDEN FRAMES KIEM THU CHUAN (MIPS MARS 4.5)",
            weights=weights,
            weight_src=weight_src,
        )
    else:
        csv_file = Path(args.csv).resolve()
        if not csv_file.is_file():
            print(f"[ERROR] Khong tim thay file CSV: {csv_file}")
            sys.exit(1)
        out_file = Path(args.out).resolve()

        print(f"[INFO] Dang doc va phan tich file CSV: {csv_file.name}...")
        vectors = convert_csv_to_vectors(csv_file, weights)
        export_mips_asm(
            vectors,
            out_file,
            f"TEST VECTORS TRICH XUAT TU: {csv_file.name}",
            weights=weights,
            weight_src=weight_src,
        )


if __name__ == "__main__":
    main()
