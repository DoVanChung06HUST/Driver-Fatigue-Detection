# ============================================================================
# Chuong trinh Firmware MIPS 32-bit cho He thong Canh bao Ngu gat
# Dia chi MMIO co so: $s0 = 0xFFFF0000 (LUI $s0, 0xFFFF)
# ============================================================================

        # 1. Khoi tao dia chi co so vung MMIO vao $s0 (0xFFFF0000)
        lui     $s0, 0xFFFF

        # ====================================================================
        # TEST CASE 1: Tai xe tinh tao (EAR = 277, MAR = 27)
        # ====================================================================
        addi    $t1, $zero, 277         # in_ear = 277
        sw      $t1, 0x0010($s0)        # Ghi in_ear vao MMIO 0xFFFF0010
        addi    $t2, $zero, 27          # in_mar = 27
        sw      $t2, 0x0014($s0)        # Ghi in_mar vao MMIO 0xFFFF0014

        # Kich hoat khoi AI tinh toan
        addi    $t3, $zero, 1
        sw      $t3, 0x0018($s0)        # ai_start = 1 (MMIO 0xFFFF0018)

poll_ai1:
        lw      $t4, 0x001C($s0)        # Doc co ai_done tu MMIO 0xFFFF001C
        beq     $t4, $zero, poll_ai1    # Neu done == 0 thi tiep tuc cho

        lw      $s1, 0x0020($s0)        # Doc ket qua ai_result (Ky vong: 0 - Tinh tao)
        sw      $s1, 0x0030($s0)        # Tat coi buzzer (0xFFFF0030 = 0)

        # ====================================================================
        # TEST CASE 2: Tai xe nham mat ngu gat (EAR = 39, MAR = 27)
        # ====================================================================
        addi    $t1, $zero, 39          # in_ear = 39 (nham mat)
        sw      $t1, 0x0010($s0)
        addi    $t2, $zero, 27          # in_mar = 27
        sw      $t2, 0x0014($s0)

        # Kich hoat khoi AI tinh toan
        addi    $t3, $zero, 1
        sw      $t3, 0x0018($s0)

poll_ai2:
        lw      $t4, 0x001C($s0)        # Doc co ai_done
        beq     $t4, $zero, poll_ai2

        lw      $s2, 0x0020($s0)        # Doc ket qua ai_result (Ky vong: 1 - Ngu gat)
        beq     $s2, $zero, end_loop

        # Phat hien ngu gat:
        # 1) Bat coi buzzer keu
        sw      $s2, 0x0030($s0)        # Buzzer = 1 tai 0xFFFF0030

        # 2) Gui byte canh bao 0xFF (255) qua UART ve PC
        addi    $t5, $zero, 255
        sw      $t5, 0x0008($s0)        # UART_TX = 0xFF tai 0xFFFF0008

end_loop:
        # Vong lap ket thuc giu nguyen trang thai
        j       end_loop
