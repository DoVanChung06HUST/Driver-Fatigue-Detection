# STATE PROTOCOL — Giao Thức Trạng Thái & Quy Tắc Phân Loại
**Module:** MIPS Assembly (Nguyễn Minh Hà)  
**Phiên bản:** 2.0 (Thống nhất 1:1 theo logic Verilog `AI_accelerator`)  
**Ngày cập nhật:** 26/11/2026  
**Trạng thái:** Đã đồng bộ hoàn toàn với phần cứng `ai_classifier.v` & `ai_temporal_filter.v`

---

## 1. MỤC ĐÍCH & PHẠM VI TÀI LIỆU

Tài liệu này chuẩn hóa giao thức định nghĩa trạng thái đầu ra, mô hình phân loại Logistic Regression fixed-point và quy tắc xử lý chuỗi thời gian để đồng bộ giữa các phân hệ:
* **AI (Đỗ Văn Chung):** Xuất luồng dữ liệu 6 cột (`timestamp_ms`, `ear`, `mar`, `ear_int`, `mar_int`, `face_detected`).
* **Verilog (Hoàng Đình Duy & Trần Tuấn Anh):** Phần cứng `AI_accelerator` (`ai_mac_unit.v`, `ai_classifier.v`, `ai_temporal_filter.v`, `ai_weights.hex`).
* **MIPS (Nguyễn Minh Hà):** Hiện thực phần mềm trên MARS 4.5 khớp 1:1 về toán học và máy trạng thái thời gian với khối `AI_accelerator`.
* **UI (Phạm Anh Tú):** Hiển thị chỉ số, cảnh báo và trạng thái mất mặt.

---

## 2. BẢNG MÃ HÓA TRẠNG THÁI ĐẦU RA (STATE CODES)

| Mã trạng thái | Tên hằng số | Ý nghĩa kỹ thuật | Biểu thị trên giao diện (UI) | Kích hoạt phần cứng (`AI_RESULT`) |
|:---:|:---|:---|:---|:---:|
| `0` | `STATUS_NORMAL` | Tài xế tỉnh táo, hoặc ứng viên cảnh báo chưa đủ $800\text{ ms}$ | Đèn xanh / "Tỉnh táo" | `0` |
| `1` | `STATUS_WARNING` | Cảnh báo: Logit vượt ngưỡng kéo dài liên tục $\ge 800\text{ ms}$ | Đèn đỏ / "CẢNH BÁO NGUY HIỂM" | `1` |
| `2` | `STATUS_UNKNOWN` | Không phát hiện mặt (`face=0`) hoặc dữ liệu thiếu (`-1`) | Đèn vàng / "MẤT DỮ LIỆU" | `2` |

---

## 3. MÔ HÌNH PHÂN LOẠI FRAME & THAM SỐ THỜI GIAN

Toàn bộ chỉ số đầu vào được chuẩn hóa ở dạng số nguyên cố định (**Fixed-Point $\times 1000$**) theo quy định trong `AI_DoVanChung/DATA_PROTOCOL.md`:
* `ear_int = floor(ear * 1000 + 0.5)`
* `mar_int = floor(mar * 1000 + 0.5)`

### 3.1. Bộ phân loại từng khung hình (Logistic Regression 64-bit MAC)
Thay vì so ngưỡng rời rạc `EAR < 200 || MAR > 500`, cả Verilog (`ai_mac_unit.v` + `ai_classifier.v`) và MIPS (`classifier.asm`) dùng chung phương trình tuyến tính 64-bit có dấu từ `ai_weights.hex` (`ai_weights_info.json`):

$$\text{logit\_z} = W_1 \cdot \text{ear\_int} + W_2 \cdot \text{mar\_int} + \text{BIAS}$$

