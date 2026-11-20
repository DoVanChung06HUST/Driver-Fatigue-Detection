"""Chạy một phiên nhận dữ liệu, phân loại và ghi kết quả."""

from __future__ import annotations

import csv
import time
from contextlib import closing, nullcontext
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path
from threading import Event
from typing import Callable

from .backends import (
    LOCAL, ROOT, UART, Cancelled, LocalClassifier, SerialClassifier, classify_recording,
)
from .protocol import CSV_FIELDS, UART_2, Decision, Reading, read_csv
from .sources import camera_frames

VIDEO = "Video"
WEBCAM = "Webcam"
CSV = "CSV"


@dataclass(frozen=True)
class Settings:
    source: str
    input: Path | int
    backend: str = LOCAL
    port: str = ""
    uart_profile: str = UART_2
    jar: Path | None = None


@dataclass(frozen=True)
class Update:
    reading: Reading
    decision: Decision
    image: object | None = None


def _recording(settings: Settings, stop: Event):
    rows = read_csv(settings.input)
    decisions = classify_recording(settings.backend, rows, settings.jar, stop)
    started = time.monotonic()
    previous = rows[0].timestamp_ms
    elapsed = 0
    for reading, decision in zip(rows, decisions, strict=True):
        elapsed += max(0, reading.timestamp_ms - previous)
        previous = reading.timestamp_ms
        if stop.wait(max(0, started + elapsed / 1000 - time.monotonic())):
            return
        yield Update(reading, decision)


def _live(settings: Settings, stop: Event):
    if settings.backend == UART:
        classifier = closing(SerialClassifier(settings.port, settings.uart_profile, stop))
    else:
        classifier = nullcontext(LocalClassifier())
    with classifier as selected, closing(camera_frames(settings.input, stop)) as frames:
        for reading, image in frames:
            yield Update(reading, selected.classify(reading), image)


def run_session(settings: Settings, stop: Event, emit: Callable[[Update], None],
                output_dir: Path = ROOT / "outputs" / "ui") -> Path:
    output_dir.mkdir(parents=True, exist_ok=True)
    path = output_dir / f"session_{datetime.now():%Y%m%d_%H%M%S_%f}.csv"
    stream = _recording(settings, stop) if settings.source == CSV else _live(settings, stop)

    with path.open("x", newline="", encoding="utf-8") as file, closing(stream):
        writer = csv.writer(file)
        writer.writerow((*CSV_FIELDS, "state_code", "state", "duration_ms", "backend", "detail"))
        try:
            for update in stream:
                if stop.is_set():
                    break
                d = update.decision
                writer.writerow((*update.reading.csv_row(), int(d.status), d.status.name,
                                 d.duration_ms, settings.backend, d.detail))
                emit(update)
        except Cancelled:
            pass
        except Exception as error:
            raise RuntimeError(f"{error}\nNhật ký phiên: {path}") from error
    return path
