# NOVA-8 Eco - results

NOVA-8 Eco is the low-power version of NOVA-8 v1. Same ISA, same programs,
same cycle counts. Four changes were kept, two ideas were tried and dropped.

Everything here was measured with Icarus Verilog 12.0 and Yosys 0.52 on
Linux. Every number comes from `eco/results/<step>.md`, which
`sh eco/measure.sh <step>` writes from the tool outputs.

**Important: this is not a power number in mW.** There is no cell library,
no capacitance and no clock tree model. I use three proxies and compare them
before and after:
- cells and flip-flops from Yosys (area)
- toggles: how many times a net goes 0->1 or 1->0 in a gate-level sim of
  the Yosys netlist (every net counts the same, so it is only a relative
  switching-activity number)
- clock edges delivered: for every flip-flop, how many rising edges reach
  its clock pin, added up (clock power, which toggles don't show)

How the activity is measured (`eco/tb_activity.v`, `eco/run_activity.sh`):
each program runs alone for a fixed window of 400 clock cycles after reset,
then sits in HALT until the window ends, like a chip that halts and waits.
The gate-level sim uses the hierarchical Yosys netlist so toggles can be
split per module. The RAM is preloaded with random bytes (fixed seed),
because an all-x RAM shows no read-mux activity; the programs never read
before writing, and the RTL and gate traces were the same in all 400 cycles
for every program at every step.

## What changed

| step | change | files |
|---|---|---|
| 1 | MAR: the RAM address comes from an 8-bit `mar` loaded in DECODE of LD/ST (`mar_load`), not straight from `imm8`. The 256:1 RAM read mux stops switching on every new instruction. | `nova8_top.v`, `control_unit.v`, `tb_control_unit.v` |
| 2 | Clock gating with `rtl/clock_gate.v` (enable sampled on the falling edge, no latch). `gclk_core` stops in HALT (`en = ~halted \| rst`), `gclk_ram` only runs in the MEMORY cycle of a ST. | `clock_gate.v`, `nova8_top.v`, `tb_clock_gate.v`, `tb_nova8_top.v`, Makefile, run.ps1, synth scripts |
| 3 | Clocked RAM read with a read enable. The RAM output register replaces `mdr`, `mdr_load` is now the RAM read enable, LD is still 4 cycles. The RAM gate also opens for LD. | `data_ram.v`, `nova8_top.v`, `tb_data_ram.v` |
| 4 | ALU operand isolation: operand registers `opa`, `opb`, `opc` loaded in DECODE of MOV/LDI/ALU ops (`opr_load`), on their own gated clock `gclk_opr`. | `nova8_top.v`, `control_unit.v`, `tb_control_unit.v` |

## Before / after (v1 vs Eco = after step 4)

### Checks

| | v1 | Eco |
|---|---|---|
| testbench checks | 252 / 252 pass | 278 / 278 pass (26 new) |
| gate-level lockstep, 7 programs | 0 mismatches | 0 mismatches |
| cycles to HLT (smoke, arith, countdown, memcopy, fib, branch, misc) | 71, 113, 130, 114, 344, 140, 168 | same |
| Yosys `check` | 0 problems, no latches | 0 problems, no latches |

New checks: 11 in tb_control_unit (`mar_load` / `opr_load` in every state
for 9 opcodes, plus 0 in HALT), 10 in the new tb_clock_gate, 4 in
tb_nova8_top (clock stopped in HALT, reset wakes it up, second run same
cycles and result), 1 in tb_data_ram (`r_en = 0` keeps `r_data`).

### Area (Yosys 0.52, ROM = programs/program.hex)

| module | v1 cells | v1 FFs | Eco cells | Eco FFs |
|---|---|---|---|---|
| data_ram | 4648 | 2048 | 4656 | 2056 |
| alu | 292 | 0 | 292 | 0 |
| reg_file | 144 | 32 | 144 | 32 |
| instr_rom | 103 | 0 | 103 | 0 |
| control_unit | 75 | 3 | 77 | 3 |
| nova8_top (own cells) | 36 | 20 | 59 | 40 |
| pc | 33 | 8 | 33 | 8 |
| ir | 16 | 16 | 16 | 16 |
| clock_gate (x3) | - | - | 6 | 3 |
| **total, hierarchy kept** | **5347** | **2127** | **5386** | **2158** |
| flattened | 3048 | 1103 | 3068 | 1132 |
| ice40 (`synth_ice40`), whole CPU | 347 | | 366 | |
| ice40, data_ram alone | 4042 (2048 SB_DFFE + 1994 SB_LUT4) | | 47 (1 SB_RAM40_4K block RAM + 46 small cells) | |

With the generic gate library the RAM is still built from flip-flops, so
the area stays about the same (+0.7% cells, +31 FFs). The real area win is
on a real memory: the v1 RAM can't go into a RAM block because its read is
combinational, the Eco RAM can (data_ram alone: 4042 -> 47 cells on ice40).
The whole-CPU ice40 number hardly changes because Yosys already pulled `mdr`
into the RAM block by itself when it flattened v1 ("merging output FF to
cell"); step 3 just makes that the actual design.

`nova8_top` own cells = the stat row minus 1 per submodule instance (v1
has 7, Eco 10 with the clock gates).

### Activity (400-cycle window, gate-level)

| program | toggles v1 | toggles Eco | change | RAM toggles v1 | RAM toggles Eco | change | clock edges v1 | clock edges Eco | change |
|---|---|---|---|---|---|---|---|---|---|
| smoke | 10219 | 3448 | -66.3% | 6310 | 115 | -98.2% | 850800 | 11161 | -98.7% |
| arith | 22635 | 16951 | -25.1% | 15843 | 10725 | -32.3% | 850800 | 33143 | -96.1% |
| countdown | 31670 | 6981 | -78.0% | 25234 | 1227 | -95.1% | 850800 | 16062 | -98.1% |
| memcopy | 26814 | 21749 | -18.9% | 21346 | 16724 | -21.7% | 850800 | 59730 | -93.0% |
| fib | 73661 | 17374 | -76.4% | 55155 | 1182 | -97.9% | 850800 | 34008 | -96.0% |
| branch | 36813 | 20910 | -43.2% | 25370 | 10676 | -57.9% | 850800 | 35196 | -95.9% |
| misc | 49186 | 24216 | -50.8% | 35606 | 11814 | -66.8% | 850800 | 41620 | -95.1% |
| all 7 | 250998 | 111629 | -55.5% | 184864 | 52463 | -71.6% | 5955600 | 230920 | -96.1% |

ALU toggles went down 51.8% to 66.9% in every program (v1 1157-6326, Eco
383-3049).

Things to keep in mind when reading this:
- Programs with lots of LD/ST to different addresses (arith, memcopy,
  branch, misc) keep more RAM toggles, because those reads and writes are
  real work.
- Part of the clock-edge saving comes from the HALT time in the 400-cycle
  window (v1 keeps clocking all 2127 FFs while halted). But even fib,
  which runs 344 of the 400 cycles, goes from 850,800 to 34,008, because
  the 2056 RAM FFs only get a clock edge on a LD or ST.

## Step by step

| step | checks | gate-level | cells (hier) | FFs | ice40 data_ram | toggles, all 7 | RAM toggles, all 7 | clock edges, all 7 |
|---|---|---|---|---|---|---|---|---|
| v1 | 252/252 | 0 mismatches | 5347 | 2127 | 4042 | 250998 | 184864 | 5955600 |
| 1 MAR | 262/262 | 0 mismatches | 5356 | 2135 | 4042 | 118794 | 52429 | 5978000 |
| 2 clock gating | 276/276 | 0 mismatches | 5361 | 2137 | 4042 | 118914 | 52429 | 208104 |
| 3 clocked RAM read | 277/277 | 0 mismatches | 5362 | 2137 | 47 | 119078 | 52463 | 224560 |
| 4 ALU isolation | 278/278 | 0 mismatches | 5386 | 2158 | 47 | 111629 | 52463 | 230920 |

Notes per step:
- Step 1 gives most of the toggle saving. The FFs go up by 8 (mar), so the
  clock edges go up a little until step 2.
- Step 2 is the clock win. Each gate adds 1 FF that runs on every falling
  edge; that is counted in the clock edges.
- Step 3 costs some clock edges in the flip-flop RAM model (the RAM now also
  gets a clock edge on LD, and 8 output FFs were added to it), but it is the
  step that lets the RAM become a real RAM block.
- Step 4 was measured twice. Without its own clock gate
  (`eco/results/step4a_alu_isolation_no_gate.md`) the 20 operand FFs sit on
  `gclk_core`: toggles went down 3.0-15.8% against step 3, but clock edges
  went up 3.9-21.4%. With `gclk_opr` toggles go down 2.8-14.7% and clock edges
  only go up 1.0-6.1% (+24 cells), so that version was kept. It is a
  trade-off, not a free win: if clock power matters more than logic
  switching in a real library, step 4 could be dropped.

## Tried and not kept

- **State encoding** (F=000 D=001 E=011 M=100 W=010 H=101, so the common
  path flips one bit per step). The state bits do toggle less, but the
  decode logic toggles more: gate-level toggles went up in 5 of 7 programs
  (e.g. fib 17374 -> 17632) and ice40 went from 366 to 377 cells. Clock
  edges are the same. Results: `eco/results/try_fsm_encoding_not_kept.md`.
  Also, Yosys recodes the FSM to one-hot by itself in the flattened run
  anyway.
- **RAM depth parameter.** With the default depth of 256 a parameter
  changes nothing. Smaller depths do shrink the RAM (data_ram alone,
  generic synth: 256 words 4648 cells, 128 -> 2333, 64 -> 1170, 32 -> 585,
  from `eco/whatif/ram_param.v`), but the test programs use addresses up to
  0x91 (misc), so 128 words would break misc and change the ISA's memory
  map. Not done.

## Pictures

![waveform](screenshots/eco_waveform_memcopy.png)

`screenshots/eco_waveform_memcopy.png`: memcopy, last two LD/ST pairs.
`mar_load` only pulses in DECODE of LD/ST, `mar` / RAM address only change
then, `gclk_ram` only ticks in the MEM cycles, and after HLT `gclk_core`
stops while `clk` keeps running.

![tests](screenshots/eco_test_summary.png)

![before and after](screenshots/eco_before_after.png)

All three are made by `python3 eco/make_figures.py --tag <tag>` from the
measurement outputs.

## Rerun everything

    sh eco/measure.sh mytag        # tests, gls, synth, ice40, activity -> eco/results/mytag.md
    python3 eco/make_figures.py --tag mytag
