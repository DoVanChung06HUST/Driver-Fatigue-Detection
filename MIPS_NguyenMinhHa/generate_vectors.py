#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
generate_vectors.py
Module: MIPS Assembly
Dự án: Driver Fatigue Detection - Kien truc may tinh

Mô tả:
  Script đọc file CSV 6 cột từ module AI (hoặc tạo dữ liệu golden test),
  xử lý giá trị trống / -1, tự động tính toán expected_state theo giao thức
  đề xuất của Hà, và xuất ra định dạng mảng .word cho MIPS Assembly (.asm).

Cột CSV đầu vào (theo AI_DoVanChung/DATA_PROTOCOL.md):
  timestamp_ms, ear, mar, ear_int, mar_int, face_detected

Định dạng MIPS xuất ra:
  .word timestamp_ms, ear_int, mar_int, face_detected, expected_state
"""

from __future__ import annotations
import argparse
import csv
import sys
from pathlib import Path

# Các tham số theo STATE_PROTOCOL.md
EAR_THRESHOLD = 200
MAR_THRESHOLD = 500
MIN_DURATION_MS = 800
MAX_GAP_MS = 300

STATUS_NORMAL = 0
STATUS_WARNING = 1
STATUS_UNKNOWN = 2

# 25 Frames kiểm thử chuẩn (Golden Vectors)
GOLDEN_FRAMES = [
    # Case 1: Frame khởi tạo, tài xế bình thường
    (0, 277, 27, 1, STATUS_NORMAL, "Case 1: Khoi tao ban dau, binh thuong"),
    # Case 2: Kiểm tra biên không vi phạm
    (100, 200, 500, 1, STATUS_NORMAL, "Case 2: Bien EAR=200, MAR=500 -> NORMAL"),
    # Case 3: Chớp mắt ngắn (2 frame)
    (200, 199, 27, 1, STATUS_NORMAL, "Case 3: Chop mat dau chuoi (EAR=199 < 200) -> NORMAL"),
    (300, 280, 27, 1, STATUS_NORMAL, "Case 3: Chop mat ket thuc (EAR=280) -> Reset NORMAL"),
    # Case 4: Nhắm mắt kéo dài >= 800ms
    (500, 39, 27, 1, STATUS_NORMAL, "Case 4: Bat dau nham mat (dur=0ms) -> NORMAL"),
    (700, 39, 27, 1, STATUS_NORMAL, "Case 4: Nham mat lien tuc (dur=200ms) -> NORMAL"),
    (900, 39, 27, 1, STATUS_NORMAL, "Case 4: Nham mat lien tuc (dur=400ms) -> NORMAL"),
    (1100, 39, 27, 1, STATUS_NORMAL, "Case 4: Nham mat lien tuc (dur=600ms) -> NORMAL"),
    (1299, 39, 27, 1, STATUS_NORMAL, "Case 4: Bien thoi luong (dur=799ms < 800) -> NORMAL"),
    (1300, 39, 27, 1, STATUS_WARNING, "Case 4: Kich hoat WARNING (dur=800ms >= 800)"),
    (1400, 39, 27, 1, STATUS_WARNING, "Case 4: Duy tri WARNING (dur=900ms)"),
    (1500, 275, 27, 1, STATUS_NORMAL, "Case 4: Mat mo lai -> Reset ve NORMAL"),
    # Case 5: Ngáp kéo dài >= 800ms & Cả EAR+MAR cùng vi phạm
    (3000, 275, 501, 1, STATUS_NORMAL, "Case 5: Bien ngap MAR=501 (> 500, dur=0ms) -> NORMAL"),
    (3200, 275, 501, 1, STATUS_NORMAL, "Case 5: Ngap lien tuc (dur=200ms) -> NORMAL"),
    (3400, 275, 501, 1, STATUS_NORMAL, "Case 5: Ngap lien tuc (dur=400ms) -> NORMAL"),
    (3600, 275, 501, 1, STATUS_NORMAL, "Case 5: Ngap lien tuc (dur=600ms) -> NORMAL"),
    (3800, 275, 950, 1, STATUS_WARNING, "Case 5: Kich hoat WARNING do ngap (dur=800ms)"),
    (3900, 39, 950, 1, STATUS_WARNING, "Case 5: Ca EAR va MAR cung vi pham -> Duy tri WARNING"),
    # Case 6: Mất khuôn mặt và dữ liệu thiếu
    (4000, -1, -1, 0, STATUS_UNKNOWN, "Case 6: Mat khuon mat (face=0, -1/-1) -> UNKNOWN"),
    (4100, -1, 27, 1, STATUS_UNKNOWN, "Case 6: Du lieu thieu (face=1, ear=-1) -> UNKNOWN"),
    # Case 7: Vi phạm lại sau UNKNOWN (không cộng dồn)
    (4200, 39, 27, 1, STATUS_NORMAL, "Case 7: Vi pham sau UNKNOWN (chuoi moi, dur=0ms) -> NORMAL"),
    # Case 8: Timestamp không tăng
    (4200, 39, 27, 1, STATUS_UNKNOWN, "Case 8: Timestamp khong tang (t=4200 <= last=4200) -> UNKNOWN"),
    # Case 9: Biên Gap thời gian
    (5000, 39, 27, 1, STATUS_NORMAL, "Case 9: Khoi tao chuoi sau UNKNOWN (dur=0ms) -> NORMAL"),
    (5300, 39, 27, 1, STATUS_NORMAL, "Case 9: Bien Gap hop le (delta=300ms <= 300, dur=300ms) -> NORMAL"),
    (5601, 39, 27, 1, STATUS_NORMAL, "Case 9: Bien Gap vi pham (delta=301ms > 300) -> Huy cu, tinh moi dur=0ms -> NORMAL"),
]


class ProtocolEvaluator:
    """Mô phỏng máy trạng thái MIPS để tính expected_state tự động."""

    def __init__(self):
        self.streak_active = False
        self.start_ms = 0
        self.last_valid_ms = 0
        self.has_last_valid = False

    def evaluate(self, timestamp_ms: int, ear_int: int, mar_int: int, face_detected: int) -> int:
        # 1. Kiểm tra tính hợp lệ dữ liệu / mất mặt
        if face_detected <= 0 or ear_int < 0 or mar_int < 0:
            self.streak_active = False
            self.has_last_valid = False
            return STATUS_UNKNOWN

        # 2. Kiểm tra timestamp không tăng (t <= last_valid_ms)
        if self.has_last_valid and timestamp_ms <= self.last_valid_ms:
            self.streak_active = False
            self.has_last_valid = False
            return STATUS_UNKNOWN

        # 3. Kiểm tra Gap (> 300 ms)
        if self.has_last_valid and (timestamp_ms - self.last_valid_ms > MAX_GAP_MS):
            self.streak_active = False

        # 4. Đánh giá điều kiện vi phạm ứng viên
        is_violation = (ear_int < EAR_THRESHOLD) or (mar_int > MAR_THRESHOLD)

        if not is_violation:
            self.streak_active = False
            self.has_last_valid = True
            self.last_valid_ms = timestamp_ms
            return STATUS_NORMAL
        else:
            if not self.streak_active:
                self.streak_active = True
                self.start_ms = timestamp_ms

            duration = timestamp_ms - self.start_ms
            self.has_last_valid = True
            self.last_valid_ms = timestamp_ms

            if duration >= MIN_DURATION_MS:
                return STATUS_WARNING
            else:
                return STATUS_NORMAL


def parse_int_field(val: str, default: int = -1) -> int:
    """Chuyển đổi chuỗi CSV sang số nguyên an toàn, hỗ trợ ô rỗng."""
    s = val.strip()
    if not s:
        return default
    try:
        return int(float(s))
    except ValueError:
        return default


def convert_csv_to_vectors(csv_path: Path) -> list[tuple[int, int, int, int, int, str]]:
    """Đọc CSV 6 cột và tính expected_state cho từng frame."""
    evaluator = ProtocolEvaluator()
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

            # timestamp_ms, ear, mar, ear_int, mar_int, face_detected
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


def export_mips_asm(vectors: list[tuple[int, int, int, int, int, str]], out_path: Path, title: str):
    """Xuất mảng vector sang định dạng MIPS Assembly .data."""
    num_frames = len(vectors)
    lines = [
        "# ============================================================================",
        f"# {title}",
        "# Tu dong tao boi generate_vectors.py (Module MIPS - Driver Fatigue Detection)",
        f"# Tong so frames: {num_frames}",
        "# Dinh dang moi frame: timestamp_ms, ear_int, mar_int, face_detected, expected_state",
        "# ============================================================================",
        "",
        ".data",
        ".globl NUM_FRAMES",
        ".globl TEST_VECTORS",
        "",
        f"NUM_FRAMES:   .word {num_frames}",
        "",
        "TEST_VECTORS:",
    ]

    for idx, (t, ear, mar, face, exp, cmt) in enumerate(vectors):
        lines.append(f"    # [{idx:02d}] {cmt}")
        lines.append(f"    .word {t:8d}, {ear:6d}, {mar:6d}, {face:2d}, {exp:2d}")

    lines.append("")
    out_path.write_text("\n".join(lines), encoding="utf-8")
    print(f"[OK] Da xuat {num_frames} frames vao: {out_path}")


def main():
    parser = argparse.ArgumentParser(description="Chuyen doi CSV AI sang test vector MIPS Assembly")
    parser.add_argument("--csv", type=str, help="Duong dan toi file CSV 6 cot cua AI")
    parser.add_argument("--out", type=str, default="test_vectors_mips.asm", help="Duong dan file .asm dau ra")
    parser.add_argument("--golden", action="store_true", help="Xuat bo 25 frames kiem thu chuan (Golden Test Vectors)")

    args = parser.parse_args()
    base_dir = Path(__file__).resolve().parent

    if args.golden or not args.csv:
        out_file = (base_dir / args.out) if args.out == "test_vectors_mips.asm" else Path(args.out).resolve()
        print("[INFO] Dang tao bo 25 Golden Frames kiem thu chuan...")
        export_mips_asm(GOLDEN_FRAMES, out_file, "BO 25 GOLDEN FRAMES KIEM THU CHUAN (MIPS MARS 4.5)")
    else:
        csv_file = Path(args.csv).resolve()
        if not csv_file.is_file():
            print(f"[ERROR] Khong tim thay file CSV: {csv_file}")
            sys.exit(1)
        out_file = Path(args.out).resolve()

        print(f"[INFO] Dang doc va phan tich file CSV: {csv_file.name}...")
        vectors = convert_csv_to_vectors(csv_file)
        export_mips_asm(vectors, out_file, f"TEST VECTORS TRICH XUAT TU: {csv_file.name}")


if __name__ == "__main__":
    main()
