import argparse
import csv
import math
import time
from pathlib import Path

import cv2
import mediapipe as mp


# ================== CAU HINH: CHI CAN DOI O DAY ==================
INPUT_MODE = "camera"            # "video" hoac "camera"
VIDEO_FILENAME = "d_1.mp4"      # File nam trong thu muc samples/
MAX_DISPLAY_WIDTH = 900         # Gioi han kich thuoc cua so
MAX_DISPLAY_HEIGHT = 650
SCALE_FACTOR = 1000             # He so chuyen EAR/MAR sang so nguyen
# ================================================================

PROJECT_DIR = Path(__file__).resolve().parent.parent
MODEL_PATH = Path(__file__).resolve().parent / "face_landmarker.task"
SAMPLES_DIR = PROJECT_DIR / "samples"
OUTPUT_DIR = PROJECT_DIR / "outputs"

LEFT_EYE = (33, 160, 158, 133, 153, 144)
RIGHT_EYE = (362, 385, 387, 263, 373, 380)
MOUTH_POINTS = (78, 308, 81, 178, 13, 14, 311, 402)
WINDOW_NAME = "Driver Fatigue Detection - Chung"


def pixel_point(landmarks, index, width, height):
    p = landmarks[index]
    return (p.x * width, p.y * height)


def calculate_ear(landmarks, eye_indices, width, height):
    points = [pixel_point(landmarks, i, width, height) for i in eye_indices]
    vertical_1 = math.dist(points[1], points[5])
    vertical_2 = math.dist(points[2], points[4])
    horizontal = math.dist(points[0], points[3])
    if horizontal < 1e-6:
        return None
    return (vertical_1 + vertical_2) / (2.0 * horizontal)


def to_fixed_point(value):
    if value is None:
        return -1
    return int(value * SCALE_FACTOR + 0.5)


def calculate_mar(landmarks, width, height):
    def distance(a, b):
        return math.dist(
            pixel_point(landmarks, a, width, height),
            pixel_point(landmarks, b, width, height),
        )

    horizontal = distance(78, 308)
    if horizontal < 1e-6:
        return None
    return (distance(81, 178) + distance(13, 14) + distance(311, 402)) / (2 * horizontal)


def draw_landmarks(frame, landmarks, width, height):
    for p in landmarks:
        x, y = int(p.x * width), int(p.y * height)
        if 0 <= x < width and 0 <= y < height:
            cv2.circle(frame, (x, y), 2, (0, 255, 0), -1)

    for i in LEFT_EYE + RIGHT_EYE:
        x, y = pixel_point(landmarks, i, width, height)
        if 0 <= x < width and 0 <= y < height:
            cv2.circle(frame, (int(x), int(y)), 2, (255, 0, 0), -1)

    for i in MOUTH_POINTS:
        x, y = pixel_point(landmarks, i, width, height)
        if 0 <= x < width and 0 <= y < height:
            cv2.circle(frame, (int(x), int(y)), 2, (0, 0, 255), -1)


def fit_to_screen(frame):
    """Chi resize ban hien thi; khong thay doi khung hinh dung tinh EAR/MAR."""
    h, w = frame.shape[:2]
    scale = min(1.0, MAX_DISPLAY_WIDTH / w, MAX_DISPLAY_HEIGHT / h)
    if scale >= 1.0:
        return frame
    new_size = (max(1, round(w * scale)), max(1, round(h * scale)))
    return cv2.resize(frame, new_size, interpolation=cv2.INTER_AREA)


def draw_hud(frame, face_found, left_ear, right_ear, average_ear, mar):
    if face_found:
        lines = [
            ("Face: DETECTED (478)", (0, 255, 0)),
            (f"Left EAR: {left_ear:.3f}" if left_ear is not None else "Left EAR: N/A", (255, 255, 0)),
            (f"Right EAR: {right_ear:.3f}" if right_ear is not None else "Right EAR: N/A", (255, 255, 0)),
            (f"Average EAR: {average_ear:.3f}" if average_ear is not None else "Average EAR: N/A", (0, 255, 255)),
            (f"MAR: {mar:.3f}" if mar is not None else "MAR: N/A", (0, 0, 255)),
        ]
    else:
        lines = [("No face detected", (0, 0, 255))]

    # HUD ve SAU khi resize de chu doc duoc, ke ca video doc.
    font = cv2.FONT_HERSHEY_SIMPLEX
    font_scale = 0.55
    thickness = 2
    line_height = 31
    overlay = frame.copy()
    cv2.rectangle(overlay, (0, 0), (frame.shape[1], len(lines) * line_height + 15), (0, 0, 0), -1)
    cv2.addWeighted(overlay, 0.45, frame, 0.55, 0, frame)
    for idx, (text, color) in enumerate(lines):
        cv2.putText(frame, text, (12, 28 + idx * line_height), font, font_scale, color, thickness, cv2.LINE_AA)


def parse_args():
    parser = argparse.ArgumentParser(description="Driver Fatigue Detection - AI")
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--camera", action="store_true", help="Su dung webcam")
    group.add_argument("--video", type=str, help="File MP4/AVI trong samples/ hoac duong dan day du")
    return parser.parse_args()


