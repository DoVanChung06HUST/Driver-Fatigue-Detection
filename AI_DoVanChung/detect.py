from __future__ import annotations

import argparse
import csv
import json
import math
import time
from pathlib import Path

import cv2
import mediapipe as mp
import numpy as np

from metrics import (LEFT_EYE, RIGHT_EYE, MOUTH, SCALE_FACTOR,
                     calculate_ear, calculate_mar, create_detectors,
                     to_fixed_point)

# ======================= CAU HINH CAN SUA ========================
INPUT_MODE = "video"        # "video" / "camera"
VIDEO_FILENAME = "d_1.mp4"  # Ten file trong samples/: vi du n_100.mp4
CAMERA_INDEX = 0
MAX_DISPLAY_WIDTH = 1000
MAX_DISPLAY_HEIGHT = 680
DRAW_LANDMARKS = True

# NGUONG DE MINH HOA SU KIEN (khong phai nguong chan doan buon ngu)
EAR_THRESHOLD = 0.20
MAR_THRESHOLD = 0.50
EYE_MIN_DURATION_MS = 800
MOUTH_MIN_DURATION_MS = 800
MAX_MEASUREMENT_GAP_MS = 300
# ================================================================

PROJECT_DIR = Path(__file__).resolve().parent.parent
AI_DIR = Path(__file__).resolve().parent
MODEL_PATH = AI_DIR / "face_landmarker.task"
SAMPLES_DIR = PROJECT_DIR / "samples"
OUTPUT_DIR = PROJECT_DIR / "outputs"
EVIDENCE_DIR = PROJECT_DIR / "evidence"
WINDOW_NAME = "Driver Fatigue Detection - Chung (AI)"
VIDEO_EXTENSIONS = {".mp4", ".avi", ".mov", ".mkv", ".webm"}
CSV_FIELDS = ["timestamp_ms", "ear", "mar", "ear_int", "mar_int", "face_detected"]
EVENT_FIELDS = ["event", "start_ms", "end_ms", "duration_ms",
                "threshold", "min_duration_ms"]


def parse_args():
    parser = argparse.ArgumentParser(description="AI feature extraction for driver monitoring")
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--camera", action="store_true", help="Use webcam")
    source.add_argument("--video", type=str, help="MP4 name in samples/ or absolute path")
    source.add_argument("--batch", action="store_true", help="Analyze every video in samples/")
    parser.add_argument("--no-window", action="store_true", help="Do not open GUI window (fast)")
    parser.add_argument("--save-video", action="store_true", help="Save annotated MP4 in outputs/")
    parser.add_argument("--hide-landmarks", action="store_true", help="Hide landmark dots")
    return parser.parse_args()


def resolve_video(name: str) -> Path:
    path = Path(name).expanduser()
    if not path.is_absolute():
        path = SAMPLES_DIR / path if path.parent == Path(".") else PROJECT_DIR / path
    path = path.resolve()
    if not path.is_file():
        raise FileNotFoundError(f"Video khong ton tai: {path}")
    return path


def fit_frame(frame, max_w: int, max_h: int):
    h, w = frame.shape[:2]
    scale = min(1.0, max_w / w, max_h / h)
    if scale >= 1.0:
        return frame.copy()
    size = (max(1, round(w * scale)), max(1, round(h * scale)))
    return cv2.resize(frame, size, interpolation=cv2.INTER_AREA)


def draw_points(display, landmarks):
    """Ve landmark sau khi thu nho de luon thay duoc point 2 pixel."""
    h, w = display.shape[:2]
    for point in landmarks:
        x, y = round(point.x * w), round(point.y * h)
        if 0 <= x < w and 0 <= y < h:
            cv2.circle(display, (x, y), 2, (0, 255, 60), -1)
    for indices, color in ((LEFT_EYE + RIGHT_EYE, (255, 150, 0)),
                           (MOUTH, (60, 60, 255))):
        for index in indices:
            p = landmarks[index]
            x, y = round(p.x * w), round(p.y * h)
            if 0 <= x < w and 0 <= y < h:
                cv2.circle(display, (x, y), 3, color, -1)


