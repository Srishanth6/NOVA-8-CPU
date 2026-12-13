#!/usr/bin/env python3
"""make_figures.py - pictures for docs/screenshots/ (NOVA-8 Eco)

    python3 eco/make_figures.py

Needs matplotlib and Pillow. Run after `sh eco/measure.sh <tag>` for the
current RTL, because it reads:
    eco/vcd/rtl_memcopy.vcd           waveform (RTL sim of memcopy)
    eco/logs/measure_<tag>/test.log   terminal summary (give --tag)
    eco/results/v1_baseline.md and eco/results/step4_alu_isolation.md
                                      before / after numbers
Nothing is typed in by hand, every number comes from those files.
"""
import argparse
import os
import re
import sys

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from PIL import Image, ImageDraw, ImageFont

sys.path.insert(0, os.path.dirname(__file__))
from toggle_count import parse  # same VCD reader as the toggle counter

OUT = "docs/screenshots"
STATES = {0: "FETCH", 1: "DECODE", 2: "EXEC", 3: "MEM", 4: "WB", 5: "HALT"}
PROGS = ["smoke", "arith", "countdown", "memcopy", "fib", "branch", "misc"]


def waveform(vcd, t0, t1, png):
    # signals to show: (label, vcd name ending, kind)
    rows = [
        ("clk",                 "dut.clk",              "bit"),
        ("state",               "dut.u_ctrl.state[2:0]", "state"),
        ("mar_load",            "dut.u_ctrl.mar_load",  "bit"),
        ("mar",                 "dut.mar[7:0]",         "bus"),
        ("ram addr",            "dut.u_ram.addr[7:0]",  "bus"),
        ("mem_we (ST)",         "dut.u_ctrl.mem_we",    "bit"),
        ("mdr_load (LD read)",  "dut.u_ctrl.mdr_load",  "bit"),
        ("ram r_data",          "dut.u_ram.r_data[7:0]", "bus"),
        ("gclk_core",           "dut.gclk_core",        "bit"),
        ("gclk_ram",            "dut.gclk_ram",         "bit"),
        ("gclk_opr",            "dut.gclk_opr",         "bit"),
        ("halted",              "dut.halted",           "bit"),
    ]
    codes = {}
    hist = {}
    for ev in parse(vcd, "dut"):
        if ev[0] == "var":
            _, code, w, full, sc = ev
            for lab, end, kind in rows:
                if full.endswith("." + end) or full == "tb_activity." + end:
                    codes.setdefault(lab, code)
        else:
            _, t, code, v = ev
            hist.setdefault(code, []).append((t, v))
    missing = [r[0] for r in rows if r[0] not in codes]
    if missing:
        sys.exit(f"waveform: not found in VCD: {missing}")

    fig, ax = plt.subplots(figsize=(16, 7.5), dpi=200)
    n = len(rows)
    ns = 1000.0  # VCD time is in ps
    for i, (lab, end, kind) in enumerate(rows):
        y = (n - 1 - i) * 1.4
        ch = hist.get(codes[lab], [])
        # value at t0, then every change inside the window
        pts = []
        cur = None
        for t, v in ch:
            if t <= t0:
                cur = v
            elif t < t1:
                pts.append((t, v))
        seg = [(t0, cur)] + pts + [(t1, None)]
        # drop zero-width steps (delta glitches inside one time step)
        clean = []
        for k, (t, v) in enumerate(seg):
            if k + 1 < len(seg) and seg[k + 1][0] == t and v is not None:
                continue
            if clean and v == clean[-1][1] and v is not None:
                continue
            clean.append((t, v))
        seg = clean
        ax.text(t0 / ns - 3, y + 0.4, lab, ha="right", va="center", family="monospace", fontsize=10)
        for (ta, va), (tb, _) in zip(seg, seg[1:]):
            xa, xb = ta / ns, tb / ns
            if kind == "bit":
                lvl = 0.8 if va == "1" else 0.0
                col = "red" if va not in ("0", "1") else "black"
                ax.plot([xa, xb], [y + lvl, y + lvl], color=col, lw=1.2)
                if tb != t1:
                    ax.plot([xb, xb], [y, y + 0.8], color="black", lw=1.2)
            else:
                txt = ""
                if va is not None and "x" not in va:
                    num = int(va, 2)
                    txt = STATES.get(num, str(num)) if kind == "state" else f"{num:02X}"
                col = "red" if (va is None or "x" in va) else "black"
                d = min(0.8, (xb - xa) / 2)
                ax.plot([xa, xa + d, xb - d, xb], [y + 0.4, y + 0.8, y + 0.8, y + 0.4], color=col, lw=1)
                ax.plot([xa, xa + d, xb - d, xb], [y + 0.4, y, y, y + 0.4], color=col, lw=1)
                if xb - xa > 6:
                    ax.text((xa + xb) / 2, y + 0.4, txt if txt else "x", ha="center", va="center",
                            family="monospace", fontsize=8, color=col)
    ax.set_xlim(t0 / ns - 1, t1 / ns + 1)
    ax.set_ylim(-0.5, n * 1.4)
    ax.set_yticks([])
    ax.set_xlabel("time (ns), 10 ns clock")
    for s in ("top", "right", "left"):
        ax.spines[s].set_visible(False)
    ax.grid(axis="x", color="#dddddd", lw=0.5)
    ax.set_title("NOVA-8 Eco, programs/memcopy.hex: last LD/ST pairs, HLT, then the gated clocks stop",
                 fontsize=11, loc="left")
    fig.subplots_adjust(left=0.12, right=0.99, top=0.94, bottom=0.08)
    fig.savefig(png)
    plt.close(fig)


