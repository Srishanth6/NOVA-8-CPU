# NOVA-8 architecture (Eco)

8-bit, multi-cycle, Harvard CPU. Instructions are 16 bits and live in a
read-only instruction ROM; data lives in a separate 256-byte RAM.

This is the Eco version. Compared with v1 it adds a memory address register
(`mar`), three clock gates, a clocked RAM read (the RAM output register
replaces `mdr`) and ALU operand registers. The ISA and the cycle counts are
the same. The block diagram picture below is still the v1 one; the mermaid
diagram and the tables are up to date. Results: [ECO_RESULTS.md](ECO_RESULTS.md).

## Block diagram

![NOVA-8 datapath and control block diagram](nova8_architecture.png)

```mermaid
flowchart LR
    PC["pc<br/>8-bit"] -->|addr| ROM["instr_rom<br/>256 x 16"]
    ROM -->|instr| IR["ir<br/>16-bit"]
    IR -->|"opcode, rs (cond)"| CU["control_unit<br/>FSM"]
    IR -->|"rd, rs"| RF["reg_file<br/>R0-R3"]
    IR -->|imm8| BMUX{{"alu_b_sel"}}
    IR -->|imm8 = jump target| PC
    IR -->|imm8 = address| MAR["mar"]
    MAR --> RAM["data_ram<br/>256 x 8"]
    RF -->|"R[rd]"| OPA["opa"]
    RF -->|"R[rs]"| BMUX
    BMUX --> OPB["opb"]
    OPA --> ALU["alu"]
    OPB --> ALU
    ALU --> AOUT["alu_out"]
    ALU -->|flags| FL["flags ZCNV"]
    FL --> ALU
    FL --> CU
    RF -->|"R[rd] (ST data)"| RAM
    AOUT --> WMUX{{"wb_sel"}}
    RAM -->|"r_data (clocked read)"| WMUX
    WMUX -->|write rd| RF
```

| Block          | File               | What it does |
|----------------|--------------------|--------------|
| PC             | `rtl/pc.v`         | 8-bit program counter. Increment in FETCH, load imm8 on JMP / taken branch. |
| Instruction ROM| `rtl/instr_rom.v`  | 256 x 16, combinational read, loaded from a hex file with `$readmemh`. |
| IR             | `rtl/ir.v`         | Holds the current instruction and splits it into opcode / rd / rs / imm8. |
| Register file  | `rtl/reg_file.v`   | R0-R3. Port A reads `rd`, port B reads `rs`, write port writes `rd`. |
| ALU            | `rtl/alu.v`        | 8-bit operations and the Z C N V flags. Passes `b` through for MOV/LDI. |
| Data RAM       | `rtl/data_ram.v`   | 256 x 8, synchronous write, synchronous read with read enable (`r_data` only changes on a LD). Address comes from `mar`. |
| Control unit   | `rtl/control_unit.v` | Multi-cycle FSM that drives every load/write enable. |
| Clock gate     | `rtl/clock_gate.v` | `gclk = clk & en_q`, `en` sampled on the falling edge (no latch, no glitches). Used 3 times. |
| Top level      | `rtl/nova8_top.v`  | Wires everything together, plus the flags, `alu_out`, `mar`, `opa`/`opb`/`opc` registers, the two muxes and the clock gates. |

Datapath registers inside `nova8_top`:
- `flags` {Z, C, N, V}: written only in EXECUTE of an ALU instruction (ADD to SHR)
- `alu_out`: ALU result, captured in EXECUTE, written to `rd` in WRITEBACK
- `mar`: memory address register, loaded with imm8 in DECODE of LD/ST
- `opa`, `opb`, `opc`: ALU operands (R[rd], R[rs] or imm8, opcode), loaded in
  DECODE of MOV/LDI/ALU ops, so the ALU doesn't switch for other instructions
- (no `mdr` any more: the RAM's own output register holds the LD data for WRITEBACK)

Clocks:
- `gclk_core`: every register except the RAM and the ALU operands. Enable
  `~halted | rst`, so it stops in HALT. Hold `rst` for 2 clocks to leave HALT.
- `gclk_ram`: the RAM, enable `mem_we | mdr_load` (MEMORY cycle of ST or LD)
- `gclk_opr`: `opa`/`opb`/`opc`, enable `opr_load | rst`

Muxes:
- `alu_b_sel`: ALU input b is `R[rs]`, or `imm8` for LDI
- `wb_sel`: register write data is `alu_out`, or the RAM `r_data` for LD

## Control FSM

![NOVA-8 control unit FSM](nova8_fsm.png)

```mermaid
stateDiagram-v2
    [*] --> FETCH : rst
    FETCH --> DECODE
    DECODE --> FETCH : NOP
    DECODE --> HALT : HLT
    DECODE --> MEMORY : LD, ST
    DECODE --> EXECUTE : MOV, LDI, ALU, JMP, BR
    EXECUTE --> WRITEBACK : MOV, LDI, ALU
    EXECUTE --> FETCH : JMP, BR
    MEMORY --> WRITEBACK : LD
    MEMORY --> FETCH : ST
    WRITEBACK --> FETCH
    HALT --> HALT
```

The state is 3 bits: FETCH=0, DECODE=1, EXECUTE=2, MEMORY=3, WRITEBACK=4, HALT=5.
Reset (synchronous, active high) always goes back to FETCH with PC = 0.

| State     | Signals asserted                          | Effect |
|-----------|-------------------------------------------|--------|
| FETCH     | `ir_load`, `pc_inc`                       | IR <= ROM[PC], PC <= PC + 1 |
| DECODE    | `mar_load` (LD/ST), `opr_load` (MOV/LDI/ALU) | IR fields settle and the next state is chosen from the opcode. mar <= imm8 for LD/ST, opa/opb/opc <= operands for MOV/LDI/ALU |
| EXECUTE   | `alu_load` (MOV/LDI/ALU), `flags_we` (ALU only), `pc_load` (JMP, taken BR) | alu_out <= ALU result (from opa/opb/opc), flags updated, or PC <= imm8 |
| MEMORY    | `mdr_load` (LD, now the RAM read enable) or `mem_we` (ST) | r_data <= RAM[mar], or RAM[mar] <= R[rd] |
| WRITEBACK | `reg_we`                                  | R[rd] <= alu_out (or RAM r_data for LD) |
| HALT      | none                                      | `halted` = 1, nothing changes until reset |

Because the PC is incremented in FETCH, a branch that is not taken simply
continues at the next instruction; a taken branch overwrites the PC in EXECUTE.

## Cycles per instruction

| Instruction            | States            | Cycles |
|------------------------|-------------------|-------:|
| NOP                    | F D               | 2 |
| MOV, LDI, ALU ops      | F D E W           | 4 |
| LD                     | F D M W           | 4 |
| ST                     | F D M             | 3 |
| JMP, BRx (taken or not)| F D E             | 3 |
| HLT                    | F D, then HALT    | 2 |

Example: `programs/fib.asm` runs in 344 cycles (12 loop passes of 27 cycles,
plus setup and stores).

## Known limits

- Only absolute addresses: there is no pointer register, so loops over arrays
  (like a memory copy) have to be unrolled.
- No CALL/RET or stack.
- No add-with-carry, so 16-bit maths needs branches on C.
- No branch on V (the four branch conditions are Z, C, N and not Z).
- With the generic Yosys library the RAM is still flip-flops and dominates the
  area. Since Eco the read is clocked, so it maps to a RAM block on a real
  target (ice40: 1 SB_RAM40_4K).
- Leaving HALT needs `rst` held for at least 2 clocks (the core clock gate
  only looks at `rst` on a falling edge).