def draw_panel(image, info: dict, eye_is_long: bool, mouth_is_long: bool):
    """Sidebar rieng, khong che mat tai xe. Gioi han cua so vua man hinh."""
    h, w = image.shape[:2]
    sidebar_w = 305
    canvas = np.zeros((max(h, 355), w + sidebar_w, 3), dtype=np.uint8)
    canvas[:] = (23, 25, 28)
    canvas[:h, :w] = image
    x0 = w + 15
    yellow = (0, 220, 255)
    cyan = (255, 225, 70)
    green = (60, 230, 80)
    red = (70, 80, 250)
    white = (235, 235, 235)

    def write(text, y, color=white, scale=0.53):
        cv2.putText(canvas, text, (x0, y), cv2.FONT_HERSHEY_SIMPLEX,
                    scale, color, 1, cv2.LINE_AA)

    write("DRIVER FATIGUE - AI", 34, cyan, 0.56)
    write(info["source"][:33], 63, white, 0.42)
    write("FACE: DETECTED" if info["face"] else "FACE: NOT FOUND",
          104, green if info["face"] else red)
    write(f"LEFT EAR:  {info['left_ear']:.3f}" if info["left_ear"] is not None
          else "LEFT EAR:  N/A", 142, cyan)
    write(f"RIGHT EAR: {info['right_ear']:.3f}" if info["right_ear"] is not None
          else "RIGHT EAR: N/A", 170, cyan)
    write(f"AVG EAR:   {info['ear']:.3f}" if info["ear"] is not None
          else "AVG EAR:   N/A", 198, yellow)
    write(f"MAR:       {info['mar']:.3f}" if info["mar"] is not None
          else "MAR:       N/A", 226, red)
    write("LOW EAR:  CANDIDATE" if eye_is_long else "LOW EAR:  ---", 265,
          yellow if eye_is_long else white, 0.48)
    write("HIGH MAR: CANDIDATE" if mouth_is_long else "HIGH MAR: ---", 290,
          yellow if mouth_is_long else white, 0.48)
    write("Events are NOT diagnoses", 316, (130, 150, 230), 0.40)
    write("Q=Quit  S=Screenshot", 340, (170, 170, 170), 0.43)
    return canvas


def make_options():
    return mp.tasks.vision.FaceLandmarkerOptions(
        base_options=mp.tasks.BaseOptions(model_asset_path=str(MODEL_PATH)),
        running_mode=mp.tasks.vision.RunningMode.VIDEO,
        num_faces=1,
        min_face_detection_confidence=0.5,
        min_face_presence_confidence=0.5,
        min_tracking_confidence=0.5,
    )


def write_summary(out_path, summary):
    with out_path.open("w", encoding="utf-8") as f:
        json.dump(summary, f, indent=2, ensure_ascii=False)


