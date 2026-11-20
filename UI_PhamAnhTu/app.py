"""Cửa sổ máy trạm Giai đoạn 4."""

from __future__ import annotations

import math
import os
import queue
import subprocess
import sys
import time
import tkinter as tk
import tkinter.font as tkfont
from collections import deque
from pathlib import Path
from threading import Event, Thread
from tkinter import filedialog, ttk

from .backends import LIVE_BACKENDS, LOCAL, MARS, REPLAY_BACKENDS, ROOT, UART
from .protocol import Status, UART_2, UART_4
from .session import CSV, VIDEO, WEBCAM, Settings, Update, run_session
from .sound import AlarmSound

BASE = "#0c141f"
PANEL = "#142232"
INSET = "#0a131f"
RULE = "#273b50"
TEXT = "#e5ecf4"
MUTED = "#9aafc2"
GREEN = "#45d6a3"
RED = "#ff626f"
AMBER = "#f5b766"
CYAN = "#62c8f0"


class Chart(tk.Canvas):
    def __init__(self, parent, font, color, typical, threshold):
        super().__init__(parent, bg=INSET, highlightthickness=0, height=112)
        self.font = font
        self.color = color
        self.typical = typical
        self.threshold = threshold
        self.samples = deque(maxlen=1800)
        self.bind("<Configure>", lambda _: self.draw())

    def add(self, timestamp, value):
        stamp = timestamp / 1000
        if self.samples and stamp < self.samples[-1][0]:
            self.samples.clear()
        self.samples.append((stamp, value))
        while self.samples and self.samples[0][0] < stamp - 20:
            self.samples.popleft()

    def clear(self):
        self.samples.clear()
        self.draw()

    def draw(self):
        self.delete("all")
        width, height = self.winfo_width(), self.winfo_height()
        if width < 100 or height < 40:
            return
        x0, x1, y0, y1 = 43, width - 14, 10, height - 22
        end = max(20.0, self.samples[-1][0] if self.samples else 0.0)
        start = end - 20
        top = max(self.typical, max((v for _, v in self.samples if v is not None), default=0))
        top = math.ceil(top * 10) / 10
        for j in range(4):
            value = top * j / 3
            y = y1 - (y1 - y0) * j / 3
            self.create_line(x0, y, x1, y, fill=RULE)
            self.create_text(x0 - 7, y, text=f"{value:.2f}", anchor="e",
                             font=(self.font, 8), fill=MUTED)
        for j in range(3):
            x = x0 + (x1 - x0) * j / 2
            self.create_text(x, y1 + 5, text=f"{start + 10*j:.0f}s", anchor="n",
                             font=(self.font, 8), fill=MUTED)
        threshold_y = y1 - (y1 - y0) * self.threshold / top
        self.create_line(x0, threshold_y, x1, threshold_y, fill=self.color, dash=(3, 5))
        points = []
        previous = None
        for stamp, value in self.samples:
            if value is None or (previous is not None and stamp - previous > .3):
                self._trace(points)
                points = []
            if value is not None:
                points.extend((x0 + (x1-x0)*(stamp-start)/20, y1 - (y1-y0)*value/top))
            previous = stamp
        self._trace(points)

    def _trace(self, points):
        if len(points) > 2:
            self.create_line(*points, fill=self.color, width=2)
        elif points:
            x, y = points
            self.create_oval(x-2, y-2, x+2, y+2, fill=self.color, outline="")


