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

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 350, "nodeSpacing": 30, "rankSpacing": 35}} }%%
flowchart TB
  subgraph aclk_domain["aclk domain - 40 MHz"]
    core["NOVA-8 SoC core - nova8_soc_core<br/>Local Data RAM 256x8 at 0x00 to 0xBF<br/>Stalls on MMIO until mmio_ready<br/>EI / DI / RETI, interrupt vector 0x80"]
    bridge["MMIO to AXI4-Lite bridge<br/>nova8_axi4lite_bridge - 8 to 32 bits"]
    dec["1-to-2 decoder - axi4lite_decoder<br/>SOC_IRQ_PEND at 0xEC<br/>DECERR at 0xE4 to 0xEB"]
    fifo_a["Slave 0 - AXI4-Lite-Async-FIFO<br/>axi4lite_slave and control registers"]
    timer["Slave 1 - Timer<br/>axi4lite_timer"]
    irq_or["OR"]
    core <-->|"mmio_* - 0xC0 to 0xFF"| bridge
    bridge <-->|"AXI4-Lite - axi_*"| dec
    dec <-->|"0xC0 to 0xE3 - s0_*"| fifo_a
    dec <-->|"0xF0 to 0xFF - s1_*"| timer
    fifo_a -.->|"fifo_irq"| irq_or
    timer -.->|"timer_irq"| irq_or
  end
  subgraph cdc["Slave 0 - axi4lite_async_fifo_top"]
    txfifo["u_tx_fifo - 16x32 async FIFO<br/>aclk to pclk - Gray pointers, 2-FF sync"]
    rxfifo["u_rx_fifo - 16x32 async FIFO<br/>pclk to aclk - Gray pointers, 2-FF sync"]
  end
  subgraph pclk_domain["pclk domain - 28.57 MHz"]
    ext["External peripheral side<br/>echo model in testbench"]
  end
  fifo_a --> txfifo
  txfifo -->|"tx_valid, tx_data, tx_ready"| ext
  ext -->|"rx_valid, rx_data, rx_ready"| rxfifo
  rxfifo --> fifo_a
  irq_or -.->|"irq"| core
