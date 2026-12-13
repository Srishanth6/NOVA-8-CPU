# Eco results: step1_mar

make test: PASS, make gls: PASS

| testbench | PASS | FAIL |
|---|---|---|
| tb_alu | 30 | 0 |
| tb_control_unit | 46 | 0 |
| tb_cpu_programs | 119 | 0 |
| tb_data_ram | 12 | 0 |
| tb_instr_rom | 8 | 0 |
| tb_ir | 6 | 0 |
| tb_nova8_top | 8 | 0 |
| tb_pc | 15 | 0 |
| tb_reg_file | 18 | 0 |
| total | 262 | 0 |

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
| control_unit | 76 | 3 |
| data_ram | 4648 | 2048 |
| ir | 16 | 16 |
| nova8_top | 51 | 28 |
| pc | 33 | 8 |
| reg_file | 144 | 32 |
| total (hierarchy) | 5356 | 2135 |
| flattened | 3053 | 1109 |

(module rows count each submodule instance as 1 cell; the total row is the real sum.)

ice40 whole CPU (flattened, smoke ROM): 361 cells (22 SB_CARRY, 6 SB_DFF, 61 SB_DFFESR, 263 SB_LUT4, 2 SB_RAM40_4K)  
ice40 data_ram alone: 4042 cells (2048 SB_DFFE, 1994 SB_LUT4)

FFs per clock: core 87, RAM 2048, clock gates 0 (on clk)

## Activity (400-cycle window, gate-level netlist with RAM preloaded)

Toggles are a relative switching-activity proxy, not power. Clock edges
delivered = sum over FFs of the rising edges their clock pin got.

| program | cycles to HLT | gate toggles total | RAM toggles | ALU toggles | RTL toggles | core clk edges | RAM clk edges | clock edges delivered | RTL vs gate trace |
|---|---|---|---|---|---|---|---|---|---|
| smoke | 71 | 4037 | 115 | 1157 | 1105 | 400 | 400 | 854000 | same |
| arith | 113 | 17557 | 10721 | 2302 | 1742 | 400 | 400 | 854000 | same |
| countdown | 130 | 7684 | 1231 | 1848 | 1952 | 400 | 400 | 854000 | same |
| memcopy | 114 | 22248 | 16690 | 1323 | 1909 | 400 | 400 | 854000 | same |
| fib | 344 | 19694 | 1182 | 6326 | 5091 | 400 | 400 | 854000 | same |
| branch | 140 | 22131 | 10676 | 2631 | 2541 | 400 | 400 | 854000 | same |
| misc | 168 | 25443 | 11814 | 3059 | 2940 | 400 | 400 | 854000 | same |

