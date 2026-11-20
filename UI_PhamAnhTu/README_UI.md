# Giai đoạn 4 · Ứng dụng máy trạm

Giao diện Tkinter của **Phạm Anh Tú** có ba vùng theo đặc tả tại Mục 5 của `main-4.pdf`. Vùng khung hình vẽ lưới từ 468 điểm đầu của Face Landmarker và ba hộp cho hai mắt cùng miệng. Hai đồ thị EAR/MAR hiển thị 20 giây, kèm ngưỡng 0,20 và 0,50 để đối chiếu quy tắc hình học. Đường đồ thị ngắt khi thiếu phép đo hoặc gap lớn hơn 300 ms. Vùng trạng thái hiển thị `STATUS: NORMAL` với viền xanh, `STATUS: UNKNOWN` khi thiếu dữ liệu, và `WARNING: DRIVER DROWSINESS DETECTED!` với viền đỏ chớp cùng âm báo. Phím F11 mở toàn màn hình để viền bao quanh màn hình, Esc thoát và nút **Tắt tiếng** điều khiển âm báo.

## Cài đặt và mở ứng dụng

Dùng Python 3.12 hoặc 3.13 có Tkinter. Trên Windows, cài bản chuẩn 64-bit, giữ thành phần Tcl/Tk và chọn **Add python.exe to PATH** nếu dùng trình cài đặt python.org. Sau khi giải nén toàn bộ ZIP, nhấp đúp `RUN_UI.cmd` ở thư mục gốc. Tệp này bỏ qua Python free-threaded (`python3.13t.exe`), tạo môi trường `.venv-ui-standard` và chỉ dùng gói thư viện dựng sẵn. Lần chạy đầu cần internet để tải thư viện.

Nếu chạy thủ công, mở PowerShell tại thư mục chứa `RUN_UI.cmd`:

~~~powershell
py -3.12 -m venv .venv-ui-standard
.\.venv-ui-standard\Scripts\python.exe -m pip install --only-binary=:all: -r .\UI_PhamAnhTu\requirements-ui.txt
.\.venv-ui-standard\Scripts\python.exe -m UI_PhamAnhTu
~~~

