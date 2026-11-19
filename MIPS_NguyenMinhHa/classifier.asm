# ============================================================================
# CHUONG TRINH PHAN LOAI TRANG THAI TAI XE - DRIVER FATIGUE DETECTION
# Module: MIPS Assembly
# Du an: Driver Fatigue Detection - Kien truc may tinh
# Moi truong chay: Trinh gia lap MARS 4.5 (MIPS32)
# ============================================================================
# Mo ta:
#   - Doc tung vector dac trung (timestamp_ms, ear_int, mar_int, face_detected)
#   - Kiem tra tinh hop le, xu ly mat khuon mat / gia tri thieu (-1)
#   - Kiem tra timestamp khong tang (t <= last_valid_ms) -> bao loi UNKNOWN
#   - Kiem tra khoang cach thoi gian (Gap > 300ms) -> huy chuoi cu
#   - Phan loai nguong: EAR < 200 hoac MAR > 500
#   - Bo loc thoi gian: chi bat WARNING khi vi pham keo dai lien tuc >= 800ms
#   - Tu dong so khop expected_state, in log tung frame [PASS]/[FAIL] va tong ket
# ============================================================================

# ----------------------------------------------------------------------------
# 1. KHAI BAO HANG SO GIAO THUC (.eqv)
# ----------------------------------------------------------------------------
.eqv STATUS_NORMAL       0      # Tai xe tinh tao / Binh thuong
.eqv STATUS_WARNING      1      # Canh bao ngu gat / ngap keo dai >= 800ms
.eqv STATUS_UNKNOWN      2      # Mat mat / Du lieu thieu (-1) / Loi thoi gian

.eqv EAR_THRESHOLD     200      # Nguong EAR (0.20 * 1000)
.eqv MAR_THRESHOLD     500      # Nguong MAR (0.50 * 1000)
.eqv MIN_DURATION_MS   800      # Thoi luong kich hoat canh bao toi thieu (800ms)
.eqv MAX_GAP_MS        300      # Khoang ngat toi da giua 2 frame (300ms)

# ----------------------------------------------------------------------------
# 2. PHAN VUNG DU LIEU (.data)
# ----------------------------------------------------------------------------
.data
str_header:
    .asciiz "\n========================================================================================\n  KIEM THU THUAT TOAN MIPS - DRIVER FATIGUE DETECTION (MARS 4.5)\n  Module: MIPS Assembly | He thong canh bao ngu gat\n========================================================================================\n"
str_frame_prefix:   .asciiz "[FRAME "
str_frame_mid:      .asciiz "] Time: "
str_ms:             .asciiz "ms | EAR: "
str_mar:            .asciiz " | MAR: "
str_face:           .asciiz " | Face: "
str_dur:            .asciiz " | Dur: "
str_state:          .asciiz "ms => STATE: "
str_expected:       .asciiz " | Expected: "
str_pass:           .asciiz " [PASS]\n"
str_fail:           .asciiz " [FAIL] <<<\n"

str_name_normal:    .asciiz "NORMAL "
str_name_warning:   .asciiz "WARNING"
str_name_unknown:   .asciiz "UNKNOWN"

str_summary_div:
    .asciiz "========================================================================================\n"
str_summary_res:
    .asciiz "KET QUA KIEM THU MIPS (MARS 4.5): "
str_summary_passed:
    .asciiz " PASSED, "
str_summary_failed:
    .asciiz " FAILED\n"
str_all_pass:
    .asciiz ">>> KET LUAN: TOAN BO 25/25 TEST FRAMES CHAY DUNG 100% (PASS)!\n========================================================================================\n"
str_has_fail:
    .asciiz ">>> KET LUAN: CO TEST CASE THAT BAI (FAIL), CAN KIEM TRA LAI!\n========================================================================================\n"

# Nap mang du lieu kiem thu test_vectors_mips.asm
.include "test_vectors_mips.asm"

