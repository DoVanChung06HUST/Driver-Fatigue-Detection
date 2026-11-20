"""Kiểu bản ghi chung giữa trích xuất, phân loại và hiển thị."""

from __future__ import annotations

import csv
import math
import struct
from dataclasses import dataclass
from enum import IntEnum
from pathlib import Path

CSV_FIELDS = ("timestamp_ms", "ear", "mar", "ear_int", "mar_int", "face_detected")
UART_2 = "2 byte theo PDF"
UART_4 = "4 byte Q8.8 LE"


class Status(IntEnum):
    NORMAL = 0
    WARNING = 1
    UNKNOWN = 2


@dataclass(frozen=True)
class Reading:
    timestamp_ms: int
    ear: float | None
    mar: float | None
    ear_int: int
    mar_int: int
    face_detected: int

    @property
    def valid(self) -> bool:
        return self.face_detected == 1 and self.ear_int >= 0 and self.mar_int >= 0

    def csv_row(self) -> tuple:
        return (self.timestamp_ms, self.ear, self.mar,
                self.ear_int, self.mar_int, self.face_detected)


@dataclass(frozen=True)
class Decision:
    status: Status
    duration_ms: int | None = None
    detail: str = ""


def _ratio(raw: str, fixed: int) -> float | None:
    if fixed < 0:
        return None
    value = float(raw) if raw.strip() else fixed / 1000
    if not math.isfinite(value) or value < 0:
        raise ValueError("EAR/MAR phải hữu hạn và không âm")
    return value


def read_csv(path: Path) -> list[Reading]:
    """Chấp nhận cả timestamp lặp để trình phân loại xử lý đúng giao thức."""
    rows = []
    with path.open(newline="", encoding="utf-8-sig") as file:
        reader = csv.DictReader(file)
        if not set(CSV_FIELDS).issubset(reader.fieldnames or ()):
            raise ValueError("CSV phải có sáu cột " + ", ".join(CSV_FIELDS))
        for row in reader:
            try:
                timestamp, ear, mar, face = (int(row[key]) for key in
                                             ("timestamp_ms", "ear_int", "mar_int", "face_detected"))
                if not 0 <= timestamp <= 0x7FFFFFFF or face not in (0, 1):
                    raise ValueError("timestamp hoặc cờ khuôn mặt nằm ngoài miền")
                if any(not -1 <= fixed <= 0x7FFFFFFF for fixed in (ear, mar)):
                    raise ValueError("đặc trưng nguyên phải thuộc miền -1 đến 2147483647")
                raw_ear = _ratio(row["ear"], ear) if face else None
                raw_mar = _ratio(row["mar"], mar) if face else None
                rows.append(Reading(timestamp, raw_ear, raw_mar, ear, mar, face))
            except (TypeError, ValueError, AttributeError) as error:
                raise ValueError(f"Dòng CSV {reader.line_num} không hợp lệ: {error}") from error
    if not rows:
        raise ValueError("Tệp CSV chưa có khung hình.")
    return rows


def uart_packet(reading: Reading, profile: str) -> tuple[bytes, bool]:
    """Trả payload và cờ bão hòa, với bước lượng tử 1/256 ở cả hai chế độ."""
    if not reading.valid or reading.ear is None or reading.mar is None:
        raise ValueError("Thiếu đặc trưng cần truyền qua UART.")
    scaled = [math.floor(value * 256 + 0.5) for value in (reading.ear, reading.mar)]
    if profile == UART_2:
        return bytes(min(value, 0xFF) for value in scaled), max(scaled) > 0xFF
    if profile == UART_4:
        return struct.pack("<HH", *(min(value, 0xFFFF) for value in scaled)), max(scaled) > 0xFFFF
    raise ValueError(f"Không có cấu hình UART {profile!r}.")


def decode_uart(response: bytes) -> Status:
    if response == b"\x00":
        return Status.NORMAL
    if response == b"\xff":
        return Status.WARNING
    raise ValueError(f"Byte phản hồi ngoài giao thức: {response.hex(' ').upper()}.")
