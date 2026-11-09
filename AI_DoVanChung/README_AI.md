# Driver Fatigue Detection — AI Module (Đỗ Văn Chung)

**Môn học:** Kiến trúc máy tính · **Ngôn ngữ:** Python 3.13 · **Phân công:** AI / xử lý video / trích xuất đặc trưng.

## Trạng thái

Module AI xử lý webcam hoặc video ghi sẵn bằng MediaPipe Face Landmarker, tính EAR/MAR, xuất các chỉ số dạng số thực và fixed-point, ghi dữ liệu khung hình và *các sự kiện ứng viên* EAR thấp/MAR cao theo thời gian, đồng thời vẽ biểu đồ thống kê. **Không tự kết luận tài xế ngủ gật**: thuật toán phân loại chính thức thuộc phần tích hợp MIPS/Verilog sau khi thống nhất giao thức và kiểm thử.

## Cấu trúc

```text
Driver-Fatigue-Detection-Chung/
├── AI_DoVanChung/
│   ├── detect.py               # Webcam / MP4 / batch / CSV / events
│   ├── metrics.py              # EAR, MAR, fixed-point, thời lượng sự kiện
│   ├── analyze_results.py      # Báo cáo CSV + đồ thị PNG
│   ├── DATA_PROTOCOL.md        # Giao thức chia sẻ với MIPS & Verilog
│   ├── test_vectors.csv        # Mẫu kiểm thử giao thức (không phải dữ liệu gắn nhãn)
│   ├── requirements-ai.txt     # Thư viện Python
│   ├── face_landmarker.task    # Giữ model ĐÃ CÓ trên máy, không kèm trong ZIP
│   └── tests/test_ai_module.py # Unit tests
├── samples/                    # Video của tài xế, KHÔNG push GitHub
│   ├── d_1.mp4
│   └── n_1.mp4
├── outputs/                    # Dữ liệu & ảnh phân tích, KHÔNG push GitHub
└── evidence/                   # Ảnh webcam nhấn S, KHÔNG push GitHub
```

## 1. Cài đặt một lần

Mở terminal **CMD** tại thư mục gốc project trong VS Code:

```cmd
python --version
python -m pip install -r AI_DoVanChung\requirements-ai.txt
python -m unittest discover -s AI_DoVanChung\tests -v
```

Đây là phương án cài trực tiếp vào Python 3.13, **không cần `.venv`**. Đảm bảo bạn đã giữ file `AI_DoVanChung/face_landmarker.task` tải từ MediaPipe. Nếu mất file model, xem link hướng dẫn ở cuối tài liệu.

## 2. Dễ nhất: chỉ đổi tên file video

Mở `AI_DoVanChung/detect.py`, tìm đầu file:

```python
INPUT_MODE = "video"
VIDEO_FILENAME = "d_1.mp4"
```

Đổi thành tên bất kỳ có trong `samples/`, ví dụ `"n_100.mp4"`, rồi chạy:

```cmd
python AI_DoVanChung\detect.py
```

Không cần ghi tên video trong lệnh.

### Các chế độ khác

```cmd
python AI_DoVanChung\detect.py --camera
python AI_DoVanChung\detect.py --video d_10.mp4
python AI_DoVanChung\detect.py --video samples\n_1.mp4
python AI_DoVanChung\detect.py --video d_1.mp4 --save-video
python AI_DoVanChung\detect.py --batch --no-window
python AI_DoVanChung\detect.py --help
```

- Nhấn `Q` hoặc `Esc` để dừng sớm.
- Nhấn `S` để chụp ảnh cửa sổ đang hiển thị vào `evidence/`.
- Video gốc **không bị biến đổi**. Cửa sổ video tự thu nhỏ giữ tỷ lệ; 478 điểm được vẽ theo **kích thước hiển thị**, còn EAR/MAR vẫn tính từ **tọa độ ảnh gốc**.
- `--batch --no-window` xử lý tất cả MP4/AVI/MOV/MKV/WEBM trong `samples/` (mỗi video có CSV riêng). Không cần mở giao diện.
- `--save-video` tạo video MP4 có thông số và landmark trong `outputs/`. Nếu máy không có codec MP4 tương thích, bỏ tham số này.

## 3. Dữ liệu đầu ra

Nếu video là `d_1.mp4`, kết quả trong `outputs/` gồm:

```text
d_1_ear_mar.csv   # Dữ liệu 6 cột theo từng frame
d_1_events.csv    # Các sự kiện ứng viên EAR thấp/MAR cao kéo dài
d_1_summary.json  # Thống kê số frame và tỷ lệ phát hiện khuôn mặt
```

**Quan trọng:** `d_1_events.csv` chỉ đánh dấu sự kiện theo ngưỡng **minh họa**, KHÔNG được báo cáo như một phép đo độ chính xác phân loại ngủ gật.

### CSV 6 cột

```csv
timestamp_ms,ear,mar,ear_int,mar_int,face_detected
0,0.2770,0.0270,277,27,1
1000,0.0390,0.0270,39,27,1
2000,,,-1,-1,0
```

