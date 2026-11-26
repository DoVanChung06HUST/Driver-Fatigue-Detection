# MODULE MIPS ASSEMBLY — PHÂN LOẠI TRẠNG THÁI LÁI XE (DRIVER FATIGUE DETECTION)

Tài liệu thiết kế thuật toán phân loại Logistic Regression và bộ lọc thời gian thực bằng hợp ngữ **MIPS 32-bit**, chạy kiểm thử trên trình giả lập **MARS 4.5**, được đồng bộ 1:1 về toán học và máy trạng thái với khối phần cứng **Verilog `AI_accelerator`**.

---

## 1. TỔNG QUAN HỆ THỐNG

Module MIPS đảm nhiệm vai trò bộ phân loại phần mềm tham chiếu trong chuỗi xử lý của dự án:
```text
Webcam / MP4  ==>  AI (MediaPipe + OpenCV)  ==>  Fixed-Point (x1000)  ==>  [MIPS Assembly]  ==>  UI / Cảnh báo
```
* **Đầu vào:** Nhận 4 trường số nguyên đã chuẩn hóa từ module AI (`AI_DoVanChung/DATA_PROTOCOL.md`): `timestamp_ms`, `ear_int`, `mar_int`, `face_detected`.
* **Nhiệm vụ:**
  1. Kiểm tra tính hợp lệ của dữ liệu (`face_detected <= 0`, `ear_int < 0`, hoặc `mar_int < 0`).
  2. Tính phép nhân cộng dồn **64-bit có dấu (MAC)** cho mô hình Logistic Regression dùng chung bộ trọng số `ai_weights.hex` của Verilog.
  3. Lọc theo thời gian thực (`ai_temporal_filter.v` logic): xử lý đứt quãng (`gap > 300 ms`), timestamp không tăng (`t <= last_valid_ms`) và chỉ kích hoạt `WARNING` khi kéo dài liên tục $\ge 800\text{ ms}$.
* **Đầu ra:** Mã trạng thái lái xe (`0: NORMAL`, `1: WARNING`, `2: UNKNOWN`).

---

## 2. GIAO THỨC TRẠNG THÁI & ĐỒNG BỘ VỚI VERILOG

> [!NOTE]
> **Trạng thái đồng bộ:** Từ phiên bản này, module MIPS sử dụng **cùng bộ trọng số Logistic Regression** (`ai_weights.hex` / `ai_weights_info.json`) và **cùng quy tắc máy trạng thái thời gian** (`ai_temporal_filter.v`) với phân hệ Verilog của nhóm, đảm bảo đầu ra giữa phần mềm (MARS 4.5) và phần cứng (`ai_accelerator_top.v`) khớp 100% trên mọi khung hình.

### 2.1. Bảng mã hóa trạng thái đầu ra
| Mã | Hằng số (`.eqv`) | Ý nghĩa trạng thái | Trạng thái trên Verilog (`ai_classifier.v`) |
|:---:|:---|:---|:---:|
| `0` | `STATUS_NORMAL` | Tài xế tỉnh táo, hoặc ứng viên cảnh báo chưa đủ $800\text{ ms}$ | `STATUS_NORMAL` (`2'd0`) |
| `1` | `STATUS_WARNING` | Cảnh báo: Logit vượt ngưỡng kéo dài liên tục $\ge 800\text{ ms}$ | `STATUS_WARNING` (`2'd1`) |
| `2` | `STATUS_UNKNOWN` | Mất khuôn mặt (`face=0`) hoặc dữ liệu thiếu (`-1`) | `STATUS_UNKNOWN` (`2'd2`) |

### 2.2. Tham số mô hình Logistic & Bộ lọc thời gian
* Trọng số nạp từ `.data` trong `test_vectors_mips.asm` (do `generate_vectors.py` đọc tự động từ `../Verilog_HoangDinhDuy_TranTuanAnh/AI_accelerator/ai_weights.hex`):
  * `WEIGHT_W1 = -92581`
  * `WEIGHT_W2 = 22119`
  * `WEIGHT_BIAS = 17402455`
  * `WEIGHT_THRESHOLD = 0`
* Phương trình phân loại từng frame (64-bit signed):
  `logit_z = (WEIGHT_W1 * ear_int) + (WEIGHT_W2 * mar_int) + WEIGHT_BIAS`
  * `logit_z >= WEIGHT_THRESHOLD` $\implies$ Khung hình ứng viên `WARNING`.
  * `logit_z < WEIGHT_THRESHOLD` $\implies$ Khung hình `NORMAL`.
* Tham số thời gian (`.eqv` trong `classifier.asm`):
  * `.eqv MIN_DURATION_MS 800`: Kích hoạt cảnh báo khi `timestamp_ms - start_ms >= 800`.
  * `.eqv MAX_GAP_MS 300`: Hủy chuỗi cũ khi `(timestamp_ms - last_valid_ms) > 300`.

