# MODULE MIPS ASSEMBLY — PHÂN LOẠI TRẠNG THÁI LÁI XE (DRIVER FATIGUE DETECTION)

Tài liệu thiết kế thuật toán phân loại và bộ lọc thời gian thực bằng hợp ngữ **MIPS 32-bit**, chạy kiểm thử trên trình giả lập **MARS 4.5**.

---

## 1. TỔNG QUAN HỆ THỐNG

Module MIPS đảm nhiệm vai trò ra quyết định logic trong chuỗi xử lý của dự án:
```text
Webcam / MP4  ==>  AI (MediaPipe + OpenCV)  ==>  Fixed-Point (x1000)  ==>  [MIPS Assembly]  ==>  UI / Cảnh báo
```
* **Đầu vào:** Nhận luồng dữ liệu 4 trường số nguyên đã chuẩn hóa từ module AI: `timestamp_ms`, `ear_int`, `mar_int`, `face_detected`.
* **Nhiệm vụ:**
  1. Kiểm tra tính hợp lệ của dữ liệu khung hình (xử lý mất mặt `face_detected = 0` hoặc dữ liệu thiếu `-1`).
  2. Kiểm tra tính đơn điệu của thời gian (phát hiện lỗi lặp frame hoặc timestamp nhảy lùi).
  3. Xử lý khoảng gián đoạn lấy mẫu (Gap rule).
  4. Đánh giá ngưỡng hình học của mắt (EAR) và miệng (MAR).
  5. Bộ lọc thời gian thực (Temporal Persistence Filter) nhằm chống báo động giả do chớp mắt tự nhiên hoặc nói chuyện.
* **Đầu ra:** Mã trạng thái lái xe (`0: NORMAL`, `1: WARNING`, `2: UNKNOWN`).

---

## 2. GIAO THỨC TRẠNG THÁI ĐỀ XUẤT & TÌNH TRẠNG XÁC NHẬN

> [!NOTE]
> **Tình trạng xác nhận:** Các giá trị số học (`EAR = 200`, `MAR = 500`, `duration = 800ms`, `gap = 300ms`) được lấy khớp với các tham số thử nghiệm trong mã nguồn `AI_DoVanChung/metrics.py`. Các quy tắc dấu so sánh biên và mã hóa trạng thái dưới đây là **đề xuất mặc định của Hà**, đã được gửi trong `STATE_PROTOCOL.md` để chờ nhóm xác nhận chính thức.

### 2.1. Bảng mã hóa trạng thái đầu ra
| Mã | Hằng số (`.eqv`) | Ý nghĩa trạng thái | Hiển thị giao diện |
|:---:|:---|:---|:---:|
| `0` | `STATUS_NORMAL` | Tài xế tỉnh táo, mắt mở bình thường, không ngáp kéo dài | Bình thường |
| `1` | `STATUS_WARNING` | Cảnh báo: Nhắm mắt hoặc ngáp liên tục $\ge 800\text{ ms}$ | CẢNH BÁO |
| `2` | `STATUS_UNKNOWN` | Mất khuôn mặt, dữ liệu thiếu hoặc lỗi thời gian | MẤT MẶT / LỖI |

### 2.2. Bảng tham số ngưỡng & Dấu so sánh biên
* `.eqv EAR_THRESHOLD 200`: Mắt nhắm ứng viên khi `ear_int < 200` ($\le 199$ là vi phạm; $\ge 200$ là bình thường).
* `.eqv MAR_THRESHOLD 500`: Miệng ngáp ứng viên khi `mar_int > 500` ($\ge 501$ là vi phạm; $\le 500$ là bình thường).
* `.eqv MIN_DURATION_MS 800`: Thời lượng cảnh báo tối thiểu $duration = timestamp - start\_ms \ge 800\text{ ms}$ ($799\text{ ms}$ vẫn là `NORMAL`, $800\text{ ms}$ lần đầu lên `WARNING`).
* `.eqv MAX_GAP_MS 300`: Khoảng gián đoạn tối đa giữa 2 frame liên tiếp $\Delta t = timestamp - last\_valid\_ms > 300\text{ ms}$ ($\le 300\text{ ms}$ tính liên tục; $> 300\text{ ms}$ hủy chuỗi cũ).

