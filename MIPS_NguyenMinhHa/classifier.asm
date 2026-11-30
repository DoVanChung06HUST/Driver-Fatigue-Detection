# ============================================================================
# CHUONG TRINH PHAN LOAI TRANG THAI TAI XE - DRIVER FATIGUE DETECTION
# Module: MIPS Assembly
# Du an: Driver Fatigue Detection - Kien truc may tinh
# Moi truong chay: Trinh gia lap MARS 4.5 (MIPS32)
# ============================================================================
# Mo ta (Thong nhat 1:1 voi khoi Verilog AI_accelerator):
#   - Doc tung vector dac trung (timestamp_ms, ear_int, mar_int, face_detected)
#   - Kiem tra tinh hop le, xu ly mat khuon mat / gia tri thieu (-1) -> UNKNOWN
#   - Tinh Logistic Regression 64-bit signed MAC giong ai_mac_unit.v:
#       logit_z = W1 * ear_int + W2 * mar_int + BIAS
#       logit_z >= WEIGHT_THRESHOLD -> ung vien WARNING, nguoc lai NORMAL
#   - Bo loc thoi gian giong ai_temporal_filter.v:
#       + Chi bat WARNING khi keo dai lien tuc >= 800ms
#       + Khi timestamp khong tang (<= last_valid_ms) hoac gap > 300ms:
#         huy chuoi cu; neu frame hien tai la ung vien WARNING thi khoi tao
#         chuoi moi ngay tai frame hien tai (dur = 0, tra ve NORMAL)
#   - Tu dong so khop expected_state, in log tung frame [PASS]/[FAIL] va tong ket
# ============================================================================

# ----------------------------------------------------------------------------
# 1. KHAI BAO HANG SO GIAO THUC (.eqv)
# ----------------------------------------------------------------------------
.eqv STATUS_NORMAL       0      # Tai xe tinh tao / Binh thuong
.eqv STATUS_WARNING      1      # Canh bao ngu gat / ngap keo dai >= 800ms
.eqv STATUS_UNKNOWN      2      # Mat mat / Du lieu thieu (-1)

.eqv MIN_DURATION_MS   800      # Thoi luong kich hoat canh bao toi thieu (800ms)
.eqv MAX_GAP_MS        300      # Khoang ngat toi da giua 2 frame (300ms)

# ----------------------------------------------------------------------------
# 2. PHAN VUNG DU LIEU (.data)
# ----------------------------------------------------------------------------
.data
str_header:
    .asciiz "\n========================================================================================\n  KIEM THU THUAT TOAN MIPS - DRIVER FATIGUE DETECTION (MARS 4.5)\n  Module: MIPS Assembly | Dong bo Logistic Regression & Temporal Filter voi Verilog\n========================================================================================\n"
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
    .asciiz ">>> KET LUAN: TOAN BO TEST FRAMES CHAY DUNG 100% (PASS)!\n========================================================================================\n"
str_has_fail:
    .asciiz ">>> KET LUAN: CO TEST CASE THAT BAI (FAIL), CAN KIEM TRA LAI!\n========================================================================================\n"

# Nap trong so Logistic va mang du lieu kiem thu tu test_vectors_mips.asm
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
    lw      $t8, NUM_FRAMES     # $t8: tong so frames
    li      $t9, 0              # $t9: frame_idx = 0..NUM_FRAMES-1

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
    jal     classify_frame      # Ket qua tra ve nam o $v0 (ban sao tai $v1)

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
    subu    $t0, $t1, $s1       # duration = timestamp - start_ms

