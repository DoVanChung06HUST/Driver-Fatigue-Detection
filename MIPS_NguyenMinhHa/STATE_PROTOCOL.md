# STATE PROTOCOL — Giao Thức Trạng Thái & Quy Tắc Phân Loại
**Module:** MIPS Assembly (Nguyễn Minh Hà)  
**Phiên bản:** 1.0 (Bản thảo đề xuất nội bộ nhóm)  
**Ngày soạn:** 18/11/2026  
**Trạng thái:** Đề xuất kỹ thuật của Hà — Chờ nhóm thống nhất chính thức

---

## 1. MỤC ĐÍCH & PHẠM VI TÀI LIỆU

Tài liệu này chuẩn hóa giao thức định nghĩa trạng thái đầu ra, các ngưỡng hình học, dấu so sánh biên và quy tắc xử lý chuỗi thời gian nhằm đồng bộ giữa 4 phân hệ:
* **AI (Đỗ Văn Chung):** Xuất luồng dữ liệu 6 cột (EAR, MAR, Fixed-point, Timestamp).
* **MIPS (Nguyễn Minh Hà):** Phân loại trạng thái và lọc thời gian bằng mã nguồn Assembly.
* **Verilog (Hoàng Đình Duy & Trần Tuấn Anh):** Hiện thực logic phân loại trên phần cứng SoC.
* **UI (Phạm Anh Tú):** Hiển thị trực quan chỉ số, cảnh báo và trạng thái mất mặt.

> [!NOTE]
> **Thông báo gửi nhóm (Chung, Duy, Tuấn Anh, Tú):**  
> Các tham số ngưỡng và thời lượng trong tài liệu này được trích xuất khớp với logic thử nghiệm trong `AI_DoVanChung/metrics.py`. Các quy tắc dấu biên, xử lý mất mặt và mã hóa trạng thái là **đề xuất mặc định của Hà**. MIPS sẽ sử dụng quy chuẩn này để lập trình và nghiệm thu độc lập. Nếu các thành viên không có phản đối trước ngày chốt chung, đây sẽ là giao thức nghiệm thu chính thức của toàn nhóm.

---

## 2. ĐỀ XUẤT BẢNG MÃ HÓA TRẠNG THÁI (STATE CODES)

| Mã trạng thái | Tên hằng số | Ý nghĩa kỹ thuật | Biểu thị trên giao diện (UI) | Kích hoạt phần cứng (Buzzer) |
|:---:|:---|:---|:---|:---:|
| `0` | `STATUS_NORMAL` | Tài xế tỉnh táo, mắt mở bình thường, không ngáp kéo dài | Đèn xanh / "Tỉnh táo" | Tắt (`0`) |
| `1` | `STATUS_WARNING` | Cảnh báo: Nhắm mắt hoặc ngáp liên tục $\ge 800\text{ ms}$ | Đèn đỏ / "CẢNH BÁO NGUY HIỂM" | Bật (`1`) |
| `2` | `STATUS_UNKNOWN` | Không phát hiện mặt, dữ liệu thiếu hoặc lỗi thời gian | Đèn vàng / "MẤT DỮ LIỆU" | Tắt (`0`) |

*(Ghi chú: Thứ tự mã `0: NORMAL`, `1: WARNING` khớp với thanh ghi `AI_RESULT` của khối Verilog SoC. Mã `2: UNKNOWN` biểu thị mất dữ liệu).*

---

## 3. THAM SỐ NGƯỠNG & DẤU SO SÁNH BIÊN (BOUNDARY CONDITIONS)

Toàn bộ chỉ số đo được chuẩn hóa ở dạng số nguyên cố định (**Fixed-Point $\times 1000$**) theo quy định trong `AI_DoVanChung/DATA_PROTOCOL.md`:
* `ear_int = floor(ear * 1000 + 0.5)`
* `mar_int = floor(mar * 1000 + 0.5)`

### Bảng tham số ngưỡng:
| Tham số | Giá trị | Dấu so sánh biên | Diễn giải quy tắc |
|:---|:---:|:---:|:---|
| **EAR Threshold** | `200` ($0.20$) | `ear_int < 200` | • $ear\_int \le 199$: Mắt nhắm ứng viên (Vi phạm).<br>• $ear\_int \ge 200$: Mắt mở bình thường. |
| **MAR Threshold** | `500` ($0.50$) | `mar_int > 500` | • $mar\_int \ge 501$: Miệng ngáp ứng viên (Vi phạm).<br>• $mar\_int \le 500$: Miệng ngậm bình thường. |
| **Min Duration** | `800 ms` | $duration \ge 800$ | • $duration \le 799\text{ ms}$: Chưa kích hoạt cảnh báo, vẫn giữ `STATUS_NORMAL (0)`.<br>• $duration \ge 800\text{ ms}$: Kích hoạt cảnh báo `STATUS_WARNING (1)`. |
| **Max Gap** | `300 ms` | $\Delta t > 300$ | • $\Delta t \le 300\text{ ms}$: Khoảng cách giữa 2 frame liên tiếp hợp lệ $\implies$ Tiếp tục chuỗi.<br>• $\Delta t > 300\text{ ms}$: Mất mẫu quá lâu $\implies$ Hủy chuỗi cũ. |

