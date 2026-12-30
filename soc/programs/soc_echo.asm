; soc_echo.asm - Dual-clock mini-SoC firmware for NOVA-8 + AXI4-Lite-Async-FIFO
;
; Address map:
;   0x00..0xBF  NOVA-8 Data RAM
;   0xC0..0xFF  AXI4-Lite MMIO bridge (offset = addr[5:0])
;     0xC0 = CTRL       (0x00 byte 0: [0]=ENABLE, [1]=SOFT_RST/BUSY)
;     0xC4 = STATUS     (0x04 byte 0: [3]=rx_empty)
;     0xCC = INT_EN     (0x0C byte 0: [0]=rx_not_empty_en)
;     0xD4 = TX_DATA    (0x14 byte 0)
;     0xD8 = RX_DATA    (0x18 byte 0)
;     0xDC = SCRATCH[0] (0x1C byte 0)
;     0xDD = SCRATCH[1] (0x1C byte 1, exercises WSTRB=4'b0010)
;     0xE0 = VERSION[0] (0x20 byte 0 -> 0x00)
;     0xE2 = VERSION[2] (0x20 byte 2 -> 0x01)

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

        ; 3. Enable peripheral and RX-not-empty interrupt
        LDI  R0, 0x01
        ST   R0, 0xC0
        ST   R0, 0xCC

        ; 4. Push 8 bytes into TX Async FIFO (aclk -> pclk)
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

        ; 5. Poll STATUS.rx_empty (bit 3) and pull 8 XOR-transformed bytes (pclk -> aclk)
        LDI  R3, 0x08

wait_rx0:
        LD   R0, 0xC4
        AND  R0, R3
        BRNZ wait_rx0
        LD   R1, 0xD8
        ST   R1, 0x10

wait_rx1:
        LD   R0, 0xC4
        AND  R0, R3
        BRNZ wait_rx1
        LD   R1, 0xD8
        ST   R1, 0x11

wait_rx2:
        LD   R0, 0xC4
        AND  R0, R3
        BRNZ wait_rx2
        LD   R1, 0xD8
        ST   R1, 0x12

wait_rx3:
        LD   R0, 0xC4
        AND  R0, R3
        BRNZ wait_rx3
        LD   R1, 0xD8
        ST   R1, 0x13

wait_rx4:
        LD   R0, 0xC4
        AND  R0, R3
        BRNZ wait_rx4
        LD   R1, 0xD8
        ST   R1, 0x14

wait_rx5:
        LD   R0, 0xC4
        AND  R0, R3
        BRNZ wait_rx5
        LD   R1, 0xD8
        ST   R1, 0x15

wait_rx6:
        LD   R0, 0xC4
        AND  R0, R3
        BRNZ wait_rx6
        LD   R1, 0xD8
        ST   R1, 0x16

wait_rx7:
        LD   R0, 0xC4
        AND  R0, R3
        BRNZ wait_rx7
        LD   R1, 0xD8
        ST   R1, 0x17

        ; 6. Trigger 4-phase CDC soft reset (CTRL = 0x03) and poll CTRL[1] busy
        LDI  R0, 0x03
        ST   R0, 0xC0
        LDI  R2, 0x02

wait_srst:
        LD   R0, 0xC0
        AND  R0, R2
        BRNZ wait_srst

        ; 7. Post-reset sanity transfer (0x99 -> 0x99 ^ 0xA5 = 0x3C) + completion marker
        LDI  R0, 0x99
        ST   R0, 0xD4

wait_post:
        LD   R0, 0xC4
        AND  R0, R3
        BRNZ wait_post
        LD   R1, 0xD8
        ST   R1, 0x18

        LDI  R0, 0xAA
        ST   R0, 0x1F
        HLT
