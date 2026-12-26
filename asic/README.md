# NOVA-8 on SKY130: RTL to GDSII

This folder has the LibreLane configuration and the signoff reports for the
SKY130 implementation of NOVA-8. The summary is in the main
[README](../README.md#sky130-rtl-to-gdsii-implementation).

## What was hardened

The top module is `nova8_top`, the full Eco CPU: control FSM, datapath, the
three clock gates, the 256 x 16 instruction ROM and the 256 x 8 data RAM.
There is no SRAM macro in this run, so Yosys builds the RAM from flip-flops
(2056 `edfxtp_1` cells in the final netlist, 2048 of them the RAM bits).

One setting matters here: `SYNTH_HIERARCHY_MODE` is `deferred_flatten`.
With the default (`flatten`) Yosys flattens before optimisation, sees the
constant ROM contents (`programs/program.hex`, the smoke test) and removes the
RAM locations that this one program never touches: only addresses 0-31 and
224-255 were left (512 RAM bits). Keeping the hierarchy until after synthesis
keeps the whole 256 x 8 RAM, so the layout is the CPU and not a version
specialised to one program. The cost is size: 4388 cells after synthesis
instead of 1575.

The clock gates are the RTL version from `rtl/clock_gate.v` (negative-edge
flip-flop + AND), not the library clock-gating cell. OpenSTA checks them as
clock gating checks, and CTS builds the clock tree through them.

## Tools

| Tool | Version |
|------|---------|
| LibreLane | 3.1.1 |
| Yosys (pyosys used by LibreLane) | 0.72 |
| OpenROAD | 815563c764 |
| OpenSTA | 3.1.0 |
| Magic | 8.3.706 |
| Netgen | 1.5.336 (LVS) |
| KLayout | 0.30.0 (picture), 0.30.14 (LibreLane DRC/XOR) |
| PDK | sky130A, open_pdks 18519922fbe66f4bb44388c662ab9bb1daa19f53, `sky130_fd_sc_hd` |

## Files

- `config.json`: LibreLane configuration (clock 20 ns, core utilisation 40 %)
- `run_flow.sh`: runs the flow from the repository root
- `render_gds.rb`: KLayout batch script that makes the layout picture
- `images/nova8_top_layout.png`: KLayout render of the final GDS
- `images/nova8_top_layout_zoom.png`: crop of the top-left corner of the same render
- `reports/`: signoff reports copied from the run
  - `metrics.json`, `metrics.csv`: all LibreLane metrics
  - `synthesis_stat.rpt`, `synthesis_check.rpt`: Yosys cell count and checks
  - `sta_summary.rpt`, `sta_fmax.rpt`, `sta_<corner>/`: post-PnR STA per corner
    (setup/hold slack, checks, power, top 3 paths)
  - `magic_drc.rpt`, `magic_drc.log`, `klayout_drc.json`: DRC
  - `netgen_lvs.rpt`, `netgen_lvs.log`: LVS
  - `antenna.rpt`: antenna check after detailed routing
  - `cell_count.rpt`: cells by master after filler insertion
  - `nova8_top.sdc`: constraints used for signoff STA
  - `resolved_config.json`: every LibreLane setting after defaults
- `gds/nova8_top.gds`: final GDSII (12.9 MB, not committed, made again by `run_flow.sh`)

## Reproduce

```
pip install "librelane[tools]==3.1.1"
sh asic/run_flow.sh
```
