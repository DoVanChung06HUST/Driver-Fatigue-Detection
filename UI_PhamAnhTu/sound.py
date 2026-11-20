"""Âm báo ngắn trên loa máy trạm, được kích hoạt bên ngoài luồng phân loại."""

from __future__ import annotations

import math
import shutil
import struct
import subprocess
import sys
import tempfile
import wave
from pathlib import Path


class AlarmSound:
    def __init__(self, bell):
        self.bell = bell
        self.directory = tempfile.TemporaryDirectory(prefix="fatigue-alarm-")
        self.path = Path(self.directory.name) / "alarm.wav"
        self.process = None
        self.playback = next(
            (command for command in (("paplay",), ("aplay", "-q"), ("afplay",))
             if shutil.which(command[0])), None
        )
        rate = 16000
        samples = []
        for i in range(rate // 3):
            t = i / rate
            gain = min(1.0, t * 100, (rate // 3 - i) * 100 / rate)
            frequency = 880 if i < rate // 6 else 1047
            samples.append(int(9000 * gain * math.sin(2 * math.pi * frequency * t)))
        with wave.open(str(self.path), "wb") as wav:
            wav.setparams((1, 2, rate, 0, "NONE", "not compressed"))
            wav.writeframes(struct.pack(f"<{len(samples)}h", *samples))

    def play(self):
        if sys.platform == "win32":
            import winsound
            try:
                winsound.PlaySound(str(self.path), winsound.SND_FILENAME | winsound.SND_ASYNC)
            except RuntimeError:
                self.bell()
        elif self.playback:
            if self.process is not None and self.process.poll() is None:
                return
            try:
                self.process = subprocess.Popen([*self.playback, str(self.path)],
                                                stdout=subprocess.DEVNULL,
                                                stderr=subprocess.DEVNULL)
            except OSError:
                self.bell()
        else:
            self.bell()

    def stop(self):
        if sys.platform == "win32":
            import winsound
            winsound.PlaySound(None, 0)
        if self.process is not None and self.process.poll() is None:
            self.process.terminate()
            try:
                self.process.wait(timeout=0.5)
            except subprocess.TimeoutExpired:
                self.process.kill()
                self.process.wait()

    def close(self):
        self.stop()
        self.directory.cleanup()