### 2.3. Quy tắc xử lý đặc biệt
* **Mất mặt hoặc thiếu dữ liệu:** Khi `face_detected <= 0` hoặc có trường đo bằng `-1` $\implies$ Trả về `STATUS_UNKNOWN (2)`, reset ngay chuỗi đếm thời gian. Tuyệt đối không suy diễn nhắm mắt xuyên qua quãng mất mặt.
* **Timestamp không tăng:** Khi $timestamp_{hiện tại} \le last\_valid\_ms \implies$ Trả về `STATUS_UNKNOWN (2)`, xóa chuỗi.
* **Cả EAR và MAR cùng vi phạm:** Được tính chung vào một chuỗi vi phạm liên tục, cùng dẫn đến `STATUS_WARNING (1)`.

---

## 3. BẢNG PHÂN BỔ THANH GHI CỐ ĐỊNH (REGISTER MAPPING)

Toàn bộ trạng thái chuỗi được lưu trữ trực tiếp trên tập thanh ghi của MIPS để tối ưu hiệu năng:

| Thanh ghi | Tên biến logic | Vai trò và ý nghĩa sử dụng |
|:---|:---|:---|
| `$s0` | `streak_active` | Cờ trạng thái chuỗi (`1`: đang có chuỗi vi phạm ứng viên, `0`: bình thường) |
| `$s1` | `start_ms` | Mốc thời gian bắt đầu chuỗi vi phạm hiện tại |
| `$s2` | `last_valid_ms` | Mốc thời gian của khung hình hợp lệ gần nhất |
| `$s3` | `has_last_valid` | Cờ ghi nhận đã có khung hình hợp lệ trước đó (`1`: có, `0`: chưa) |
| `$s4` | `data_ptr` | Con trỏ duyệt mảng vector kiểm thử (`TEST_VECTORS`) |
| `$s5` | `pass_count` | Bộ đếm số lượng ca kiểm thử đạt (`PASS`) |
| `$s6` | `fail_count` | Bộ đếm số lượng ca kiểm thử thất bại (`FAIL`) |
| `$s7` | `expected_state` | Nhãn trạng thái kỳ vọng của khung hình hiện tại |
| `$a0` | `timestamp_ms` | Tham số đầu vào: Mốc thời gian khung hình (ms) |
| `$a1` | `ear_int` | Tham số đầu vào: Chỉ số độ mở mắt Fixed-Point ($\times 1000$) |
| `$a2` | `mar_int` | Tham số đầu vào: Chỉ số độ mở miệng Fixed-Point ($\times 1000$) |
| `$a3` | `face_detected` | Tham số đầu vào: Cờ phát hiện khuôn mặt (`1` hoặc `0`) |
| `$v0` | `return_state` | Kết quả đầu ra: Mã trạng thái (`0: NORMAL`, `1: WARNING`, `2: UNKNOWN`) |
| `$v1` | `saved_state` | Bản sao an toàn của mã trạng thái phục vụ Test Harness |

---

## 4. LƯU ĐỒ THUẬT TOÁN (FLOWCHART)