### 2.3. Quy tắc xử lý ngoại lệ (khớp `ai_temporal_filter.v`)
* **Mất mặt hoặc thiếu dữ liệu (`-1`):** Trả về `STATUS_UNKNOWN (2)`, xóa ngay chuỗi (`streak_active = 0`, `has_last_valid = 0`). Tuyệt đối không suy diễn là nhắm mắt.
* **Timestamp không tăng (`timestamp_ms <= last_valid_ms`):** Không trả về `UNKNOWN`; coi như đứt chuỗi cũ (`streak_active = 0`), khởi tạo chuỗi mới ngay tại `timestamp_ms` nếu frame hiện tại là ứng viên `WARNING` (hoặc giữ `NORMAL` nếu frame hiện tại `NORMAL`), đồng thời cập nhật `last_valid_ms = timestamp_ms`.

---

## 3. BẢNG PHÂN BỔ THANH GHI CỐ ĐỊNH (REGISTER MAPPING)

Toàn bộ trạng thái chuỗi được lưu trữ trực tiếp trên tập thanh ghi của MIPS:

| Thanh ghi | Tên biến logic | Vai trò và ý nghĩa sử dụng |
|:---|:---|:---|
| `$s0` | `streak_active` | Cờ trạng thái chuỗi (`1`: đang có chuỗi ứng viên WARNING, `0`: không) |
| `$s1` | `start_ms` | Mốc thời gian bắt đầu chuỗi ứng viên hiện tại |
| `$s2` | `last_valid_ms` | Mốc thời gian của khung hình hợp lệ gần nhất |
| `$s3` | `has_last_valid` | Cờ ghi nhận đã có khung hình hợp lệ trước đó (`1`: có, `0`: chưa) |
| `$s4` | `data_ptr` | Con trỏ duyệt mảng vector kiểm thử (`TEST_VECTORS`) |
| `$s5` | `pass_count` | Bộ đếm số lượng ca kiểm thử đạt (`PASS`) |
| `$s6` | `fail_count` | Bộ đếm số lượng ca kiểm thử thất bại (`FAIL`) |
| `$s7` | `expected_state` | Nhãn trạng thái kỳ vọng của khung hình hiện tại |
| `$a0..$a3` | `ts, ear, mar, face` | Tham số đầu vào của hàm `classify_frame` |
| `$v0`, `$v1` | `return_state` | Kết quả đầu ra (`0: NORMAL`, `1: WARNING`, `2: UNKNOWN`) |
| `$t0..$t7`, `HI/LO` | `scratch / MAC64` | Thanh ghi tạm tính nhân cộng dồn 64-bit có dấu (`mult`, `addu`, `sltu`) |

---

## 4. LƯU ĐỒ THUẬT TOÁN (FLOWCHART)

```mermaid
flowchart TD
    Start([Frame Input: a0, a1, a2, a3]) --> CheckValid{face <= 0 ||<br>ear < 0 || mar < 0?}
    
    CheckValid -- Đúng --> RetUnknown[v0 = UNKNOWN<br>streak_active = 0<br>has_last_valid = 0]
    
    CheckValid -- Sai --> CalcMAC["Tính 64-bit signed MAC:<br>logit_z = W1*ear + W2*mar + BIAS"]
    CalcMAC --> EvalLogit{logit_z >= THRESHOLD?}
    
    EvalLogit -- Sai --> HandleNormal[streak_active = 0<br>last_valid = t, has_last = 1<br>v0 = NORMAL]
    
    EvalLogit -- Đúng --> CheckCont{"has_last == 1 && streak == 1 &&<br>t > last_valid && (t - last_valid) <= 300?"}
    
    CheckCont -- Sai --> StartNew[streak_active = 1, start_ms = t<br>last_valid = t, has_last = 1<br>v0 = NORMAL]
    CheckCont -- Đúng --> CalcDur[last_valid = t, has_last = 1<br>duration = t - start_ms]
    
    CalcDur --> CheckDur{duration >= 800ms?}
    CheckDur -- Đúng --> RetWarning[v0 = WARNING]
    CheckDur -- Sai --> RetNormalCand[v0 = NORMAL]
    
    RetUnknown --> End([jr ra])
    HandleNormal --> End
    StartNew --> End
    RetWarning --> End
    RetNormalCand --> End
```

---

## 5. HƯỚNG DẪN CHẠY MÔ PHỎNG TRÊN MARS 4.5 & CẬP NHẬT VECTOR

### 5.1. Sinh lại vector từ bộ mẫu chuẩn hoặc CSV của AI
Từ thư mục `MIPS_NguyenMinhHa/`:
```bash
# Tạo lại bộ 34 Golden Frames chuẩn (tự đọc trọng số từ ai_weights.hex):
python generate_vectors.py --golden

# Hoặc chuyển đổi một file CSV 6 cột bất kỳ từ AI_DoVanChung:
python generate_vectors.py --csv ../AI_DoVanChung/test_vectors.csv --out test_vectors_mips.asm
```

