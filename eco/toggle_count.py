#!/usr/bin/env python3
"""
toggle_count.py - count signal toggles in a VCD file (NOVA-8 Eco baseline)

A toggle is one bit going 0->1 or 1->0. Changes from/to x or z are NOT
counted (the RAM starts as x because it has no reset). Clocks (clk and the
Eco gated clocks gclk*) are skipped, they are counted as clock edges instead.

This is a RELATIVE switching-activity proxy only. It is not power in mW:
there is no cell library, no capacitance, no voltage, and every net counts
the same. Use it to compare v1 against Eco versions run the same way.

Each net is put in a group by its scope (module instance) path:
    u_ram -> RAM, u_rf -> REGFILE, u_alu -> ALU, u_pc -> PC, u_ir -> IR,
    u_ctrl -> CONTROL, u_rom -> ROM, anything else in the top -> TOP
A wire that shows up in several scopes (e.g. imm8 is an output of u_ir,
a top wire, and an input of u_pc and u_ram) is counted ONCE and charged
to the module that DRIVES it (the instance where it is an output port;
port directions are read from the RTL in --rtl). Icarus writes each scope
as its own VCD variable, so copies are found by identical width + change
history in different scopes. If no submodule drives it, it is charged to
the top level (e.g. a wire driven by an assign in nova8_top).

usage:
    toggle_count.py file.vcd [--start PS] [--split PS] [--end PS]
                    [--top dut] [--signals] [--csv out.csv]

    --start  ignore changes before this time (e.g. reset release)
    --split  also report toggles before / after this time
             (e.g. the time the CPU halted)
    --signals  print a per-signal table as well
    --by-state  also split every group's toggles by the FSM state that was
             current when the toggle happened (state = value of
             <top>.u_ctrl.state right after that time step)
"""
import argparse
import bisect
import csv
import os
import re
import sys
from collections import defaultdict

GROUPS = {
    "u_ram": "RAM", "u_rf": "REGFILE", "u_alu": "ALU", "u_pc": "PC",
    "u_ir": "IR", "u_ctrl": "CONTROL", "u_rom": "ROM",
}
STATE_NAMES = {0: "FETCH", 1: "DECODE", 2: "EXECUTE", 3: "MEMORY",
               4: "WRITEBACK", 5: "HALT"}
OPCLASS = {0: "NOP", 1: "MOVLDI", 2: "MOVLDI", 3: "ALU", 4: "ALU", 5: "ALU",
           6: "ALU", 7: "ALU", 8: "ALU", 9: "ALU", 10: "ALU", 11: "LD", 12: "ST",
           13: "JMPBR", 14: "JMPBR", 15: "HLT"}
ORDER = ["RAM", "REGFILE", "ALU", "PC", "IR", "CONTROL", "ROM", "TOP"]


def output_ports(rtl_dir, top_file="nova8_top.v"):
    """instance name -> set of output port names, read from the RTL"""
    outs = {}
    for fn in os.listdir(rtl_dir):
        if not fn.endswith(".v"):
            continue
        txt = re.sub(r"//.*", "", open(os.path.join(rtl_dir, fn)).read())
        m = re.search(r"\bmodule\s+(\w+)", txt)
        if not m:
            continue
        ports = set(re.findall(r"output\s+(?:wire|reg)?\s*(?:\[[^\]]*\])?\s*(\w+)", txt))
        outs[m.group(1)] = ports
    inst = {}
    top = re.sub(r"//.*", "", open(os.path.join(rtl_dir, top_file)).read())
    for mod, iname in re.findall(r"\b(\w+)\s*(?:#\s*\([^;]*?\))?\s+(u_\w+)\s*\(", top):
        if mod in outs:
            inst[iname] = outs[mod]
    return inst


def output_ports_of_top(rtl_dir, top_file="nova8_top.v"):
    txt = re.sub(r"//.*", "", open(os.path.join(rtl_dir, top_file)).read())
    return set(re.findall(r"output\s+(?:wire|reg)?\s*(?:\[[^\]]*\])?\s*(\w+)", txt))


def group_of(scope, top):
    parts = scope.split(".")
    if top in parts:
        parts = parts[parts.index(top) + 1:]
    for p in parts:
        if p in GROUPS:
            return GROUPS[p]
    return "TOP"


