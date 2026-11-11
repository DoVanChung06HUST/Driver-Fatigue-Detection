r"""Dua bat ky file CSV nao tu AI_DoVanChung (*_ear_mar.csv hoac test_vectors.csv)
chay qua mach phan cung Verilog AI Accelerator (iverilog + vvp).

Cach dung:
  python analyze_csv_hw.py
  python analyze_csv_hw.py --csv ..\..\outputs\n_1_ear_mar.csv
  python analyze_csv_hw.py --csv ..\..\AI_DoVanChung\test_vectors.csv
"""

from __future__ import annotations

import argparse
import csv
import subprocess
import sys
from pathlib import Path

ACCEL_DIR = Path(__file__).resolve().parent
PROJECT_DIR = ACCEL_DIR.parent.parent
SIM_DIR = ACCEL_DIR / "sim"
DEFAULT_OUTPUTS = PROJECT_DIR / "outputs"
DEFAULT_TEST_VECTORS = PROJECT_DIR / "AI_DoVanChung" / "test_vectors.csv"


def to_hex32(val: int) -> str:
    return f"{val & 0xFFFFFFFF:08x}"


def pick_default_csv() -> Path:
    if DEFAULT_OUTPUTS.is_dir():
        candidates = sorted(DEFAULT_OUTPUTS.glob("*_ear_mar.csv"),
                            key=lambda p: p.stat().st_mtime, reverse=True)
        if candidates:
            return candidates[0]
    return DEFAULT_TEST_VECTORS


def main():
    parser = argparse.ArgumentParser(description="Run CSV feature vectors through Verilog AI Accelerator")
    parser.add_argument("--csv", type=Path, help="Input 6-column CSV from AI_DoVanChung")
    args = parser.parse_args()

    csv_path = args.csv.resolve() if args.csv else pick_default_csv()
    if not csv_path.is_file():
        raise FileNotFoundError(f"Khong tim thay file CSV: {csv_path}")

    SIM_DIR.mkdir(parents=True, exist_ok=True)
    if not (ACCEL_DIR / "ai_weights.hex").is_file():
        print("[0/3] Chua co ai_weights.hex, dang chay train_weights.py...")
        subprocess.run([sys.executable, "train_weights.py"], cwd=ACCEL_DIR, check=True)

    mem_lines = []
    num_frames = 0
    with csv_path.open("r", encoding="utf-8") as f:
        for row in csv.DictReader(f):
            ts = int(row["timestamp_ms"])
            ear_i = int(row["ear_int"])
            mar_i = int(row["mar_int"])
            face = int(row["face_detected"])
            mem_lines.extend([
                to_hex32(ts),
                to_hex32(ear_i),
                to_hex32(mar_i),
                to_hex32(face),
            ])
            num_frames += 1

    if num_frames == 0:
        raise RuntimeError(f"File CSV rong: {csv_path}")

    mem_path = SIM_DIR / "csv_vectors.mem"
    mem_path.write_text("\n".join(mem_lines) + "\n", encoding="utf-8")

    vvp_path = SIM_DIR / "csv_stream.vvp"
    compile_cmd = [
        "iverilog", "-Wall", "-g2001",
        f"-DNUM_FRAMES={num_frames}",
        "-o", str(vvp_path),
        "ai_mac_unit.v",
        "ai_classifier.v",
        "ai_temporal_filter.v",
        "ai_accelerator_top.v",
        "tb_csv_stream.v",
    ]
    print(f"[1/3] Nap {num_frames} frames tu: {csv_path.name}")
    subprocess.run(compile_cmd, cwd=ACCEL_DIR, check=True)

    print("[2/3] Chay phan tich tren mach phan cung Verilog...")
    subprocess.run(["vvp", str(vvp_path)], cwd=ACCEL_DIR, check=True)


if __name__ == "__main__":
    main()