class Dashboard:
    def __init__(self, root: tk.Tk):
        self.root = root
        root.title("Driver Fatigue Detection | Giai đoạn 4")
        preferred = ("Inter", "Segoe UI", "DejaVu Sans", "Arial")
        families = tkfont.families(root)
        self.font = next((name for name in preferred if name in families), "TkDefaultFont")
        root.option_add("*Font", (self.font, 10))
        root.minsize(960, 640)
        root.geometry("1230x770")
        root.configure(bg=BASE)

        self.source = tk.StringVar(value=VIDEO)
        sample = ROOT / "samples" / "d_1.mp4"
        self.video = tk.StringVar(value=str(sample) if sample.is_file() else "")
        self.csv = tk.StringVar(value=str(ROOT / "AI_DoVanChung" / "test_vectors.csv"))
        self.camera = tk.StringVar(value="0")
        self.backend = tk.StringVar(value=LOCAL)
        self.port = tk.StringVar(value="COM3" if sys.platform == "win32" else "/dev/ttyUSB0")
        self.profile = tk.StringVar(value=UART_2)
        self.jar = tk.StringVar()
        self.mute = tk.BooleanVar(value=False)
        self.note = tk.StringVar(value="Chọn nguồn để bắt đầu.")
        self.meta = tk.StringVar(value="Chưa có khung hình")
        self.closing = False
        self.worker = None
        self.stop = Event()
        self.events = queue.Queue(maxsize=12)
        self.status = Status.UNKNOWN
        self.fullscreen = False
        self.last_signal = None
        self.last_beep = 0.0
        self.preview_image = None
        self.preview_photo = None
        self.preview_dirty = False
        self.charts_dirty = False
        self.sound = AlarmSound(root.bell)
        self.active_source = None

        self._style()
        self._layout()
        self._source_changed()
        self._show_status(Status.UNKNOWN)
        root.bind("<F11>", self._full_screen)
        root.bind("<Escape>", lambda _: self._set_fullscreen(False))
        root.protocol("WM_DELETE_WINDOW", self._close)
        root.after(30, self._poll)

    def _style(self):
        style = ttk.Style(self.root)
        style.theme_use("clam")
        style.configure("TCombobox", fieldbackground=INSET, background=PANEL,
                        foreground=TEXT, arrowcolor=TEXT, bordercolor=RULE,
                        lightcolor=RULE, darkcolor=RULE, padding=5)
        style.map("TCombobox", fieldbackground=[("readonly", INSET), ("disabled", PANEL)],
                  foreground=[("disabled", MUTED), ("readonly", TEXT)],
                  selectbackground=[("readonly", INSET)], selectforeground=[("readonly", TEXT)])
        style.configure("TEntry", fieldbackground=INSET, foreground=TEXT,
                        insertcolor=TEXT, bordercolor=RULE, lightcolor=RULE,
                        darkcolor=RULE, padding=5)

    def _label(self, parent, text="", size=10, color=TEXT, weight="normal", **options):
        return tk.Label(parent, text=text, bg=parent.cget("bg"), fg=color,
                        font=(self.font, size, weight), anchor="w", **options)

    def _button(self, parent, label, command, primary=False):
        return tk.Button(parent, text=label, command=command, borderwidth=0,
                         padx=11, pady=6, cursor="hand2", font=(self.font, 9, "bold"),
                         fg=INSET if primary else TEXT, bg=CYAN if primary else RULE,
                         activebackground="#9bddf5" if primary else "#3a556b",
                         activeforeground=INSET if primary else TEXT,
                         disabledforeground=MUTED)

    def _layout(self):
        self.border = tk.Frame(self.root, bg=RULE)
        self.border.pack(fill="both", expand=True)
        body = tk.Frame(self.border, bg=BASE)
        body.pack(fill="both", expand=True, padx=5, pady=5)
        body.grid_columnconfigure(0, weight=1)
        body.grid_rowconfigure(2, weight=1)

        heading = tk.Frame(body, bg=BASE)
        heading.grid(row=0, column=0, sticky="ew", padx=17, pady=(12, 8))
        self._label(heading, "Driver Fatigue Detection", 22, weight="bold").pack(side="left")
        self._button(heading, "Toàn màn hình · F11", self._full_screen).pack(side="right")
        tk.Checkbutton(heading, text="Tắt tiếng", variable=self.mute, command=self._mute,
                       bg=BASE, fg=MUTED, selectcolor=INSET, highlightthickness=0,
                       activebackground=BASE, activeforeground=TEXT).pack(side="right", padx=10)

        controls = tk.Frame(body, bg=PANEL, padx=12, pady=8)
        controls.grid(row=1, column=0, sticky="ew", padx=17, pady=(0, 11))
        controls.grid_columnconfigure(3, weight=1)
        self._label(controls, "Nguồn").grid(row=0, column=0, sticky="w", padx=(0, 6))
        self.source_box = ttk.Combobox(controls, textvariable=self.source, values=(VIDEO, WEBCAM, CSV),
                                       state="readonly", width=9)
        self.source_box.grid(row=0, column=1, sticky="w")
        self.source_box.bind("<<ComboboxSelected>>", self._source_changed)
        self.input_label = self._label(controls)
        self.input_label.grid(row=0, column=2, sticky="w", padx=(12, 6))
        self.input = ttk.Entry(controls)
        self.input.grid(row=0, column=3, sticky="ew", padx=(0, 6))
        self.choose = self._button(controls, "Chọn tệp", self._select_input)
        self.choose.grid(row=0, column=4, sticky="ew", padx=(0, 9))
        self.start_button = self._button(controls, "Bắt đầu", self._start, primary=True)
        self.start_button.grid(row=0, column=5, rowspan=2, padx=(8, 5))
        self.stop_button = self._button(controls, "Dừng", self._stop)
        self.stop_button.grid(row=0, column=6, rowspan=2)
        self.stop_button.configure(state="disabled")

        self._label(controls, "Xử lý").grid(row=1, column=0, sticky="w", pady=(7, 0))
        self.backend_box = ttk.Combobox(controls, textvariable=self.backend,
                                        state="readonly", width=23)
        self.backend_box.grid(row=1, column=1, columnspan=2, sticky="w", pady=(7, 0))
        self.backend_box.bind("<<ComboboxSelected>>", self._backend_changed)
        self.extra = tk.Frame(controls, bg=PANEL)
        self.extra.grid(row=1, column=3, columnspan=2, sticky="ew", pady=(7, 0))
        self.extra_label = self._label(self.extra, color=MUTED)
        self.extra_entry = ttk.Entry(self.extra, width=13)
        self.profile_box = ttk.Combobox(self.extra, textvariable=self.profile,
                                        state="readonly", width=17, values=(UART_2, UART_4))
        self.choose_jar = self._button(self.extra, "Chọn JAR", self._select_jar)

        panels = tk.Frame(body, bg=BASE)
        panels.grid(row=2, column=0, sticky="nsew", padx=17)
        panels.grid_columnconfigure(0, weight=3, uniform="columns")
        panels.grid_columnconfigure(1, weight=2, uniform="columns")
        panels.grid_rowconfigure(0, weight=1)

        camera = tk.Frame(panels, bg=PANEL, padx=11, pady=10)
        camera.grid(row=0, column=0, sticky="nsew", padx=(0, 11))
        self._label(camera, "Khung hình", 13, weight="bold").pack(fill="x", pady=(0, 8))
        self.preview = tk.Canvas(camera, bg=INSET, highlightthickness=0, height=265)
        self.preview.pack(fill="both", expand=True)
        self.preview.bind("<Configure>", lambda _: self._draw_preview())
        self._label(camera, textvariable=self.meta, color=MUTED).pack(fill="x", pady=(7, 0))

        telemetry = tk.Frame(panels, bg=PANEL, padx=11, pady=10)
        telemetry.grid(row=0, column=1, sticky="nsew")
        self._label(telemetry, "EAR và MAR theo thời gian", 13, weight="bold").pack(fill="x")
        self.stats = []
        for name, color, typical, threshold in (("EAR · độ mở mắt", CYAN, .45, .20),
                                                ("MAR · độ mở miệng", AMBER, 1.05, .50)):
            line = tk.Frame(telemetry, bg=PANEL)
            line.pack(fill="x", pady=(8, 3))
            self._label(line, name, 10, color, "bold").pack(side="left")
            value = self._label(line, "—", 12, color, "bold")
            value.pack(side="right")
            chart = Chart(telemetry, self.font, color, typical, threshold)
            chart.pack(fill="both", expand=True)
            self.stats.append((value, chart))

        self.banner = tk.Label(body, anchor="w", padx=13, pady=8,
                               font=(self.font, 15, "bold"))
        self.banner.grid(row=3, column=0, sticky="ew", padx=17, pady=(11, 0))
        footer = tk.Frame(body, bg=BASE)
        footer.grid(row=4, column=0, sticky="ew", padx=17, pady=(7, 10))
        self._label(footer, textvariable=self.note, size=9, color=MUTED, justify="left",
                    wraplength=800).pack(side="left", fill="x", expand=True)
        self.logs_button = self._button(footer, "Mở thư mục nhật ký", self._open_logs)
        self.logs_button.pack(side="right")

    def _source_changed(self, _=None):
        source = self.source.get()
        self.input_label.configure(text="Camera" if source == WEBCAM else "Đường dẫn")
        variables = {VIDEO: self.video, CSV: self.csv, WEBCAM: self.camera}
        self.input.configure(textvariable=variables[source])
        self.choose.configure(state="disabled" if source == WEBCAM else "normal")
        kinds = REPLAY_BACKENDS if source == CSV else LIVE_BACKENDS
        self.backend_box.configure(values=kinds)
        if self.backend.get() not in kinds:
            self.backend.set(LOCAL)
        self.preview_dirty = True
        self._backend_changed()

    def _backend_changed(self, _=None):
        for item in self.extra.winfo_children():
            item.pack_forget()
        kind = self.backend.get()
        if kind == UART:
            self.extra_label.configure(text="Cổng")
            self.extra_entry.configure(textvariable=self.port)
            self.extra_label.pack(side="left", padx=(0, 5))
            self.extra_entry.pack(side="left", padx=(0, 6))
            self.profile_box.pack(side="left")
        elif kind == MARS:
            self.extra_entry.configure(textvariable=self.jar)
            self.extra_entry.pack(side="left", fill="x", expand=True, padx=(0, 6))
            self.choose_jar.pack(side="left")

    def _select_input(self):
        variable = self.video if self.source.get() == VIDEO else self.csv
        types = [("Video", "*.mp4 *.avi *.mov *.mkv *.webm")] if variable is self.video else [("CSV", "*.csv")]
        name = filedialog.askopenfilename(parent=self.root, filetypes=[*types, ("Tất cả", "*")])
        if name:
            variable.set(name)

    def _select_jar(self):
        name = filedialog.askopenfilename(parent=self.root, filetypes=[("Java archive", "*.jar")])
        if name:
            self.jar.set(name)

    def _settings(self):
        source = self.source.get()
        if source == WEBCAM:
            path = int(self.camera.get().strip())
            if path < 0:
                raise ValueError("Chỉ số webcam phải >= 0.")
        else:
            raw_path = self.video.get() if source == VIDEO else self.csv.get()
            path = Path(raw_path.strip()).expanduser().resolve()
            if not path.is_file():
                raise ValueError("Chọn đường dẫn đến tệp đầu vào.")
        kind = self.backend.get()
        port = self.port.get().strip()
        if kind == UART and not port:
            raise ValueError("Nhập cổng UART.")
        jar = None
        if kind == MARS:
            jar = Path(self.jar.get().strip()).expanduser().resolve()
            if not jar.is_file():
                raise ValueError("Chọn Mars4_5.jar.")
        return Settings(source, path, kind, port, self.profile.get(), jar)

    def _start(self):
        if self.worker is not None:
            return
        try:
            settings = self._settings()
        except ValueError as error:
            self.note.set(str(error))
            return
        self.stop = Event()
        self.preview_image = None
        self.preview_dirty = True
        self.active_source = settings.source
        for value, chart in self.stats:
            chart.clear()
            value.configure(text="—")
        self.meta.set("Chờ khung hình")
        self.last_signal = None
        self.note.set(f"Đang chuẩn bị · {settings.backend}")
        self._show_status(Status.UNKNOWN)
        self._controls_active(True)

        def emit(update):
            while not self.stop.is_set():
                try:
                    self.events.put(("frame", update), timeout=.05)
                    return
                except queue.Full:
                    continue

        def work():
            try:
                result = run_session(settings, self.stop, emit)
                self.events.put(("done", result))
            except Exception as error:
                self.events.put(("error", str(error)))

        self.worker = Thread(target=work, name="fatigue-source", daemon=True)
        self.worker.start()

    def _controls_active(self, active):
        for box in (self.source_box, self.backend_box):
            box.configure(state="disabled" if active else "readonly")
        for item in (self.input, self.extra_entry, self.choose_jar):
            item.configure(state="disabled" if active else "normal")
        self.profile_box.configure(state="disabled" if active else "readonly")
        self.choose.configure(state="disabled" if active or self.source.get() == WEBCAM else "normal")
        self.start_button.configure(state="disabled" if active else "normal")
        self.stop_button.configure(state="normal" if active else "disabled")

    def _stop(self):
        self.stop.set()
        self.note.set("Đang dừng nguồn.")
        self._show_status(Status.UNKNOWN)

    def _finish(self, action, payload):
        self.worker = None
        self.active_source = None
        self._controls_active(False)
        self._show_status(Status.UNKNOWN)
        if action == "done":
            self.note.set(f"{'Đã dừng' if self.stop.is_set() else 'Đã hoàn thành'} · {payload.name}")
        else:
            self.note.set(payload)

    def _poll(self):
        while True:
            try:
                action, payload = self.events.get_nowait()
            except queue.Empty:
                break
            if action == "frame":
                if not self.stop.is_set():
                    self._update_view(payload)
            else:
                self._finish(action, payload)
        if self.preview_dirty:
            self._draw_preview()
        if self.charts_dirty:
            for _, chart in self.stats:
                chart.draw()
            self.charts_dirty = False
        now = time.monotonic()
        if (self.active_source in (WEBCAM, VIDEO) and self.last_signal is not None
                and now - self.last_signal > 1.2 and not self.stop.is_set()):
            self._show_status(Status.UNKNOWN)
            self.note.set("Đang chờ khung hình mới.")
        self._signal(now)
        self.root.after(30, self._poll)

    def _update_view(self, update: Update):
        m, d = update.reading, update.decision
        self.last_signal = time.monotonic()
        self.preview_image = update.image
        self.preview_dirty = True
        self.charts_dirty = True
        for data, (value, chart) in zip((m.ear, m.mar), self.stats):
            value.configure(text=f"{data:.3f}" if data is not None else "—")
            chart.add(m.timestamp_ms, data)
        face = "Có khuôn mặt" if m.face_detected else "Không có khuôn mặt"
        duration = f" · Chuỗi {d.duration_ms} ms" if d.duration_ms is not None else ""
        self.meta.set(f"{face} · {m.timestamp_ms / 1000:.3f} s{duration}")
        self.note.set(f"{self.backend.get()}{' · ' + d.detail if d.detail else ''}")
        self._show_status(d.status)

    def _draw_preview(self):
        self.preview_dirty = False
        self.preview.delete("all")
        w, h = self.preview.winfo_width(), self.preview.winfo_height()
        if self.preview_image is None:
            text = "Phát lại CSV · chỉ có đặc trưng" if self.source.get() == CSV else "Chưa có khung hình"
            self.preview.create_text(w/2, h/2, text=text, fill=MUTED, font=(self.font, 12))
            return
        from PIL import Image, ImageTk

        image = self.preview_image.copy()
        image.thumbnail((max(1, w), max(1, h)), Image.Resampling.BILINEAR)
        self.preview_photo = ImageTk.PhotoImage(image, master=self.root)
        self.preview.create_image(w // 2, h // 2, image=self.preview_photo)

    def _show_status(self, status):
        if status != self.status and self.status == Status.WARNING:
            self.sound.stop()
        if status != self.status and status == Status.WARNING:
            self.last_beep = 0.0
        self.status = status
        if status == Status.NORMAL:
            self.banner.configure(text="STATUS: NORMAL", fg=GREEN, bg="#123427")
        elif status == Status.WARNING:
            self.banner.configure(text="WARNING: DRIVER DROWSINESS DETECTED!", fg="#fff4f4", bg="#902b38")
        else:
            self.banner.configure(text="STATUS: UNKNOWN", fg=AMBER, bg="#3a2a1b")

    def _signal(self, now):
        color = {Status.NORMAL: GREEN, Status.UNKNOWN: RULE, Status.WARNING: RED}[self.status]
        if self.status == Status.WARNING:
            color = RED if int(now * 3) % 2 else "#752537"
            if not self.mute.get() and now - self.last_beep >= 1:
                self.sound.play()
                self.last_beep = now
        self.border.configure(bg=color)

    def _mute(self):
        if self.mute.get():
            self.sound.stop()

    def _set_fullscreen(self, value):
        self.fullscreen = value
        self.root.attributes("-fullscreen", value)

    def _full_screen(self, _=None):
        self._set_fullscreen(not self.fullscreen)

    def _open_logs(self):
        directory = ROOT / "outputs" / "ui"
        directory.mkdir(parents=True, exist_ok=True)
        if sys.platform == "win32":
            os.startfile(directory)
        else:
            try:
                subprocess.Popen(["open" if sys.platform == "darwin" else "xdg-open", str(directory)])
            except OSError:
                self.note.set(str(directory))

    def _close(self):
        if self.closing:
            return
        self.closing = True
        self.stop.set()
        self._show_status(Status.UNKNOWN)
        self.root.withdraw()
        deadline = time.monotonic() + 2.0

        def close_when_idle():
            if self.worker is not None and time.monotonic() < deadline:
                self.root.after(40, close_when_idle)
                return
            self.sound.close()
            self.root.destroy()

        close_when_idle()


def main():
    root = tk.Tk()
    Dashboard(root)
    root.mainloop()