def parse(path, top):
    """yields ('var', code, width, fullname, scope) and ('chg', time, code, value)"""
    scope = []
    t = 0
    in_defs = True
    with open(path) as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            if in_defs:
                tok = line.split()
                if tok[0] == "$scope":
                    scope.append(tok[2])
                elif tok[0] == "$upscope":
                    scope.pop()
                elif tok[0] == "$var":
                    # $var type width code name [range] $end
                    width = int(tok[2])
                    code = tok[3]
                    name = tok[4]
                    if len(tok) > 6 and tok[5] != "$end":
                        name += tok[5]
                    yield ("var", code, width, ".".join(scope + [name]), ".".join(scope))
                elif tok[0] == "$enddefinitions":
                    in_defs = False
                continue
            c = line[0]
            if c == "#":
                t = int(line[1:])
            elif c in "01xXzZ":
                yield ("chg", t, line[1:], line[0].lower())
            elif c in "bB":
                val, code = line[1:].split()
                yield ("chg", t, code, val.lower())
            elif c in "rR":
                pass  # real values, not used here
            # $dumpvars / $end / $comment lines fall through


def bit_toggles(old, new, width):
    old = old.rjust(width, old[0] if old and old[0] in "xz" else "0")
    new = new.rjust(width, new[0] if new and new[0] in "xz" else "0")
    n = 0
    for a, b in zip(old[-width:], new[-width:]):
        if a != b and a in "01" and b in "01":
            n += 1
    return n


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("vcd")
    ap.add_argument("--start", type=int, default=0)
    ap.add_argument("--split", type=int, default=None)
    ap.add_argument("--end", type=int, default=None)
    ap.add_argument("--top", default="dut")
    ap.add_argument("--signals", action="store_true")
    ap.add_argument("--csv", default=None)
    ap.add_argument("--rtl", default="rtl", help="RTL dir, for port directions")
    ap.add_argument("--by-state", action="store_true")
    ap.add_argument("--state-signal", default="u_ctrl.state")
    ap.add_argument("--ir-signal", default="u_ir.ir_out")
    ap.add_argument("--by-op", action="store_true",
                    help="split toggles by (FSM state, opcode class in the IR)")
    a = ap.parse_args()

    names = defaultdict(list)   # code -> [(fullname, scope)]
    width = {}
    hist = defaultdict(list)    # code -> [(time, value)], whole run

    for ev in parse(a.vcd, a.top):
        if ev[0] == "var":
            _, code, w, full, sc = ev
            names[code].append((full, sc))
            width[code] = w
        else:
            _, t, code, val = ev
            hist[code].append((t, val))

    # FSM state history, for --by-state
    st_t, st_v = [], []
    if a.by_state:
        for code, lst in names.items():
            if any(full.endswith("." + a.state_signal + "[2:0]") or
                   full.endswith("." + a.state_signal) for full, _ in lst):
                for t, v in hist[code]:
                    st_t.append(t)
                    st_v.append(v)
                break

    ir_t, ir_v = [], []
    if a.by_op:
        for code, lst in names.items():
            if any(full.endswith("." + a.ir_signal + "[15:0]") for full, _ in lst):
                for t, v in hist[code]:
                    ir_t.append(t)
                    ir_v.append(v.rjust(16, "0"))
                break

    def op_at(t):
        i = bisect.bisect_right(ir_t, t) - 1
        if i < 0 or "x" in ir_v[i][:4]:
            return "?"
        return OPCLASS[int(ir_v[i][:4], 2)]

    by_op = defaultdict(lambda: defaultdict(int))  # group -> (state, op) -> n

    def state_at(t):
        i = bisect.bisect_right(st_t, t) - 1
        if i < 0:
            return "?"
        v = st_v[i]
        try:
            return STATE_NAMES.get(int(v, 2), v)
        except ValueError:
            return v

    by_state = defaultdict(lambda: defaultdict(int))  # group -> state -> n

    def count(code, grp=None):
        """toggles of one net, split at --split"""
        b = af = 0
        old = None
        for t, val in hist[code]:
            if old is not None and t >= a.start and (a.end is None or t <= a.end):
                n = bit_toggles(old, val, width[code])
                if a.split is not None and t >= a.split:
                    af += n
                else:
                    b += n
                if n and a.by_state and grp:
                    by_state[grp][state_at(t)] += n
                if n and a.by_op and grp:
                    by_op[grp][(state_at(t), op_at(t))] += n
            old = val
        return b, af

    # one entry per VCD variable
    allvars = []
    for code, lst in names.items():
        for full, sc in lst:
            leaf = full.split(".")[-1]
            if leaf == "clk" or leaf.startswith("gclk"):
                continue  # clocks are counted as clock edges, not toggles
            allvars.append((full, sc, code))

    # Icarus gives every scope its own copy of a port, so the same wire is
    # seen several times (u_ir.imm8, top imm8, u_pc.pc_in, u_ram.addr ...).
    # Copies have the same width and the same change history. Merge those,
    # but only across DIFFERENT scopes (two signals inside one module are
    # always two nets, even if they happen to switch together).
    buckets = defaultdict(list)
    for full, sc, code in allvars:
        key = (width[code], tuple(hist[code]))
        buckets[key].append((full, sc, code))

    outs = output_ports(a.rtl)

    def is_driver(full, sc):
        leaf = re.sub(r"\[.*", "", full.split(".")[-1])
        return leaf in outs.get(sc.split(".")[-1], set())

    # the top's own output ports (ram_addr, ram_wdata, ...) are plain
    # assign copies of internal wires, so drop them when a copy exists
    top_outs = output_ports_of_top(a.rtl)

    nets = []   # list of member lists
    for members in buckets.values():
        if len(members) > 1:
            keep = [m for m in members
                    if not (m[1].split(".")[-1] == a.top
                            and re.sub(r"\[.*", "", m[0].split(".")[-1]) in top_outs)]
            members = keep or members
        per_scope = defaultdict(list)
        for m in members:
            per_scope[m[1]].append(m)
        n = max(len(v) for v in per_scope.values())
        for i in range(n):
            nets.append([v[i] for v in per_scope.values() if i < len(v)])

    rows = []
    for mem in nets:
        drv = [m for m in mem if is_driver(m[0], m[1])]
        if drv:
            full, sc, code = drv[0]
        else:
            # not a submodule output: an internal signal, or a top-level wire
            full, sc, code = min(mem, key=lambda m: m[1].count("."))
        g = group_of(sc, a.top)
        b, af = count(code, g)
        rows.append((g, full, width[code], b, af))

    gsum = defaultdict(lambda: [0, 0, 0])  # bits, before, after
    for g, full, w, b, af in rows:
        gsum[g][0] += w
        gsum[g][1] += b
        gsum[g][2] += af

    total_b = sum(v[1] for v in gsum.values())
    total_a = sum(v[2] for v in gsum.values())
    total = total_b + total_a
    if a.split is not None:
        print(f"{'group':<9}{'nets(bits)':>11}{'running':>10}{'halted':>9}{'total':>9}{'share':>8}")
    else:
        print(f"{'group':<9}{'nets(bits)':>11}{'toggles':>10}{'share':>8}")
    for g in ORDER:
        if g not in gsum:
            continue
        bits, b, af = gsum[g]
        share = 100.0 * (b + af) / total if total else 0.0
        if a.split is not None:
            print(f"{g:<9}{bits:>11}{b:>10}{af:>9}{b+af:>9}{share:>7.1f}%")
        else:
            print(f"{g:<9}{bits:>11}{b:>10}{share:>7.1f}%")
    if a.split is not None:
        print(f"{'TOTAL':<9}{sum(v[0] for v in gsum.values()):>11}{total_b:>10}{total_a:>9}{total:>9}")
    else:
        print(f"{'TOTAL':<9}{sum(v[0] for v in gsum.values()):>11}{total_b:>10}")

    if a.by_state:
        sts = ["FETCH", "DECODE", "EXECUTE", "MEMORY", "WRITEBACK", "HALT"]
        print()
        print("toggles by FSM state (state right after the toggle's time step)")
        print(f"{'group':<9}" + "".join(f"{x:>10}" for x in sts))
        for g in ORDER:
            if g in by_state:
                print(f"{g:<9}" + "".join(f"{by_state[g].get(x, 0):>10}" for x in sts))
        tot = {x: sum(by_state[g].get(x, 0) for g in by_state) for x in sts}
        print(f"{'TOTAL':<9}" + "".join(f"{tot[x]:>10}" for x in sts))

    if a.by_op:
        print()
        print("toggles by (FSM state, opcode class in IR)")
        for g in ORDER:
            if g in by_op:
                for (st, op), n in sorted(by_op[g].items()):
                    print(f"BYOP {g} {st} {op} {n}")

    if a.signals:
        print()
        for g, full, w, b, af in sorted(rows, key=lambda r: -(r[3] + r[4])):
            if b + af:
                print(f"  {g:<8} {full:<45} w={w:<3} {b:>7} {af:>7}")

    if a.csv:
        with open(a.csv, "w", newline="") as f:
            wr = csv.writer(f)
            wr.writerow(["group", "signal", "width", "toggles_running", "toggles_halted"])
            for r in sorted(rows):
                wr.writerow(r)


if __name__ == "__main__":
    sys.exit(main())