print_dur_val:
    move    $a0, $t0
    li      $v0, 1
    syscall

    # In "ms => STATE: "
    li      $v0, 4
    la      $a0, str_state
    syscall

    # In ten trang thai thuc te ($v1 chua actual_state)
    move    $a0, $v1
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
#   $a0: timestamp_ms (uint32)
#   $a1: ear_int (signed 32-bit x1000, -1 khi thieu)
#   $a2: mar_int (signed 32-bit x1000, -1 khi thieu)
#   $a3: face_detected (1: co mat, 0: mat mat, -1: thieu)
#
# Thanh ghi trang thai chuoi su dung (persistent across calls):
#   $s0: streak_active (1: dang co chuoi WARNING, 0: khong)
#   $s1: start_ms (moc thoi gian bat dau chuoi WARNING)
#   $s2: last_valid_ms (moc thoi gian frame hop le gan nhat)
#   $s3: has_last_valid (1: da co frame hop le truoc do, 0: chua co)
#
# Thanh ghi tam su dung: $t0-$t7 (khong lam hong $t8, $t9, $s4-$s7 cua main)
#
# Dau ra (Output):
#   $v0: ma trang thai (0: STATUS_NORMAL, 1: STATUS_WARNING, 2: STATUS_UNKNOWN)
#   $v1: ban sao cua $v0 de test harness su dung an toan khi goi syscall
# ============================================================================
classify_frame:
    # ------------------------------------------------------------------------
    # [Buoc 1]: Kiem tra tinh hop le cua du lieu va mat khuon mat (ai_classifier.v)
    # ------------------------------------------------------------------------
    blez    $a3, cf_ret_unknown         # face_detected <= 0 -> UNKNOWN
    bltz    $a1, cf_ret_unknown         # ear_int < 0 (-1) -> UNKNOWN
    bltz    $a2, cf_ret_unknown         # mar_int < 0 (-1) -> UNKNOWN

    # ------------------------------------------------------------------------
    # [Buoc 2]: Tinh 64-bit signed MAC: logit_z = W1*ear_int + W2*mar_int + BIAS
    #           (Khop chinh xac 64-bit accumulator trong ai_mac_unit.v)
    # ------------------------------------------------------------------------
    lw      $t0, WEIGHT_W1
    mult    $t0, $a1                    # (HI:LO) = W1 * ear_int (signed 64-bit)
    mfhi    $t2                         # $t2 = hi1
    mflo    $t3                         # $t3 = lo1

    lw      $t0, WEIGHT_W2
    mult    $t0, $a2                    # (HI:LO) = W2 * mar_int (signed 64-bit)
    mfhi    $t4                         # $t4 = hi2
    mflo    $t5                         # $t5 = lo2

    # Cong 64-bit: ($t2:$t3) + ($t4:$t5) -> ($t2:$t0)
    addu    $t0, $t3, $t5               # lo_12 = lo1 + lo2
    sltu    $t1, $t0, $t3               # carry1 = (lo_12 < lo1) ? 1 : 0
    addu    $t2, $t2, $t4               # hi_12 = hi1 + hi2
    addu    $t2, $t2, $t1               # hi_12 += carry1

    # Mo rong dau 32->64 bit cho WEIGHT_BIAS va cong vao ($t2:$t0) -> ($t2:$t3)
    lw      $t6, WEIGHT_BIAS
    sra     $t7, $t6, 31                # $t7 = sign_ext(BIAS)
    addu    $t3, $t0, $t6               # z_lo = lo_12 + BIAS
    sltu    $t1, $t3, $t0               # carry2 = (z_lo < lo_12) ? 1 : 0
    addu    $t2, $t2, $t7               # z_hi = hi_12 + sign_ext(BIAS)
    addu    $t2, $t2, $t1               # z_hi += carry2  => logit_z = ($t2:$t3)

    # So sanh 64-bit signed: logit_z ($t2:$t3) >= WEIGHT_THRESHOLD ($t7:$t6)
    lw      $t6, WEIGHT_THRESHOLD
    sra     $t7, $t6, 31                # $t7 = sign_ext(THRESHOLD)

    slt     $t0, $t2, $t7               # z_hi < th_hi (signed) => logit_z < threshold
    bnez    $t0, cf_handle_normal
    slt     $t0, $t7, $t2               # th_hi < z_hi (signed) => logit_z > threshold
    bnez    $t0, cf_frame_warning
    sltu    $t0, $t3, $t6               # z_hi == th_hi => so sanh 32-bit thap (unsigned)
    bnez    $t0, cf_handle_normal

    # ------------------------------------------------------------------------
    # [Buoc 3]: Bo loc thoi gian cho frame WARNING (ai_temporal_filter.v)
    # ------------------------------------------------------------------------
cf_frame_warning:
    beqz    $s3, cf_start_new_streak    # !has_last_valid -> bat dau chuoi moi
    beqz    $s0, cf_start_new_streak    # !streak_active  -> bat dau chuoi moi

    # Kiem tra non_monotonic: timestamp_ms <= last_valid_ms (unsigned)
    sltu    $t0, $s2, $a0               # $t0 = 1 neu last_valid_ms < timestamp_ms
    beqz    $t0, cf_start_new_streak    # neu timestamp <= last_valid_ms -> reset chuoi moi

    # Kiem tra gap_too_large: (timestamp_ms - last_valid_ms) > MAX_GAP_MS
    subu    $t0, $a0, $s2               # delta_ms = timestamp_ms - last_valid_ms
    li      $t1, MAX_GAP_MS
    sltu    $t0, $t1, $t0               # $t0 = 1 neu MAX_GAP_MS < delta_ms
    bnez    $t0, cf_start_new_streak    # gap > 300ms -> reset chuoi moi

    # Tiep tuc chuoi canh bao hien tai
    li      $s3, 1                      # has_last_valid = 1
    move    $s2, $a0                    # last_valid_ms = timestamp_ms
    subu    $t5, $a0, $s1               # next_dur = timestamp_ms - start_ms
    li      $t1, MIN_DURATION_MS
    sltu    $t0, $t5, $t1               # next_dur < MIN_DURATION_MS?
    bnez    $t0, cf_ret_normal_keep

    # Dat du >= 800ms -> Kich hoat WARNING
    li      $v0, STATUS_WARNING
    move    $v1, $v0
    jr      $ra

cf_start_new_streak:
    li      $s0, 1                      # streak_active = 1
    move    $s1, $a0                    # start_ms = timestamp_ms
    li      $s3, 1                      # has_last_valid = 1
    move    $s2, $a0                    # last_valid_ms = timestamp_ms
    li      $t1, MIN_DURATION_MS
    beqz    $t1, cf_ret_warning_direct

cf_ret_normal_keep:
    li      $v0, STATUS_NORMAL
    move    $v1, $v0
    jr      $ra

cf_ret_warning_direct:
    li      $v0, STATUS_WARNING
    move    $v1, $v0
    jr      $ra

cf_handle_normal:
    # Frame binh thuong: reset chuoi nhung van cap nhat last_valid_ms
    li      $s0, 0                      # streak_active = 0
    li      $s3, 1                      # has_last_valid = 1
    move    $s2, $a0                    # last_valid_ms = timestamp_ms
    li      $v0, STATUS_NORMAL
    move    $v1, $v0
    jr      $ra

cf_ret_unknown:
    # Mat mat hoac du lieu -1: ngat chuoi ngay lap tuc, tra ve UNKNOWN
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