# ----------------------------------------------------------------------------
# 3. CHUONG TRINH CHINH / TEST HARNESS (.text)
# ----------------------------------------------------------------------------
.text
.globl main

main:
    # --- Khoi tao bang thanh ghi trang thai chuoi ---
    li      $s0, 0              # $s0: streak_active = 0
    li      $s1, 0              # $s1: start_ms = 0
    li      $s2, 0              # $s2: last_valid_ms = 0
    li      $s3, 0              # $s3: has_last_valid = 0

    # --- Khoi tao bo dem kiem thu ---
    li      $s5, 0              # $s5: pass_count = 0
    li      $s6, 0              # $s6: fail_count = 0

    # --- Khoi tao con tro mang va bo dem frame ---
    la      $s4, TEST_VECTORS   # $s4: con tro duyet mang TEST_VECTORS
    lw      $t8, NUM_FRAMES     # $t8: tong so frames (25)
    li      $t9, 0              # $t9: frame_idx = 0..24

    # --- In Header tieu de ---
    li      $v0, 4
    la      $a0, str_header
    syscall

# ----------------------------------------------------------------------------
# Vong lap duyet tung frame kiem thu
# ----------------------------------------------------------------------------
loop_frames:
    bge     $t9, $t8, finish_test   # Neu da duyet het cac frame thi ket thuc

    # Nap 5 truong du lieu cua frame hien tai tu bo nho vao thanh ghi
    lw      $a0, 0($s4)         # $a0: timestamp_ms
    lw      $a1, 4($s4)         # $a1: ear_int
    lw      $a2, 8($s4)         # $a2: mar_int
    lw      $a3, 12($s4)        # $a3: face_detected
    lw      $s7, 16($s4)        # $s7: expected_state

    # Goi chuong trinh con phan loai trang thai
    jal     classify_frame      # Ket qua tra ve nam o $v0 (actual_state)

    # --- In log chi tiet cho frame hien tai ---
    # In "[FRAME "
    li      $v0, 4
    la      $a0, str_frame_prefix
    syscall

    # In frame_idx dang 2 chu so
    bge     $t9, 10, print_idx_num
    li      $v0, 1
    li      $a0, 0
    syscall

print_idx_num:
    li      $v0, 1
    move    $a0, $t9
    syscall

    # In "] Time: "
    li      $v0, 4
    la      $a0, str_frame_mid
    syscall

    # In timestamp_ms
    lw      $a0, 0($s4)
    li      $v0, 1
    syscall

    # In "ms | EAR: "
    li      $v0, 4
    la      $a0, str_ms
    syscall

    # In ear_int
    lw      $a0, 4($s4)
    li      $v0, 1
    syscall

    # In " | MAR: "
    li      $v0, 4
    la      $a0, str_mar
    syscall

    # In mar_int
    lw      $a0, 8($s4)
    li      $v0, 1
    syscall

    # In " | Face: "
    li      $v0, 4
    la      $a0, str_face
    syscall

    # In face_detected
    lw      $a0, 12($s4)
    li      $v0, 1
    syscall

    # In " | Dur: "
    li      $v0, 4
    la      $a0, str_dur
    syscall

    # Tinh va in duration hien tai: neu streak_active == 1 thi dur = t - start_ms, nguoc lai = 0
    li      $t0, 0
    beqz    $s0, print_dur_val
    lw      $t1, 0($s4)         # timestamp_ms
    sub     $t0, $t1, $s1       # duration = timestamp - start_ms

print_dur_val:
    move    $a0, $t0
    li      $v0, 1
    syscall

    # In "ms => STATE: "
    li      $v0, 4
    la      $a0, str_state
    syscall

    # In ten trang thai thuc te ($v1 chua actual_state da luu tu truoc)
    move    $a0, $v1            # Lay lai actual_state
    jal     print_state_name

    # In " | Expected: "
    li      $v0, 4
    la      $a0, str_expected
    syscall

    # In ten trang thai ky vong ($s7)
    move    $a0, $s7
    jal     print_state_name

    # So sanh actual_state ($v1) voi expected_state ($s7)
    beq     $v1, $s7, test_passed

