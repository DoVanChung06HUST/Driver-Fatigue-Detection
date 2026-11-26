# ============================================================================
# BO 34 GOLDEN FRAMES KIEM THU CHUAN (MIPS MARS 4.5)
# Tu dong tao boi generate_vectors.py (Module MIPS - Driver Fatigue Detection)
# Nguon trong so: ai_weights.hex
# Trong so Logistic: W1=-92581, W2=22119, BIAS=17402455, THRESHOLD=0
# Tong so frames: 34
# Dinh dang moi frame: timestamp_ms, ear_int, mar_int, face_detected, expected_state
# ============================================================================

.data
.globl WEIGHT_W1
.globl WEIGHT_W2
.globl WEIGHT_BIAS
.globl WEIGHT_THRESHOLD
.globl NUM_FRAMES
.globl TEST_VECTORS

WEIGHT_W1:        .word -92581
WEIGHT_W2:        .word 22119
WEIGHT_BIAS:      .word 17402455
WEIGHT_THRESHOLD: .word 0
NUM_FRAMES:       .word 34

TEST_VECTORS:
    # [00] Case 1: Khoi tao ban dau, tinh tao (z=-7645269 < 0) -> NORMAL
    .word        0,    277,     27,  1,  0
    # [01] Case 2: Bien Logistic NORMAL (ear=195, mar=27, z=-53627 < 0) -> NORMAL
    .word      100,    195,     27,  1,  0
    # [02] Case 2: Chop mat tai bien WARNING (ear=194, mar=27, z=38954 >= 0, dur=0ms) -> NORMAL
    .word      200,    194,     27,  1,  0
    # [03] Case 2: Ket thuc chop mat (ear=280) -> Reset ve NORMAL
    .word      300,    280,     27,  1,  0
    # [04] Case 3: Ket hop EAR=200, MAR=500 (z=9945755 >= 0, dur=0ms) -> NORMAL
    .word      400,    200,    500,  1,  0
    # [05] Case 3: Mo mat/ngam mieng tro lai -> Reset ve NORMAL
    .word      450,    280,     27,  1,  0
    # [06] Case 4: Bat dau nham mat (dur=0ms) -> NORMAL
    .word      500,     39,     27,  1,  0
    # [07] Case 4: Nham mat lien tuc (dur=200ms) -> NORMAL
    .word      700,     39,     27,  1,  0
    # [08] Case 4: Nham mat lien tuc (dur=400ms) -> NORMAL
    .word      900,     39,     27,  1,  0
    # [09] Case 4: Nham mat lien tuc (dur=600ms) -> NORMAL
    .word     1100,     39,     27,  1,  0
    # [10] Case 4: Bien thoi luong (dur=799ms < 800) -> NORMAL
    .word     1299,     39,     27,  1,  0
    # [11] Case 4: Kich hoat WARNING (dur=800ms >= 800)
    .word     1300,     39,     27,  1,  1
    # [12] Case 4: Duy tri WARNING (dur=900ms)
    .word     1400,     39,     27,  1,  1
    # [13] Case 4: Mat mo lai -> Reset ve NORMAL
    .word     1500,    275,     27,  1,  0
    # [14] Case 5: Bat dau ngap (mar=501, z=3024299 >= 0, dur=0ms) -> NORMAL
    .word     3000,    275,    501,  1,  0
    # [15] Case 5: Ngap lien tuc (dur=200ms) -> NORMAL
    .word     3200,    275,    501,  1,  0
    # [16] Case 5: Ngap lien tuc (dur=400ms) -> NORMAL
    .word     3400,    275,    501,  1,  0
    # [17] Case 5: Ngap lien tuc (dur=600ms) -> NORMAL
    .word     3600,    275,    501,  1,  0
    # [18] Case 5: Kich hoat WARNING do ngap (dur=800ms)
    .word     3800,    275,    950,  1,  1
    # [19] Case 5: Ca EAR va MAR cung vi pham (z=34804846) -> Duy tri WARNING
    .word     3900,     39,    950,  1,  1
    # [20] Case 6: Mat khuon mat (face=0, -1/-1) -> UNKNOWN
    .word     4000,     -1,     -1,  0,  2
    # [21] Case 6: Du lieu thieu (face=1, ear=-1) -> UNKNOWN
    .word     4100,     -1,     27,  1,  2
    # [22] Case 6: Du lieu thieu (face=1, mar=-1) -> UNKNOWN
    .word     4150,    277,     -1,  1,  2
    # [23] Case 7: Vi pham sau UNKNOWN (chuoi moi start=4200, dur=0ms) -> NORMAL
    .word     4200,     39,     27,  1,  0
    # [24] Case 7: Tiep tuc chuoi (dur=200ms) -> NORMAL
    .word     4400,     39,     27,  1,  0
    # [25] Case 7: Non-monotonic (4350 < 4400) -> Reset chuoi cu, bat dau lai tai 4350 (dur=0ms) -> NORMAL
    .word     4350,     39,     27,  1,  0
    # [26] Case 7: Tiep tuc chuoi moi tu 4350 (gap=300ms <= 300, dur=300ms) -> NORMAL
    .word     4650,     39,     27,  1,  0
    # [27] Case 7: Tiep tuc chuoi moi tu 4350 (gap=300ms <= 300, dur=600ms) -> NORMAL
    .word     4950,     39,     27,  1,  0
    # [28] Case 7: Chung minh da reset o 4350 (dur=650ms < 800, khong tinh tu 4200) -> NORMAL
    .word     5000,     39,     27,  1,  0
    # [29] Case 7: Chuoi moi tu 4350 dat 800ms -> Kich hoat WARNING
    .word     5150,     39,     27,  1,  1
    # [30] Case 8: Gap lon (850ms > 300) -> Huy cu, bat dau lai tai 6000 (dur=0ms) -> NORMAL
    .word     6000,     39,     27,  1,  0
    # [31] Case 8: Bien Gap hop le (delta=300ms <= 300, dur=300ms) -> NORMAL
    .word     6300,     39,     27,  1,  0
    # [32] Case 8: Bien Gap vi pham (delta=301ms > 300) -> Huy cu, bat dau lai tai 6601 (dur=0ms) -> NORMAL
    .word     6601,     39,     27,  1,  0
    # [33] Case 8: Non-monotonic trung timestamp (6601 == 6601) -> Reset chuoi, bat dau lai (dur=0ms) -> NORMAL
    .word     6601,     39,     27,  1,  0
