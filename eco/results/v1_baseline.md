# Eco results: v1_baseline

make test: PASS, make gls: PASS

| testbench | PASS | FAIL |
|---|---|---|
| tb_alu | 30 | 0 |
| tb_control_unit | 36 | 0 |
| tb_cpu_programs | 119 | 0 |
| tb_data_ram | 12 | 0 |
| tb_instr_rom | 8 | 0 |
| tb_ir | 6 | 0 |
| tb_nova8_top | 8 | 0 |
| tb_pc | 15 | 0 |
| tb_reg_file | 18 | 0 |
| total | 252 | 0 |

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
| control_unit | 75 | 3 |
| data_ram | 4648 | 2048 |
| ir | 16 | 16 |
| nova8_top | 43 | 20 |
| pc | 33 | 8 |
| reg_file | 144 | 32 |
| total (hierarchy) | 5347 | 2127 |
| flattened | 3048 | 1103 |

(module rows count each submodule instance as 1 cell; the total row is the real sum.)

ice40 whole CPU (flattened, smoke ROM): 347 cells (22 SB_CARRY, 6 SB_DFF, 53 SB_DFFESR, 257 SB_LUT4, 2 SB_RAM40_4K)  
ice40 data_ram alone: 4042 cells (2048 SB_DFFE, 1994 SB_LUT4)

FFs per clock: core 79, RAM 2048, clock gates 0 (on clk)

## Activity (400-cycle window, gate-level netlist with RAM preloaded)

Toggles are a relative switching-activity proxy, not power. Clock edges
delivered = sum over FFs of the rising edges their clock pin got.

| program | cycles to HLT | gate toggles total | RAM toggles | ALU toggles | RTL toggles | core clk edges | RAM clk edges | clock edges delivered | RTL vs gate trace |
|---|---|---|---|---|---|---|---|---|---|
| smoke | 71 | 10219 | 6310 | 1157 | 1100 | 400 | 400 | 850800 | same |
| arith | 113 | 22635 | 15843 | 2302 | 1702 | 400 | 400 | 850800 | same |
| countdown | 130 | 31670 | 25234 | 1848 | 1945 | 400 | 400 | 850800 | same |
| memcopy | 114 | 26814 | 21346 | 1323 | 1819 | 400 | 400 | 850800 | same |
| fib | 344 | 73661 | 55155 | 6326 | 5085 | 400 | 400 | 850800 | same |
| branch | 140 | 36813 | 25370 | 2631 | 2499 | 400 | 400 | 850800 | same |
| misc | 168 | 49186 | 35606 | 3059 | 2893 | 400 | 400 | 850800 | same |