test_failed:
    addi    $s6, $s6, 1         # fail_count++
    li      $v0, 4
    la      $a0, str_fail
    syscall
    j       next_frame

test_passed:
    addi    $s5, $s5, 1         # pass_count++
    li      $v0, 4
    la      $a0, str_pass
    syscall

next_frame:
    addi    $s4, $s4, 20        # Nhay toi vector tiep theo (5 words * 4 bytes = 20 bytes)
    addi    $t9, $t9, 1         # frame_idx++
    j       loop_frames

# ----------------------------------------------------------------------------
# In tong ket ket qua toan bo chuong trinh
# ----------------------------------------------------------------------------
finish_test:
    li      $v0, 4
    la      $a0, str_summary_div
    syscall

    li      $v0, 4
    la      $a0, str_summary_res
    syscall

    # In so luong pass
    move    $a0, $s5
    li      $v0, 1
    syscall

    li      $v0, 4
    la      $a0, str_summary_passed
    syscall

    # In so luong fail
    move    $a0, $s6
    li      $v0, 1
    syscall

    li      $v0, 4
    la      $a0, str_summary_failed
    syscall

    bnez    $s6, show_fail_msg

    # Truong hop 100% Passed
    li      $v0, 4
    la      $a0, str_all_pass
    syscall
    j       exit_program

show_fail_msg:
    li      $v0, 4
    la      $a0, str_has_fail
    syscall

exit_program:
    li      $v0, 10             # Syscall 10: Exit program
    syscall


# ============================================================================
# 4. CHUONG TRINH CON PHAN LOAI TRANG THAI (classify_frame)
# ============================================================================
# Dau vao (Input):
#   $a0: timestamp_ms (unsigned/positive integer)
#   $a1: ear_int (signed integer x1000, -1 khi thieu)
#   $a2: mar_int (signed integer x1000, -1 khi thieu)
#   $a3: face_detected (1: co mat, 0: mat mat, -1: thieu)
#
# Thanh ghi trang thai chuoi su dung (persistent across calls):
#   $s0: streak_active (1: dang co chuoi vi pham, 0: khong)
#   $s1: start_ms (moc thoi gian bat dau chuoi vi pham)
#   $s2: last_valid_ms (moc thoi gian frame hop le gan nhat)
#   $s3: has_last_valid (1: da co frame hop le truoc do, 0: chua co)
#
# Dau ra (Output):
#   $v0: ma trang thai (0: STATUS_NORMAL, 1: STATUS_WARNING, 2: STATUS_UNKNOWN)
#   $v1: luu mot ban sao cua ma trang thai de test harness su dung an toan
# ============================================================================
classify_frame:
    # ------------------------------------------------------------------------
    # [Kiem tra 1]: Tinh hop le cua du lieu va mat khuon mat
    # ------------------------------------------------------------------------
    blez    $a3, cf_ret_unknown         # face_detected <= 0 -> UNKNOWN
    bltz    $a1, cf_ret_unknown         # ear_int < 0 (-1) -> UNKNOWN
    bltz    $a2, cf_ret_unknown         # mar_int < 0 (-1) -> UNKNOWN

    # ------------------------------------------------------------------------
    # [Kiem tra 2]: Timestamp khong tang (t_ms <= last_valid_ms)
    # ------------------------------------------------------------------------
    beqz    $s3, cf_check_gap           # Neu chua co last_valid thi bo qua kiem tra nay
    ble     $a0, $s2, cf_ret_unknown    # timestamp <= last_valid -> Loi du lieu -> UNKNOWN

    # ------------------------------------------------------------------------
    # [Kiem tra 3]: Kiem tra khoang cach thoi gian (Gap > 300ms)
    # ------------------------------------------------------------------------
