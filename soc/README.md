# NOVA-8 + AXI4-Lite-Async-FIFO dual-clock mini-SoC

This folder connects NOVA-8 to my
[AXI4-Lite-Async-FIFO](https://github.com/Srishanth6/AXI4-Lite-Async-FIFO) peripheral,
so the CPU can talk to a peripheral that runs on a second, unrelated clock.
The standalone CPU (`rtl/`, `nova8_top`) is not changed by any of this.

The peripheral RTL in `soc/rtl/axi4lite_peripheral/` is copied unchanged from
AXI4-Lite-Async-FIFO at commit `f19e25f`, except for three Verilator lint comment
lines around the reset synchronizer in `cdc_sync.v` (no logic change).

## How it is connected

```
  aclk domain                                   |  pclk domain
                                                |
  +-----------+   MMIO    +----------------+    |    +------------------------+
  | NOVA-8    |  0xC0-FF  | nova8_axi4lite |    |    | AXI4-Lite-Async-FIFO   |
  | soc core  |---------->| _bridge        |====|===>| TX FIFO (aclk -> pclk) |--> tx_*
  | + RAM     |  wait     | 8-bit to 32-bit| AXI|    | RX FIFO (pclk -> aclk) |<-- rx_*
  +-----------+           | AXI4-Lite      |    |    +------------------------+
                          | master         |    |
                          +----------------+    |
```

- `nova8_soc_core.v` is the NOVA-8 datapath built from the same `pc`, `instr_rom`,
  `ir`, `reg_file`, `alu`, `data_ram` and `clock_gate` modules. Addresses
  `0x00..0xBF` go to the local data RAM, `0xC0..0xFF` go to the MMIO bus.
- `nova8_soc_control.v` is the control unit with one change: the MEMORY state
  waits while `mem_wait` is high, so an LD/ST to MMIO can take several cycles.
- `nova8_axi4lite_bridge.v` turns one 8-bit MMIO request into one 32-bit
  AXI4-Lite transaction. The register is `mmio_addr[5:2]` and the byte lane is
  `mmio_addr[1:0]`, which picks the WSTRB bit and the read byte.
- `TX_DATA` (AXI offset `0x14`) is a word-wide FIFO port, and since `f19e25f`
  the peripheral rejects a write with `WSTRB != 4'b1111` using `SLVERR`. So for
  a `TX_DATA` store the bridge always sends the CPU byte zero-extended in the
  low byte (`{24'h0, cpu_wdata}`) with `WSTRB = 4'b1111`. Other registers keep
  the single byte-lane strobe, which the firmware uses on `SCRATCH`.
- `nova8_axi_soc_top.v` wires the core, the bridge and the peripheral together.

## Firmware

`soc/programs/soc_echo.asm`:

1. Reads `VERSION` byte 0 and byte 2.
2. Writes and reads back `SCRATCH` byte 0 and byte 1 (byte lane 1, `WSTRB = 4'b0010`).
3. Enables the peripheral and the RX-not-empty interrupt.
4. Pushes 8 bytes (`0x11..0x88`) into the TX FIFO.
5. Polls `STATUS.rx_empty` and reads back the 8 bytes after the `pclk` side XORs them with `0xA5`.
6. Writes `CTRL = 0x03` to start the 4-phase soft reset and waits until `CTRL[1]` clears.
7. Sends `0x99` again after the reset, stores `0xAA` as a done marker and halts.

## Running

From the repo root:

```
./soc/run_soc.sh
```

It assembles the firmware, runs Verilator `-Wall` lint, runs the Verilator
simulation with the AXI4-Lite SVA checker on the internal bus at four clock
ratios, runs the Icarus Verilog simulation (writes `soc/sim/soc_wave.vcd`), and
runs Yosys synthesis of `nova8_axi_soc_top`.

## Results

All numbers are from `./soc/run_soc.sh` on this machine.

| Clock ratio | aclk | pclk | Checks | SVA failures |
|-------------|------|------|--------|--------------|
| fast_to_slow | 10.0 ns | 27.0 ns | 22/22 | 0 |
| slow_to_fast | 27.0 ns | 10.0 ns | 22/22 | 0 |
| same_clk | 10.0 ns | 10.0 ns | 22/22 | 0 |
| extreme_8to1 | 5.0 ns | 40.0 ns | 22/22 | 0 |

- Icarus Verilog: 17/17 checks passed.
- The SVA checker has 21 assertions; 0 failures on every ratio.
- Verilator `-Wall` lint: 0 warnings.
- Yosys: 9853 cells, 3467 flip-flops, 0 latches. Most of the flip-flops are the
  256x8 data RAM and the FIFO memories, which Yosys maps to registers.
- In the Icarus waveform all 9 `TX_DATA` writes use `WSTRB = 4'b1111`, and all
  14 write responses are `OKAY`.
- The standalone NOVA-8 tests (`make test`) still pass: 278/278 checks.

![Terminal output of ./soc/run_soc.sh](images/soc_terminal.png)

GTKWave capture of `soc/sim/soc_wave.vcd`: NOVA-8 stores `0x11..0x88` to
`TX_DATA` (`axi_awaddr = 0x14`) with `axi_wstrb = F`, each word crosses to
`pclk` and comes out on `tx_data`, and the XOR'ed bytes come back on `rx_data`.

![GTKWave: NOVA-8 TX_DATA writes crossing to pclk and returning on rx_data](images/soc_waveform.png)
