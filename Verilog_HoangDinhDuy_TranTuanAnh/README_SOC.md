# Hệ Thống SoC Driver Fatigue Detection (MIPS 32-bit + AI Accelerator + MMIO)

Tài liệu thiết kế phần cứng vi xử lý và hệ thống vi mạch nhúng do **Trần Tuấn Anh** (Phần 1 & 4) và **Hoàng Đình Duy** (Phần 2 & 3) thực hiện.

Cấu trúc thư mục được phân chia tương ứng với 4 nhóm module trong tài liệu:
```text
Verilog_HoangDinhDuy_TranTuanAnh/
├── MIPS_CPU/              # Nhóm 1: Lõi CPU MIPS 32-bit Single-Cycle (Trần Tuấn Anh)
├── AI_accelerator/        # Nhóm 2: Khối Tăng Tốc AI (Hoàng Đình Duy)
├── Peripherals/           # Nhóm 3: Khối Ngoại Vi (Hoàng Đình Duy)
├── MMIO_SoC_Top/          # Nhóm 4: Kết Nối Bus MMIO & Top-Level SoC (Trần Tuấn Anh)
└── README_SOC.md          # Tài liệu tổng quan kiến trúc
```

---

## 1. Phân chia cấu trúc phân hệ (4 Nhóm Module)

### Nhóm 1: Lõi CPU MIPS 32-bit Single-Cycle (Thư mục `MIPS_CPU/` — Trần Tuấn Anh)
| File | Vai trò |
|---|---|
| [`pc.v`](MIPS_CPU/pc.v) | Program Counter 32-bit, cập nhật tại cạnh lên `posedge clk`. Hỗ trợ tăng PC+4, rẽ nhánh Branch (BEQ/BNE), hoặc nhảy Jump (J). |
| [`imem.v`](MIPS_CPU/imem.v) | Instruction Memory (ROM 4KB / 1024 words) nạp mã máy từ `firmware.hex` qua `$readmemh`. |
| [`reg_file.v`](MIPS_CPU/reg_file.v) | Mảng 32 thanh ghi 32-bit ($0..$31). Thanh ghi `$0` luôn bằng 0. Có 2 cổng đọc bất đồng bộ (combinational) và 1 cổng ghi đồng bộ. |
| [`alu.v`](MIPS_CPU/alu.v) | Khối ALU tính toán số học & logic (ADD, SUB, AND, OR, SLT, PASS_B cho LUI) và xuất cờ `zero`. |
| [`alu_control.v`](MIPS_CPU/alu_control.v) | Giải mã `alu_op` và trường `funct` của lệnh R-type thành tín hiệu `alu_ctrl[3:0]`. |
| [`control_unit.v`](MIPS_CPU/control_unit.v) | Giải mã 6-bit opcode của lệnh: `RegDst`, `ALUSrc`, `MemtoReg`, `RegWrite`, `MemRead`, `MemWrite`, `Branch`, `BranchBNE`, `Jump`, `ALUOp`, và `ImmExtType`. |
| [`mips_core.v`](MIPS_CPU/mips_core.v) | Top CPU Core bọc các module trên, tích hợp bộ mở rộng hằng số (Sign/Zero/LUI extension) và xuất bus `mem_addr`, `mem_write_data`, `mem_write_en`, `mem_read_en`, `mem_read_data`. |
| [`assemble.py`](MIPS_CPU/assemble.py) | Bộ dịch mã nguồn Assembly `firmware.asm` sang `firmware.hex`. |
| [`tb_mips_core.v`](MIPS_CPU/tb_mips_core.v) | Testbench kiểm thử độc lập các lệnh MIPS ISA. |
| [`RUN_MIPS_TEST.cmd`](MIPS_CPU/RUN_MIPS_TEST.cmd) | Script chạy mô phỏng kiểm thử lõi CPU MIPS. |

> **Tập lệnh tối thiểu hỗ trợ đầy đủ:** `LW`, `SW`, `ADDI`, `ANDI`, `ORI`, `LUI`, `BEQ`, `BNE`, `J`, `ADD`, `SUB`, `SLT`.

---