cf_check_gap:
    beqz    $s3, cf_eval_threshold      # Neu chua co last_valid thi bo qua kiem tra Gap
    sub     $t0, $a0, $s2               # delta_ms = timestamp_ms - last_valid_ms
    ble     $t0, MAX_GAP_MS, cf_eval_threshold
    # Neu delta_ms > 300ms: Huy chuoi canh bao cu
    li      $s0, 0                      # streak_active = 0

    # ------------------------------------------------------------------------
    # [Kiem tra 4]: Danh gia nguong vi pham ung vien (EAR < 200 || MAR > 500)
    # ------------------------------------------------------------------------
cf_eval_threshold:
    li      $t1, 0                      # is_violation = 0

    # Kiem tra EAR < 200
    slti    $t2, $a1, EAR_THRESHOLD     # $t2 = (ear_int < 200) ? 1 : 0
    bnez    $t2, cf_mark_violation

    # Kiem tra MAR > 500 <=> 500 < mar_int
    li      $t3, MAR_THRESHOLD
    slt     $t4, $t3, $a2               # $t4 = (500 < mar_int) ? 1 : 0
    bnez    $t4, cf_mark_violation

    # Khong vi pham nguong (Mat mo binh thuong, khong ngap)
    j       cf_handle_normal

cf_mark_violation:
    li      $t1, 1                      # is_violation = 1

    # Neu dang khong co chuoi vi pham nao -> Bat dau chuoi moi
    bnez    $s0, cf_update_duration
    li      $s0, 1                      # streak_active = 1
    move    $s1, $a0                    # start_ms = timestamp_ms

cf_update_duration:
    # Cap nhat thong tin frame hop le
    li      $s3, 1                      # has_last_valid = 1
    move    $s2, $a0                    # last_valid_ms = timestamp_ms

    # Tinh thoi luong chuoi vi pham hien tai: duration = timestamp - start_ms
    sub     $t5, $a0, $s1

    # So sanh duration >= 800ms
    bge     $t5, MIN_DURATION_MS, cf_ret_warning

    # Chua du 800ms -> Voi vang chua bao dong, tam thoi giu NORMAL
    li      $v0, STATUS_NORMAL
    move    $v1, $v0
    jr      $ra

cf_ret_warning:
    # Da vi pham lien tuc >= 800ms -> Kich hoat canh bao WARNING
    li      $v0, STATUS_WARNING
    move    $v1, $v0
    jr      $ra

cf_handle_normal:
    # Reset chuoi vi pham
    li      $s0, 0                      # streak_active = 0
    li      $s3, 1                      # has_last_valid = 1
    move    $s2, $a0                    # last_valid_ms = timestamp_ms
    li      $v0, STATUS_NORMAL
    move    $v1, $v0
    jr      $ra

cf_ret_unknown:
    # Mat mat, du lieu -1 hoac loi thoi gian: Xoa sach chuoi va tra ve UNKNOWN
    li      $s0, 0                      # streak_active = 0
    li      $s3, 0                      # has_last_valid = 0
    li      $s1, 0                      # start_ms = 0
    li      $s2, 0                      # last_valid_ms = 0
    li      $v0, STATUS_UNKNOWN
    move    $v1, $v0
    jr      $ra


# ============================================================================
# 5. HAM TRO GIUP: IN TEN TRANG THAI RA CONSOLE (print_state_name)
# ============================================================================
# Dau vao: $a0 = ma trang thai (0, 1, 2)
# ============================================================================
print_state_name:
    beq     $a0, STATUS_NORMAL,  ps_normal
    beq     $a0, STATUS_WARNING, ps_warning
    beq     $a0, STATUS_UNKNOWN, ps_unknown
    jr      $ra

ps_normal:
    li      $v0, 4
    la      $a0, str_name_normal
    syscall
    jr      $ra

ps_warning:
    li      $v0, 4
    la      $a0, str_name_warning
    syscall
    jr      $ra

ps_unknown:
    li      $v0, 4
    la      $a0, str_name_unknown
    syscall
    jr      $ra
