# Khối Tăng Tốc AI (AI Accelerator) — Verilog HDL

Phân hệ phần cứng tăng tốc suy luận **Hồi quy Logistic (Logistic Regression)** cho hệ thống **Máy AI Cảnh Báo Ngủ Gật Cho Tài Xế**, đồng bộ giao thức fixed-point `x1000` với [`AI_DoVanChung/DATA_PROTOCOL.md`](../../AI_DoVanChung/DATA_PROTOCOL.md).

---

## 1. Cấu trúc các file trong thư mục `AI_accelerator/`

| File | Vai trò |
|---|---|
| `train_weights.py` | Huấn luyện mô hình **Logistic Regression** (`scikit-learn`), lượng tử hóa sang `x1000` và xuất ra file trọng số `ai_weights.hex` + `ai_weights_info.json`. |
| `training_dataset.csv` | Tập dữ liệu chuẩn hóa `(ear_int, mar_int, label)` dùng để huấn luyện khi thư mục `outputs/` chưa có CSV từ `detect.py`. |
| `ai_weights.hex` | File ROM chứa 4 từ 32-bit hex (`W1`, `W2`, `BIAS`, `THRESHOLD`) được nạp trực tiếp vào phần cứng Verilog qua `$readmemh`. |
| `ai_mac_unit.v` | Khối nhân - cộng dồn (MAC) 2 chiều tính `logit_z = W1*ear_int + W2*mar_int + bias` với bộ tích lũy **64-bit có dấu** qua pipeline 2 chu kỳ. |
| `ai_classifier.v` | Kiểm tra tính hợp lệ (`face_detected == 1`, `ear_int >= 0`, `mar_int >= 0`, không coi `-1` là nhắm mắt) và so sánh `logit_z >= threshold` ra `NORMAL (0)`, `WARNING (1)`, `UNKNOWN (2)`. |
| `ai_temporal_filter.v` | Bộ lọc thời gian thực theo `timestamp_ms`: chỉ bật `WARNING` kéo dài khi nhắm mắt/ngáp liên tục `>= min_duration_ms` (`800 ms`), ngắt chuỗi ngay khi mất mặt (`UNKNOWN`) hoặc gián đoạn `> max_gap_ms` (`300 ms`). |
| `ai_accelerator_top.v` | Top-level của khối AI, nạp trọng số từ `ai_weights.hex`, tích hợp FSM điều khiển (`IDLE -> WAIT_MAC`) và bộ 16 thanh ghi **MMIO** kết nối CPU MIPS 32-bit. |
| `tb_ai_accelerator.v` | Testbench tự kiểm thử (`74` assertions), đọc trực tiếp `ai_weights.hex` để kiểm chứng phép tính MAC, các vector `AI_DoVanChung/test_vectors.csv`, xử lý `-1`/`0`, bộ lọc thời gian và ghi đè MMIO. |
| `tb_csv_stream.v` | Testbench chạy luồng nhiều frame từ file CSV bất kỳ qua `ai_accelerator_top`, xuất kết quả từng frame ra `sim/hw_predictions.csv`. |
| `analyze_csv_hw.py` | Chuyển CSV 6 cột từ `AI_DoVanChung` sang `sim/csv_vectors.mem` và chạy phân tích trực tiếp qua mạch phần cứng Verilog (`iverilog` + `vvp`). |
| `RUN_TRAIN_WEIGHTS.cmd` | Chạy nhanh `train_weights.py` để cập nhật `ai_weights.hex`. |
| `RUN_ANALYZE_CSV.cmd` | Chạy nhanh `analyze_csv_hw.py` để đưa file CSV (từ video bất kỳ) qua mạch AI Accelerator phân tích. |
| `RUN_AI_ACCEL_SIM.cmd` | Biên dịch bằng `iverilog`, chạy `vvp` và mở `gtkwave` (`--no-gui` để bỏ qua cửa sổ sóng). |

---

## 2. Quy trình trích xuất trọng số (Không dùng trọng số cứng mặc định)

> **Lưu ý:** Mô hình MediaPipe (`face_landmarker.task`) ở module AI chỉ làm nhiệm vụ phát hiện 478 điểm landmark trên khuôn mặt để trích xuất 2 chỉ số hình học `EAR` và `MAR`. Trọng số của bộ phân loại buồn ngủ nằm ở tầng **Logistic Regression** phía sau.

Script `train_weights.py` tự động ưu tiên nguồn dữ liệu theo thứ tự:
1. Nếu truyền `--csv <file.csv>`: huấn luyện từ file CSV tự gắn nhãn.
2. Nếu thư mục `outputs/` (do `AI_DoVanChung/detect.py --batch` tạo ra) đã có các file `*_ear_mar.csv`: tự động đọc và huấn luyện trên dữ liệu trích xuất từ video thật.
3. Nếu chưa chạy `detect.py`: tự động dùng `training_dataset.csv` để tạo `ai_weights.hex`.

Công thức ánh xạ lên phần cứng `x1000`:
```text
logit_z = W1 * ear_int + W2 * mar_int + BIAS
  với W1   = round(w1 * 1000)
      W2   = round(w2 * 1000)
      BIAS = round(b  * 1,000,000)
```
Khi chạy mô phỏng Verilog, `ai_accelerator_top.v` nạp trực tiếp 4 giá trị này từ `ai_weights.hex` bằng `$readmemh`. Nếu muốn đổi ngưỡng hoặc trọng số lúc chạy mà không sửa `.hex`, CPU MIPS có thể ghi trực tiếp vào các thanh ghi MMIO `0x28..0x3C`.

---

## 3. Bản đồ thanh ghi MMIO của khối AI (`addr[5:0]`)

