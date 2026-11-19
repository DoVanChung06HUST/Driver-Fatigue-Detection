# ============================================================================
# BO 25 GOLDEN FRAMES KIEM THU CHUAN (MIPS MARS 4.5)
# Tu dong tao boi generate_vectors.py (Module MIPS - Driver Fatigue Detection)
# Tong so frames: 25
# Dinh dang moi frame: timestamp_ms, ear_int, mar_int, face_detected, expected_state
# ============================================================================

.data
.globl NUM_FRAMES
.globl TEST_VECTORS

NUM_FRAMES:   .word 25

TEST_VECTORS:
    # [00] Case 1: Khoi tao ban dau, binh thuong
    .word        0,    277,     27,  1,  0
    # [01] Case 2: Bien EAR=200, MAR=500 -> NORMAL
    .word      100,    200,    500,  1,  0
    # [02] Case 3: Chop mat dau chuoi (EAR=199 < 200) -> NORMAL
    .word      200,    199,     27,  1,  0
    # [03] Case 3: Chop mat ket thuc (EAR=280) -> Reset NORMAL
    .word      300,    280,     27,  1,  0
    # [04] Case 4: Bat dau nham mat (dur=0ms) -> NORMAL
    .word      500,     39,     27,  1,  0
    # [05] Case 4: Nham mat lien tuc (dur=200ms) -> NORMAL
    .word      700,     39,     27,  1,  0
    # [06] Case 4: Nham mat lien tuc (dur=400ms) -> NORMAL
    .word      900,     39,     27,  1,  0
    # [07] Case 4: Nham mat lien tuc (dur=600ms) -> NORMAL
    .word     1100,     39,     27,  1,  0
    # [08] Case 4: Bien thoi luong (dur=799ms < 800) -> NORMAL
    .word     1299,     39,     27,  1,  0
    # [09] Case 4: Kich hoat WARNING (dur=800ms >= 800)
    .word     1300,     39,     27,  1,  1
    # [10] Case 4: Duy tri WARNING (dur=900ms)
    .word     1400,     39,     27,  1,  1
    # [11] Case 4: Mat mo lai -> Reset ve NORMAL
    .word     1500,    275,     27,  1,  0
    # [12] Case 5: Bien ngap MAR=501 (> 500, dur=0ms) -> NORMAL
    .word     3000,    275,    501,  1,  0
    # [13] Case 5: Ngap lien tuc (dur=200ms) -> NORMAL
    .word     3200,    275,    501,  1,  0
    # [14] Case 5: Ngap lien tuc (dur=400ms) -> NORMAL
    .word     3400,    275,    501,  1,  0
    # [15] Case 5: Ngap lien tuc (dur=600ms) -> NORMAL
    .word     3600,    275,    501,  1,  0
    # [16] Case 5: Kich hoat WARNING do ngap (dur=800ms)
    .word     3800,    275,    950,  1,  1
    # [17] Case 5: Ca EAR va MAR cung vi pham -> Duy tri WARNING
    .word     3900,     39,    950,  1,  1
    # [18] Case 6: Mat khuon mat (face=0, -1/-1) -> UNKNOWN
    .word     4000,     -1,     -1,  0,  2
    # [19] Case 6: Du lieu thieu (face=1, ear=-1) -> UNKNOWN
    .word     4100,     -1,     27,  1,  2
    # [20] Case 7: Vi pham sau UNKNOWN (chuoi moi, dur=0ms) -> NORMAL
    .word     4200,     39,     27,  1,  0
    # [21] Case 8: Timestamp khong tang (t=4200 <= last=4200) -> UNKNOWN
    .word     4200,     39,     27,  1,  2
    # [22] Case 9: Khoi tao chuoi sau UNKNOWN (dur=0ms) -> NORMAL
    .word     5000,     39,     27,  1,  0
    # [23] Case 9: Bien Gap hop le (delta=300ms <= 300, dur=300ms) -> NORMAL
    .word     5300,     39,     27,  1,  0
    # [24] Case 9: Bien Gap vi pham (delta=301ms > 300) -> Huy cu, tinh moi dur=0ms -> NORMAL
    .word     5601,     39,     27,  1,  0
