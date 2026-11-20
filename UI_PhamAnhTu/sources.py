"""Luồng ảnh OpenCV và trích đo dựa trên mô hình do nhóm bàn giao."""

from __future__ import annotations

import math
import sys
import time
from pathlib import Path
from threading import Event

from .backends import ROOT
from .protocol import Reading


def camera_frames(source: int | Path, stop: Event):
    import cv2
    import mediapipe as mp
    import numpy as np
    from PIL import Image

    ai_directory = str(ROOT / "AI_DoVanChung")
    if ai_directory not in sys.path:
        sys.path.insert(0, ai_directory)
    from detect import MODEL_PATH, make_options
    from metrics import LEFT_EYE, MOUTH, RIGHT_EYE, calculate_ear, calculate_mar, to_fixed_point

    if not MODEL_PATH.is_file():
        raise FileNotFoundError(f"Thiếu mô hình {MODEL_PATH.name} trong AI_DoVanChung.")
    is_camera = isinstance(source, int)
    stream = cv2.VideoCapture(source if is_camera else str(source))
    try:
        if not stream.isOpened():
            raise RuntimeError(f"Không mở được nguồn {source}.")
        fps = stream.get(cv2.CAP_PROP_FPS)
        if not math.isfinite(fps) or not 1 <= fps <= 240:
            fps = 30.0

        landmarker = mp.tasks.vision.FaceLandmarker
        connections = getattr(mp.tasks.vision, "FaceLandmarksConnections", None)
        if connections is not None:
            mesh = [(edge.start, edge.end) for edge in connections.FACE_LANDMARKS_TESSELATION]
        else:
            mesh = mp.solutions.face_mesh.FACEMESH_TESSELATION
        topology = np.array([(start, end) for start, end in mesh
                             if start < 468 and end < 468], dtype=np.intp)
        origin = None
        previous = -1
        playback_start = time.monotonic()

        with landmarker.create_from_options(make_options()) as detector:
            index = 0
            while not stop.is_set():
                ok, bgr = stream.read()
                if not ok:
                    if stop.is_set():
                        return
                    if is_camera or index == 0:
                        raise RuntimeError("Không đọc được khung hình từ nguồn đã chọn.")
                    break
                if is_camera:
                    bgr = cv2.flip(bgr, 1)
                    stamp = int((time.monotonic() - playback_start) * 1000)
                else:
                    pts = stream.get(cv2.CAP_PROP_POS_MSEC)
                    if index == 0:
                        origin = pts if math.isfinite(pts) and pts >= 0 else None
                    stamp = round(index * 1000 / fps)
                    if origin is not None and math.isfinite(pts) and (
                        0 < pts - origin - previous < 1000
                    ):
                        stamp = round(pts - origin)
                stamp = max(previous + 1, stamp)
                previous = stamp
                if not is_camera and stop.wait(max(0, playback_start + stamp / 1000 - time.monotonic())):
                    return

                rgb = cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB)
                results = detector.detect_for_video(
                    mp.Image(image_format=mp.ImageFormat.SRGB, data=rgb), stamp
                )
                height, width = rgb.shape[:2]
                face = results.face_landmarks[0] if results.face_landmarks else []
                ear = mar = None
                if face:
                    left = calculate_ear(face, LEFT_EYE, width, height)
                    right = calculate_ear(face, RIGHT_EYE, width, height)
                    if left is not None and right is not None:
                        ear = (left + right) / 2
                    mar = calculate_mar(face, width, height)
                reading = Reading(stamp, ear, mar, to_fixed_point(ear),
                                  to_fixed_point(mar), int(bool(face)))
                preview = _draw_preview(cv2, np, rgb, face, topology,
                                        (LEFT_EYE, RIGHT_EYE, MOUTH))
                yield reading, Image.fromarray(preview)
                index += 1
    finally:
        stream.release()


def _draw_preview(cv2, np, rgb, face, topology, boxes):
    height, width = rgb.shape[:2]
    ratio = min(1.0, 1100 / max(height, width))
    if ratio < 1:
        rgb = cv2.resize(rgb, (round(width * ratio), round(height * ratio)),
                         interpolation=cv2.INTER_AREA)
    if not face:
        return rgb

    height, width = rgb.shape[:2]
    points = np.rint([(p.x * (width - 1), p.y * (height - 1))
                       for p in face[:468]]).astype(np.int32)
    if len(points) >= 468:
        overlay = rgb.copy()
        lines = points[topology].reshape(-1, 2, 1, 2)
        cv2.polylines(overlay, lines, False, (45, 205, 173), 1, cv2.LINE_8)
        rgb = cv2.addWeighted(overlay, 0.48, rgb, 0.52, 0)
        for x, y in points:
            if 0 <= x < width and 0 <= y < height:
                cv2.circle(rgb, (int(x), int(y)), 1, (164, 255, 225), -1)
        for name, indices, color in zip(("EYE L", "EYE R", "MOUTH"), boxes,
                                        ((99, 212, 255), (99, 212, 255), (255, 194, 105))):
            x0, y0 = points[list(indices)].min(axis=0) - 7
            x1, y1 = points[list(indices)].max(axis=0) + 7
            x0, y0 = min(width - 1, max(0, int(x0))), min(height - 1, max(0, int(y0)))
            x1, y1 = min(width - 1, max(0, int(x1))), min(height - 1, max(0, int(y1)))
            cv2.rectangle(rgb, (x0, y0), (x1, y1), color, 2, cv2.LINE_AA)
            cv2.putText(rgb, name, (x0, max(12, y0 - 5)), cv2.FONT_HERSHEY_SIMPLEX,
                        0.34, color, 1, cv2.LINE_AA)
    return rgb