def process_source(source: Path | None, no_window=False,
                   save_video=False, hide_landmarks=False):
    """Source=None la webcam; source=Path la file video."""
    video_mode = source is not None
    src_name = source.name if video_mode else "webcam"
    file_prefix = source.stem if video_mode else "ear_mar"  # naming below
    base = file_prefix if video_mode else "webcam"
    csv_path = OUTPUT_DIR / (f"{file_prefix}_ear_mar.csv" if video_mode else "ear_mar.csv")
    events_path = OUTPUT_DIR / f"{base}_events.csv"
    summary_path = OUTPUT_DIR / f"{base}_summary.json"
    annotated_path = OUTPUT_DIR / f"{base}_annotated.mp4"

    if video_mode:
        cap = cv2.VideoCapture(str(source))
    else:
        cap = cv2.VideoCapture(CAMERA_INDEX, cv2.CAP_DSHOW)
        if not cap.isOpened():
            cap.release()
            cap = cv2.VideoCapture(CAMERA_INDEX)
    if not cap.isOpened():
        cap.release()
        raise RuntimeError(f"Khong mo duoc input: {src_name}")

    source_fps = float(cap.get(cv2.CAP_PROP_FPS))
    if not math.isfinite(source_fps) or not 1 <= source_fps <= 240:
        source_fps = 30.0
    start_monotonic = time.monotonic()
    last_timestamp = -1
    pts_origin_ms = None
    frames = detected = missing = 0
    ear_detector, mouth_detector = create_detectors(
        EAR_THRESHOLD, MAR_THRESHOLD,
        EYE_MIN_DURATION_MS, MOUTH_MIN_DURATION_MS,
        MAX_MEASUREMENT_GAP_MS,
    )
    video_writer = None

    print(f"\n[AI] Input: {src_name}")
    print(f"[AI] CSV:   {csv_path}")
    print(f"[AI] Events: {events_path}")
    print("[AI] Q=thoat, S=luu anh; khong co ket luan buon ngu tu dong.")

    try:
        with (mp.tasks.vision.FaceLandmarker.create_from_options(make_options()) as detector,
              csv_path.open("w", newline="", encoding="utf-8") as output_file):
            writer = csv.DictWriter(output_file, fieldnames=CSV_FIELDS)
            writer.writeheader()

            while True:
                started = time.monotonic()
                ok, frame = cap.read()
                if not ok:
                    break

                if not video_mode:
                    frame = cv2.flip(frame, 1)
                frame_h, frame_w = frame.shape[:2]
                if video_mode:
                    # OpenCV presentation timestamp (if supplied); otherwise CFR fallback.
                    pts = cap.get(cv2.CAP_PROP_POS_MSEC)
                    approx_ms = round(frames * 1000.0 / source_fps)
                    if frames == 0:
                        timestamp_ms = 0
                        pts_origin_ms = pts if math.isfinite(pts) and pts >= 0 else None
                    elif (pts_origin_ms is not None and math.isfinite(pts)
                          and pts > pts_origin_ms
                          and 0 < pts - pts_origin_ms - last_timestamp < 1000):
                        timestamp_ms = round(pts - pts_origin_ms)
                    else:
                        timestamp_ms = approx_ms
                else:
                    timestamp_ms = int((time.monotonic() - start_monotonic) * 1000)
                timestamp_ms = max(last_timestamp + 1, timestamp_ms)
                last_timestamp = timestamp_ms

                # BGR -> RGB va nhan dien.
                rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
                mp_image = mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb)
                result = detector.detect_for_video(mp_image, timestamp_ms)
                face_found = bool(result.face_landmarks)
                left_ear = right_ear = ear = mar = None
                landmarks = None
                if face_found:
                    detected += 1
                    landmarks = result.face_landmarks[0]
                    left_ear = calculate_ear(landmarks, LEFT_EYE, frame_w, frame_h)
                    right_ear = calculate_ear(landmarks, RIGHT_EYE, frame_w, frame_h)
                    if left_ear is not None and right_ear is not None:
                        ear = (left_ear + right_ear) / 2
                    mar = calculate_mar(landmarks, frame_w, frame_h)
                else:
                    missing += 1

                eye_alert = ear_detector.update(timestamp_ms, ear, face_found)
                mouth_alert = mouth_detector.update(timestamp_ms, mar, face_found)
                writer.writerow({
                    "timestamp_ms": timestamp_ms,
                    "ear": f"{ear:.4f}" if ear is not None else "",
                    "mar": f"{mar:.4f}" if mar is not None else "",
                    "ear_int": to_fixed_point(ear),
                    "mar_int": to_fixed_point(mar),
                    "face_detected": int(face_found),
                })
                frames += 1

                if no_window and not save_video:
                    continue

                # Lay point theo toa do frame hiển thi, KHONG thay doi toa do tinh EAR/MAR.
                display = fit_frame(frame, max(200, MAX_DISPLAY_WIDTH - 305),
                                    MAX_DISPLAY_HEIGHT)
                if DRAW_LANDMARKS and not hide_landmarks and landmarks is not None:
                    draw_points(display, landmarks)
                info = {
                    "source": src_name, "face": face_found,
                    "left_ear": left_ear, "right_ear": right_ear,
                    "ear": ear, "mar": mar,
                }
                canvas = draw_panel(display, info, eye_alert, mouth_alert)

                if save_video:
                    # MP4 codecs typically require even frame dimensions.
                    out_h0, out_w0 = canvas.shape[:2]
                    if out_h0 % 2 or out_w0 % 2:
                        canvas_to_save = cv2.copyMakeBorder(
                            canvas, 0, out_h0 % 2, 0, out_w0 % 2,
                            cv2.BORDER_CONSTANT, value=(23, 25, 28),
                        )
                    else:
                        canvas_to_save = canvas
                    if video_writer is None:
                        out_h, out_w = canvas_to_save.shape[:2]
                        video_writer = cv2.VideoWriter(
                            str(annotated_path), cv2.VideoWriter_fourcc(*"mp4v"),
                            source_fps if video_mode else 20.0, (out_w, out_h),
                        )
                        if not video_writer.isOpened():
                            raise RuntimeError("Khong tao duoc video MP4 dau ra")
                    video_writer.write(canvas_to_save)

                if not no_window:
                    cv2.imshow(WINDOW_NAME, canvas)
                    if video_mode:
                        elapsed = (time.monotonic() - started) * 1000
                        delay = max(1, round(1000.0 / source_fps - elapsed))
                    else:
                        delay = 1
                    key = cv2.waitKey(delay) & 0xFF
                    if key in (ord("q"), ord("Q"), 27):
                        break
                    if key in (ord("s"), ord("S")):
                        EVIDENCE_DIR.mkdir(parents=True, exist_ok=True)
                        shot = EVIDENCE_DIR / f"{base}_{timestamp_ms}.png"
                        cv2.imwrite(str(shot), canvas)
                        print(f"[AI] Screenshot: {shot}")

    finally:
        ear_detector.finish()
        mouth_detector.finish()
        cap.release()
        if video_writer is not None:
            video_writer.release()
        if not no_window:
            cv2.destroyAllWindows()

    all_events = sorted(ear_detector.events + mouth_detector.events,
                        key=lambda e: (e.start_ms, e.event))
    with events_path.open("w", newline="", encoding="utf-8") as f:
        ewriter = csv.DictWriter(f, fieldnames=EVENT_FIELDS)
        ewriter.writeheader()
        for ev in all_events:
            ewriter.writerow({k: getattr(ev, k) for k in EVENT_FIELDS})

    summary = {
        "source": src_name, "mode": "video" if video_mode else "camera",
        "frames_processed": frames, "face_detected_frames": detected,
        "face_missing_frames": missing,
        "face_detection_rate_percent": round(100 * detected / frames, 2) if frames else 0.0,
        "timeline_end_ms": last_timestamp if frames else 0,
        "scale_factor": SCALE_FACTOR,
        "missing_value": -1,
        "candidate_event_count": len(all_events),
        "candidate_low_EAR_events": len(ear_detector.events),
        "candidate_high_MAR_events": len(mouth_detector.events),
        "thresholds_are_provisional": True,
        "ear_threshold": EAR_THRESHOLD,
        "mar_threshold": MAR_THRESHOLD,
        "min_eye_duration_ms": EYE_MIN_DURATION_MS,
        "min_mouth_duration_ms": MOUTH_MIN_DURATION_MS,
        "note": "Events are preliminary feature patterns, NOT validated drowsiness diagnoses",
    }
    write_summary(summary_path, summary)
    print(f"[AI] Frames={frames} Detected={detected} Missing={missing}")
    print(f"[AI] Saved CSV: {csv_path}")
    print(f"[AI] Candidate events: {events_path} ({len(all_events)})")
    print(f"[AI] Summary: {summary_path}")
    if video_writer is not None:
        print(f"[AI] Annotated video: {annotated_path}")
    return summary


def main():
    args = parse_args()
    if not MODEL_PATH.is_file() or MODEL_PATH.stat().st_size == 0:
        raise FileNotFoundError(
            f"Khong tim thay face_landmarker.task tai {MODEL_PATH}. "
            "Copy model da tai vao thu muc AI_DoVanChung/."
        )
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

    if args.batch:
        videos = sorted(f for f in SAMPLES_DIR.iterdir()
                        if f.is_file() and f.suffix.lower() in VIDEO_EXTENSIONS) if SAMPLES_DIR.is_dir() else []
        if not videos:
            raise FileNotFoundError(f"Khong co video trong {SAMPLES_DIR}")
        summaries = []
        for path in videos:
            summaries.append(process_source(path, no_window=True,
                                            save_video=args.save_video,
                                            hide_landmarks=args.hide_landmarks))
        print(f"\n[AI] Hoan thanh {len(summaries)} video trong samples/")
        return

    camera_mode = args.camera or (not args.video and INPUT_MODE.lower() == "camera")
    source = None if camera_mode else resolve_video(args.video or VIDEO_FILENAME)
    process_source(source, no_window=args.no_window,
                   save_video=args.save_video,
                   hide_landmarks=args.hide_landmarks)


if __name__ == "__main__":
    main()
