"""Phep do EAR/MAR va su kien thoi gian. Khong phu thuoc OpenCV/MediaPipe.

- Toa do landmark cua MediaPipe duoc chuyen sang pixel truoc khi tinh khoang cach.
- Event detectors la cong cu giam sat *ung vien*, KHONG phai mo hinh chan doan
  buon ngu, va KHONG thay the bo phan phan loai MIPS/Verilog cua nhom.
"""

from __future__ import annotations

from dataclasses import dataclass
import math
from typing import Optional

SCALE_FACTOR = 1000
MISSING_VALUE = -1
LEFT_EYE = (33, 160, 158, 133, 153, 144)
RIGHT_EYE = (362, 385, 387, 263, 373, 380)
MOUTH = (78, 308, 81, 178, 13, 14, 311, 402)


def pixel_point(landmarks, index: int, width: int, height: int):
    point = landmarks[index]
    return float(point.x) * width, float(point.y) * height


def calculate_ear(landmarks, indices, width: int, height: int) -> Optional[float]:
    """EAR 6 diem: (|p2-p6|+|p3-p5|)/(2|p1-p4|)."""
    p = [pixel_point(landmarks, i, width, height) for i in indices]
    horizontal = math.dist(p[0], p[3])
    if not math.isfinite(horizontal) or horizontal <= 1e-6:
        return None
    value = (math.dist(p[1], p[5]) + math.dist(p[2], p[4])) / (2 * horizontal)
    return value if math.isfinite(value) else None


def calculate_mar(landmarks, width: int, height: int) -> Optional[float]:
    """MAR tu 8 landmarks moi trong; khong thay doi cong thuc da kiem thu."""
    def dist(i, j):
        return math.dist(pixel_point(landmarks, i, width, height),
                         pixel_point(landmarks, j, width, height))
    horizontal = dist(78, 308)
    if not math.isfinite(horizontal) or horizontal <= 1e-6:
        return None
    value = (dist(81, 178) + dist(13, 14) + dist(311, 402)) / (2 * horizontal)
    return value if math.isfinite(value) else None


def to_fixed_point(value: Optional[float], scale: int = SCALE_FACTOR) -> int:
    """Lam tron half-up cho EAR/MAR khong am; -1 neu khong hop le."""
    if value is None or not math.isfinite(value) or value < 0:
        return MISSING_VALUE
    return int(value * scale + 0.5)


@dataclass(frozen=True)
class Event:
    event: str
    start_ms: int
    end_ms: int
    duration_ms: int
    threshold: float
    min_duration_ms: int


class DurationEventDetector:
    """Nhan dien chuoi lien tuc EAR thap/MAR cao, co loai tru gap/mat face.

    Ghi lai su kien CHI KHI thoi luong >= min_duration_ms.
    Khi mat face, su kien ket thuc o timestamp cua lan do hop le cuoi,
    khong suy dien rang mat van nham trong thoi gian khong thay mat.
    """

    def __init__(self, name: str, threshold: float, min_duration_ms: int,
                 direction: str, max_gap_ms: int = 300):
        if direction not in ("below", "above"):
            raise ValueError("direction must be below or above")
        if min_duration_ms <= 0 or max_gap_ms <= 0:
            raise ValueError("min_duration_ms and max_gap_ms must be positive")
        self.name = name
        self.threshold = float(threshold)
        self.min_duration_ms = int(min_duration_ms)
        self.direction = direction
        self.max_gap_ms = int(max_gap_ms)
        self.start_ms = None
        self.last_valid_ms = None
        self.events: list[Event] = []

    def _condition(self, value: float):
        return value < self.threshold if self.direction == "below" else value > self.threshold

    def _close(self, end_ms: int):
        if self.start_ms is not None:
            duration = max(0, end_ms - self.start_ms)
            if duration >= self.min_duration_ms:
                self.events.append(Event(
                    self.name, self.start_ms, end_ms, duration,
                    self.threshold, self.min_duration_ms,
                ))
        self.start_ms = None

    def update(self, timestamp_ms: int, value: Optional[float], valid: bool = True) -> bool:
        """True neu da vuot thoi luong min; chi la su kien nghi ngo."""
        t = int(timestamp_ms)
        if self.last_valid_ms is not None and t <= self.last_valid_ms:
            raise ValueError("Timestamps must be strictly increasing")

        if self.last_valid_ms is not None and t - self.last_valid_ms > self.max_gap_ms:
            self._close(self.last_valid_ms)

        if not valid or value is None or not math.isfinite(value) or value < 0:
            if self.start_ms is not None:
                self._close(self.last_valid_ms if self.last_valid_ms is not None else t)
            self.last_valid_ms = None
            return False

        if self._condition(value):
            if self.start_ms is None:
                self.start_ms = t
            is_long = t - self.start_ms >= self.min_duration_ms
        else:
            if self.start_ms is not None:
                self._close(t)
            is_long = False

        self.last_valid_ms = t
        return is_long

    def current_duration_ms(self, timestamp_ms: int):
        if self.start_ms is None:
            return 0
        return max(0, int(timestamp_ms) - self.start_ms)

    def finish(self):
        if self.start_ms is not None and self.last_valid_ms is not None:
            self._close(self.last_valid_ms)
        return self.events


def create_detectors(ear_threshold=0.20, mar_threshold=0.50,
                     eye_duration_ms=800, mouth_duration_ms=800,
                     max_gap_ms=300):
    """Nguong chi de thu nghiem; tuyet doi khong hieu la chuan y khoa."""
    return (
        DurationEventDetector("low_EAR_candidate", ear_threshold,
                              eye_duration_ms, "below", max_gap_ms),
        DurationEventDetector("high_MAR_candidate", mar_threshold,
                              mouth_duration_ms, "above", max_gap_ms),
    )