- Giá trị số nguyên: `ear_int = int(ear * 1000 + 0.5)`, `mar_int = int(mar * 1000 + 0.5)` với giá trị không âm, hữu hạn.
- Khi không có mặt: số thực để trống, 2 số nguyên bằng `-1`, `face_detected = 0`.
- Nếu có mặt nhưng phép đo không hợp lệ: `face_detected = 1`, phép đo thiếu cũng có `-1`; bên nhận phải kiểm tra từng trường.
- Các timestamp tăng dần, đơn vị **mili giây**; video ưu tiên PTS khi OpenCV cung cấp, nếu không dùng chỉ số frame/FPS. Với video VFR, phải kiểm tra chất lượng timestamp.

Chi tiết xem [`DATA_PROTOCOL.md`](DATA_PROTOCOL.md).

## 4. Phân tích nhiều video và xuất biểu đồ

```cmd
python AI_DoVanChung\analyze_results.py
python AI_DoVanChung\analyze_results.py --file outputs\d_1_ear_mar.csv
python AI_DoVanChung\analyze_results.py --no-plot
```

Các file sinh thêm:

```text
outputs/analysis_summary.csv
outputs/reports/d_1_ear_mar_timeline.png
outputs/reports/d_1_ear_mar_events_review.csv
```

**Chỉ số đo được:** tổng frame, số frame có mặt/mất mặt, tỷ lệ phát hiện khuôn mặt, mean/median/min/max EAR và MAR, số sự kiện ứng viên theo thời gian. Không có phép đo accuracy/precision/recall cho trạng thái buồn ngủ, vì chưa có **nhãn thời gian** và thuật toán phân loại thống nhất.

## 5. Ngưỡng thử nghiệm (có thể thay ở đầu detect.py)

```python
EAR_THRESHOLD = 0.20
MAR_THRESHOLD = 0.50
EYE_MIN_DURATION_MS = 800
MOUTH_MIN_DURATION_MS = 800
```

Chúng chỉ là ngưỡng thử nghiệm nhằm minh họa hành vi theo thời gian. EAR phụ thuộc đặc điểm mặt, kính, góc nhìn và loại camera; MAR có thể tăng do nói chuyện. Chúng không được mặc định là ngưỡng lâm sàng hoặc bằng chứng tài xế buồn ngủ. Thuật toán ngắt chuỗi khi mất mặt hoặc cách biệt hai phép đo quá dài để tránh kết luận sai.

## 6. Kiểm thử

```cmd
python -m unittest discover -s AI_DoVanChung\tests -v
```

Bộ test kiểm tra công thức EAR/MAR theo hình học giả lập, làm tròn/giá trị thiếu, chuỗi sự kiện và phân tích CSV. Ngoài test tự động, hãy dùng clip thực tế có nhãn từ dataset và so sánh bằng tay. **Unit test không thay thế kiểm thử mô hình MediaPipe trên camera thật**.

## 7. Làm việc nhóm trên GitHub

Branch của Chung: `ai-chung`. Để cập nhật mã nguồn AI:

```cmd
git switch ai-chung
git add AI_DoVanChung

git status
git commit -m "Finalize AI feature extraction, temporal analysis and tests"
git push origin ai-chung
```

Không đưa video khuôn mặt, file CSV cá nhân hoặc ảnh webcam lên repository chung khi không có sự đồng ý; giữ `.gitignore` của nhóm với `samples/`, `outputs/`, `evidence/` hoặc từng loại file dữ liệu.

## 8. Hạn chế và đề xuất tích hợp

1. Đây là pipeline nhận diện landmark từ mô hình có sẵn, **không tự huấn luyện** bộ phân loại buồn ngủ.
2. MIPS/Verilog **không thể đọc CSV tự động** nếu không có chương trình nạp dữ liệu/mô phỏng phù hợp. Có thể dùng `ear_int`, `mar_int`, `face_detected` làm test vectors cho simulation; tích hợp online cần cầu nối riêng.
3. Một video ghi sẵn có tên nhãn `d_` hoặc `n_` **không chứng minh được** mọi frame của nó là buồn ngủ/tỉnh táo. Cần ground truth và phép đánh giá độc lập nếu muốn công bố độ chính xác.
4. Phân tích EAR/MAR khi nghiêng đầu mạnh, che mặt và ánh sáng yếu vẫn cần thêm thử nghiệm.
5. Không dùng sản phẩm như hệ thống an toàn giao thông thực tế khi chưa qua kiểm chứng.

**Tài liệu API:**
- MediaPipe: https://ai.google.dev/edge/api/mediapipe/python/mp/tasks/vision/FaceLandmarker
- OpenCV: https://docs.opencv.org/4.x/d4/d15/group__videoio__flags__base.html
- Model (nếu cần tải lại): https://storage.googleapis.com/mediapipe-models/face_landmarker/face_landmarker/float16/latest/face_landmarker.task
