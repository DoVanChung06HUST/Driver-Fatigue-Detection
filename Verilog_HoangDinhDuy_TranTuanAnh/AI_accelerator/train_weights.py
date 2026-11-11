r"""Huan luyen mo hinh Logistic Regression va xuat file trong so (ai_weights.hex)
cho khoi tang toc phan cung Verilog AI Accelerator.

Uu tien nguon du lieu:
  1) File CSV da gan nhan duoc truyen qua --csv <path>
  2) Cac file CSV ket qua tu AI_DoVanChung/detect.py trong outputs/ (*_ear_mar.csv)
  3) Du lieu hieu chuan mac dinh training_dataset.csv neu chua chay detect.py

Cach chay:
  python train_weights.py
  python train_weights.py --csv path\to\labeled.csv
  python train_weights.py --outputs-dir ..\..\outputs
"""

from __future__ import annotations

import argparse
import csv
import json
from pathlib import Path

import numpy as np
from sklearn.linear_model import LogisticRegression
from sklearn.metrics import accuracy_score, confusion_matrix
from sklearn.preprocessing import StandardScaler

ACCEL_DIR = Path(__file__).resolve().parent
PROJECT_DIR = ACCEL_DIR.parent.parent
DEFAULT_OUTPUTS_DIR = PROJECT_DIR / "outputs"
DEFAULT_BOOTSTRAP_CSV = ACCEL_DIR / "training_dataset.csv"
DEFAULT_TEST_VECTORS = PROJECT_DIR / "AI_DoVanChung" / "test_vectors.csv"
OUT_HEX_PATH = ACCEL_DIR / "ai_weights.hex"
OUT_INFO_PATH = ACCEL_DIR / "ai_weights_info.json"

SCALE_FACTOR = 1000.0  # Khop voi AI_DoVanChung/metrics.py (ear_int, mar_int)


def to_hex32(val: int) -> str:
    """Chuyen so nguyen co dau 32-bit sang chuoi 8 ky tu Hex (bu 2)."""
    return f"{val & 0xFFFFFFFF:08x}"


def load_labeled_csv(csv_path: Path):
    """Doc file CSV da co cot 'label' (0: NORMAL, 1: WARNING)."""
    X, y = [], []
    with csv_path.open("r", encoding="utf-8") as f:
        reader = csv.DictReader(f)
        for row in reader:
            ear_i = int(row["ear_int"])
            mar_i = int(row["mar_int"])
            if ear_i < 0 or mar_i < 0:
                continue
            X.append([ear_i / SCALE_FACTOR, mar_i / SCALE_FACTOR])
            y.append(int(row["label"]))
    return np.array(X, dtype=np.float64), np.array(y, dtype=np.int32)


def load_events_intervals(events_csv: Path) -> list[tuple[int, int]]:
    """Doc khoang thoi gian (start_ms, end_ms) tu *_events.csv."""
    intervals = []
    if not events_csv.is_file():
        return intervals
    with events_csv.open("r", encoding="utf-8") as f:
        for row in csv.DictReader(f):
            intervals.append((int(row["start_ms"]), int(row["end_ms"])))
    return intervals


def load_from_ai_outputs(outputs_dir: Path):
    """Doc du lieu tu outputs/*_ear_mar.csv do AI_DoVanChung/detect.py xuat ra."""
    if not outputs_dir.is_dir():
        return None, None, []

    csv_files = sorted(outputs_dir.glob("*_ear_mar.csv"))
    if not csv_files:
        return None, None, []

    X, y = [], []
    used_files = []
    for ear_mar_file in csv_files:
        stem = ear_mar_file.name.replace("_ear_mar.csv", "")
        events_file = outputs_dir / f"{stem}_events.csv"
        intervals = load_events_intervals(events_file)
        is_normal_clip = stem.lower().startswith("n_")

        used_files.append(ear_mar_file.name)
        with ear_mar_file.open("r", encoding="utf-8") as f:
            for row in csv.DictReader(f):
                face_det = int(row["face_detected"])
                ear_i = int(row["ear_int"])
                mar_i = int(row["mar_int"])
                ts = int(row["timestamp_ms"])
                if face_det != 1 or ear_i < 0 or mar_i < 0:
                    continue

                ear = ear_i / SCALE_FACTOR
                mar = mar_i / SCALE_FACTOR

                if is_normal_clip:
                    label = 0
                else:
                    in_event = any(s <= ts <= e for (s, e) in intervals)
                    label = 1 if (in_event or ear < 0.20 or mar > 0.50) else 0

                X.append([ear, mar])
                y.append(label)

    if len(X) == 0:
        return None, None, used_files
    return np.array(X, dtype=np.float64), np.array(y, dtype=np.int32), used_files


