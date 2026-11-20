"""Các bộ phân loại dùng chung với các giai đoạn trước."""

from __future__ import annotations

import csv
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from threading import Event

from MIPS_NguyenMinhHa.generate_vectors import (
    ProtocolEvaluator,
    convert_csv_to_vectors,
    export_mips_asm,
)

from .protocol import CSV_FIELDS, Decision, Reading, Status, decode_uart, uart_packet

ROOT = Path(__file__).resolve().parents[1]
MIPS_DIR = ROOT / "MIPS_NguyenMinhHa"
RTL_DIR = ROOT / "Verilog_HoangDinhDuy_TranTuanAnh" / "AI_accelerator"

LOCAL = "Quy tắc MIPS · Python"
UART = "FPGA · UART"
MARS = "MARS 4.5 · Assembly"
RTL = "Verilog · Icarus"
LIVE_BACKENDS = (LOCAL, UART)
REPLAY_BACKENDS = (LOCAL, MARS, RTL)


class Cancelled(Exception):
    pass


class LinkError(Exception):
    pass


class LocalClassifier:
    def __init__(self):
        self.evaluator = ProtocolEvaluator()

    def classify(self, reading: Reading) -> Decision:
        m = reading
        status = Status(self.evaluator.evaluate(m.timestamp_ms, m.ear_int, m.mar_int, m.face_detected))
        duration = m.timestamp_ms - self.evaluator.start_ms if self.evaluator.streak_active else 0
        return Decision(status, duration)


class SerialClassifier:
    """Một yêu cầu đang chờ tại một thời điểm vì phản hồi không có số thứ tự."""

    def __init__(self, port: str, profile: str, stop: Event):
        import serial

        self.serial = serial.Serial(port, 115200, bytesize=serial.EIGHTBITS,
                                    parity=serial.PARITY_NONE, stopbits=serial.STOPBITS_ONE,
                                    timeout=0.02, write_timeout=0.25)
        try:
            self.serial.reset_input_buffer()
        except Exception:
            self.serial.close()
            raise
        self.profile = profile
        self.stop = stop
        self.last_sent = float("-inf")

    def close(self) -> None:
        self.serial.close()

    def classify(self, reading: Reading) -> Decision:
        if not reading.valid:
            return Decision(Status.UNKNOWN, detail="Thiếu dữ liệu, bỏ qua gói UART.")
        if self.stop.wait(max(0.0, self.last_sent + 1 / 30 - time.monotonic())):
            raise Cancelled
        if self.serial.in_waiting:
            raise LinkError("UART có byte ngoài lượt yêu cầu. Kiểm tra firmware và kết nối lại.")
        payload, saturated = uart_packet(reading, self.profile)
        self.last_sent = time.monotonic()
        if self.serial.write(payload) != len(payload):
            raise LinkError("UART gửi thiếu byte.")
        deadline = time.monotonic() + 0.20
        while time.monotonic() < deadline:
            if self.stop.is_set():
                raise Cancelled
            response = self.serial.read(1)
            if response:
                try:
                    status = decode_uart(response)
                except ValueError as error:
                    raise LinkError(str(error)) from error
                detail = f"RX 0x{response.hex().upper()}"
                if saturated:
                    detail += " · có đặc trưng bão hòa"
                return Decision(status, detail=detail)
        raise LinkError("UART hết thời gian chờ phản hồi. Kiểm tra FPGA và tải lại phiên.")


def _run(command: list[str], cwd: Path, stop: Event) -> str:
    """Chạy trình mô phỏng có thời hạn và có thể hủy từ giao diện."""
    if stop.is_set():
        raise Cancelled
    flags = subprocess.CREATE_NO_WINDOW if sys.platform == "win32" else 0
    with subprocess.Popen(command, cwd=cwd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, text=True, encoding="utf-8",
                          errors="replace", creationflags=flags) as process:
        deadline = time.monotonic() + 120
        while True:
            if stop.is_set() or time.monotonic() >= deadline:
                process.kill()
                process.communicate()
                if stop.is_set():
                    raise Cancelled
                raise RuntimeError("Mô phỏng quá 120 giây.")
            try:
                output, _ = process.communicate(timeout=0.1)
                break
            except subprocess.TimeoutExpired:
                continue
        if process.returncode:
            raise RuntimeError(output.strip()[-600:] or "Không chạy được trình mô phỏng.")
        return output