```mermaid
flowchart TD
    Start([Frame Input: a0, a1, a2, a3]) --> CheckValid{face <= 0 ||<br>ear < 0 || mar < 0?}
    
    CheckValid -- Đúng --> RetUnknown[v0 = UNKNOWN<br>streak_active = 0<br>has_last_valid = 0]
    
    CheckValid -- Sai --> CheckNonMono{has_last == 1 &&<br>t <= last_valid?}
    CheckNonMono -- Đúng --> RetUnknown
    
    CheckNonMono -- Sai --> CheckGap{has_last == 1 &&<br>t - last_valid > 300ms?}
    CheckGap -- Đúng --> ClearStreak[streak_active = 0]
    CheckGap -- Sai --> EvalThreshold
    ClearStreak --> EvalThreshold
    
    EvalThreshold{ear < 200 ||<br>mar > 500?}
    
    EvalThreshold -- Không vi phạm --> HandleNormal[streak_active = 0<br>last_valid = t, has_last = 1<br>v0 = NORMAL]
    
    EvalThreshold -- Có vi phạm --> CheckStreak{streak_active == 1?}
    CheckStreak -- Sai --> StartStreak[streak_active = 1<br>start_ms = t]
    CheckStreak -- Đúng --> CalcDur
    StartStreak --> CalcDur[last_valid = t, has_last = 1<br>duration = t - start_ms]
    
    CalcDur --> CheckDur{duration >= 800ms?}
    CheckDur -- Đúng --> RetWarning[v0 = WARNING]
    CheckDur -- Sai --> RetNormalCandidate[v0 = NORMAL]
    
    RetUnknown --> End([jr ra])
    HandleNormal --> End
    RetWarning --> End
    RetNormalCandidate --> End
```

---

## 5. HƯỚNG DẪN CHẠY MÔ PHỎNG TRÊN MARS 4.5

### Cách 1: Chạy trực tiếp trên giao diện MARS GUI
1. Mở MARS bằng cách nhấp đúp chuột vào file `Mars4_5.jar` (hoặc chạy lệnh: `java -jar Mars4_5.jar`).
2. Chọn menu **File $\to$ Open...** và mở file `MIPS_NguyenMinhHa/classifier.asm`.
3. Nhấn **F3** (hoặc menu *Run $\to$ Assemble*) để biên dịch chương trình.
4. Nhấn **F5** (hoặc menu *Run $\to$ Go*) để chạy mô phỏng.
5. Quan sát kết quả tại tab **Run I/O Console** phía dưới.

### Cách 2: Chạy nhanh qua dòng lệnh (Command Line)
Mở Terminal / PowerShell tại thư mục `MIPS_NguyenMinhHa/` và chạy:
```bash
java -jar path/to/Mars4_5.jar nc sm classifier.asm
```
*(Trong đó `nc` là No Copyright banner, `sm` là Start at Main).*

---

## 6. MA TRẬN KIỂM THỬ (TEST MATRIX) & KẾT QUẢ THỰC TẾ

Chương trình đã được kiểm thử tự động trên bộ 25 frames chuẩn, bao phủ 9 nhóm kịch bản kiểm thử biên:

| Frame | Time (ms) | EAR | MAR | Face | Vết tính toán (start / gap / dur) | Expected | Kết quả thực tế | Trạng thái |
|:---:|:---:|:---:|:---:|:---:|:---|:---:|:---:|:---:|
| `00` | 0 | 277 | 27 | 1 | start=-, gap=0, dur=0 | NORMAL | NORMAL | `[PASS]` |
| `01` | 100 | 200 | 500 | 1 | start=-, gap=100, dur=0 | NORMAL | NORMAL | `[PASS]` |
| `02` | 200 | 199 | 27 | 1 | start=200, gap=100, dur=0 | NORMAL | NORMAL | `[PASS]` |
| `03` | 300 | 280 | 27 | 1 | gap=100, streak reset | NORMAL | NORMAL | `[PASS]` |
| `04` | 500 | 39 | 27 | 1 | start=500, gap=200, dur=0 | NORMAL | NORMAL | `[PASS]` |
| `05` | 700 | 39 | 27 | 1 | start=500, gap=200, dur=200 | NORMAL | NORMAL | `[PASS]` |
| `06` | 900 | 39 | 27 | 1 | start=500, gap=200, dur=400 | NORMAL | NORMAL | `[PASS]` |
| `07` | 1100 | 39 | 27 | 1 | start=500, gap=200, dur=600 | NORMAL | NORMAL | `[PASS]` |
| `08` | 1299 | 39 | 27 | 1 | start=500, gap=199, dur=799 | NORMAL | NORMAL | `[PASS]` |
| `09` | 1300 | 39 | 27 | 1 | start=500, gap=1, dur=800 | WARNING | WARNING | `[PASS]` |
| `10` | 1400 | 39 | 27 | 1 | start=500, gap=100, dur=900 | WARNING | WARNING | `[PASS]` |
| `11` | 1500 | 275 | 27 | 1 | gap=100, streak reset | NORMAL | NORMAL | `[PASS]` |
| `12` | 3000 | 275 | 501 | 1 | gap=1500>300 (reset cũ), start=3000, dur=0 | NORMAL | NORMAL | `[PASS]` |
| `13` | 3200 | 275 | 501 | 1 | start=3000, gap=200, dur=200 | NORMAL | NORMAL | `[PASS]` |
| `14` | 3400 | 275 | 501 | 1 | start=3000, gap=200, dur=400 | NORMAL | NORMAL | `[PASS]` |
| `15` | 3600 | 275 | 501 | 1 | start=3000, gap=200, dur=600 | NORMAL | NORMAL | `[PASS]` |
| `16` | 3800 | 275 | 950 | 1 | start=3000, gap=200, dur=800 | WARNING | WARNING | `[PASS]` |
| `17` | 3900 | 39 | 950 | 1 | start=3000, gap=100, dur=900 | WARNING | WARNING | `[PASS]` |
| `18` | 4000 | -1 | -1 | 0 | face=0 $\to$ reset streak | UNKNOWN | UNKNOWN | `[PASS]` |
| `19` | 4100 | -1 | 27 | 1 | ear=-1 $\to$ reset streak | UNKNOWN | UNKNOWN | `[PASS]` |
| `20` | 4200 | 39 | 27 | 1 | has_last=0 $\to$ start=4200, dur=0 | NORMAL | NORMAL | `[PASS]` |
| `21` | 4200 | 39 | 27 | 1 | t=4200 <= last=4200 $\to$ timestamp lỗi | UNKNOWN | UNKNOWN | `[PASS]` |
| `22` | 5000 | 39 | 27 | 1 | has_last=0 $\to$ start=5000, dur=0 | NORMAL | NORMAL | `[PASS]` |
| `23` | 5300 | 39 | 27 | 1 | gap = 300ms $\le 300$, dur=300 | NORMAL | NORMAL | `[PASS]` |
| `24` | 5601 | 39 | 27 | 1 | gap = 301ms > 300 $\to$ hủy cũ, start=5601, dur=0 | NORMAL | NORMAL | `[PASS]` |

**Tổng kết:** **25/25 frames PASSED (Tỷ lệ chính xác: 100%)**.

---

## 7. GIỚI HẠN THỰC NGHIỆM

* Mô hình sử dụng các chỉ số hình học của mắt (EAR) và miệng (MAR) kết hợp bộ lọc thời gian thực.
* Các ngưỡng `EAR = 0.20`, `MAR = 0.50`, thời lượng `800ms` là các tham số minh họa cho logic xử lý của hệ thống vi xử lý, **tuyệt đối không được xem là tiêu chuẩn chẩn đoán y khoa**.
* **Không tuyên bố độ chính xác phần trăm nhận diện buồn ngủ** nếu chưa được đánh giá và hiệu chuẩn trên bộ dữ liệu có nhãn chuẩn (Ground Truth Annotation).

---

## 8. GỢI Ý TÍCH HỢP CHO NHÓM INTEGRATION

* Toàn bộ thuật toán phân loại được đóng gói hoàn chỉnh trong chương trình con độc lập **`classify_frame`** (nhận `$a0..$a3`, trả kết quả tại `$v0`, kết thúc bằng `jr $ra`).
* Nhóm Integration có thể dễ dàng nạp luồng dữ liệu thời gian thực hoặc file CSV bất kỳ qua script `generate_vectors.py` để chạy thử nghiệm và đối chiếu kết quả với các phân hệ khác (Verilog / UI).