def evaluate_test_vectors(w1_int: int, w2_int: int, bias_int: int, thresh_int: int):
    """Kiem tra bo trong so da luong tu hoa voi AI_DoVanChung/test_vectors.csv."""
    if not DEFAULT_TEST_VECTORS.is_file():
        return []
    results = []
    with DEFAULT_TEST_VECTORS.open("r", encoding="utf-8") as f:
        for row in csv.DictReader(f):
            ts = int(row["timestamp_ms"])
            ear_i = int(row["ear_int"])
            mar_i = int(row["mar_int"])
            face = int(row["face_detected"])
            if face == 0 or ear_i < 0 or mar_i < 0:
                logit = 0
                status = "UNKNOWN"
            else:
                logit = w1_int * ear_i + w2_int * mar_i + bias_int
                status = "WARNING" if logit >= thresh_int else "NORMAL"
            results.append({
                "timestamp_ms": ts,
                "ear_int": ear_i,
                "mar_int": mar_i,
                "face_detected": face,
                "logit_z": logit,
                "predicted_status": status,
            })
    return results


def main():
    parser = argparse.ArgumentParser(description="Train Logistic Regression & export Verilog weights")
    parser.add_argument("--csv", type=Path, help="Path to labeled CSV (ear_int, mar_int, label)")
    parser.add_argument("--outputs-dir", type=Path, default=DEFAULT_OUTPUTS_DIR,
                        help="Directory containing *_ear_mar.csv from AI_DoVanChung")
    parser.add_argument("--C", type=float, default=50.0,
                        help="Inverse regularization strength for LogisticRegression")
    args = parser.parse_args()

    source_desc = ""
    if args.csv is not None:
        X, y = load_labeled_csv(args.csv)
        source_desc = f"Labeled CSV: {args.csv}"
    else:
        X, y, used = load_from_ai_outputs(args.outputs_dir)
        if X is not None:
            present = set(y.tolist())
            if len(present) == 2:
                source_desc = f"AI outputs ({len(used)} files): {', '.join(used)}"
            else:
                # Neu video chi co 1 lop (vd: video khong buon ngu 100% NORMAL),
                # giu nguyen du lieu that tu video va bo sung lop con thieu tu training_dataset.csv
                X_boot, y_boot = load_labeled_csv(DEFAULT_BOOTSTRAP_CSV)
                missing_cls = 1 if 0 in present else 0
                mask = (y_boot == missing_cls)
                X = np.vstack([X, X_boot[mask]])
                y = np.concatenate([y, y_boot[mask]])
                cls_name = "WARNING (1)" if missing_cls == 1 else "NORMAL (0)"
                source_desc = (f"AI outputs ({', '.join(used)}) + bo sung lop {cls_name} "
                               f"tu {DEFAULT_BOOTSTRAP_CSV.name}")
        else:
            X, y = load_labeled_csv(DEFAULT_BOOTSTRAP_CSV)
            source_desc = f"Calibration dataset (chua co outputs/ tu detect.py): {DEFAULT_BOOTSTRAP_CSV.name}"

    if len(X) == 0 or len(set(y)) < 2:
        raise RuntimeError("Tap du lieu khong du ca 2 lop (0 va 1) de huan luyen Logistic Regression.")

    # Chuan hoa dac trung khi train de EAR va MAR cong bang ve regularization,
    # sau do quy doi nguoc ve khong gian goc de phan cung MAC tinh truc tiep.
    scaler = StandardScaler()
    X_scaled = scaler.fit_transform(X)

    model = LogisticRegression(C=args.C, max_iter=2000, class_weight="balanced", random_state=42)
    model.fit(X_scaled, y)

    w_raw = model.coef_[0] / scaler.scale_
    b_raw = float(model.intercept_[0] - np.sum(model.coef_[0] * scaler.mean_ / scaler.scale_))
    w1_float = float(w_raw[0])
    w2_float = float(w_raw[1])
    b_float = b_raw

    # Luong tu hoa khop scale x1000 cua AI_DoVanChung/DATA_PROTOCOL.md
    # logit_z = W1_int * ear_int + W2_int * mar_int + BIAS_int (scale 10^6)
    w1_int = int(round(w1_float * 1000.0))
    w2_int = int(round(w2_float * 1000.0))
    bias_int = int(round(b_float * 1_000_000.0))
    thresh_int = 0  # sigma(z) >= 0.5 <=> z >= 0

    y_pred = model.predict(X_scaled)
    acc = float(accuracy_score(y, y_pred))
    cm = confusion_matrix(y, y_pred).tolist()

    # Kiem tra do chinh xac sau luong tu hoa so nguyen (khop phan cung Verilog)
    X_int = np.round(X * SCALE_FACTOR).astype(np.int64)
    y_pred_quant = ((w1_int * X_int[:, 0] + w2_int * X_int[:, 1] + bias_int) >= thresh_int).astype(np.int32)
    acc_quant = float(accuracy_score(y, y_pred_quant))
    cm_quant = confusion_matrix(y, y_pred_quant).tolist()

    # Ghi file .hex cho Verilog $readmemh
    hex_lines = [
        to_hex32(w1_int),
        to_hex32(w2_int),
        to_hex32(bias_int),
        to_hex32(thresh_int),
    ]
    OUT_HEX_PATH.write_text("\n".join(hex_lines) + "\n", encoding="utf-8")

    tv_results = evaluate_test_vectors(w1_int, w2_int, bias_int, thresh_int)

    info = {
        "source": source_desc,
        "samples_count": int(len(X)),
        "class_0_normal": int(np.sum(y == 0)),
        "class_1_warning": int(np.sum(y == 1)),
        "train_accuracy_float": round(acc, 4),
        "train_accuracy_quantized": round(acc_quant, 4),
        "confusion_matrix_quantized": cm_quant,
        "float_model": {
            "w1": w1_float,
            "w2": w2_float,
            "bias": b_float,
        },
        "quantized_verilog_int": {
            "W1": w1_int,
            "W2": w2_int,
            "BIAS": bias_int,
            "THRESHOLD": thresh_int,
        },
        "hex_file": OUT_HEX_PATH.name,
        "test_vectors_check": tv_results,
    }
    OUT_INFO_PATH.write_text(json.dumps(info, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")

    print("============================================================")
    print("HUAN LUYEN LOGISTIC REGRESSION & XUAT TRONG SO CHO VERILOG")
    print("============================================================")
    print(f"Nguon du lieu : {source_desc}")
    print(f"So mau        : {len(X)} (NORMAL={info['class_0_normal']}, WARNING={info['class_1_warning']})")
    print(f"Chinh xac (F) : {acc * 100:.2f}% | Quantized Int: {acc_quant * 100:.2f}% | CM: {cm_quant}")
    print(f"Float model   : w1 = {w1_float:.6f}, w2 = {w2_float:.6f}, b = {b_float:.6f}")
    print(f"Quantized Int : W1 = {w1_int}, W2 = {w2_int}, BIAS = {bias_int}, THRESHOLD = {thresh_int}")
    print(f"Da ghi file   : {OUT_HEX_PATH}")
    print(f"Chi tiet JSON : {OUT_INFO_PATH}")
    if tv_results:
        print("\nKiem tra nhanh tren AI_DoVanChung/test_vectors.csv:")
        for r in tv_results:
            print(f"  ts={r['timestamp_ms']:4d} | ear={r['ear_int']:3d}, mar={r['mar_int']:3d}, face={r['face_detected']} "
                  f"=> logit={r['logit_z']:9d} => {r['predicted_status']}")


if __name__ == "__main__":
    main()