def terminal(test_log, gls_log, counts, png):
    lines = ["$ make test"]
    log = open(test_log).read().splitlines()
    i = max(k for k, l in enumerate(log) if l.startswith("TEST SUMMARY"))
    lines += log[i - 1:]
    lines += ["", "$ grep -c '^PASS' sim/tb_*.log"]
    total = 0
    for l in open(counts):
        name, n, m = l.split()
        if name.startswith("tb_gls"):
            continue
        total += int(n)
        lines.append(f"sim/{name}.log:{n}")
    lines.append(f"# total: {total} checks passed")
    lines += ["", "$ make gls"]
    g = open(gls_log).read().splitlines()
    j = max(k for k, l in enumerate(g) if l.startswith("GLS SUMMARY"))
    lines += g[j - 1:]
    lines += ["", "$ grep -h 'lockstep' sim/tb_gls_*.log"]
    for p in PROGS:
        for l in open(f"sim/tb_gls_{p}.log"):
            if "lockstep compare" in l:
                lines.append(f"{p:<10}" + l.strip())

    font = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf", 26)
    lh = 34
    wmax = max(font.getlength(l) for l in lines)
    img = Image.new("RGB", (int(wmax) + 60, lh * len(lines) + 60), (30, 30, 30))
    dr = ImageDraw.Draw(img)
    for k, l in enumerate(lines):
        col = (220, 220, 220)
        if l.startswith("$"):
            col = (120, 200, 255)
        elif "PASS" in l:
            col = (140, 220, 140)
        elif "FAIL" in l:
            col = (255, 110, 110)
        dr.text((30, 30 + k * lh), l, font=font, fill=col)
    img.save(png)


def numbers(md):
    t = open(md).read().replace("\r", "")
    r = {}
    r["cells"] = int(re.search(r"\| total \(hierarchy\) \| (\d+) \|", t).group(1))
    r["ice_cpu"] = int(re.search(r"ice40 whole CPU.*?: (\d+) cells", t).group(1))
    r["ice_ram"] = int(re.search(r"ice40 data_ram alone: (\d+) cells", t).group(1))
    for line in t.splitlines():
        m = re.match(r"\| (\w+) \| (\d+) \| (\d+) \| (\d+) \| (\d+) \| (\d+) \| (\d+) \| (\d+) \| (\d+) \| same \|", line)
        if m and m.group(1) in PROGS:
            v = [int(x) for x in m.groups()[1:]]
            r[m.group(1)] = {"toggles": v[1], "ram": v[2], "clk": v[7]}
    return r


def bars(before_md, after_md, png):
    a, b = numbers(before_md), numbers(after_md)
    fig, axs = plt.subplots(1, 3, figsize=(16, 5), dpi=200)
    w = 0.38

    def grouped(ax, labels, va, vb, title, ylabel, log=False):
        x = range(len(labels))
        r1 = ax.bar([i - w / 2 for i in x], va, w, label="v1", color="#999999", edgecolor="black")
        r2 = ax.bar([i + w / 2 for i in x], vb, w, label="Eco", color="#4a7ab5", edgecolor="black")
        ax.set_xticks(list(x))
        ax.set_xticklabels(labels, fontsize=9)
        ax.set_title(title, fontsize=11)
        ax.set_ylabel(ylabel)
        if log:
            ax.set_yscale("log")
        for rr in (r1, r2):
            for bar in rr:
                ax.annotate(f"{int(bar.get_height())}", (bar.get_x() + bar.get_width() / 2, bar.get_height()),
                            ha="center", va="bottom", fontsize=7)
        ax.legend(fontsize=9)
        ax.grid(axis="y", color="#e5e5e5", lw=0.5)
        ax.set_axisbelow(True)

    grouped(axs[0], ["generic\n(hier total)", "ice40\nwhole CPU", "ice40\ndata_ram"],
            [a["cells"], a["ice_cpu"], a["ice_ram"]], [b["cells"], b["ice_cpu"], b["ice_ram"]],
            "Cells (Yosys 0.52)", "cells (log scale)", log=True)
    grouped(axs[1], PROGS, [a[p]["ram"] for p in PROGS], [b[p]["ram"] for p in PROGS],
            "RAM toggles, gate level, 400 cycles", "toggles")
    grouped(axs[2], PROGS, [a[p]["clk"] for p in PROGS], [b[p]["clk"] for p in PROGS],
            "Clock edges delivered to FFs, 400 cycles", "FF clock edges (log scale)", log=True)
    for ax in axs[1:]:
        plt.setp(ax.get_xticklabels(), rotation=30)
    fig.suptitle("NOVA-8 v1 vs Eco (toggles = relative switching proxy, not mW)", fontsize=12)
    fig.tight_layout()
    fig.savefig(png)
    plt.close(fig)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--tag", required=True, help="measure.sh tag whose logs to use")
    a = ap.parse_args()
    os.makedirs(OUT, exist_ok=True)
    d = f"eco/logs/measure_{a.tag}"
    waveform("eco/vcd/rtl_memcopy.vcd", 990000, 1240000, f"{OUT}/eco_waveform_memcopy.png")
    terminal(f"{d}/test.log", f"{d}/gls.log", f"{d}/counts.txt", f"{OUT}/eco_test_summary.png")
    bars("eco/results/v1_baseline.md", "eco/results/step4_alu_isolation.md", f"{OUT}/eco_before_after.png")
    print("wrote", ", ".join(sorted(os.listdir(OUT))))


if __name__ == "__main__":
    main()
