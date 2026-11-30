from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Event
import unittest

from UI_PhamAnhTu.backends import ROOT, LocalClassifier
from UI_PhamAnhTu.protocol import (
    UART_2, UART_4, Reading, Status, decode_uart, read_csv, uart_packet,
)
from UI_PhamAnhTu.session import CSV, Settings, run_session


def sample(timestamp, ear=39, mar=27, face=1):
    return Reading(timestamp, ear / 1000 if ear >= 0 else None,
                   mar / 1000 if mar >= 0 else None, ear, mar, face)


class WireTests(unittest.TestCase):
    def test_two_byte_order_and_saturation(self):
        self.assertEqual(uart_packet(sample(0, 277, 27), UART_2), (b"\x47\x07", False))
        self.assertEqual(uart_packet(sample(0, 500, 1250), UART_2), (b"\x80\xff", True))

    def test_four_byte_little_endian_preserves_magnitude(self):
        self.assertEqual(uart_packet(sample(0, 500, 1250), UART_4),
                         (b"\x80\x00\x40\x01", False))

    def test_missing_never_encoded_as_normal(self):
        with self.assertRaises(ValueError):
            uart_packet(sample(0, -1, -1, 0), UART_2)

    def test_decode_single_byte_responses(self):
        self.assertEqual(decode_uart(b"\x00"), Status.NORMAL)
        self.assertEqual(decode_uart(b"\xff"), Status.WARNING)
        for unknown in (b"", b"\x02", b"\x00\xff"):
            with self.subTest(unknown=unknown), self.assertRaises(ValueError):
                decode_uart(unknown)


class IntegrationTests(unittest.TestCase):
    def test_warning_boundary_gap_and_duplicate_timestamp(self):
        classifier = LocalClassifier()
        decisions = [classifier.classify(sample(t)) for t in
                     (0, 200, 400, 600, 799, 800, 800, 1000, 1300, 1601)]
        self.assertEqual([d.duration_ms for d in decisions], [0, 200, 400, 600, 799, 800, 0, 200, 500, 0])
        self.assertEqual([d.status for d in decisions][4:8],
                         [Status.NORMAL, Status.WARNING, Status.NORMAL, Status.NORMAL])

    def test_project_csv_keeps_missing_and_scale(self):
        rows = read_csv(ROOT / "AI_DoVanChung" / "test_vectors.csv")
        self.assertEqual(rows[0], sample(0, 277, 27))
        self.assertEqual(rows[-1].face_detected, 0)
        self.assertIsNone(rows[-1].ear)
        self.assertEqual(rows[-1].ear_int, -1)

    def test_invalid_csv_reports_line_number(self):
        with TemporaryDirectory() as directory:
            file = Path(directory) / "input.csv"
            file.write_text("timestamp_ms,ear,mar,ear_int,mar_int,face_detected\n"
                            "0,NaN,0.1,200,100,1\n")
            with self.assertRaisesRegex(ValueError, "Dòng CSV 2"):
                read_csv(file)

    def test_replay_writes_session_in_reusable_format(self):
        with TemporaryDirectory() as directory:
            path = Path(directory)
            source = path / "input.csv"
            source.write_text("timestamp_ms,ear,mar,ear_int,mar_int,face_detected\n"
                              "0,0.277,0.027,277,27,1\n"
                              "1,,,-1,-1,0\n")
            emitted = []
            output = run_session(Settings(CSV, source), Event(), emitted.append, path)
            self.assertEqual([item.decision.status for item in emitted], [Status.NORMAL, Status.UNKNOWN])
            self.assertEqual(read_csv(output), read_csv(source))
