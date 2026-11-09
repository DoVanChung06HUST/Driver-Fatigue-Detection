"""Tong hop CSV va ve bieu do EAR/MAR theo thoi gian.

Run from project root:
  python AI_DoVanChung/analyze_results.py
  python AI_DoVanChung/analyze_results.py --file outputs/d_1_ear_mar.csv
  python AI_DoVanChung/analyze_results.py --no-plot

Outputs:
  outputs/analysis_summary.csv
  outputs/reports/<video>_timeline.png
  outputs/reports/<video>_events_review.csv

IMPORTANT: KQ la quality/feature stats, NOT validated fatigue-classification accuracy.
"""

from __future__ import annotations

import argparse
import csv
import math
from pathlib import Path
from statistics import mean, median

from metrics import create_detectors

PROJECT_DIR = Path(__file__).resolve().parent.parent
OUTPUT_DIR = PROJECT_DIR / "outputs"
REPORT_DIR = OUTPUT_DIR / "reports"
SUMMARY_COLUMNS = ["source", "frames", "detected", "missing", "detection_rate_percent",
                   "ear_mean", "ear_median", "ear_min", "ear_max",
                   "mar_mean", "mar_median", "mar_min", "mar_max",
                   "low_ear_candidates", "high_mar_candidates"]
EVENT_COLUMNS = ["event", "start_ms", "end_ms", "duration_ms",
                 "threshold", "min_duration_ms"]


def float_or_none(value):
    if value is None or not str(value).strip():
        return None
    try:
        number = float(value)
    except ValueError:
        return None
    if not math.isfinite(number) or number < 0:
        return None
    return number


def summarize_csv(path: Path):
    frames = detected = 0
    ears, mars = [], []
    times, ear_series, mar_series = [], [], []
    eye_detector, mouth_detector = create_detectors()

    with path.open("r", encoding="utf-8-sig", newline="") as f:
        reader = csv.DictReader(f)
        needed = {"timestamp_ms", "ear", "mar", "face_detected"}
        if not needed.issubset(reader.fieldnames or []):
            raise ValueError(f"File {path.name} thieu cot: {needed - set(reader.fieldnames or [])}")
        last_timestamp = -1
        for row in reader:
            try:
                timestamp = int(float(row["timestamp_ms"]))
                found = int(row["face_detected"]) == 1
            except (ValueError, TypeError) as exc:
                raise ValueError(f"Invalid timestamp/flag in {path.name}, row {frames+2}") from exc
            if timestamp <= last_timestamp:
                raise ValueError(f"Timestamp must increase: {path.name}, row {frames+2}")
            last_timestamp = timestamp
            ear = float_or_none(row.get("ear")) if found else None
            mar = float_or_none(row.get("mar")) if found else None
            frames += 1
            detected += int(found)
            if ear is not None:
                ears.append(ear)
            if mar is not None:
                mars.append(mar)
            times.append(timestamp / 1000.0)
            ear_series.append(ear if ear is not None else math.nan)
            mar_series.append(mar if mar is not None else math.nan)
            eye_detector.update(timestamp, ear, found)
            mouth_detector.update(timestamp, mar, found)

    eye_detector.finish()
    mouth_detector.finish()

    def stat(items, kind):
        if not items:
            return ""
        return round(kind(items), 5)

    result = {
        "source": path.name,
        "frames": frames, "detected": detected, "missing": frames - detected,
        "detection_rate_percent": round(100 * detected / frames, 2) if frames else 0,
        "ear_mean": stat(ears, mean), "ear_median": stat(ears, median),
        "ear_min": stat(ears, min), "ear_max": stat(ears, max),
        "mar_mean": stat(mars, mean), "mar_median": stat(mars, median),
        "mar_min": stat(mars, min), "mar_max": stat(mars, max),
        "low_ear_candidates": len(eye_detector.events),
        "high_mar_candidates": len(mouth_detector.events),
    }
    events = sorted(eye_detector.events + mouth_detector.events,
                    key=lambda e: (e.start_ms, e.event))
    return result, events, (times, ear_series, mar_series)


def save_events(events, path: Path):
    with path.open("w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=EVENT_COLUMNS)
        writer.writeheader()
        for event in events:
            writer.writerow({field: getattr(event, field) for field in EVENT_COLUMNS})


def save_plot(times, ears, mars, outfile, name):
    try:
        import matplotlib
        matplotlib.use("Agg")
        import matplotlib.pyplot as plt
    except ImportError:
        print("[WARN] Matplotlib chua cai. Chay: python -m pip install matplotlib")
        return False

    fig, ax = plt.subplots(figsize=(11, 4.8))
    ax.plot(times, ears, label="EAR", linewidth=1.2)
    ax.plot(times, mars, label="MAR", linewidth=1.2)
    ax.axhline(0.20, linestyle="--", linewidth=1, label="EAR demo threshold 0.20")
    ax.axhline(0.50, linestyle=":", linewidth=1, label="MAR demo threshold 0.50")
    ax.set(title=f"EAR / MAR timeline - {name}", xlabel="Video time (seconds)",
           ylabel="Ratio")
    ax.grid(True, alpha=0.25)
    ax.legend(loc="best")
    fig.tight_layout()
    fig.savefig(outfile, dpi=155)
    plt.close(fig)
    return True


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--file", type=str, default=None,
                        help="CSV file, default: all ear_mar CSVs in outputs")
    parser.add_argument("--no-plot", action="store_true")
    args = parser.parse_args()

    if args.file:
        path = Path(args.file)
        if not path.is_absolute():
            path = PROJECT_DIR / path
        csv_files = [path]
    else:
        csv_files = sorted(OUTPUT_DIR.glob("*_ear_mar.csv"))
        webcam_csv = OUTPUT_DIR / "ear_mar.csv"
        if webcam_csv.is_file():
            csv_files.append(webcam_csv)

    if not csv_files:
        print(f"Chua co CSV trong {OUTPUT_DIR}. Hay chay detect.py truoc.")
        return

    REPORT_DIR.mkdir(parents=True, exist_ok=True)
    summaries = []
    for file in csv_files:
        if not file.is_file():
            print(f"Bo qua file khong ton tai: {file}")
            continue
        info, events, series = summarize_csv(file)
        summaries.append(info)
        print(f"{file.name}: {info['frames']} frames, "
              f"face {info['detection_rate_percent']}%, "
              f"low-EAR candidates={len([e for e in events if e.event=='low_EAR_candidate'])}, "
              f"high-MAR candidates={len([e for e in events if e.event=='high_MAR_candidate'])}")
        name = file.stem
        save_events(events, REPORT_DIR / f"{name}_events_review.csv")
        if not args.no_plot:
            if save_plot(*series, REPORT_DIR / f"{name}_timeline.png", file.name):
                print(f"  Plot: reports/{name}_timeline.png")

    if summaries:
        summary_path = OUTPUT_DIR / "analysis_summary.csv"
        with summary_path.open("w", newline="", encoding="utf-8") as f:
            writer = csv.DictWriter(f, fieldnames=SUMMARY_COLUMNS)
            writer.writeheader()
            writer.writerows(summaries)
        print(f"\nSummary: {summary_path}")
        print("Note: detection rate != classification accuracy; events are not validated fatigue labels.")


if __name__ == "__main__":
    main()
