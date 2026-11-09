# FINAL — PHẦN AI CỦA CHUNG

**Tài liệu ngắn để dùng bản ZIP.** Giữ nguyên các thư mục MIPS, Verilog, UI, Integration trong repository hiện tại.

## Cập nhật đúng cách

1. **Sao lưu file `AI_DoVanChung/detect.py` đang chạy tốt** trước khi thay.
2. Giải nén ZIP này **vào thư mục gốc `Driver-Fatigue-Detection-Chung`** của bạn, cho phép cập nhật file trong `AI_DoVanChung/`. Không xóa cả thư mục cũ.
3. **Giữ nguyên file model `AI_DoVanChung/face_landmarker.task` của bạn.** ZIP không có model này.
4. **Giữ nguyên** thư mục `samples/` chứa video, `outputs/` chứa CSV, và các thư mục của 4 thành viên còn lại.
5. Mở VS Code ở thư mục gốc và chạy:

```cmd
python -m pip install -r AI_DoVanChung\requirements-ai.txt
python -m unittest discover -s AI_DoVanChung\tests -v
python AI_DoVanChung\detect.py
python AI_DoVanChung\analyze_results.py
```

## Phương án đơn giản

Mở `AI_DoVanChung/detect.py`, chỉnh:

```python
INPUT_MODE = "video"
VIDEO_FILENAME = "d_1.mp4"
```

Chạy bằng `python AI_DoVanChung\detect.py` hoặc đúp chuột `RUN_VIDEO.cmd`.

Các file `.cmd` dùng Python đang cài toàn hệ thống, không cần `.venv`.

## Bàn giao GitHub

Từ thư mục gốc khi đang ở branch `ai-chung`:

```cmd
git switch ai-chung
git add AI_DoVanChung
git commit -m "Finalize AI module with temporal events and analysis"
git push origin ai-chung
```

**Không push `samples/`, `outputs/`, `evidence/` chứa dữ liệu cá nhân.** Bộ final chỉ hoàn thiện phần AI. MIPS/Verilog/UI chưa được tích hợp vào một chương trình end-to-end chỉ bằng cách sao chép ZIP.

Chi tiết xem `AI_DoVanChung/README_AI.md` và `DATA_PROTOCOL.md`.