Nếu máy có Python 3.13 bản chuẩn, dùng `py -3.13` ở lệnh tạo môi trường. Có thể kiểm tra bằng `py -3.13 -c "import sys, sysconfig; print(sys.executable); print(bool(sysconfig.get_config_var('Py_GIL_DISABLED')))"`. Kết quả `False` xác nhận đó là bản chuẩn. Nếu cần cài thêm, tải [trình cài đặt Python 3.12.10 cho Windows 64-bit](https://www.python.org/downloads/release/python-31210/) rồi mở PowerShell mới. Trên Linux, dùng Tkinter cùng phiên desktop đang hoạt động và chạy các lệnh cài/chạy tương ứng với `python3`.

`opencv-contrib-python` cung cấp mô-đun `cv2` mà mã nguồn dùng chung. Trong một môi trường mới chỉ cần cài tệp `requirements-ui.txt` trên để chạy UI. Giữ `face_landmarker.task` trong `AI_DoVanChung`. Âm báo dùng `winsound` trên Windows. Trên Linux/macOS, ứng dụng chọn `paplay`, `aplay` hoặc `afplay` nếu có, sau đó dùng chuông Tk khi thiếu lệnh phát.

## Chọn nguồn và bộ xử lý

| Nguồn | Chế độ xử lý | Hành vi |
|---|---|---|
| Video hoặc webcam | **Quy tắc MIPS · Python** | Dùng mô hình, tùy chọn Face Landmarker và phép tính EAR/MAR của Đỗ Văn Chung. Dùng `ProtocolEvaluator` mà Nguyễn Minh Hà đã bàn giao để trả mã theo ngưỡng và thời lượng. Chế độ này chạy trên PC. |
| Video hoặc webcam | **FPGA · UART** | Trích đặc trưng trên PC, gửi qua cổng nối tiếp, hiển thị đúng mã phản hồi. Nhập `COMx` trên Windows hoặc tên thiết bị tương ứng trên Linux. |
| CSV | **Quy tắc MIPS · Python** | Phát lại lần lượt các hàng mẫu theo timestamp qua cùng bộ quy tắc. |
| CSV | **MARS 4.5 · Assembly** | Dùng Java và JAR `Mars4_5.jar` do người dùng chọn. Sinh mảng `.word` và chạy `classifier.asm` trong thư mục tạm, rồi đọc trạng thái và thời lượng thật từ MARS. |
| CSV | **Verilog · Icarus** | Yêu cầu `iverilog` và `vvp` trên PATH. Dùng `analyze_csv_hw.py` và `tb_csv_stream.v` của nhóm để lấy `temporal_status`. Thông tin chân trang cho biết thêm trạng thái tức thời. |

Để thử ngay, giữ **Video** và **Quy tắc MIPS · Python**, chọn một video trong `samples` rồi nhấn **Bắt đầu**. Với webcam, đổi nguồn thành **Webcam** và nhập chỉ số `0`. Chế độ CSV nhận sáu cột `timestamp_ms,ear,mar,ear_int,mar_int,face_detected`. Có thể dùng `AI_DoVanChung/test_vectors.csv` hoặc CSV xuất ra bằng `detect.py`. CSV chỉ mang đặc trưng nên vùng video hiển thị thông báo nguồn. Khi chuyển sang MARS/RTL, chương trình chạy trình mô phỏng trước rồi phát lại kết quả theo timeline, theo đúng thứ tự của CSV kể cả timestamp lặp. Phần MARS và RTL dùng thư mục tạm riêng cho mỗi phiên.

Các dòng kết quả của phiên được lưu trong `outputs/ui/session_*.csv`. Tệp giữ sáu cột gốc, sau đó thêm mã và tên trạng thái, thời lượng, tên bộ xử lý và thông tin nguồn phản hồi. Có thể nạp tệp này lại ở chế độ CSV.

## Cấu hình UART theo thiết bị nhận

Ứng dụng mở cổng ở **115200 baud, 8N1**. PC gửi theo thứ tự EAR rồi MAR, tối đa 30 yêu cầu/giây. Phản hồi theo PDF là đúng một byte `0x00` (NORMAL) hoặc `0xFF` (WARNING).

PDF ghi gói hai byte đồng thời gọi mỗi chỉ số là Q8.8. Q8.8 cần hai byte cho mỗi chỉ số. Khi kết nối FPGA, chọn cách đóng gói tương ứng với firmware của nhóm:

| Cấu hình | Payload PC → FPGA | Ví dụ EAR 0,277 và MAR 0,027 |
|---|---|---|
| **2 byte theo PDF** | Hai số không dấu 8 bit với bước `1/256`. Dùng `round-half-up(x × 256)` và giới hạn vào `0…255`. Giá trị vượt khả năng biểu diễn được báo bão hòa. | `47 07` (hex) |
| **4 byte Q8.8 LE** | Hai từ không dấu Q8.8, mỗi từ 16 bit little-endian. | `47 00 07 00` (hex) |

`ear_int`/`mar_int` trong CSV vẫn dùng thang x1000 cho các bộ xử lý trong dự án. Chuyển từ tỉ số sang bước `1/256` chỉ diễn ra ở đường UART. Khi mất mặt hoặc thiếu EAR/MAR, UI hiển thị `UNKNOWN` và bỏ qua payload vì PDF chưa định nghĩa gói báo thiếu. Giao thức một byte phản hồi không có số thứ tự. Ứng dụng xử lý từng yêu cầu một, dừng phiên khi quá 200 ms không có phản hồi hoặc nhận byte ngoài giao thức. Nếu thử lại sau timeout, cần thiết lập lại thiết bị nhận để loại phản hồi còn sót.

Firmware mẫu `Verilog_HoangDinhDuy_TranTuanAnh/MIPS_CPU/firmware.asm` đang nạp sẵn hai cặp thử và phát byte `0xFF` ở ca cảnh báo. Để chạy đường UART với bo thật, firmware nhận cần đọc đúng payload đã chọn và gửi về một phản hồi cho mỗi gói. Chế độ Verilog trong UI chạy testbench bộ tăng tốc trên CSV.

## Kiểm thử mã UI

Từ thư mục gốc:

~~~powershell
python -m unittest discover -s UI_PhamAnhTu/tests -v
~~~
