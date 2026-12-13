# Eco results: step4_alu_isolation

make test: PASS, make gls: PASS

| testbench | PASS | FAIL |
|---|---|---|
| tb_alu | 30 | 0 |
| tb_clock_gate | 10 | 0 |
| tb_control_unit | 47 | 0 |
| tb_cpu_programs | 119 | 0 |
| tb_data_ram | 13 | 0 |
| tb_instr_rom | 8 | 0 |
| tb_ir | 6 | 0 |
| tb_nova8_top | 12 | 0 |
| tb_pc | 15 | 0 |
| tb_reg_file | 18 | 0 |
| total | 278 | 0 |

Gate-level lockstep (RTL vs Yosys netlist):

    PASS  lockstep compare : 113 cycles to HLT, 117 compared, 0 mismatches
    PASS  lockstep compare : 140 cycles to HLT, 144 compared, 0 mismatches
    PASS  lockstep compare : 130 cycles to HLT, 134 compared, 0 mismatches
    PASS  lockstep compare : 344 cycles to HLT, 348 compared, 0 mismatches
    PASS  lockstep compare : 114 cycles to HLT, 118 compared, 0 mismatches
    PASS  lockstep compare : 168 cycles to HLT, 172 compared, 0 mismatches
    PASS  lockstep compare : 71 cycles to HLT, 75 compared, 0 mismatches

## Synthesis (Yosys generic synth, ROM = programs/program.hex)

check: 0 problems, latches: 0 latch cells

| module | cells | FFs |
|---|---|---|
| instr_rom | 103 | 0 |
| alu | 292 | 0 |
| clock_gate | 2 | 1 |
| control_unit | 77 | 3 |
| data_ram | 4656 | 2056 |
| ir | 16 | 16 |
| nova8_top | 69 | 40 |
| pc | 33 | 8 |
| reg_file | 144 | 32 |
| total (hierarchy) | 5386 | 2158 |
| flattened | 3068 | 1132 |

(module rows count each submodule instance as 1 cell; the total row is the real sum.)

ice40 whole CPU (flattened, smoke ROM): 366 cells (22 SB_CARRY, 6 SB_DFF, 60 SB_DFFESR, 3 SB_DFFN, 20 SB_DFFSR, 243 SB_LUT4, 2 SB_RAM40_4K)  
ice40 data_ram alone: 47 cells (17 SB_DFF, 9 SB_DFFE, 20 SB_LUT4, 1 SB_RAM40_4K)

FFs per clock: core 79, RAM 2056, ALU operands 20, clock gates 3 (on clk)

## Activity (400-cycle window, gate-level netlist with RAM preloaded)

Toggles are a relative switching-activity proxy, not power. Clock edges
delivered = sum over FFs of the rising edges their clock pin got.

| program | cycles to HLT | gate toggles total | RAM toggles | ALU toggles | RTL toggles | core clk edges | RAM clk edges | clock edges delivered | RTL vs gate trace |
|---|---|---|---|---|---|---|---|---|---|
| smoke | 71 | 3448 | 115 | 383 | 1132 | 71 | 2 | 11161 | same |
| arith | 113 | 16951 | 10725 | 1320 | 1996 | 113 | 11 | 33143 | same |
| countdown | 130 | 6981 | 1227 | 753 | 2049 | 130 | 2 | 16062 | same |
| memcopy | 114 | 21749 | 16724 | 457 | 2076 | 114 | 24 | 59730 | same |
| fib | 344 | 17374 | 1182 | 3049 | 5754 | 344 | 2 | 34008 | same |
| branch | 140 | 20910 | 10676 | 1099 | 2709 | 140 | 11 | 35196 | same |
| misc | 168 | 24216 | 11814 | 1297 | 3145 | 168 | 13 | 41620 | same |

