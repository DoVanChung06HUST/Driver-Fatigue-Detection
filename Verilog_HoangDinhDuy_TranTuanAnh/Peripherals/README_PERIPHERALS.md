# Nhóm Khối Ngoại Vi (Peripherals) — UART & GPIO (Verilog HDL)

Phân hệ phần cứng giao tiếp giữa vi điều khiển **CPU MIPS 32-bit** với máy tính (PC qua chuẩn **UART 8N1 - 115200 bps**) và thiết bị cảnh báo vật lý (**Còi Buzzer + Đèn LED qua GPIO**).

---

## 1. Cấu trúc các file trong thư mục `Peripherals/`

| File | Vai trò |
|---|---|
| `uart_rx.v` | Bộ nhận UART 8N1 (115200 bps @ 50 MHz, `434` chu kỳ/bit), tích hợp bộ đồng bộ 2 tầng chống metastable, lấy mẫu tại giữa bit Start chống nhiễu và **tự động xóa cờ `rx_ready = 0` ngay khi CPU MIPS đọc `UART_RX_DATA`**. |
| `uart_tx.v` | Bộ truyền UART 8N1 (115200 bps @ 50 MHz), tuần tự đẩy bit Start (`0`), 8 bit dữ liệu (LSB trước) và bit Stop (`1`) ra chân `uart_tx_pin` kèm cờ `tx_busy`. |
| `gpio_controller.v` | Thanh ghi chốt (Flip-Flop) 32-bit xuất tín hiệu trực tiếp ra chân vật lý `buzzer_out` (`bit[0]`) và 3 đèn LED trạng thái `leds_out[2:0]` (`bits[3:1]`). |
| `peripherals_top.v` | Module bọc top-level kết hợp `uart_rx`, `uart_tx` và `gpio_controller` qua bus thanh ghi **MMIO** thống nhất, sẵn sàng ghép vào `SoC_Top` cùng CPU MIPS và `AI_accelerator`. |
| `tb_peripherals.v` | Testbench tự kiểm thử toàn diện: Reset, tự xóa `rx_ready`, nhận 2 byte back-to-back, lọc xung nhiễu ngắn, bắt lỗi `Frame Error` & `Overrun`, giải mã sóng `uart_tx_pin` (`0xFF`/`0x00`/`0x5A`), GPIO Buzzer/LED và hoạt động song công Full-Duplex. |
| `RUN_PERIPH_SIM.cmd` | Script biên dịch bằng `iverilog`, chạy `vvp` và mở `gtkwave` (`--no-gui` để bỏ qua cửa sổ sóng). |

---

## 2. Đặc tả Truyền thông UART (8N1)

- **Xung nhịp hệ thống mặc định:** `CLK_FREQ = 50,000,000 Hz` (`20 ns/chu kỳ`)
- **Tốc độ truyền mặc định:** `BAUD_RATE = 115,200 bps`
- **Số xung nhịp cho 1 bit:** `CLKS_PER_BIT = 50,000,000 / 115,200 = 434` chu kỳ (~`8.68 µs/bit`, ~`86.8 µs/byte`)
- **Định dạng khung truyền:** `1 Start bit (0)` + `8 Data bits (LSB -> MSB)` + `1 Stop bit (1)`, không Parity.

---

## 3. Bản đồ thanh ghi MMIO nội bộ khối Ngoại vi (`addr[3:0]`)

| Offset | Tên thanh ghi | Quyền | Chi tiết bit |
|---|---|---|---|
| `0x0` | `UART_RX_DATA` | RO | `[7:0]`: Byte nhận được từ PC. **Khi CPU MIPS đọc địa chỉ này, cờ `rx_ready` (và `rx_frame_err`, `rx_overrun`) tự xóa về `0` ở cạnh lên clock.** |
| `0x4` | `UART_STATUS` | RO | `[0]`=`rx_ready` (`1`: có byte mới), `[1]`=`tx_busy` (`1`: đang truyền), `[2]`=`rx_frame_err` (lỗi Stop bit), `[3]`=`rx_overrun` (tràn do chưa kịp đọc byte trước). |
| `0x8` | `UART_TX_DATA` | WO/RW | Ghi `[7:0]` vào đây (khi `tx_busy == 0`) để kích hoạt gửi byte phản hồi về PC (ví dụ `0xFF`: báo động, `0x00`: an toàn). Đọc lại trả về byte cuối đã ghi. |
| `0xC` | `GPIO_BUZZER` | RW | `[0]`=`buzzer_out` (`1`: bật còi, `0`: tắt còi); `[1]`=LED Đỏ (`WARNING`); `[2]`=LED Xanh (`NORMAL`); `[3]`=LED Vàng (`UNKNOWN`). |

---

## 4. Hướng dẫn chạy mô phỏng (`iverilog` + `GTKWave`)

Mở CMD tại thư mục `Verilog_HoangDinhDuy_TranTuanAnh\Peripherals\` và chạy:

```cmd
RUN_PERIPH_SIM.cmd
```

Hoặc chỉ xem kết quả kiểm thử trên terminal:

```cmd
RUN_PERIPH_SIM.cmd --no-gui
```

Khi mở **GTKWave** (`sim/tb_peripherals.vcd`), bạn có thể kéo các tín hiệu sau vào khung sóng để kiểm tra & chụp ảnh báo cáo:
- `clk`, `rst_n`, `addr[3:0]`, `write_en`, `read_en`, `write_data[31:0]`, `read_data[31:0]`
- `uart_rx_pin`, `dut.rx_ready`, `dut.rx_read_ack`, `dut.rx_data[7:0]`
- `uart_tx_pin`, `dut.tx_busy`, `dut.u_uart_tx.state[1:0]`
- `buzzer_out`, `leds_out[2:0]`
