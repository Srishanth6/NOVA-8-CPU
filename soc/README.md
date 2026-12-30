# NOVA-8 Dual-Clock Mini-SoC (Interrupts, Timer, AXI4-Lite-Async-FIFO & SKY130 GDSII)

This folder connects NOVA-8 to my
[AXI4-Lite-Async-FIFO](https://github.com/Srishanth6/AXI4-Lite-Async-FIFO) peripheral
and a countdown timer through a 1-to-2 AXI4-Lite address decoder, adds maskable
interrupts to the SoC core, and takes the full dual-clock SoC (`nova8_axi_soc_top`)
through SKY130 RTL-to-GDSII. The standalone CPU (`rtl/`, `tb/`, `programs/`,
`nova8_top`) and its `asic/` flow are untouched.

The FIFO peripheral RTL in `soc/rtl/axi4lite_peripheral/` is copied from
AXI4-Lite-Async-FIFO at commit `f19e25f` (only Verilator lint comments added in
`cdc_sync.v`, no logic changes).

## Architecture

```
  aclk domain (40 MHz)                                |  pclk domain (28.6 MHz)
                                                      |
  +-----------+  MMIO   +---------+   +-----------+   |   +----------------------+
  | NOVA-8    | 0xC0-FF | AXI4-   |   | 1-to-2    |---+-->| Slave 0: Async-FIFO  |--> tx_*
  | soc core  |-------->| Lite    |-->| AXI4-Lite |   |   | (TX & RX 16x32 CDC)  |<-- rx_*
  | (IRQ/RETI)|  wait   | bridge  |   | decoder   |   |   +----------------------+
  +-----------+         +---------+   | (+IRQ_PEND|   |             | fifo_irq
        ^                             |  +DECERR) |---+-->+---------+------------+
        | irq = fifo_irq | timer_irq  +-----------+       | Slave 1: Timer       |
        +-------------------------------------------------| (CTRL/LOAD/CNT/STAT) |
                                                          +----------------------+
```

- `nova8_soc_core.v` & `nova8_soc_control.v`: reuses the standalone datapath
  modules (`pc`, `instr_rom`, `ir`, `reg_file`, `alu`, `data_ram`, `clock_gate`)
  with MMIO wait states (`0xC0..0xFF`) and a maskable interrupt (`irq`).
- `nova8_axi4lite_bridge.v`: turns 8-bit MMIO LD/ST requests into 32-bit
  AXI4-Lite transfers. `TX_DATA` (`0xD4`, AXI `0x14`) always drives `WSTRB = 4'b1111`
  (`{24'h0, cpu_wdata}`) as required by `f19e25f`; other registers use single
  byte-lane strobes.
- `axi4lite_decoder.v`: registered 1-to-2 AXI4-Lite interconnect routing Slave 0
  (FIFO) and Slave 1 (Timer), serving `SOC_IRQ_PEND` at `0x2C`, and returning
  `DECERR` (`2'b11`) on unmapped addresses.
- `axi4lite_timer.v`: 32-bit AXI4-Lite countdown timer (`aclk` domain) with
  enable, auto-reload, IRQ enable, optional 8-bit prescaler, and W1C expired status.

## Interrupt extension (SoC core only)

All 16 4-bit opcodes were already used in NOVA-8, so interrupt control is encoded
as sub-opcodes under `NOP` (`opcode = 4'h0`), keeping `0x0000 = NOP` unchanged:

| Mnemonic | Encoding | Behavior |
|----------|----------|----------|
| `NOP` | `0x0000` | No operation (unchanged) |
| `EI` | `0x0001` | Set `ie = 1` (enable interrupts) |
| `DI` | `0x0002` | Clear `ie = 0` (mask interrupts) |
| `RETI` | `0x0003` | Restore `pc <= epc`, `flags <= eflags`, set `ie = 1` |

When `irq && ie` is high at `S_FETCH` (instruction boundary), the core does not
fetch the next instruction; instead it saves `pc_out -> epc` and `flags -> eflags`,
clears `ie` (preventing nested glitches), and jumps to fixed vector `0x80`. The
assembler (`assembler.py`) also supports `.ORG <addr>` for placing the ISR at `0x80`.

## Full memory map

| CPU Address | AXI Offset | Target | Register / Notes |
|-------------|------------|--------|------------------|
| `0x00..0xBF` | — | Local Data RAM | Single-cycle 256×8 RAM (`0xB0..0xB2` used by ISR to save R0–R2) |
| `0xC0` | `0x00` | Slave 0 (FIFO) | `CTRL` (`[0]=ENABLE`, `[1]=SOFT_RST/BUSY`) |
| `0xC4` | `0x04` | Slave 0 (FIFO) | `STATUS` (`[3]=rx_empty`, `[5:4]` sticky W1C) |
| `0xC8` | `0x08` | Slave 0 (FIFO) | `FIFO_LEVEL` |
| `0xCC` | `0x0C` | Slave 0 (FIFO) | `INT_EN` (`[0]=rx_not_empty_en`) |
| `0xD0` | `0x10` | Slave 0 (FIFO) | `INT_STATUS` |
| `0xD4` | `0x14` | Slave 0 (FIFO) | `TX_DATA` (bridge forces `WSTRB = 4'b1111`) |
| `0xD8` | `0x18` | Slave 0 (FIFO) | `RX_DATA` |
| `0xDC..0xDF` | `0x1C` | Slave 0 (FIFO) | `SCRATCH` (byte-accessible via `WSTRB`) |
| `0xE0..0xE3` | `0x20` | Slave 0 (FIFO) | `VERSION` (`32'h0001_0000`) |
| `0xE4..0xEB` | `0x24..0x2B` | Unmapped | Returns `DECERR` (`2'b11`) |
| `0xEC` | `0x2C` | Decoder | `SOC_IRQ_PEND` (RO: `[0]=fifo_irq`, `[1]=timer_irq`; writes -> `SLVERR`) |
| `0xF0..0xF3` | `0x30` | Slave 1 (Timer) | `TMR_CTRL` (`[0]=EN`, `[1]=AUTO_RELOAD`, `[2]=IRQ_EN`, `[15:8]=PRESCALER`) |
| `0xF4..0xF7` | `0x34` | Slave 1 (Timer) | `TMR_LOAD` (32-bit reload value) |
| `0xF8..0xFB` | `0x38` | Slave 1 (Timer) | `TMR_COUNT` (RO current down-counter) |
| `0xFC..0xFF` | `0x3C` | Slave 1 (Timer) | `TMR_STATUS` (`[0]=EXPIRED` W1C) |

## Firmware & simulation results

`soc/programs/soc_echo.asm` reads `VERSION`, tests byte-lane `WSTRB` on `SCRATCH`,
reads unmapped `0xE4` (verifying `DECERR`), configures the periodic timer (`LOAD=0x50`,
auto-reload + IRQ) and FIFO with CPU interrupts masked (`IE=0`), pushes 8 TX bytes
while masked, then executes `EI` and sleeps in an idle loop while the ISR at `0x80`
dispatches both timer ticks (`RAM[0x22]`) and RX FIFO drains (`RAM[0x10..0x17]`) via
`SOC_IRQ_PEND` (`0xEC`). Afterwards it masks interrupts (`DI`), stops the timer, runs
the 4-phase CDC soft reset, echoes a post-reset byte (`0x99 -> 0x3C`) via interrupt,
and halts.

Run everything from the repo root:

```sh
./soc/run_soc.sh
```

| Clock ratio | aclk | pclk | Checks | IRQs / Timer ticks | SVA failures (M / S0 / S1) |
|-------------|------|------|--------|--------------------|----------------------------|
| fast_to_slow | 10.0 ns | 27.0 ns | 36/36 | 5 / 4 | 0 / 0 / 0 |
| slow_to_fast | 27.0 ns | 10.0 ns | 36/36 | 5 / 4 | 0 / 0 / 0 |
| same_clk | 10.0 ns | 10.0 ns | 36/36 | 5 / 4 | 0 / 0 / 0 |
| extreme_8to1 | 5.0 ns | 40.0 ns | 36/36 | 5 / 4 | 0 / 0 / 0 |

- **3-port SVA**: `axi4lite_sva_checker` is bound on the master bus (`ALLOW_DECERR=1`),
  Slave 0 (FIFO + FIFO invariants), and Slave 1 (Timer): **0 failures** on all 4 ratios.
- **Icarus Verilog**: **19/19** checks passed.
- **Verilator `-Wall` lint**: **0 warnings**.
- **Yosys synthesis (`nova8_axi_soc_top`)**: **11,869 cells**, **3,800 flip-flops**, **0 latches**.
- **Standalone CPU (`make test`)**: **278/278** unchanged.

![Mini-SoC verification terminal run](images/soc_terminal.png)

![Interrupt vector 0x80 and RETI waveform](images/soc_irq_waveform.png)

![Dual-clock AXI4-Lite and Async-FIFO waveform](images/soc_waveform.png)

## SKY130 RTL-to-GDSII signoff (`soc/asic/`)

The complete dual-clock `nova8_axi_soc_top` (with full 16×32 TX & RX async FIFOs,
256×8 FF-based Data RAM, interrupt core, 1-to-2 decoder, and timer) was hardened on
SKY130 (`sky130_fd_sc_hd`) using LibreLane 3.1.1 (`SYNTH_HIERARCHY_MODE=deferred_flatten`
so Yosys keeps the full Data RAM). `soc/asic/soc.sdc` defines both clocks (`aclk` at
25 ns / 40 MHz, `pclk` at 35 ns / 28.57 MHz) with `set_clock_groups -asynchronous`
because all crossings are protected by Gray-coded FIFO pointers, 2-FF synchronizers,
and the 4-phase soft-reset handshake.

| Metric | Result |
|--------|-------:|
| Clocks | `aclk` 25.0 ns (40 MHz), `pclk` 35.0 ns (28.57 MHz) |
| Die area | 447,378 µm² (663.53 × 674.25 µm) |
| Core area / utilization | 424,034 µm² / 45.17% |
| Standard cells (PnR) / total instances | 17,024 / 43,996 |
| Routed wirelength | 578,314 µm |
| Setup WNS / TNS (all 9 corners) | 0.000 ns / 0.000 ns (0 violations) |
| Hold WNS / TNS (all 9 corners) | 0.000 ns / 0.000 ns (0 violations) |
| Total power (`nom_tt_025C_1v80`) | 6.06 mW |
| Detailed routing DRC / Magic DRC / KLayout DRC | 0 / 0 / 0 |
| Netgen LVS | 0 errors (circuits match) |
| Antenna violations (nets / pins) | 0 / 0 |
| Remaining electrical DRVs (`nom_tt` / worst `max_ss`) | Slew: 0 / 1,086 · Cap: 41 / 48 · Fanout: 33 / 33 |

Note: the remaining max slew, max cap, and max fanout flags occur mainly on high-fanout
reset/RAM-select nets (setup and hold still close with WNS = 0 across all 9 corners).
The 24 MB GDSII file (`soc/asic/gds/nova8_axi_soc_top.gds`) is kept local and gitignored.

![Dual-clock mini-SoC SKY130 full-chip layout](asic/images/nova8_soc_layout.png)

![Dual-clock mini-SoC SKY130 zoomed layout](asic/images/nova8_soc_layout_zoom.png)
