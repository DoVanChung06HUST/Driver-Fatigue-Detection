import csv
import math
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

AI_DIR = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(AI_DIR))
from metrics import (LEFT_EYE, RIGHT_EYE, calculate_ear, calculate_mar,
                     to_fixed_point, DurationEventDetector, create_detectors)
from analyze_results import summarize_csv


def mock_landmarks():
    return [SimpleNamespace(x=0.0, y=0.0) for _ in range(478)]


def put(pts, i, x, y):
    pts[i] = SimpleNamespace(x=x / 1000, y=y / 1000)


class MetricsTests(unittest.TestCase):
    def test_ear_known_geometry(self):
        pts = mock_landmarks()
        # Horizontal 80px; vertical distances 20px each -> EAR = 40/160 = .25
        for idx, xy in zip(LEFT_EYE, [(100, 100), (120, 90), (160, 90),
                                       (180, 100), (160, 110), (120, 110)]):
            put(pts, idx, *xy)
        self.assertAlmostEqual(calculate_ear(pts, LEFT_EYE, 1000, 1000), 0.25)

    def test_ear_closed(self):
        pts = mock_landmarks()
        for idx, xy in zip(RIGHT_EYE, [(100, 100), (120, 100), (160, 100),
                                        (180, 100), (160, 100), (120, 100)]):
            put(pts, idx, *xy)
        self.assertAlmostEqual(calculate_ear(pts, RIGHT_EYE, 1000, 1000), 0)

    def test_mar_known_geometry(self):
        pts = mock_landmarks()
        for i, x, y in ((78, 100, 100), (308, 200, 100),
                        (81, 120, 90), (178, 120, 110),
                        (13, 150, 80), (14, 150, 120),
                        (311, 180, 85), (402, 180, 115)):
            put(pts, i, x, y)
        # (20+40+30) / (2*100) = .45
        self.assertAlmostEqual(calculate_mar(pts, 1000, 1000), 0.45)

    def test_fixed_point_rounding_and_missing(self):
        self.assertEqual(to_fixed_point(0.2386), 239)
        self.assertEqual(to_fixed_point(0.0143), 14)
        self.assertEqual(to_fixed_point(0.0005), 1)
        self.assertEqual(to_fixed_point(0), 0)
        for x in (None, -0.1, float('nan'), float('inf')):
            self.assertEqual(to_fixed_point(x), -1)

    def test_event_requires_duration(self):
        d = DurationEventDetector("eye", 0.2, 800, "below")
        for t in (0, 200, 400, 600):
            self.assertFalse(d.update(t, 0.04))
        self.assertTrue(d.update(800, 0.04))
        d.update(1000, 0.30)
        self.assertEqual(len(d.events), 1)
        self.assertEqual(d.events[0].duration_ms, 1000)

    def test_face_missing_breaks_run(self):
        d = DurationEventDetector("eye", 0.2, 800, "below")
        for t in (0, 200, 400):
            d.update(t, 0.1)
        d.update(600, None, False)
        for t in (800, 1000, 1200):
            d.update(t, 0.1)
        d.finish()
        self.assertEqual(len(d.events), 0)

    def test_gaps_break_run(self):
        d = DurationEventDetector("eye", 0.2, 500, "below", max_gap_ms=250)
        d.update(0, 0.1)
        d.update(100, 0.1)
        d.update(700, 0.1)  # 600ms gap, must NOT count
        d.update(800, 0.1)
        d.finish()
        self.assertEqual(len(d.events), 0)

    def test_temporal_event_summary_from_csv(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "test_ear_mar.csv"
            with path.open('w', newline='', encoding='utf-8') as f:
                writer = csv.writer(f)
                writer.writerow(['timestamp_ms', 'ear', 'mar', 'ear_int', 'mar_int', 'face_detected'])
                for t in (0, 200, 400, 600, 800, 1000):
                    writer.writerow([t, '.10', '.03', 100, 30, 1])
                writer.writerow([1200, '', '', -1, -1, 0])
            summary, events, _ = summarize_csv(path)
            self.assertEqual(summary['frames'], 7)
            self.assertEqual(summary['detected'], 6)
            self.assertEqual(summary['low_ear_candidates'], 1)
            self.assertEqual(summary['high_mar_candidates'], 0)
            self.assertEqual(len(events), 1)


if __name__ == '__main__':
    unittest.main()