| Tham số | Giá trị chuẩn (`ai_weights.hex`) | Điều kiện & Diễn giải |
|:---|:---:|:---|
| `WEIGHT_W1` | `-92581` | Trọng số cho `ear_int` ($\times 1000$) |
| `WEIGHT_W2` | `22119` | Trọng số cho `mar_int` ($\times 1000$) |
| `WEIGHT_BIAS` | `17402455` | Hệ số Bias ($\times 1{,}000{,}000$) |
| `WEIGHT_THRESHOLD` | `0` | • $\text{logit\_z} \ge 0$: Khung hình ứng viên `WARNING`.<br>• $\text{logit\_z} < 0$: Khung hình `NORMAL`. |
| `MIN_DURATION_MS` | `800 ms` | • $duration \le 799\text{ ms}$: Chưa cảnh báo, giữ `STATUS_NORMAL (0)`.<br>• $duration \ge 800\text{ ms}$: Kích hoạt `STATUS_WARNING (1)`. |
| `MAX_GAP_MS` | `300 ms` | • $\Delta t \le 300\text{ ms}$: Tiếp tục chuỗi thời gian.<br>• $\Delta t > 300\text{ ms}$: Hủy chuỗi cũ. |

*(Lưu ý: Với bộ trọng số mặc định và `mar_int = 27`, ranh giới kích hoạt ứng viên là `ear_int = 194` với $\text{logit\_z} = 38{,}954 \ge 0$, còn `ear_int = 195` cho $\text{logit\_z} = -53{,}627 < 0$).*

---

## 4. QUY TẮC BẮT BUỘC KHI PHÂN LOẠI & LỌC THỜI GIAN

### 4.1. Quy tắc kiểm tra dữ liệu hợp lệ & Xử lý mất mặt
1. Nếu `face_detected <= 0` hoặc `ear_int < 0` hoặc `mar_int < 0` (giá trị `-1`):
   * **Bắt buộc trả về `STATUS_UNKNOWN (2)`**.
   * **Reset ngay lập tức trạng thái chuỗi:** `streak_active = 0`, `has_last_valid = 0`, `start_ms = 0`, `last_valid_ms = 0`.
   * **Không hiểu `-1` hay mất mặt là nhắm mắt** và **không cộng dồn thời gian qua quãng mất mặt**.

### 4.2. Quy tắc timestamp không tăng (`non_monotonic`: $timestamp_{hiện tại} \le last\_valid\_ms$)
* Đồng bộ theo `ai_temporal_filter.v` (không trả về `UNKNOWN`):
  * Nếu khung hình hợp lệ là `NORMAL`: reset `streak_active = 0`, cập nhật `last_valid_ms = timestamp_{hiện tại}`, trả về `STATUS_NORMAL (0)`.
  * Nếu khung hình hợp lệ là ứng viên `WARNING`: **hủy chuỗi cũ**, **khởi tạo chuỗi mới ngay tại `timestamp_{hiện tại}`** (`streak_active = 1`, `start_ms = timestamp_{hiện tại}`, `dur = 0`), cập nhật `last_valid_ms = timestamp_{hiện tại}`, trả về `STATUS_NORMAL (0)` (hoặc `WARNING` nếu `MIN_DURATION_MS == 0`).

### 4.3. Quy tắc khoảng gián đoạn (Gap Rule)
* Khi `has_last_valid == 1` và timestamp tăng đúng chiều, tính $\Delta t = timestamp_{hiện tại} - last\_valid\_ms$.
* Nếu $\Delta t > 300\text{ ms}$: hủy chuỗi cũ (`streak_active = 0`). Nếu khung hình hiện tại là ứng viên `WARNING`, chuỗi mới bắt đầu tại `timestamp_{hiện tại}` (`dur = 0`).

### 4.4. Khi EAR và MAR cùng vi phạm đồng thời
* Phương trình tuyến tính $\text{logit\_z} = W_1 \cdot \text{ear\_int} + W_2 \cdot \text{mar\_int} + \text{BIAS}$ tự động kết hợp cả hai đặc trưng ($W_1 < 0$ khi mắt nhắm, $W_2 > 0$ khi miệng ngáp), dẫn tới $\text{logit\_z}$ dương lớn hơn và duy trì chung một chuỗi `STATUS_WARNING (1)`.

---

## 5. BỘ 34 FRAMES KIỂM THỬ CHUẨN (GOLDEN TEST VECTORS)

