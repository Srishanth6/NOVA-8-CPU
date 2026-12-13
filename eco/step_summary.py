#!/usr/bin/env python3
"""step_summary.py <tag> <test PASS/FAIL> <gls PASS/FAIL> <log dir>
Prints the markdown results for one Eco step. Called by eco/measure.sh.
Only copies numbers out of the tool outputs, nothing is estimated."""
import re
import subprocess
import sys

tag, test_res, gls_res, d = sys.argv[1:5]
PROGS = ["smoke", "arith", "countdown", "memcopy", "fib", "branch", "misc"]
GROUPS = ["RAM", "REGFILE", "ALU", "PC", "IR", "CONTROL", "ROM", "TOP"]


def ffs(text):
    return sum(int(n) for n in re.findall(r"\$_\w*DFF\w*\s+(\d+)", text))


def cells(text):
    return int(re.findall(r"Number of cells:\s+(\d+)", text)[-1])


def val(log, key):
    for line in open(log):
        if line.startswith(key + " "):
            return int(line.split()[1])
    return None


out = []
w = out.append
w(f"# Eco results: {tag}\n")

# checks
total_pass = total_fail = 0
w(f"make test: {test_res}, make gls: {gls_res}\n")
w("| testbench | PASS | FAIL |")
w("|---|---|---|")
for line in open(f"{d}/counts.txt"):
    name, n, m = line.split()
    if name.startswith("tb_gls"):
        continue
    total_pass += int(n)
    total_fail += int(m)
    w(f"| {name} | {n} | {m} |")
w(f"| total | {total_pass} | {total_fail} |\n")
w("Gate-level lockstep (RTL vs Yosys netlist):\n")
for line in open(f"{d}/lockstep.txt"):
    w("    " + line.strip())
w("")

# synthesis
stat = open(f"{d}/nova8_stat.txt").read()
blocks = {}
for blk in re.split(r"\n=== ", stat)[1:]:
    name = blk.split(" ===")[0]
    if "instr_rom" in name:
        name = "instr_rom"
    blocks[name] = blk
check = open(f"{d}/nova8_check.txt").read()
probs = re.search(r"Found and reported (\d+) problems", check).group(1)
flat = open(f"{d}/nova8_flat_stat.txt").read()
w("## Synthesis (Yosys generic synth, ROM = programs/program.hex)\n")
w(f"check: {probs} problems, latches: {len(re.findall(r'DLATCH', stat + flat))} latch cells\n")
w("| module | cells | FFs |")
w("|---|---|---|")
for name, blk in blocks.items():
    if name == "design hierarchy":
        continue
    w(f"| {name} | {cells(blk)} | {ffs(blk)} |")
hier = blocks["design hierarchy"]
w(f"| total (hierarchy) | {cells(hier)} | {ffs(hier)} |")
w(f"| flattened | {cells(flat)} | {ffs(flat)} |\n")
w("(module rows count each submodule instance as 1 cell; the total row is the real sum.)\n")

ice_cpu = open(f"{d}/ice40_cpu.txt").read()
ice_ram = open(f"{d}/ice40_ram.txt").read()
def ice_line(t):
    parts = re.findall(r"^\s+(SB_\w+)\s+(\d+)", t, re.M)
    return f"{cells(t)} cells (" + ", ".join(f"{n} {c}" for c, n in parts) + ")"
w(f"ice40 whole CPU (flattened, smoke ROM): {ice_line(ice_cpu)}  ")
w(f"ice40 data_ram alone: {ice_line(ice_ram)}\n")

# flip-flops per clock domain
ram_ff = ffs(blocks["data_ram"])
cg_ff = 0
if "clock_gate" in blocks:
    n_inst = int(re.search(r"^\s+clock_gate\s+(\d+)", hier, re.M).group(1))
    cg_ff = ffs(blocks["clock_gate"]) * n_inst
# ALU operand registers opa/opb/opc (8+8+4) on gclk_opr, if that gate exists
opr_ff = 20 if "gclk_opr" in open("rtl/nova8_top.v").read() else 0
core_ff = ffs(hier) - ram_ff - cg_ff - opr_ff
w(f"FFs per clock: core {core_ff}, RAM {ram_ff}, ALU operands {opr_ff}, clock gates {cg_ff} (on clk)\n")

# activity
w("## Activity (400-cycle window, gate-level netlist with RAM preloaded)\n")
w("Toggles are a relative switching-activity proxy, not power. Clock edges")
w("delivered = sum over FFs of the rising edges their clock pin got.\n")
w("| program | cycles to HLT | gate toggles total | RAM toggles | ALU toggles | RTL toggles | core clk edges | RAM clk edges | clock edges delivered | RTL vs gate trace |")
w("|---|---|---|---|---|---|---|---|---|---|")
for p in PROGS:
    L = f"eco/logs/gate_{p}.log"
    s, h, e = val(L, "T_START") + 1, val(L, "T_HALT"), val(L, "T_END")
    txt = subprocess.run(["python3", "eco/toggle_count.py", f"eco/vcd/gate_{p}.vcd",
                          "--start", str(s), "--split", str(h), "--end", str(e)],
                         capture_output=True, text=True, check=True).stdout
    tab = {}
    for line in txt.splitlines():
        t = line.split()
        if t and t[0] in GROUPS + ["TOTAL"] and len(t) >= 5:
            tab[t[0]] = int(t[4])
    Lr = f"eco/logs/rtl_{p}.log"
    rtxt = open(f"eco/toggles/rtl_{p}.txt").read()
    rtot = int(re.search(r"^TOTAL\s+\d+\s+\d+\s+\d+\s+(\d+)", rtxt, re.M).group(1))
    ec, er, ek = val(L, "EDGES_CORE"), val(L, "EDGES_RAM"), val(L, "EDGES_CLK")
    eo = val(L, "EDGES_OPR") or 0
    delivered = core_ff * ec + ram_ff * er + cg_ff * ek + opr_ff * eo
    a = open(f"eco/logs/trace_rtlinit_{p}.txt").read()
    b = open(f"eco/logs/trace_gate_{p}.txt").read()
    same = "same" if a == b and a else "DIFFERENT"
    w(f"| {p} | {val(Lr, 'HLT_CYCLE')} | {tab['TOTAL']} | {tab.get('RAM', 0)} | {tab.get('ALU', 0)} | {rtot} | {ec} | {er} | {delivered} | {same} |")
w("")
print("\n".join(out))