### 5.2. Chạy trên giao diện MARS GUI
1. Mở MARS bằng cách nhấp đúp `Mars4_5.jar` (hoặc chạy `java -jar Mars4_5.jar`).
2. Chọn **File $\to$ Open...** và mở `MIPS_NguyenMinhHa/classifier.asm`.
3. Nhấn **F3** (Assemble) $\to$ **F5** (Go).
4. Quan sát kết quả tại tab **Run I/O Console**.

### 5.3. Chạy nhanh qua dòng lệnh (CLI)
```bash
java -jar path/to/Mars4_5.jar nc sm classifier.asm
```

---

## 6. MA TRẬN KIỂM THỬ (TEST MATRIX) & ĐỐI CHIẾU VERILOG

Bộ **34 frames** chuẩn đã được kiểm chứng chéo trên **MARS 4.5** và phần cứng **Verilog (`ai_accelerator_top.v` mô phỏng bằng `iverilog` + `vvp`)**, cho kết quả trùng khớp **34/34 frames (100% PASSED)**:

| Frame | Time (ms) | EAR | MAR | Face | Logit Z | Expected | MARS & Verilog | Trạng thái |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---:|
| `00` | 0 | 277 | 27 | 1 | -7,645,269 | NORMAL | NORMAL (dur=0) | `[PASS]` |
| `01` | 100 | 195 | 27 | 1 | -53,627 | NORMAL | NORMAL (dur=0) | `[PASS]` |
| `02` | 200 | 194 | 27 | 1 | +38,954 | NORMAL | NORMAL (dur=0) | `[PASS]` |
| `03` | 300 | 280 | 27 | 1 | -7,923,012 | NORMAL | NORMAL (dur=0) | `[PASS]` |
| `04` | 400 | 200 | 500 | 1 | +9,945,755 | NORMAL | NORMAL (dur=0) | `[PASS]` |
| `05` | 450 | 280 | 27 | 1 | -7,923,012 | NORMAL | NORMAL (dur=0) | `[PASS]` |
| `06..10` | 500..1299 | 39 | 27 | 1 | +14,389,009 | NORMAL | NORMAL (dur=0..799) | `[PASS]` |
| `11..12` | 1300..1400 | 39 | 27 | 1 | +14,389,009 | WARNING | WARNING (dur=800..900) | `[PASS]` |
| `13` | 1500 | 275 | 27 | 1 | -7,460,107 | NORMAL | NORMAL (dur=0) | `[PASS]` |
| `14..17` | 3000..3600 | 275 | 501 | 1 | +3,024,299 | NORMAL | NORMAL (dur=0..600) | `[PASS]` |
| `18` | 3800 | 275 | 950 | 1 | +12,955,730 | WARNING | WARNING (dur=800) | `[PASS]` |
| `19` | 3900 | 39 | 950 | 1 | +34,804,846 | WARNING | WARNING (dur=900) | `[PASS]` |
| `20..22` | 4000..4150 | -1/277 | -1/27 | 0/1 | 0 (invalid) | UNKNOWN | UNKNOWN (dur=0) | `[PASS]` |
| `23..24` | 4200..4400 | 39 | 27 | 1 | +14,389,009 | NORMAL | NORMAL (dur=0..200) | `[PASS]` |
| `25` | 4350 | 39 | 27 | 1 | +14,389,009 | NORMAL | NORMAL (reset, dur=0) | `[PASS]` |
| `26..28` | 4650..5000 | 39 | 27 | 1 | +14,389,009 | NORMAL | NORMAL (dur=300..650) | `[PASS]` |
| `29` | 5150 | 39 | 27 | 1 | +14,389,009 | WARNING | WARNING (dur=800) | `[PASS]` |
| `30..31` | 6000..6300 | 39 | 27 | 1 | +14,389,009 | NORMAL | NORMAL (dur=0..300) | `[PASS]` |
| `32..33` | 6601..6601 | 39 | 27 | 1 | +14,389,009 | NORMAL | NORMAL (gap/non-mono reset, dur=0) | `[PASS]` |

---

## 7. GIỚI HẠN THỰC NGHIỆM

* Các trọng số mặc định trong `ai_weights.hex` hiện được huấn luyện từ dữ liệu hiệu chuẩn ban đầu (`training_dataset.csv`) nên chỉ phục vụ kiểm chứng logic phần cứng/phần mềm.
* **Không tuyên bố độ chính xác phần trăm nhận diện buồn ngủ** nếu chưa đánh giá trên bộ dữ liệu video có nhãn chuẩn y khoa (Ground Truth Annotation).

---

## 8. GỢI Ý TÍCH HỢP CHO NHÓM INTEGRATION

* Toàn bộ thuật toán phân loại được đóng gói hoàn chỉnh trong chương trình con độc lập **`classify_frame`** (nhận `$a0..$a3`, trả kết quả tại `$v0`, kết thúc bằng `jr $ra`).
* Nhóm Integration có thể dùng `generate_vectors.py --csv <file.csv>` để xuất trực tiếp dữ liệu từ `AI_DoVanChung/detect.py` sang MIPS và chạy đối chiếu 1:1 với `Verilog_HoangDinhDuy_TranTuanAnh/AI_accelerator/analyze_csv_hw.py`.