### Nhóm 2: Khối Tăng Tốc AI (Thư mục `AI_accelerator/` — Hoàng Đình Duy)
| File | Vai trò |
|---|---|
| [`ai_accelerator.v`](AI_accelerator/ai_accelerator.v) | Khối mạch tính toán mô hình **Logistic Regression** song song thay cho CPU MIPS.<br>Công thức: $Z = W_1 \cdot in\_ear + W_2 \cdot in\_mar + BIAS$<br>Ngưỡng: $Z \ge THRESHOLD \implies result = 1$ (Ngủ gật), ngược lại $0$ (Tỉnh táo).<br>FSM 3 trạng thái: `IDLE` $\to$ `COMPUTE` (tính MAC 64-bit) $\to$ `DONE`. |
| `ai_mac_unit.v`, `ai_classifier.v`, `ai_temporal_filter.v`, `ai_accelerator_top.v` | Phân hệ mở rộng nâng cao gồm pipeline 2 chu kỳ và bộ lọc thời gian thực. |

---

### Nhóm 3: Khối Ngoại Vi (Thư mục `Peripherals/` — Hoàng Đình Duy)
| File | Vai trò |
|---|---|
| [`uart_rx.v`](Peripherals/uart_rx.v) | Bộ nhận UART 8-N-1 baudrate 115200 bps từ máy tính (PC). Lấy mẫu giữa bit chống nhiễu, bật cờ `rx_ready = 1` khi có byte mới. Tự động xóa cờ `rx_ready` khi CPU đọc xong `UART_RX_DATA`. |
| [`uart_tx.v`](Peripherals/uart_tx.v) | Bộ truyền UART 8-N-1 baudrate 115200 bps gửi dữ liệu về PC. Đẩy bit Start, 8-bit data, bit Stop ra chân `uart_tx_pin`. Cờ `tx_busy = 1` khi đang truyền. |
| [`gpio_controller.v`](Peripherals/gpio_controller.v) | Thanh ghi chốt 1-bit điều khiển còi chip Buzzer (và LED chỉ thị) xuất ra chân vật lý `buzzer_out`. |

---

### Nhóm 4: Kết Nối Bus MMIO & Top-Level SoC (Thư mục `MMIO_SoC_Top/` — Trần Tuấn Anh)
| File | Vai trò |
|---|---|
| [`dmem.v`](MMIO_SoC_Top/dmem.v) | Data Memory (RAM nội bộ 4KB / 1024 words) lưu biến tạm ở dải địa chỉ thấp `0x0000_0000` - `0x0000_0FFF`. |
| [`mmio_decoder.v`](MMIO_SoC_Top/mmio_decoder.v) | Mạch giải mã GHI (Write Decoder) và dồn kênh ĐỌC (Read Multiplexer) ánh xạ toàn bộ không gian địa chỉ CPU vào RAM và các thanh ghi ngoại vi. |
| [`soc_top.v`](MMIO_SoC_Top/soc_top.v) | Top-level SoC tích hợp toàn bộ hệ thống, xuất các chân giao tiếp ngoài chip FPGA: `clk`, `reset`, `uart_rx_pin`, `uart_tx_pin`, `buzzer_out`. |
| [`tb_soc_top.v`](MMIO_SoC_Top/tb_soc_top.v) | Testbench kiểm thử toàn hệ thống SoC với firmware chạy thực tế. |
| [`RUN_SOC_SIM.cmd`](MMIO_SoC_Top/RUN_SOC_SIM.cmd) | Script 1-click biên dịch và mô phỏng toàn bộ SoC. |

---

## 2. Bản đồ địa chỉ Bus MMIO (Memory-Mapped I/O)