def classify_recording(kind: str, rows: list[Reading], jar: Path | None,
                       stop: Event) -> list[Decision]:
    if kind == LOCAL:
        classifier = LocalClassifier()
        return [classifier.classify(row) for row in rows]
    with tempfile.TemporaryDirectory(prefix="fatigue-stage4-") as directory:
        workspace = Path(directory)
        csv_path = workspace / "samples.csv"
        with csv_path.open("w", newline="", encoding="utf-8") as file:
            writer = csv.writer(file)
            writer.writerow(CSV_FIELDS)
            writer.writerows(row.csv_row() for row in rows)
        if kind == MARS:
            return _mars(workspace, csv_path, rows, jar, stop)
        if kind == RTL:
            return _rtl(workspace, csv_path, rows, stop)
    raise ValueError(f"Chế độ phân loại không hợp lệ: {kind}.")


def _mars(workspace: Path, csv_path: Path, rows: list[Reading], jar: Path | None,
          stop: Event) -> list[Decision]:
    if not shutil.which("java") or jar is None or not jar.is_file():
        raise ValueError("Cần Java trong PATH và đường dẫn đến Mars4_5.jar.")
    shutil.copyfile(MIPS_DIR / "classifier.asm", workspace / "classifier.asm")
    export_mips_asm(convert_csv_to_vectors(csv_path), workspace / "test_vectors_mips.asm",
                    "HOST APPLICATION VECTORS")
    log = _run(["java", "-Djava.awt.headless=true", "-jar", str(jar.resolve()),
                "nc", "sm", "classifier.asm"], workspace, stop)
    frames = re.findall(
        r"^\[FRAME (\d+)\] Time: (\d+)ms .*? Dur: (\d+)ms => STATE: (NORMAL|WARNING|UNKNOWN)\b",
        log, re.MULTILINE,
    )
    if len(frames) != len(rows) or any(
        int(frame[0]) != index or int(frame[1]) != row.timestamp_ms
        for index, (frame, row) in enumerate(zip(frames, rows))
    ):
        raise RuntimeError("MARS không trả đúng số lượng hoặc thứ tự khung. " + log.strip()[-450:])
    return [Decision(Status[name], int(duration)) for _, _, duration, name in frames]


def _rtl(workspace: Path, csv_path: Path, rows: list[Reading], stop: Event) -> list[Decision]:
    if not shutil.which("iverilog") or not shutil.which("vvp"):
        raise ValueError("Cần Icarus Verilog. Thêm iverilog và vvp vào PATH.")
    # Analyzer ghi vào sim/ tương đối. Chạy trong bản sao để các phiên độc lập.
    accelerator = workspace / "rtl" / "AI_accelerator"
    accelerator.mkdir(parents=True)
    for name in ("analyze_csv_hw.py", "ai_weights.hex", "ai_mac_unit.v", "ai_classifier.v",
                 "ai_temporal_filter.v", "ai_accelerator_top.v", "tb_csv_stream.v"):
        shutil.copyfile(RTL_DIR / name, accelerator / name)
    _run([sys.executable, "analyze_csv_hw.py", "--csv", str(csv_path)], accelerator, stop)
    with (accelerator / "sim" / "hw_predictions.csv").open(newline="", encoding="utf-8") as file:
        predictions = list(csv.DictReader(file))
    if len(predictions) != len(rows) or any(
        int(output["timestamp_ms"]) != source.timestamp_ms
        for output, source in zip(predictions, rows)
    ):
        raise RuntimeError("RTL không trả đúng số lượng hoặc thứ tự khung.")
    return [Decision(Status(int(row["temporal_status"])), int(row["duration_ms"]),
                     f"Frame {Status(int(row['frame_status'])).name}")
            for row in predictions]