```

Addresses in the diagram are CPU addresses; see the memory map below for the
corresponding AXI offsets. Solid lines are data paths and dashed lines are
interrupts. The TX and RX FIFO blocks belong to Slave 0 and cross between the
two clock domains.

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
- **Yosys synthesis (`nova8_axi_soc_top`)**: **11,878 cells**, **3,801 flip-flops**, **0 latches** (after the `TX_OVERFLOW` reset fix; it was 11,875 cells and 3,801 flip-flops after the earlier FIFO fixes, and 11,869 cells and 3,800 flip-flops before those).
- **Directed FIFO tests** (`soc/tb/tb_soft_reset_gap.sv`, `soc/tb/tb_domain_reset.sv`, `soc/tb/tb_enable_tx_valid.sv`, run by `soc/run_soc.sh`): 21, 15 and 65 checks passed, 0 failed. Each one fails on the FIFO RTL from before the fixes.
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
| Remaining electrical DRVs (`nom_tt_025C_1v80`) | Slew: 0 · Cap: 41 · Fanout: 33 |
| Remaining electrical DRVs (`max_ss_100C_1v60`) | Slew: 1,086 · Cap: 46 · Fanout: 33 |
| Remaining electrical DRVs (worst across all corners) | Slew: 1,086 · Cap: 48 · Fanout: 33 |

Note: the remaining max slew, max cap, and max fanout flags occur mainly on high-fanout
reset/RAM-select nets (setup and hold still close with WNS = 0 across all 9 corners).
The 24 MB GDSII file (`soc/asic/gds/nova8_axi_soc_top.gds`) is kept local and gitignored.

![Dual-clock mini-SoC SKY130 full-chip layout](asic/images/nova8_soc_layout.png)

![Dual-clock mini-SoC SKY130 zoomed layout](asic/images/nova8_soc_layout_zoom.png)

## FIFO fixes in the peripheral copy

The AXI4-Lite FIFO copy in `soc/rtl/axi4lite_peripheral/` now has the same three fixes as the
[AXI4-Lite-Async-FIFO](https://github.com/Srishanth6/AXI4-Lite-Async-FIFO) repo:

- A `TX_DATA` write right after a soft reset, while the `aclk` FIFO side is still held in reset by the reset synchronizer, now returns `SLVERR` instead of being lost. That rejected write does not set `TX_OVERFLOW`, because the FIFO is not full. A real overflow still sets `TX_OVERFLOW`.
- A reset on `aresetn` or `presetn` alone now resets both sides of both FIFOs, so old words cannot come back. A reset in either domain therefore clears both FIFOs, so any queued data is lost even if only one side was reset. That is intentional: the old behaviour could replay words that had already been read, or offer uninitialized words, which is worse than losing data that the reset side can no longer trust.
- A word already offered on `tx_valid` stays offered until `tx_ready` accepts it, even if `ENABLE` is cleared.

The SKY130 RTL-to-GDSII results in this README and in `soc/asic/` were produced from the commit before these fixes (`387618d`). The flow has not been rerun on the fixed RTL.

## Limitations and future work

- **Electrical rule violations:** Some max slew, max capacitance, and max fanout
  violations remain after the SKY130 flow. At `max_ss_100C_1v60` there are 1,086
  max slew, 46 max capacitance, and 33 max fanout violations. At
  `nom_tt_025C_1v80` the counts are 0, 41, and 33. The highest capacitance count
  across all corners is 48, at `max_ff_n40C_1v95`. Most of the slow-corner slew
  violations are in the Data RAM and FIFO logic (822 of 1,086). Setup and hold
  have 0 violations in all 9 corners. See [metrics.json](asic/reports/metrics.json).
- **Memory implementation:** The 256×8 Data RAM and both 16×32 FIFOs are built
  from flip-flops; the layout uses no SRAM macros. The Data RAM and FIFOs store a
  total of 3,072 bits, and sequential elements account for 67.78% of the
  synthesized chip area. The die is 447,378 µm², and power is 6.06 mW at `nom_tt_025C_1v80`.
- **Clock-domain crossing checks:** [`soc.sdc`](asic/soc.sdc) declares `aclk` and
  `pclk` as asynchronous with `set_clock_groups -asynchronous`, so timing
  analysis does not check the paths between them. CDC safety depends on the
  Gray-coded FIFO pointers, 2-FF synchronizers, and the 4-phase soft-reset
  handshake, which were checked in simulation rather than with a formal CDC tool.
  The [AXI4-Lite-Async-FIFO XDC constraints](https://github.com/Srishanth6/AXI4-Lite-Async-FIFO/blob/main/constraints/gray_pointer_cdc.xdc)
  have not been run in Vivado.
- **Interrupts:** Both interrupt sources share one line and one handler at
  `0x80`. There is only one saved PC and flags register, so the hardware does not
  support nested interrupts, and there is no hardware priority between the FIFO
  and the timer. The firmware reads `SOC_IRQ_PEND` to see which one fired.
- **8-bit data access:** NOVA-8 is an 8-bit CPU, so the bridge transfers one byte
  per CPU load or store. A write to `TX_DATA` zero-extends that byte to a 32-bit
  word.
- **No FPGA test yet:** The SoC has not been tested on FPGA hardware. The results
  here come from RTL simulation with Verilator and SVA, simulation with Icarus
  Verilog, Yosys synthesis, and the SKY130 static timing and physical checks.

### Future work

- Replace the flip-flop memories with SKY130 SRAM macros, for example generated
  with OpenRAM.
- Clear the remaining electrical violations by adding buffers and resizing cells,
  especially around the Data RAM.
- Bring the SoC up on an FPGA and check the FIFO timing constraints in Vivado.
- Add formal property checks for the bridge and decoder using SymbiYosys.
- Add nested interrupts and hardware interrupt priority.