| Địa chỉ Hex | Quyền | Tên thanh ghi | Chức năng chi tiết |
|:---|:---:|:---|:---|
| `0x0000_0000` - `0x0000_0FFF` | RW | `DMEM_RAM` | 4KB Data RAM lưu biến và stack của CPU MIPS |
| `0xFFFF_0000` | RO | `UART_RX_STATUS` | Bit `[0]` = `uart_rx_ready` (1: có byte mới từ PC) |
| `0xFFFF_0004` | RO | `UART_RX_DATA` | 8-bit dữ liệu nhận từ UART. **Đọc địa chỉ này sẽ tự động xóa cờ `rx_ready` về 0** |
| `0xFFFF_0008` | RW | `UART_TX_DATA` / `STATUS` | **Ghi:** kích hoạt truyền byte `[7:0]` qua UART TX.<br>**Đọc:** Bit `[0]` = `uart_tx_busy` |
| `0xFFFF_0010` | WO | `AI_IN_EAR` | Giá trị $ear\_int$ (số nguyên fixed-point $\times 1000$, ví dụ 277) |
| `0xFFFF_0014` | WO | `AI_IN_MAR` | Giá trị $mar\_int$ (số nguyên fixed-point $\times 1000$, ví dụ 27) |
| `0xFFFF_0018` | WO | `AI_CTRL` | Bit `[0]` = phát xung `start = 1` kích hoạt khối AI tính toán |
| `0xFFFF_001C` | RO | `AI_STATUS` | Bit `[0]` = `ai_done` (1: đã tính toán xong kết quả) |
| `0xFFFF_0020` | RO | `AI_RESULT` | Kết quả phân loại (`0`: Tỉnh táo, `1`: Ngủ gật/Cảnh báo) |
| `0xFFFF_0030` | RW | `GPIO_BUZZER` | Bit `[0]`: ghi `1` để bật còi kêu, ghi `0` để tắt còi |

---

## 3. Chương trình Firmware MIPS Assembly mẫu ([`firmware.asm`](MIPS_CPU/firmware.asm))

```mips
        # Khoi tao dia chi MMIO co so vao $s0 = 0xFFFF0000
        lui     $s0, 0xFFFF

        # --- Test Case 1: Tai xe tinh tao (EAR=277, MAR=27) ---
        addi    $t1, $zero, 277
        sw      $t1, 0x0010($s0)        # Ghi in_ear
        addi    $t2, $zero, 27
        sw      $t2, 0x0014($s0)        # Ghi in_mar
        addi    $t3, $zero, 1
        sw      $t3, 0x0018($s0)        # ai_start = 1

poll_ai1:
        lw      $t4, 0x001C($s0)        # Polling ai_done
        beq     $t4, $zero, poll_ai1
        lw      $s1, 0x0020($s0)        # ai_result = 0 (Tinh tao)
        sw      $s1, 0x0030($s0)        # Buzzer = 0 (Tat coi)

        # --- Test Case 2: Tai xe ngu gat (EAR=39, MAR=27) ---
        addi    $t1, $zero, 39          # in_ear = 39 (nham mat)
        sw      $t1, 0x0010($s0)
        addi    $t2, $zero, 27
        sw      $t2, 0x0014($s0)
        addi    $t3, $zero, 1
        sw      $t3, 0x0018($s0)

poll_ai2:
        lw      $t4, 0x001C($s0)
        beq     $t4, $zero, poll_ai2
        lw      $s2, 0x0020($s0)        # ai_result = 1 (Ngu gat)
        beq     $s2, $zero, end_loop

        # Phat hien ngu gat: Bat coi va truyen byte canh bao qua UART
        sw      $s2, 0x0030($s0)        # Buzzer = 1
        addi    $t5, $zero, 255
        sw      $t5, 0x0008($s0)        # Gui byte 0xFF ve PC

end_loop:
        j       end_loop
```

---

## 4. Hướng dẫn chạy mô phỏng kiểm thử

### Cách 1: Chạy mô phỏng toàn bộ SoC (1-Click từ thư mục gốc)
Nhấp đúp chuột vào file:
```cmd
RUN_SOC_TOP.cmd
```
Hoặc vào thư mục [`MMIO_SoC_Top/`](MMIO_SoC_Top/) chạy [`RUN_SOC_SIM.cmd`](MMIO_SoC_Top/RUN_SOC_SIM.cmd).

### Cách 2: Chạy kiểm thử riêng lõi CPU MIPS ISA (Thư mục `MIPS_CPU/`)
Vào thư mục [`MIPS_CPU/`](MIPS_CPU/) chạy [`RUN_MIPS_TEST.cmd`](MIPS_CPU/RUN_MIPS_TEST.cmd).