def main():
    args = parse_args()
    if args.camera:
        video_mode = False
    elif args.video is not None:
        video_mode = True
    else:
        video_mode = INPUT_MODE.lower() == "video"

    if not MODEL_PATH.is_file():
        raise FileNotFoundError(f"Khong tim thay mo hinh: {MODEL_PATH}")
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)

    if video_mode:
        video_name = args.video if args.video is not None else VIDEO_FILENAME
        video_path = Path(video_name).expanduser()
        if not video_path.is_absolute():
            if video_path.parent == Path("."):
                video_path = SAMPLES_DIR / video_path
            else:
                video_path = PROJECT_DIR / video_path
        video_path = video_path.resolve()
        if not video_path.is_file():
            raise FileNotFoundError(f"Khong tim thay video: {video_path}")
        cap = cv2.VideoCapture(str(video_path))
        csv_path = OUTPUT_DIR / f"{video_path.stem}_ear_mar.csv"
        source_name = video_path.name
    else:
        cap = cv2.VideoCapture(0, cv2.CAP_DSHOW)
        csv_path = OUTPUT_DIR / "ear_mar.csv"
        source_name = "Webcam"

    if not cap.isOpened():
        cap.release()
        raise RuntimeError(f"Khong mo duoc nguon: {source_name}")

    fps = cap.get(cv2.CAP_PROP_FPS)
    if video_mode and (not math.isfinite(fps) or fps <= 0):
        print("Khong doc duoc FPS, su dung gia dinh 30 FPS.")
        fps = 30.0

    opts = mp.tasks.vision.FaceLandmarkerOptions(
        base_options=mp.tasks.BaseOptions(model_asset_path=str(MODEL_PATH)),
        running_mode=mp.tasks.vision.RunningMode.VIDEO,
        num_faces=1,
        min_face_detection_confidence=0.5,
        min_face_presence_confidence=0.5,
        min_tracking_confidence=0.5,
    )

    print(f"Source: {source_name}")
    print(f"Output CSV: {csv_path}")
    print("Nhan Q de thoat.")

    start_time = time.monotonic()
    last_timestamp = -1
    total = detected = missing = 0

    try:
        with (
            mp.tasks.vision.FaceLandmarker.create_from_options(opts) as landmarker,
            csv_path.open("w", encoding="utf-8", newline="") as csv_file,
        ):
            writer = csv.writer(csv_file)
            writer.writerow([
                "timestamp_ms",
                "ear",
                "mar",
                "ear_int",
                "mar_int",
                "face_detected",
            ])

            while True:
                frame_start = time.monotonic()
                success, frame = cap.read()
                if not success:
                    print("Video ket thuc." if video_mode else "Khong doc duoc webcam.")
                    break

                if not video_mode:
                    frame = cv2.flip(frame, 1)  # Chi lat nhu guong khi dung webcam

                height, width = frame.shape[:2]
                rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
                mp_image = mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb)

                if video_mode:
                    timestamp_ms = round(total * 1000 / fps)
                else:
                    timestamp_ms = int((time.monotonic() - start_time) * 1000)
                timestamp_ms = max(timestamp_ms, last_timestamp + 1)
                last_timestamp = timestamp_ms

                result = landmarker.detect_for_video(mp_image, timestamp_ms)
                left_ear = right_ear = average_ear = mar = None
                face_found = bool(result.face_landmarks)

                if face_found:
                    detected += 1
                    landmarks = result.face_landmarks[0]
                    draw_landmarks(frame, landmarks, width, height)
                    left_ear = calculate_ear(landmarks, LEFT_EYE, width, height)
                    right_ear = calculate_ear(landmarks, RIGHT_EYE, width, height)
                    if left_ear is not None and right_ear is not None:
                        average_ear = (left_ear + right_ear) / 2
                    mar = calculate_mar(landmarks, width, height)
                else:
                    missing += 1

                writer.writerow([
                    timestamp_ms,
                    f"{average_ear:.4f}" if average_ear is not None else "",
                    f"{mar:.4f}" if mar is not None else "",
                    to_fixed_point(average_ear),
                    to_fixed_point(mar),
                    int(face_found),
                ])
                total += 1

                display_frame = fit_to_screen(frame)
                draw_hud(display_frame, face_found, left_ear, right_ear, average_ear, mar)
                cv2.imshow(WINDOW_NAME, display_frame)

                if video_mode:
                    elapsed_ms = (time.monotonic() - frame_start) * 1000
                    delay = max(1, round(1000 / fps - elapsed_ms))
                else:
                    delay = 1
                if cv2.waitKey(delay) & 0xFF == ord("q"):
                    break
    finally:
        cap.release()
        cv2.destroyAllWindows()

    print("\n========== RESULT ==========")
    print(f"Frames processed: {total}")
    print(f"Face detected: {detected}")
    print(f"No face: {missing}")
    print(f"CSV saved: {csv_path}")


if __name__ == "__main__":
    main()
