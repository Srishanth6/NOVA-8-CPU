#!/usr/bin/env python3
"""add_ram_init.py in.v out.v ram_init.hex
Copies a Yosys gate netlist and adds 'initial \\mem[k] = 8'hNN;' for the
256 RAM word registers, so the gate sim starts with the same RAM contents
as the RTL sim (tb_activity.v -DRAMINIT). Simulation only."""
import re, sys
src, dst, hexf = sys.argv[1:4]
vals = [l.strip() for l in open(hexf) if l.strip()]
out = []
for line in open(src):
    out.append(line)
    m = re.match(r"\s*reg \[7:0\] \\mem\[(\d+)\] ;", line)
    if m:
        k = int(m.group(1))
        out.append(f"  initial \\mem[{k}]  = 8'h{vals[k]};\n")
open(dst, "w").write("".join(out))
n = sum(1 for l in out if l.lstrip().startswith("initial \\mem["))
print(f"{dst}: {n} RAM words preloaded")
