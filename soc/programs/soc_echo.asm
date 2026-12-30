; soc_echo.asm - Interrupt-driven dual-clock mini-SoC firmware
;
; Address map:
;   0x00..0xBF  NOVA-8 Data RAM
;     0x00..0x01  VERSION[0], VERSION[2]
;     0x02..0x03  SCRATCH[0], SCRATCH[1]
;     0x10..0x17  8 echoed RX bytes (drained by ISR)
;     0x18        Post-soft-reset echoed RX byte (drained by ISR)
;     0x1F        Completion marker (0xAA)
;     0x20        RX byte count (incremented by ISR)
;     0x21        ISR entry count (incremented by ISR)
;     0xB0..0xB2  ISR saved R0, R1, R2
;   0xC0..0xFF  AXI4-Lite MMIO bridge (offset = addr[5:0])
;     0xC0 = CTRL       (0x00 byte 0: [0]=ENABLE, [1]=SOFT_RST/BUSY)
;     0xC4 = STATUS     (0x04 byte 0: [3]=rx_empty, [5:4]=sticky W1C)
;     0xCC = INT_EN     (0x0C byte 0: [0]=rx_not_empty_en)
;     0xD4 = TX_DATA    (0x14 byte 0, bridge forces WSTRB=4'b1111)
;     0xD8 = RX_DATA    (0x18 byte 0)
;     0xDC = SCRATCH[0] (0x1C byte 0)
;     0xDD = SCRATCH[1] (0x1C byte 1)
;     0xE0 = VERSION[0] (0x20 byte 0 -> 0x00)
;     0xE2 = VERSION[2] (0x20 byte 2 -> 0x01)

        ; 0. Initialize counters with interrupts disabled (IE=0 after reset)
        LDI  R0, 0x00
        ST   R0, 0x20          ; rx_count = 0
        ST   R0, 0x21          ; isr_count = 0

        ; 1. Read peripheral VERSION (32'h0001_0000) and store in RAM[0x00..0x01]
        LD   R0, 0xE0
        ST   R0, 0x00
        LD   R0, 0xE2
        ST   R0, 0x01

        ; 2. Write & read back two byte lanes of SCRATCH (exercises WSTRB)
        LDI  R0, 0x5A
        ST   R0, 0xDC
        LDI  R0, 0xC3
        ST   R0, 0xDD
        LD   R1, 0xDC
        ST   R1, 0x02
        LD   R1, 0xDD
        ST   R1, 0x03

        ; 3. Enable peripheral and RX-not-empty IRQ while CPU interrupts are MASKED (IE=0)
        LDI  R0, 0x01
        ST   R0, 0xC0
        ST   R0, 0xCC

        ; 4. Push 8 bytes into TX Async FIFO while IE=0 (verifies masked IRQ does not fire)
        LDI  R0, 0x11
        ST   R0, 0xD4
        LDI  R0, 0x22
        ST   R0, 0xD4
        LDI  R0, 0x33
        ST   R0, 0xD4
        LDI  R0, 0x44
        ST   R0, 0xD4
        LDI  R0, 0x55
        ST   R0, 0xD4
        LDI  R0, 0x66
        ST   R0, 0xD4
        LDI  R0, 0x77
        ST   R0, 0xD4
        LDI  R0, 0x88
        ST   R0, 0xD4

        ; 5. Enable CPU interrupts and sleep in idle loop until ISR drains all 8 RX bytes
        EI
idle_rx:
        LD   R0, 0x20
        LDI  R1, 0x08
        SUB  R0, R1
        BRNZ idle_rx

        ; 6. Mask interrupts, trigger 4-phase CDC soft reset (CTRL=0x03), wait for busy=0
        DI
        LDI  R0, 0x03
        ST   R0, 0xC0
        LDI  R2, 0x02
wait_srst:
        LD   R0, 0xC0
        AND  R0, R2
        BRNZ wait_srst

        ; 7. Post-reset sanity transfer (0x99 -> 0x3C) via interrupt
        LDI  R0, 0x99
        ST   R0, 0xD4
        EI
idle_post:
        LD   R0, 0x20
        LDI  R1, 0x09
        SUB  R0, R1
        BRNZ idle_post

        DI
        LDI  R0, 0xAA
        ST   R0, 0x1F
        HLT

; =============================================================================
; Interrupt Service Routine at fixed vector 0x80
; =============================================================================
        .ORG 0x80
isr_entry:
        ; Save R0, R1, R2 in scratch RAM
        ST   R0, 0xB0
        ST   R1, 0xB1
        ST   R2, 0xB2

        ; Increment ISR entry counter (RAM[0x21])
        LD   R0, 0x21
        LDI  R1, 0x01
        ADD  R0, R1
        ST   R0, 0x21

isr_drain_loop:
        ; Check FIFO STATUS.rx_empty (bit 3)
        LD   R0, 0xC4
        LDI  R2, 0x08
        AND  R0, R2
        BRNZ isr_done          ; bit 3 == 1 -> RX FIFO empty, done

        ; Pop one byte from RX_DATA
        LD   R1, 0xD8

        ; Load rx_count (RAM[0x20]), dispatch to RAM[0x10 + idx]
        LD   R0, 0x20
        LDI  R2, 0x01
        ADD  R0, R2            ; R0 = idx + 1
        ST   R0, 0x20          ; store incremented rx_count

        SUB  R0, R2            ; R0 = old idx (0..8), sets Z if idx == 0
        BRZ  st_rx0
        SUB  R0, R2
        BRZ  st_rx1
        SUB  R0, R2
        BRZ  st_rx2
        SUB  R0, R2
        BRZ  st_rx3
        SUB  R0, R2
        BRZ  st_rx4
        SUB  R0, R2
        BRZ  st_rx5
        SUB  R0, R2
        BRZ  st_rx6
        SUB  R0, R2
        BRZ  st_rx7
        ST   R1, 0x18
        JMP  isr_drain_loop

st_rx0:
        ST   R1, 0x10
        JMP  isr_drain_loop
st_rx1:
        ST   R1, 0x11
        JMP  isr_drain_loop
st_rx2:
        ST   R1, 0x12
        JMP  isr_drain_loop
st_rx3:
        ST   R1, 0x13
        JMP  isr_drain_loop
st_rx4:
        ST   R1, 0x14
        JMP  isr_drain_loop
st_rx5:
        ST   R1, 0x15
        JMP  isr_drain_loop
st_rx6:
        ST   R1, 0x16
        JMP  isr_drain_loop
st_rx7:
        ST   R1, 0x17
        JMP  isr_drain_loop

isr_done:
        ; W1C FIFO STATUS sticky bits (0xC4)
        LDI  R0, 0x30
        ST   R0, 0xC4

        ; Restore R0, R1, R2 and return from interrupt (restores PC, flags, IE=1)
        LD   R0, 0xB0
        LD   R1, 0xB1
        LD   R2, 0xB2
        RETI
