# Eco results: step3_sync_ram

make test: PASS, make gls: PASS

| testbench | PASS | FAIL |
|---|---|---|
| tb_alu | 30 | 0 |
| tb_clock_gate | 10 | 0 |
| tb_control_unit | 46 | 0 |
| tb_cpu_programs | 119 | 0 |
| tb_data_ram | 13 | 0 |
| tb_instr_rom | 8 | 0 |
| tb_ir | 6 | 0 |
| tb_nova8_top | 12 | 0 |
| tb_pc | 15 | 0 |
| tb_reg_file | 18 | 0 |
| total | 277 | 0 |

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
| control_unit | 76 | 3 |
| data_ram | 4656 | 2056 |
| ir | 16 | 16 |
| nova8_top | 47 | 20 |
| pc | 33 | 8 |
| reg_file | 144 | 32 |
| total (hierarchy) | 5362 | 2137 |
| flattened | 3061 | 1111 |

(module rows count each submodule instance as 1 cell; the total row is the real sum.)

ice40 whole CPU (flattened, smoke ROM): 356 cells (22 SB_CARRY, 6 SB_DFF, 60 SB_DFFESR, 2 SB_DFFN, 255 SB_LUT4, 2 SB_RAM40_4K)  
ice40 data_ram alone: 47 cells (17 SB_DFF, 9 SB_DFFE, 20 SB_LUT4, 1 SB_RAM40_4K)

FFs per clock: core 79, RAM 2056, clock gates 2 (on clk)

## Activity (400-cycle window, gate-level netlist with RAM preloaded)

Toggles are a relative switching-activity proxy, not power. Clock edges
delivered = sum over FFs of the rising edges their clock pin got.

| program | cycles to HLT | gate toggles total | RAM toggles | ALU toggles | RTL toggles | core clk edges | RAM clk edges | clock edges delivered | RTL vs gate trace |
|---|---|---|---|---|---|---|---|---|---|
| smoke | 71 | 4044 | 115 | 1157 | 1112 | 71 | 2 | 10521 | same |
| arith | 113 | 17591 | 10725 | 2302 | 1768 | 113 | 11 | 32343 | same |
| countdown | 130 | 7690 | 1227 | 1848 | 1962 | 130 | 2 | 15182 | same |
| memcopy | 114 | 22383 | 16724 | 1323 | 1955 | 114 | 24 | 59150 | same |
| fib | 344 | 19704 | 1182 | 6326 | 5101 | 344 | 2 | 32088 | same |
| branch | 140 | 22177 | 10676 | 2631 | 2587 | 140 | 11 | 34476 | same |
| misc | 168 | 25489 | 11814 | 3059 | 2986 | 168 | 13 | 40800 | same |