Toàn bộ 34 frames dưới đây đã được đối chiếu 1:1 giữa **MARS 4.5 (`classifier.asm`)** và **phần cứng Verilog (`ai_accelerator_top.v` mô phỏng bằng `iverilog`/`vvp`)**:

| Case | Frame | Time (ms) | EAR | MAR | Face | Logit Z (Verilog/MIPS) | Vết thời gian: start / last / gap / dur | Expected | Ý nghĩa kiểm thử |
|:---:|:---:|:---:|:---:|:---:|:---:|:---:|:---|:---:|:---|
| **Case 1** | 0 | 0 | 277 | 27 | 1 | -7,645,269 | start=-, last=0, gap=0, dur=0 | `0 (NORMAL)` | Khởi tạo ban đầu, tỉnh táo |
| **Case 2** | 1 | 100 | 195 | 27 | 1 | -53,627 | start=-, last=100, gap=100, dur=0 | `0 (NORMAL)` | **Biên Logistic NORMAL:** `ear=195, mar=27` ($\text{z} < 0$) |
| | 2 | 200 | 194 | 27 | 1 | +38,954 | start=200, last=200, gap=100, dur=0 | `0 (NORMAL)` | **Chớp mắt biên WARNING:** `ear=194` ($\text{z} \ge 0$), `dur=0` |
| | 3 | 300 | 280 | 27 | 1 | -7,923,012 | last=300, gap=100, streak reset | `0 (NORMAL)` | Mở mắt lại sau 100ms $\to$ Reset streak |
| **Case 3** | 4 | 400 | 200 | 500 | 1 | +9,945,755 | start=400, last=400, gap=100, dur=0 | `0 (NORMAL)` | **Kết hợp EAR=200, MAR=500:** Logit dương, ứng viên |
| | 5 | 450 | 280 | 27 | 1 | -7,923,012 | last=450, gap=50, streak reset | `0 (NORMAL)` | Hết vi phạm $\to$ Reset streak |
| **Case 4** | 6 | 500 | 39 | 27 | 1 | +14,389,009 | start=500, last=500, gap=50, dur=0 | `0 (NORMAL)` | Bắt đầu chuỗi nhắm mắt |
| | 7 | 700 | 39 | 27 | 1 | +14,389,009 | start=500, last=700, gap=200, dur=200 | `0 (NORMAL)` | Nhắm mắt liên tục (dur=200) |
| | 8 | 900 | 39 | 27 | 1 | +14,389,009 | start=500, last=900, gap=200, dur=400 | `0 (NORMAL)` | Nhắm mắt liên tục (dur=400) |
| | 9 | 1100 | 39 | 27 | 1 | +14,389,009 | start=500, last=1100, gap=200, dur=600 | `0 (NORMAL)` | Nhắm mắt liên tục (dur=600) |
| | 10 | 1299 | 39 | 27 | 1 | +14,389,009 | start=500, last=1299, gap=199, dur=799 | `0 (NORMAL)` | **Biên thời lượng:** dur=799ms (< 800) |
| | 11 | 1300 | 39 | 27 | 1 | +14,389,009 | start=500, last=1300, gap=1, dur=800 | `1 (WARNING)` | **Kích hoạt WARNING:** dur=800ms ($\ge 800\text{ ms}$) |
| | 12 | 1400 | 39 | 27 | 1 | +14,389,009 | start=500, last=1400, gap=100, dur=900 | `1 (WARNING)` | Tiếp tục duy trì WARNING |
| | 13 | 1500 | 275 | 27 | 1 | -7,460,107 | last=1500, gap=100, streak reset | `0 (NORMAL)` | Mở mắt trở lại $\to$ Reset NORMAL |
| **Case 5** | 14 | 3000 | 275 | 501 | 1 | +3,024,299 | gap=1500>300, start=3000, dur=0 | `0 (NORMAL)` | Bắt đầu chuỗi ngáp (`mar=501`) |
| | 15 | 3200 | 275 | 501 | 1 | +3,024,299 | start=3000, last=3200, gap=200, dur=200 | `0 (NORMAL)` | Ngáp liên tục (dur=200) |
| | 16 | 3400 | 275 | 501 | 1 | +3,024,299 | start=3000, last=3400, gap=200, dur=400 | `0 (NORMAL)` | Ngáp liên tục (dur=400) |
| | 17 | 3600 | 275 | 501 | 1 | +3,024,299 | start=3000, last=3600, gap=200, dur=600 | `0 (NORMAL)` | Ngáp liên tục (dur=600) |
| | 18 | 3800 | 275 | 950 | 1 | +12,955,730 | start=3000, last=3800, gap=200, dur=800 | `1 (WARNING)` | **Kích hoạt WARNING:** dur=800ms do ngáp |
| | 19 | 3900 | 39 | 950 | 1 | +34,804,846 | start=3000, last=3900, gap=100, dur=900 | `1 (WARNING)` | **EAR & MAR cùng vi phạm:** Duy trì WARNING |
| **Case 6** | 20 | 4000 | -1 | -1 | 0 | 0 (invalid) | reset streak & `has_last=0` | `2 (UNKNOWN)` | **Mất khuôn mặt (`face=0`)** |
| | 21 | 4100 | -1 | 27 | 1 | 0 (invalid) | reset streak & `has_last=0` | `2 (UNKNOWN)` | **Thiếu EAR (`ear=-1`)** |
| | 22 | 4150 | 277 | -1 | 1 | 0 (invalid) | reset streak & `has_last=0` | `2 (UNKNOWN)` | **Thiếu MAR (`mar=-1`)** |
| **Case 7** | 23 | 4200 | 39 | 27 | 1 | +14,389,009 | has_last=0 $\to$ start=4200, dur=0 | `0 (NORMAL)` | Vi phạm lại sau UNKNOWN (không cộng dồn) |
| | 24 | 4400 | 39 | 27 | 1 | +14,389,009 | start=4200, last=4400, gap=200, dur=200 | `0 (NORMAL)` | Tiếp tục chuỗi từ `4200` |
| | 25 | 4350 | 39 | 27 | 1 | +14,389,009 | t=4350 <= 4400 $\to$ reset, start=4350, dur=0 | `0 (NORMAL)` | **Non-monotonic (`<`):** Reset chuỗi cũ, bắt đầu lại tại `4350` |
| | 26 | 4650 | 39 | 27 | 1 | +14,389,009 | start=4350, last=4650, gap=300, dur=300 | `0 (NORMAL)` | Tiếp tục chuỗi từ `4350` |
| | 27 | 4950 | 39 | 27 | 1 | +14,389,009 | start=4350, last=4950, gap=300, dur=600 | `0 (NORMAL)` | Tiếp tục chuỗi từ `4350` |
| | 28 | 5000 | 39 | 27 | 1 | +14,389,009 | start=4350, last=5000, gap=50, dur=650 | `0 (NORMAL)` | Chứng minh đã reset ở `4350` (dur=650 < 800, chưa lên WARNING) |
| | 29 | 5150 | 39 | 27 | 1 | +14,389,009 | start=4350, last=5150, gap=150, dur=800 | `1 (WARNING)` | Chuỗi từ `4350` đạt `800 ms` $\to$ **WARNING** |
| **Case 8** | 30 | 6000 | 39 | 27 | 1 | +14,389,009 | gap=850>300 $\to$ hủy cũ, start=6000, dur=0 | `0 (NORMAL)` | Gap lớn ($850\text{ ms}$) $\to$ Hủy chuỗi cũ |
| | 31 | 6300 | 39 | 27 | 1 | +14,389,009 | start=6000, gap=300, dur=300 | `0 (NORMAL)` | **Biên Gap hợp lệ:** $\Delta t = 300\text{ ms} \le 300$ |
| | 32 | 6601 | 39 | 27 | 1 | +14,389,009 | gap=301>300 $\to$ hủy cũ, start=6601, dur=0 | `0 (NORMAL)` | **Biên Gap vi phạm:** $\Delta t = 301\text{ ms} > 300$ |
| | 33 | 6601 | 39 | 27 | 1 | +14,389,009 | t=6601 == 6601 $\to$ reset, start=6601, dur=0 | `0 (NORMAL)` | **Non-monotonic (`==`):** Reset và bắt đầu lại tại `6601` |
