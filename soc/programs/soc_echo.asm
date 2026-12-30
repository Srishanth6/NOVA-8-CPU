; soc_echo.asm - Interrupt-driven dual-clock mini-SoC firmware
; Exercises:
;   - Slave 0 (0xC0..0xE3): AXI4-Lite-Async-FIFO (aclk <-> pclk)
;   - Unmapped (0xE4..0xEB): Decoder returns DECERR (2'b11)
;   - SOC_IRQ_PEND (0xEC):   Combined IRQ source register ([0]=FIFO, [1]=Timer)
;   - Slave 1 (0xF0..0xFF): AXI4-Lite Countdown Timer (periodic auto-reload IRQ)
;
; Data RAM layout (0x00..0xBF):
;   0x00..0x01  FIFO VERSION[0], VERSION[2]
;   0x02..0x03  FIFO SCRATCH[0], SCRATCH[1]
;   0x04        Unmapped read result (0x00, bus returns DECERR)
;   0x10..0x17  8 echoed RX bytes (drained by ISR)
;   0x18        Post-soft-reset echoed RX byte (drained by ISR)
;   0x1F        Completion marker (0xAA)
;   0x20        RX byte count (incremented by ISR)
;   0x21        ISR entry count (incremented by ISR)
;   0x22        Timer tick count (incremented by ISR)
;   0xB0..0xB2  ISR saved R0, R1, R2

        ; 0. Initialize counters with interrupts disabled (IE=0 after reset)
        LDI  R0, 0x00
        ST   R0, 0x20          ; rx_count = 0
        ST   R0, 0x21          ; isr_count = 0
        ST   R0, 0x22          ; timer_ticks = 0

        ; 1. Read FIFO VERSION (32'h0001_0000) and store in RAM[0x00..0x01]
        LD   R0, 0xE0
        ST   R0, 0x00
        LD   R0, 0xE2
        ST   R0, 0x01

        ; 2. Write & read back two byte lanes of FIFO SCRATCH (exercises WSTRB)
        LDI  R0, 0x5A
        ST   R0, 0xDC
        LDI  R0, 0xC3
        ST   R0, 0xDD
        LD   R1, 0xDC
        ST   R1, 0x02
        LD   R1, 0xDD
        ST   R1, 0x03

        ; 3. Exercise unmapped address decode (0xE4 -> AXI 0x24 -> DECERR)
        LD   R0, 0xE4
        ST   R0, 0x04

        ; 4. Enable FIFO peripheral and RX-not-empty IRQ while IE=0 (masked)
        LDI  R0, 0x01
        ST   R0, 0xC0
        ST   R0, 0xCC

        ; 5. Configure periodic Timer: LOAD = 0x50 (80 aclk cycles), CTRL = 0x07 (EN|AUTO|IRQ_EN)
        LDI  R0, 0x50
        ST   R0, 0xF4
        LDI  R0, 0x07
        ST   R0, 0xF0

        ; 6. Push 8 bytes into TX Async FIFO while IE=0 (masked IRQ must not fire)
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

        ; 7. Enable CPU interrupts: ISR handles both periodic Timer ticks and RX FIFO
        EI
idle_rx:
        LD   R0, 0x20
        LDI  R1, 0x08
        SUB  R0, R1
        BRNZ idle_rx

        ; Ensure at least 3 periodic timer ticks have been counted by the ISR
idle_tmr:
        LD   R0, 0x22
        LDI  R1, 0x03
        SUB  R0, R1
        BRN  idle_tmr          ; loop while timer_ticks < 3

        ; 8. Mask interrupts, stop Timer and clear its status, then CDC soft reset FIFO
        DI
        LDI  R0, 0x00
        ST   R0, 0xF0          ; TMR_CTRL = 0 (stop timer)
        LDI  R0, 0x01
        ST   R0, 0xFC          ; TMR_STATUS W1C clear

        LDI  R0, 0x03
        ST   R0, 0xC0          ; FIFO CTRL = ENABLE | SOFT_RST
        LDI  R2, 0x02
wait_srst:
        LD   R0, 0xC0
        AND  R0, R2
        BRNZ wait_srst

        ; 9. Post-reset sanity transfer (0x99 -> 0x3C) via interrupt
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
; Combined Interrupt Service Routine at fixed vector 0x80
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

        ; Read SOC_IRQ_PEND (0xEC): [0]=fifo_irq, [1]=timer_irq
        LD   R0, 0xEC
        LDI  R2, 0x02
        AND  R0, R2
        BRZ  isr_check_fifo

        ; Service Timer IRQ: increment RAM[0x22] and W1C TMR_STATUS (0xFC)
        LD   R0, 0x22
        LDI  R1, 0x01
        ADD  R0, R1
        ST   R0, 0x22
        LDI  R0, 0x01
        ST   R0, 0xFC

isr_check_fifo:
        ; Check if FIFO IRQ is pending (SOC_IRQ_PEND bit 0)
        LD   R0, 0xEC
        LDI  R2, 0x01
        AND  R0, R2
        BRZ  isr_exit

isr_drain_loop:
        ; Check FIFO STATUS.rx_empty (bit 3)
        LD   R0, 0xC4
        LDI  R2, 0x08
        AND  R0, R2
        BRNZ isr_fifo_done

        ; Pop one byte from RX_DATA (0xD8)
        LD   R1, 0xD8

        ; Load rx_count (RAM[0x20]), dispatch to RAM[0x10 + idx]
        LD   R0, 0x20
        LDI  R2, 0x01
        ADD  R0, R2
        ST   R0, 0x20

        SUB  R0, R2            ; old idx (0..8)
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

isr_fifo_done:
        ; W1C FIFO STATUS sticky bits (0xC4)
        LDI  R0, 0x30
        ST   R0, 0xC4

isr_exit:
        ; Restore R0, R1, R2 and return from interrupt
        LD   R0, 0xB0
        LD   R1, 0xB1
        LD   R2, 0xB2
        RETI
