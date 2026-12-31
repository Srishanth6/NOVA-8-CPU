# NOVA-8

NOVA-8 is a small 8-bit CPU I wrote in Verilog-2001 as a student project. It is a
multi-cycle Harvard design: 16-bit instructions come from a read-only instruction
ROM, data lives in a separate 256-byte RAM, and a 6-state FSM steps each
instruction through fetch, decode, execute, memory and writeback. It only runs in
simulation (Icarus Verilog + GTKWave), and synthesis is checked with Yosys using its
generic gate library. A small Python assembler turns `.asm` files into hex files
for the ROM.

This is NOVA-8 Eco, the low-power version of v1: same ISA, same programs, same
cycle counts, plus a memory address register, clock gating, a clocked RAM read
and ALU operand isolation. See [NOVA-8 Eco](#nova-8-eco) below and
[docs/ECO_RESULTS.md](docs/ECO_RESULTS.md).

## Architecture (v1)

- 8-bit datapath, multi-cycle, Harvard (separate instruction ROM and data RAM)
- 4 general-purpose registers R0-R3
- 8-bit PC, 16-bit IR
- Instruction ROM: 256 x 16, loaded with `$readmemh` (default `programs/program.hex`)
- Data RAM: 256 x 8, synchronous write, combinational read
- Flags: Z, C, N, V (changed only by ALU instructions)
- FSM states: FETCH, DECODE, EXECUTE, MEMORY, WRITEBACK, HALT

Instruction format: `[15:12] opcode | [11:10] rd | [9:8] rs | [7:0] imm8/addr`

![NOVA-8 datapath and control block diagram](docs/nova8_architecture.png)

![NOVA-8 control unit FSM](docs/nova8_fsm.png)

More detail is in the docs folder:
- [docs/architecture.md](docs/architecture.md): block diagram, FSM, control signals per
  state, cycles per instruction, known limits
- [docs/isa.md](docs/isa.md): full ISA table with encodings, branch conditions, flag
  rules, assembler syntax

Quick opcode list:

| Op | Instr | Op | Instr | Op | Instr | Op | Instr |
|----|-------|----|-------|----|-------|----|-------|
| 0 | `NOP` | 4 | `SUB rd, rs` | 8 | `NOT rd` | C | `ST rd, addr` |
| 1 | `MOV rd, rs` | 5 | `AND rd, rs` | 9 | `SHL rd` | D | `JMP addr` |
| 2 | `LDI rd, imm` | 6 | `OR rd, rs` | A | `SHR rd` | E | `BRZ/BRC/BRN/BRNZ addr` |
| 3 | `ADD rd, rs` | 7 | `XOR rd, rs` | B | `LD rd, addr` | F | `HLT` |

## Folder layout

| Path            | Contents |
|-----------------|----------|
| `rtl/`          | synthesizable Verilog, one module per file (`alu`, `reg_file`, `pc`, `ir`, `instr_rom`, `data_ram`, `control_unit`, `clock_gate`, `nova8_top`) |
| `tb/`           | self-checking testbenches `tb_<module>.v`, plus `tb_cpu_programs.v`, `tb_gls.v` (gate-level) and `rom_test.hex` |
| `programs/`     | test programs (`.asm`) and assembled `.hex` files; `program.hex` is what the ROM loads by default |
| `sim/`          | compiled sims (`.vvp`), VCD dumps, logs (`tb_<name>.log`) and gate netlists, not in git |
| `synth/`        | Yosys scripts `synth.ys` and `gls.ys`, raw reports and `report.md` |
| `docs/`         | architecture and ISA documentation, Eco results, `screenshots/` |
| `eco/`          | Eco measurement scripts (toggle counting, activity testbench, results per step) |
| `soc/`          | NOVA-8 connected to the AXI4-Lite-Async-FIFO peripheral (dual-clock mini-SoC) |
| `results/`      | my own saved simulation logs, synthesis outputs and GTKWave screenshots |
| `assembler.py`  | the NOVA-8 assembler |
| `run.ps1`       | build script for Windows PowerShell |
| `Makefile`      | same targets for make |

## Tools

- Icarus Verilog (`iverilog`, `vvp`), used with `-g2012`
- GTKWave
- Yosys
- Python 3

On Windows:
- The Icarus Verilog installer from bleyer.org also installs GTKWave.
- Yosys comes with the OSS CAD Suite.
- Or install Yosys through pip: `pip install yowasp-yosys`, then tell the scripts to
  use it with `$env:YOSYS = "yowasp-yosys"` (run.ps1 reads `$env:YOSYS`, the Makefile
  takes `make report YOSYS=yowasp-yosys`). yowasp-yosys can only access files under
  the current directory, so run it from the project root.

The Makefile uses shell `for` loops, `cp` and `rm`, so on Windows it needs a make with
a Unix-style shell. Otherwise just use `run.ps1`.

## Running

Run everything from the project root. Each target works with either script:

    powershell -ExecutionPolicy Bypass -File run.ps1 <target> [module]
    make <target> M=<module>

| Target | What it does |
|--------|--------------|
| `sim <module>` | compile `tb/tb_<module>.v` and run it, log in `sim/tb_<module>.log` |
| `test` | run every testbench (except `tb_gls`), then print a PASS/FAIL summary |
| `gls [prog]` | gate-level simulation: synthesize a netlist per program and run `tb_gls.v` on it (all programs, or one: `run.ps1 gls fib` / `make gls P=fib`) |
| `wave <module>` | open `sim/tb_<module>.vcd` in GTKWave |
| `asm` | assemble every `programs/*.asm`, then copy `smoke.hex` to `program.hex`; stops at the first file with errors |
| `synth <module>` | quick Yosys synthesis + `stat` for one RTL module (testbench names are rejected) |
| `report` | full synthesis with `synth/synth.ys` |
| `clean` | delete compiled sims, VCDs, logs and gate netlists in `sim/` |

Unit tests (module names: `alu`, `reg_file`, `pc`, `ir`, `instr_rom`, `data_ram`,
`control_unit`):

    powershell -ExecutionPolicy Bypass -File run.ps1 sim alu
    make sim M=alu

Whole-CPU tests:

    # all seven test programs at the same time, plus countdown again with a
    # reset in the middle of the program (eight CPU instances)
    powershell -ExecutionPolicy Bypass -File run.ps1 sim cpu_programs
    make sim M=cpu_programs

    # step-7 smoke test (programs/smoke.hex only, prints every register/RAM write)
    powershell -ExecutionPolicy Bypass -File run.ps1 sim nova8_top
    make sim M=nova8_top

Everything else:

    powershell -ExecutionPolicy Bypass -File run.ps1 test
    powershell -ExecutionPolicy Bypass -File run.ps1 gls
    powershell -ExecutionPolicy Bypass -File run.ps1 wave alu
    powershell -ExecutionPolicy Bypass -File run.ps1 asm
    powershell -ExecutionPolicy Bypass -File run.ps1 synth control_unit
    powershell -ExecutionPolicy Bypass -File run.ps1 report
    powershell -ExecutionPolicy Bypass -File run.ps1 clean

    make test
    make gls
    make wave M=alu
    make asm
    make synth M=control_unit
    make report
    make clean

Every testbench prints one `PASS` or `FAIL` line per check, then a line like
`SUMMARY tb_alu: 30 passed, 0 failed` and `RESULT: ALL TESTS PASSED` (or
`RESULT: SOME TESTS FAILED`). It also writes `sim/tb_<name>.vcd` for GTKWave, and
the scripts save the whole output to `sim/tb_<name>.log` (`sim/tb_gls_<prog>.log`
for the gate-level runs).

A testbench counts as failed if `iverilog` or `vvp` fail, or if the output has no
`RESULT: ALL TESTS PASSED` line. `test` and `gls` run everything, then print a
summary with PASS/FAIL per testbench (or per program). `sim`, `test`, `gls` and
`asm` exit with a non-zero code if anything failed.

Gate-level simulation (`gls`): for each program, the script copies it to
`sim/gls_prog.hex`, runs `synth/gls.ys` (`synth -flatten`, module renamed to
`nova8_gate`) and writes the netlist with `write_verilog -noattr` to
`sim/nova8_gate_<prog>.v`. `tb/tb_gls.v` then runs the RTL and the netlist on
the same clock and compares `halted`, `pc_out`, `ram_we`, and `ram_addr` /
`ram_wdata` on every write, every cycle, until both halt. Each program takes a
while because of the synthesis.

`report` writes three files to `synth/`: `nova8_check.txt` (design checks),
`nova8_stat.txt` (cells per module) and `nova8_flat_stat.txt` (cells after
flattening).

## Writing a program

Example (`programs/foo.asm`):

    ; add 1 to R0 five times, store the result
            LDI  R0, 0          ; sum
            LDI  R1, 1          ; constant 1
            LDI  R2, 5          ; counter
    loop:   ADD  R0, R1
            SUB  R2, R1
            BRNZ loop
            ST   R0, 0x10       ; RAM[10] = 5
            HLT

Assemble it:

    python assembler.py programs/foo.asm              # -> programs/foo.hex
    python assembler.py programs/foo.asm -o out.hex   # other output name

The output always has 256 words (the program, then `0000` = NOP padding). To run it,
either copy it over `programs/program.hex` (the default ROM file of `nova8_top`), or
pass the file as a parameter like `tb_cpu_programs.v` does:

    nova8_top #(.PROG_FILE("programs/foo.hex")) cpu (...);

Warning: hex files for the ROM must have all 256 words. Don't add a zero-fill loop
before `$readmemh` in `instr_rom.v`. Icarus handles it fine, but Yosys applies the
loop after the file and synthesizes an empty ROM. See `synth/report.md`.

## Test programs

All in `programs/`, checked by `tb/tb_cpu_programs.v` (final registers, RAM, flags,
PC at HLT, the exact list of RAM writes in order, and the exact cycle count). It
also runs countdown a second time with a reset in the middle of its 5th loop
pass; that CPU must end exactly like the normal countdown (130 cycles, counted
from the second reset).

| Program | What it checks | Cycles |
|---------|----------------|-------:|
| `smoke` | quick whole-CPU test: LDI, ADD, ST, LD, SUB, MOV, a BRNZ loop, JMP over an instruction | 71 |
| `arith` | every ALU op once, results at RAM 0x20-0x27, plus LD of two results and ADD into 0x28 | 113 |
| `countdown` | loop from 10 to 0 with SUB/BRNZ, counts passes in R2 | 130 |
| `memcopy` | fills 8 bytes at 0x60-0x67 and copies them to 0x70-0x77; unrolled because v1 only has absolute addresses | 114 |
| `fib` | Fibonacci loop, ends with F12 = 144 and F13 = 233 (largest that fits in 8 bits) | 344 |
| `branch` | 11 flag/branch tests (taken and not taken for each condition, AND keeps C, LDI keeps flags, V flag); results at RAM 0x50-0x5A, all must be 01 | 140 |
| `misc` | what the others don't cover: NOP, a backwards JMP, NOT/SHL flags, an LD/ST round trip, V kept through AND/OR/XOR/NOT; results at RAM 0x80-0x89 and 0x90-0x91 | 168 |

## Simulation and verification results (v1)

These are the v1 numbers. The Eco numbers are in the [NOVA-8 Eco](#nova-8-eco)
section.

All unit testbenches, whole-CPU program tests and gate-level lockstep simulations
passed with Icarus Verilog 12.0 (`iverilog -g2012` / `vvp`) and Yosys. Full logs
and synthesis outputs are in [`results/`](results/).

### Testbenches (252 checks passed, 0 failed)

| Testbench | Checks passed | Failed | Scope |
|-----------|--------------:|-------:|-------|
| `tb_alu` | 30 | 0 | arithmetic, logic, shifts, edge flags (`ZCNV`) |
| `tb_reg_file` | 18 | 0 | reset, dual-port read, write enable, priority |
| `tb_pc` | 15 | 0 | reset, increment, wrap, jump load priority |
| `tb_ir` | 6 | 0 | reset, instruction load, hold, field slicing |
| `tb_instr_rom` | 8 | 0 | `$readmemh` loading and NOP padding |
| `tb_data_ram` | 12 | 0 | all 256 addresses, sync write, comb read |
| `tb_control_unit` | 36 | 0 | state transitions and strobes per cycle |
| `tb_nova8_top` | 8 | 0 | smoke test with write trace |
| `tb_cpu_programs` | 119 | 0 | all 7 programs + mid-run reset test |
| **Total** | **252** | **0** | |

### Test programs and gate-level simulation (`tb_cpu_programs`, `tb_gls`)

`tb_gls` runs the RTL `nova8_top` and the flattened Yosys gate-level netlist
side by side on the same clock until both halt, checking `halted`, `pc_out`,
`ram_we`, `ram_addr` and `ram_wdata` every cycle.

| Program | Cycles to HLT | RTL checks | Gate-level mismatches |
|---------|--------------:|-----------:|----------------------:|
| `smoke` | 71 | pass | 0 |
| `arith` | 113 | pass | 0 |
| `countdown` | 130 | pass | 0 |
| `memcopy` | 114 | pass | 0 |
| `fib` | 344 | pass | 0 |
| `branch` | 140 | pass | 0 |
| `misc` | 168 | pass | 0 |
| `countdown` (mid-run reset) | 130 | pass | - |

Full-CPU waveform (`smoke.hex`):

![NOVA-8 full CPU simulation waveform](results/wave_nova8_top.png)

## Synthesis results (v1)

From [`synth/report.md`](synth/report.md) (Yosys 0.71, generic gates,
`programs/program.hex` = smoke test in the ROM):

| Module | Cells | Flip-flops |
|--------|------:|-----------:|
| `data_ram` | 4417 | 2048 |
| `alu` | 258 | 0 |
| `reg_file` | 147 | 32 |
| `instr_rom` | 69 | 0 |
| `control_unit` | 51 | 3 |
| `nova8_top` (glue) | 36 | 20 |
| `pc` | 31 | 8 |
| `ir` | 16 | 16 |
| **Total** | **5025** | **2127** |

- The data RAM is 4417 cells, 88% of the design. Because the read is
  combinational, Yosys builds it from 2048 flip-flops plus big read muxes.
- The CPU core (everything except RAM and ROM) is 539 cells, 79 of them flip-flops.
- `check` found 0 problems (no latches, multiple drivers or undriven wires).
- After flattening the design is 2388 cells (591 flip-flops, only 512 of them
  in the RAM). The ROM contents are constants, and without module boundaries
  Yosys propagates them and removes logic it can prove is unused, including part
  of the RAM. That depends on the program, so the per-module table is the one
  to compare against later.
- Cross-checked with Yosys 0.52 (logs in `results/`): 0 problems, no latches,
  5347 hierarchical cells with the same 2127 flip-flops (3048 flattened).

The RAM is the first thing to fix in NOVA-8 Eco.

## Status

- [x] 1. Project layout and run scripts
- [x] 2. ALU
- [x] 3. Register file
- [x] 4. PC and IR
- [x] 5. Instruction ROM and data RAM
- [x] 6. Control unit
- [x] 7. Top level (smoke test)
- [x] 8. Test programs (`tb_cpu_programs.v`)
- [x] 9. Assembler
- [x] 10. Synthesis report
- [x] 11. Documentation
- [x] 12. NOVA-8 Eco (low power)

## NOVA-8 Eco

Low-power version of v1, done one step at a time (one commit each), with all
tests and the gate-level sim re-run after every step:

1. **MAR** (`mar`, `mar_load`): the RAM address only changes for LD/ST. Before,
   every new instruction changed `imm8` and the whole 256:1 RAM read mux switched.
2. **Clock gating** (`rtl/clock_gate.v`, no latch, enable sampled on the falling
   edge): the core clock stops in HALT, the RAM only gets a clock for LD/ST.
   To leave HALT, hold `rst` for 2 clocks.
3. **Clocked RAM read** with a read enable. The RAM output register replaces
   `mdr`, so the RAM can map to a real RAM block. LD is still 4 cycles.
4. **ALU operand isolation**: `opa`/`opb`/`opc` are loaded only for MOV/LDI/ALU
   ops, on their own gated clock, so the ALU doesn't switch for LD/ST/JMP/BR.

Tried and dropped (it made things worse or changed nothing): another FSM state
encoding, and a RAM depth parameter.

Results, v1 -> Eco (Yosys 0.52, Icarus 12, 400-cycle window per program,
gate-level netlist):

| | v1 | Eco |
|---|---:|---:|
| testbench checks | 252 pass | 278 pass |
| gate-level mismatches (7 programs) | 0 | 0 |
| cycles to HLT | 71 ... 344 | same |
| cells / FFs (generic, hierarchy) | 5347 / 2127 | 5386 / 2158 |
| data_ram on ice40 | 4042 cells | 47 cells (1 block RAM) |
| toggles, all 7 programs | 250998 | 111629 (-55.5%) |
| RAM toggles, all 7 programs | 184864 | 52463 (-71.6%) |
| FF clock edges, all 7 programs | 5955600 | 230920 (-96.1%) |

Toggles and clock edges are a relative proxy for power, not mW: there is no
cell library or capacitance behind them. The full tables, the per-step numbers
and what each step costs are in [docs/ECO_RESULTS.md](docs/ECO_RESULTS.md).

![NOVA-8 Eco waveform, memcopy](docs/screenshots/eco_waveform_memcopy.png)

![v1 vs Eco](docs/screenshots/eco_before_after.png)

To measure again: `sh eco/measure.sh <tag>` (runs `make test`, `make gls`, the
synthesis and the activity runs, writes `eco/results/<tag>.md`), then
`python3 eco/make_figures.py --tag <tag>` for the pictures. These need Linux
(or WSL) with iverilog, yosys and python3 + matplotlib.

## SKY130 RTL-to-GDSII Implementation

NOVA-8 Eco was taken through a full RTL-to-GDSII flow on the SkyWater SKY130
130 nm PDK (`sky130A`, standard cells `sky130_fd_sc_hd`) with LibreLane 3.1.1
(Yosys, OpenROAD/OpenSTA, Magic, Netgen, KLayout). The hardened top is
`nova8_top`, the whole CPU including the instruction ROM and the 256 x 8 data
RAM. The RAM is built from flip-flops because no SRAM macro is used.

![NOVA-8 GDSII layout on SKY130, KLayout render](asic/images/nova8_top_layout.png)

| Item | Result |
|------|-------:|
| Target clock period | 20 ns (50 MHz) |
| Setup worst slack, worst corner (`max_ss_100C_1v60`) | 5.479 ns |
| Setup WNS / TNS, all 9 corners | 0 / 0 |
| Hold worst slack, worst corner (`min_ff_n40C_1v95`) | 0.119 ns |
| Hold WNS / TNS, all 9 corners | 0 / 0 |
| Max frequency, worst corner (`max_ss_100C_1v60`) | 87.41 MHz |
| Cells after synthesis (Yosys) | 4388 |
| Standard cells after PnR (LibreLane `stdcell` count) | 8252 |
| Sequential cells after PnR | 2157 |
| Inferred latches | 0 |
| Die area | 233371 um^2 (477.755 x 488.475 um) |
| Core area | 216951 um^2 |
| Core utilisation | 47.9 % |
| Routed wirelength | 336359 um |
| Total power (`nom_tt_025C_1v80`) | 0.712 mW |
| Detailed routing DRC errors | 0 |
| Magic DRC | 0 |
| KLayout DRC | 0 |
| Netgen LVS | Circuits match uniquely |
| Antenna violations (nets / pins) | 0 / 0 |

The setup and hold slack is positive in every corner (nom/min/max RC x
tt/ss/ff), so timing is closed at 20 ns.

What is not clean yet: the max slew, max capacitance and max fanout checks
still report violations, mostly in the RAM read mux and at the slow corner
(`max_ss_100C_1v60`: 696 slew, 46 cap, 1 fanout). Setup and hold are still met
in those corners, but a real signoff would fix these with more buffering.

![NOVA-8 layout, top-left corner zoom](asic/images/nova8_top_layout_zoom.png)

The configuration, the reports and how to run it again are in
[asic/](asic/README.md). The GDSII file (12.9 MB) is not committed.

## Dual-clock mini-SoC with AXI4-Lite-Async-FIFO, Timer & SKY130 GDSII

The `soc/` folder extends NOVA-8 into a dual-clock mini-SoC (`nova8_axi_soc_top`)
with maskable interrupts (`EI`/`DI`/`RETI`, vector `0x80`), an 8-bit MMIO to 32-bit
AXI4-Lite bridge, a 1-to-2 AXI4-Lite address decoder (with `SOC_IRQ_PEND` and
`DECERR`), my [AXI4-Lite-Async-FIFO](https://github.com/Srishanth6/AXI4-Lite-Async-FIFO)
peripheral (`aclk` <-> `pclk`), and an AXI4-Lite countdown timer. It passes 36/36
checks across 4 clock ratios with 3-port live SVA (0 failures), 19/19 Icarus checks,
0 Verilator lint warnings, 0 Yosys latches (11,878 cells, 3,801 FFs), and closes
SKY130 RTL-to-GDSII signoff at 40 MHz (`aclk`) / 28.57 MHz (`pclk`) with WNS=0
across all 9 corners, 0 Magic/KLayout DRC, 0 antenna, and clean Netgen LVS
(663.5 × 674.2 µm die). The standalone CPU is unchanged (278/278 tests). Full
memory map, waveforms, and ASIC signoff reports are in [soc/README.md](soc/README.md).

```mermaid
%%{init: {"flowchart": {"wrappingWidth": 350, "nodeSpacing": 30, "rankSpacing": 35}} }%%
flowchart TB
  subgraph aclk_domain["aclk domain - 40 MHz"]
    cpu["NOVA-8 SoC core<br/>Local 256x8 Data RAM at 0x00 to 0xBF<br/>MMIO stall"]
    bridge["MMIO to AXI4-Lite bridge"]
    dec["1-to-2 decoder<br/>SOC_IRQ_PEND at 0xEC<br/>DECERR at 0xE4 to 0xEB"]
    fifo["Slave 0<br/>AXI4-Lite-Async-FIFO"]
    timer["Slave 1 - Timer"]
    irq_or["OR"]
    cpu <-->|"MMIO - 0xC0 to 0xFF"| bridge
    bridge <-->|"AXI4-Lite"| dec
    dec <-->|"0xC0 to 0xE3"| fifo
    dec <-->|"0xF0 to 0xFF"| timer
    fifo -.->|"fifo_irq"| irq_or
    timer -.->|"timer_irq"| irq_or
    irq_or -.->|"irq"| cpu
  end
  subgraph pclk_domain["pclk domain - 28.57 MHz"]
    ext["TX / RX peripheral side"]
  end
  fifo <-->|"TX and RX 16x32 async FIFOs"| ext
```

The SoC still has some electrical rule violations (slew, capacitance, and fanout)
after the SKY130 flow, its memories are flip-flops rather than SRAM macros, and it
has not been tested on an FPGA. See [SoC limitations and future work](soc/README.md#limitations-and-future-work).

## Known limitations of v1

- No indirect addressing: addresses are always the imm8 field, so array loops
  (like memcopy) have to be unrolled.
- No CALL/RET and no stack.
- No add-with-carry, so 16-bit maths needs branches on C.
- No branch on V (the four branch conditions are Z, C, N and not Z).
- The data RAM dominates the area (see above).
