# DATA PROTOCOL — AI → MIPS / Verilog / UI

**Module:** AI (Đỗ Văn Chung)  
**Scope:** Trích xuất dữ liệu đặc trưng từ video, không phụ trách suy luận phần cứng.  
**Trạng thái:** Giao thức dữ liệu đề xuất để nhóm thống nhất trước khi tích hợp.

## 1. Luồng dữ liệu

`Webcam / MP4 → OpenCV → MediaPipe Face Landmarker → EAR & MAR → CSV / Fixed-point → MIPS + Verilog (mô phỏng) → UI`

Face Landmarker cung cấp tối đa 478 điểm landmark cho khuôn mặt đang theo dõi. AI sử dụng các điểm landmark quanh mắt và miệng để trích xuất đặc trưng **không có nhãn phân loại**.

## 2. Giao thức CSV (đúng thứ tự, 6 cột)

```csv
timestamp_ms,ear,mar,ear_int,mar_int,face_detected
0,0.2770,0.0270,277,27,1
1000,0.0390,0.0270,39,27,1
2000,0.2750,0.9510,275,951,1
3000,,,-1,-1,0
```

| Trường | Kiểu dữ liệu | Ý nghĩa |
|---|---|---|
| `timestamp_ms` | integer >= 0 | Thời điểm của khung hình, tính bằng mili giây |
| `ear` | float hoặc trống | EAR trung bình hai mắt |
| `mar` | float hoặc trống | MAR theo các điểm của môi trong |
| `ear_int` | signed integer | EAR fixed-point x1000, `-1` khi thiếu |
| `mar_int` | signed integer | MAR fixed-point x1000, `-1` khi thiếu |
| `face_detected` | integer 0 hoặc 1 | MediaPipe phát hiện ít nhất 1 khuôn mặt |

### Quy tắc chuyển đổi

Với giá trị đo không âm và hữu hạn:

`ear_int = floor(ear * 1000 + 0.5)`

`mar_int = floor(mar * 1000 + 0.5)`

**Chú ý:** EAR/MAR dạng float được ghi 4 chữ số sau dấu phẩy, trong khi fixed-point được tính từ số thực gốc trước khi cắt chữ số hiển thị. Vì vậy không nên suy ra cột fixed-point bằng cách làm tròn lại chuỗi float đã định dạng.

### Giá trị thiếu

- Không nhận diện được mặt: `face_detected=0`, EAR/MAR rỗng và `ear_int=mar_int=-1`.
- Có nhận diện mặt nhưng riêng một phép đo không hợp lệ: `face_detected=1`, trường đo đó vẫn là rỗng / `-1`.
- **Không được hiểu `-1` hay `0` là tài xế nhắm mắt.** `-1` nghĩa là chưa có dữ liệu hợp lệ.
- **Không được suy diễn nhắm mắt kéo dài xuyên qua khoảng thời gian mất mặt.**

## 3. Hướng dùng trong MIPS/Verilog

Đầu vào mỗi lần cập nhật:

```text
ear_int: signed 32-bit  (example: 277)
mar_int: signed 32-bit   (example: 27)
face_detected: 0/1      (example: 1)
timestamp_ms: uint32    (example: 1000)
```

MIPS / Verilog cần thống nhất:

1. Cách nạp test vectors từ file CSV (bộ mô phỏng/driver tự chuyển).
2. Cấu trúc giao tiếp giả lập, nếu dùng truyền trực tiếp.
3. Quy tắc phân loại, thời lượng sự kiện và ngưỡng sau hiệu chỉnh.
4. Mã hóa trạng thái trả về cho UI (ví dụ: `UNKNOWN`, `NORMAL`, `WARNING`); chưa phải giao thức đã chốt.

## 4. Sự kiện theo thời gian (tùy chọn)

`outputs/<video>_events.csv`:

```csv
event,start_ms,end_ms,duration_ms,threshold,min_duration_ms
low_EAR_candidate,1000,1900,900,0.2,800
high_MAR_candidate,3000,4000,1000,0.5,800
```

**Đây chỉ là ví dụ định dạng, không phải số liệu thu được từ bộ dataset**. Ngưỡng của chương trình mặc định EAR<0.20 kéo dài >=800ms; MAR>0.50 kéo dài >=800ms, nhưng chỉ phục vụ minh họa. Các sự kiện này **không tương đương kết luận buồn ngủ/ngáp chắc chắn**. Phân loại chính thức do nhóm quyết định.

## 5. Test vectors

File `AI_DoVanChung/test_vectors.csv` cho phép MIPS/Verilog thử giao thức mà không cần mở webcam. Mục đích của bộ mẫu là thử parsing, dữ liệu không có mặt và fixed-point; **không dùng để chấm độ chính xác nhận diện buồn ngủ**.

## 6. Các điểm cần thống nhất trước khi tích hợp thời gian thực

- **Tần suất:** Có gửi mọi frame hay lấy mẫu 5–10Hz? Backend cần làm việc theo timestamp thật, không giả định mọi frame đều dài 33ms.
- **MIPS:** Chạy trong simulator, cần lớp cầu nối hoặc file test.
- **Verilog:** Đầu vào integer trên testbench hoặc giao tiếp mô phỏng, không phải nhận trực tiếp webcam.
- **UI:** Không tự suy luận tình trạng buồn ngủ khi dữ liệu thiếu; xử lý trạng thái `UNKNOWN`.
- **Quyền dữ liệu:** Không push video mẫu / ảnh mặt lên repository nếu không có quyền.

## 7. Kiểm tra bàn giao

- Có `face_landmarker.task` bên cạnh `detect.py` trên từng máy.
- Có CSV 6 cột, bao gồm dấu phẩy rỗng / `-1` khi mất mặt.
- Có nhánh `ai-chung` để kiểm tra mã nguồn.
- Có log timestamp, dữ liệu trên webcam và ít nhất hai clip nhóm d_/n_.