| Offset | Tên thanh ghi | Quyền | Chức năng |
|---|---|---|---|
| `0x00` | `REG_EAR_IN` | RW | `ear_int` (signed 32-bit, x1000, `-1` khi thiếu) |
| `0x04` | `REG_MAR_IN` | RW | `mar_int` (signed 32-bit, x1000, `-1` khi thiếu) |
| `0x08` | `REG_META_IN` | RW | Bit `[0]` = `face_detected` (`0` hoặc `1`) |
| `0x0C` | `REG_TIMESTAMP` | RW | `timestamp_ms` (uint32, mili-giây) |
| `0x10` | `REG_CTRL` | RW | `[0]`=`start` (tự xóa), `[1]`=`clear_temporal`, `[2]`=`use_temporal` (`0`: theo frame, `1`: lọc thời gian) |
| `0x14` | `REG_STATUS` | RO | `[0]`=`done`, `[1]`=`busy`, `[3:2]`=`frame_status`, `[5:4]`=`temporal_status` |
| `0x18` | `REG_RESULT` | RO | `[1:0]`=`active_status` (`0:NORMAL`, `1:WARNING`, `2:UNKNOWN`), `[8]`=`is_warning`, `[9]`=`is_unknown` |
| `0x1C` | `REG_LOGIT_LO` | RO | 32 bit thấp của `logit_z` (signed) |
| `0x20` | `REG_LOGIT_HI` | RO | 32 bit cao của `logit_z` (signed) |
| `0x24` | `REG_DURATION_MS` | RO | Thời lượng chuỗi `WARNING` hiện tại (`ms`) |
| `0x28` | `REG_W1` | RW | Trọng số `W1` (nạp từ `ai_weights.hex`, có thể ghi đè qua MMIO) |
| `0x2C` | `REG_W2` | RW | Trọng số `W2` (nạp từ `ai_weights.hex`, có thể ghi đè qua MMIO) |
| `0x30` | `REG_BIAS` | RW | Hệ số `BIAS` (nạp từ `ai_weights.hex`, có thể ghi đè qua MMIO) |
| `0x34` | `REG_THRESHOLD` | RW | Ngưỡng Logit (nạp từ `ai_weights.hex`, mặc định `0`) |
| `0x38` | `REG_MIN_DUR_MS` | RW | Thời lượng tối thiểu kích hoạt cảnh báo (mặc định `800 ms`) |
| `0x3C` | `REG_MAX_GAP_MS` | RW | Khoảng gián đoạn tối đa cho phép (mặc định `300 ms`) |

---

## 4. Cách chạy huấn luyện & mô phỏng

### A. Chạy nhanh với bộ trọng số hiệu chuẩn có sẵn
*(Dùng khi máy chưa cài `opencv-python` / `mediapipe` để chạy video thật)*
1. **Huấn luyện & xuất `ai_weights.hex`:**
   ```cmd
   RUN_TRAIN_WEIGHTS.cmd
   ```
2. **Biên dịch & chạy mô phỏng Verilog (+ mở GTKWave):**
   ```cmd
   RUN_AI_ACCEL_SIM.cmd
   ```
   *(Hoặc chạy từ thư mục gốc dự án bằng `RUN_VERILOG_AI_SIM.cmd`).*

### B. Quy trình đầy đủ với video thật (`samples/*.mp4`)
> **Lưu ý:** `AI_DoVanChung/detect.py` chỉ trích xuất đặc trưng ra CSV trong `outputs/`, **không tự ghi** `ai_weights.hex`. Sau khi chạy `detect.py`, cần chạy tiếp `RUN_TRAIN_WEIGHTS.cmd` để huấn luyện trọng số thật từ các file CSV đó.

Mở CMD tại thư mục gốc `D:\KTMT\Project\Driver-Fatigue-Detection` và chạy lần lượt:
1. **Cài thư viện AI (chỉ làm một lần):**
   ```cmd
   python -m pip install -r AI_DoVanChung\requirements-ai.txt
   ```
2. **Trích xuất CSV từ video thật vào `outputs\`:**
   Khuyên dùng `--batch` để quét đủ cả video buồn ngủ (`d_*.mp4`) lẫn bình thường (`n_*.mp4`):
   ```cmd
   python AI_DoVanChung\detect.py --batch --no-window
   ```
   *(Nếu bạn chạy video hoàn toàn không buồn ngủ `n_*.mp4`, `train_weights.py` vẫn dùng toàn bộ dữ liệu tỉnh táo thật từ video đó và tự bổ sung lớp `WARNING` từ `training_dataset.csv` để huấn luyện bình thường).*
3. **Train Logistic Regression từ `outputs\` và cập nhật `ai_weights.hex`:**
   ```cmd
   Verilog_HoangDinhDuy_TranTuanAnh\AI_accelerator\RUN_TRAIN_WEIGHTS.cmd
   ```
4. **Đưa file CSV của video bất kỳ (kể cả video không buồn ngủ) qua mạch AI Accelerator phân tích:**
   ```cmd
   Verilog_HoangDinhDuy_TranTuanAnh\AI_accelerator\RUN_ANALYZE_CSV.cmd --csv outputs\n_1_ear_mar.csv
   ```
   *(Nếu không truyền `--csv`, script tự lấy file CSV mới nhất trong `outputs\` hoặc `AI_DoVanChung\test_vectors.csv`; kết quả phần cứng từng frame được lưu tại `sim\hw_predictions.csv`).*
5. **Chạy lại mô phỏng testbench chuẩn + GTKWave với bộ trọng số mới:**
   ```cmd
   RUN_VERILOG_AI_SIM.cmd
   ```