---

## 4. QUY TẮC BẮT BUỘC KHI LẬP TRÌNH PHÂN LOẠI

### 4.1. Quy tắc kiểm tra dữ liệu hợp lệ & Xử lý mất mặt
1. Kiểm tra ưu tiên:
   * Nếu `face_detected <= 0` (mất khuôn mặt).
   * Hoặc `ear_int < 0` (dữ liệu EAR thiếu / giá trị `-1`).
   * Hoặc `mar_int < 0` (dữ liệu MAR thiếu / giá trị `-1`).
2. Xử lý:
   * **Bắt buộc trả về `STATUS_UNKNOWN (2)`**.
   * **Reset ngay lập tức trạng thái chuỗi thời gian:** `streak_active = 0`, `has_last_valid = 0`.
   * **Tuyệt đối không được hiểu `-1` hay mất mặt là tài xế đang nhắm mắt.**
   * **Tuyệt đối không cộng dồn thời gian qua khoảng thời gian mất mặt.**

### 4.2. Quy tắc kiểm tra tính đơn điệu của thời gian (Non-monotonic Timestamp)
* Nếu hệ thống đã ghi nhận mốc hợp lệ trước đó (`has_last_valid == 1`) nhưng mốc thời gian hiện tại $timestamp_{hiện tại} \le last\_valid\_ms$:
  * Coi là dữ liệu khung hình bị lỗi hoặc trễ nhịp mạng.
  * Trả về `STATUS_UNKNOWN (2)`, xóa chuỗi thời gian: `streak_active = 0`, `has_last_valid = 0`.

### 4.3. Quy tắc xử lý khoảng gián đoạn (Gap Rule)
* Khi `has_last_valid == 1`, tính khoảng cách $\Delta t = timestamp_{hiện tại} - last\_valid\_ms$.
* Nếu $\Delta t > 300\text{ ms}$:
  * Hủy chuỗi cũ (`streak_active = 0`).
  * Nếu frame hiện tại vi phạm (`ear_int < 200` hoặc `mar_int > 500`), **chuỗi cảnh báo mới sẽ bắt đầu tính từ chính frame hiện tại** ($start\_ms = timestamp_{hiện tại}$, $duration = 0\text{ ms}$).

### 4.4. Quy tắc ưu tiên khi EAR và MAR cùng vi phạm đồng thời
* Cả hai điều kiện đều là biểu hiện của tài xế đang mệt mỏi / mất tập trung.
* Khi cả hai cùng xảy ra đồng thời ở một khung hình, hệ thống tính chung vào một chuỗi thời gian duy nhất, duy trì cảnh báo `STATUS_WARNING (1)`, không phân chia độ ưu tiên hơn kém.

---

## 5. BỘ 25 FRAMES KIỂM THỬ CHUẨN (GOLDEN TEST VECTORS)

Toàn bộ 25 frames dưới đây đã được mô phỏng tay chi tiết theo thuật toán và dùng làm căn cứ kiểm thử tự động so khớp `[PASS]` / `[FAIL]`:

| Case | Frame | Time (ms) | EAR | MAR | Face | Trace tính toán: start / last / gap / dur | Expected State | Ý nghĩa kiểm thử |
|:---:|:---:|:---:|:---:|:---:|:---:|:---|:---:|:---|
| **Case 1** | 0 | 0 | 277 | 27 | 1 | start=-, last=0, gap=0, dur=0 | `0 (NORMAL)` | Frame khởi tạo, tài xế bình thường |
| **Case 2** | 1 | 100 | 200 | 500 | 1 | start=-, last=100, gap=100, dur=0 | `0 (NORMAL)` | **Biên không vi phạm:** EAR=200, MAR=500 $\to$ Vẫn bình thường |
| **Case 3** | 2 | 200 | 199 | 27 | 1 | start=200, last=200, gap=100, dur=0 | `0 (NORMAL)` | **Chớp mắt (Đầu chuỗi):** EAR=199 (< 200) $\to$ Ứng viên (dur=0 < 800) |
| | 3 | 300 | 280 | 27 | 1 | last=300, gap=100, streak reset | `0 (NORMAL)` | **Chớp mắt (Kết thúc):** Mắt mở lại sau 100ms $\to$ Reset streak về NORMAL |
| **Case 4** | 4 | 500 | 39 | 27 | 1 | start=500, last=500, gap=200, dur=0 | `0 (NORMAL)` | Bắt đầu chuỗi nhắm mắt thật sự |
| | 5 | 700 | 39 | 27 | 1 | start=500, last=700, gap=200, dur=200 | `0 (NORMAL)` | Nhắm mắt liên tục (dur=200 < 800) |
| | 6 | 900 | 39 | 27 | 1 | start=500, last=900, gap=200, dur=400 | `0 (NORMAL)` | Nhắm mắt liên tục (dur=400 < 800) |
| | 7 | 1100 | 39 | 27 | 1 | start=500, last=1100, gap=200, dur=600 | `0 (NORMAL)` | Nhắm mắt liên tục (dur=600 < 800) |
| | 8 | 1299 | 39 | 27 | 1 | start=500, last=1299, gap=199, dur=799 | `0 (NORMAL)` | **Biên thời lượng:** dur=799ms (< 800) $\to$ Vẫn NORMAL |
| | 9 | 1300 | 39 | 27 | 1 | start=500, last=1300, gap=1, dur=800 | `1 (WARNING)` | **Kích hoạt WARNING:** dur=800ms ($\ge 800\text{ ms}$) |
| | 10 | 1400 | 39 | 27 | 1 | start=500, last=1400, gap=100, dur=900 | `1 (WARNING)` | Tiếp tục nhắm mắt $\to$ Duy trì WARNING |
| | 11 | 1500 | 275 | 27 | 1 | last=1500, gap=100, streak reset | `0 (NORMAL)` | Mở mắt trở lại $\to$ Hết vi phạm, về NORMAL |
| **Case 5** | 12 | 3000 | 275 | 501 | 1 | gap=1500>300 (hủy cũ), start=3000, last=3000, dur=0 | `0 (NORMAL)` | **Biên ngáp:** MAR=501 (> 500) $\to$ Bắt đầu chuỗi ngáp |
| | 13 | 3200 | 275 | 501 | 1 | start=3000, last=3200, gap=200, dur=200 | `0 (NORMAL)` | Ngáp liên tục (dur=200 < 800) |
| | 14 | 3400 | 275 | 501 | 1 | start=3000, last=3400, gap=200, dur=400 | `0 (NORMAL)` | Ngáp liên tục (dur=400 < 800) |
| | 15 | 3600 | 275 | 501 | 1 | start=3000, last=3600, gap=200, dur=600 | `0 (NORMAL)` | Ngáp liên tục (dur=600 < 800) |
| | 16 | 3800 | 275 | 950 | 1 | start=3000, last=3800, gap=200, dur=800 | `1 (WARNING)` | **Kích hoạt WARNING:** dur=800ms ($\ge 800\text{ ms}$) do ngáp |
| | 17 | 3900 | 39 | 950 | 1 | start=3000, last=3900, gap=100, dur=900 | `1 (WARNING)` | **EAR & MAR cùng vi phạm:** Duy trì WARNING |
| **Case 6** | 18 | 4000 | -1 | -1 | 0 | face=0 $\to$ reset streak & last_valid | `2 (UNKNOWN)` | **Mất khuôn mặt:** Bắt buộc UNKNOWN, xóa chuỗi |
| | 19 | 4100 | -1 | 27 | 1 | ear=-1 $\to$ reset streak & last_valid | `2 (UNKNOWN)` | **Dữ liệu thiếu:** ear=-1 $\to$ UNKNOWN, xóa chuỗi |
| **Case 7** | 20 | 4200 | 39 | 27 | 1 | has_last=0 $\to$ start=4200, last=4200, dur=0 | `0 (NORMAL)` | **Vi phạm sau UNKNOWN:** Chuỗi mới, KHÔNG cộng dồn |
| **Case 8** | 21 | 4200 | 39 | 27 | 1 | t=4200 <= last=4200 $\to$ timestamp lỗi | `2 (UNKNOWN)` | **Timestamp không tăng:** Dữ liệu lỗi $\to$ UNKNOWN |
| **Case 9** | 22 | 5000 | 39 | 27 | 1 | has_last=0 $\to$ start=5000, last=5000, dur=0 | `0 (NORMAL)` | Khởi tạo chuỗi mới sau UNKNOWN (dur=0 < 800) |
| | 23 | 5300 | 39 | 27 | 1 | gap = 300ms ($\le 300$) $\to$ start=5000, dur=300 | `0 (NORMAL)` | **Biên Gap hợp lệ:** $\Delta t = 300\text{ ms} \implies$ Duy trì chuỗi |
| | 24 | 5601 | 39 | 27 | 1 | gap = 301ms (> 300) $\to$ HỦY streak cũ, start=5601, dur=0 | `0 (NORMAL)` | **Biên Gap vi phạm:** $\Delta t = 301\text{ ms} \implies$ Hủy streak cũ, tính chuỗi mới |

