# eco/ - NOVA-8 Eco measurement scripts

Run from the project root. Needs iverilog 12, yosys 0.52, python3 (no extra packages).

    sh eco/measure.sh <tag>         # everything: make test, make gls, make report,
                                    # ice40 synth, activity runs -> eco/results/<tag>.md
    sh eco/run_activity.sh [prog]   # only the activity runs
    python3 eco/toggle_count.py eco/vcd/gate_fib.vcd --start 20001 --split 3460000 --by-state --signals

Files:
- measure.sh         runs all checks and measurements for the current RTL
- step_summary.py    turns the outputs into eco/results/<tag>.md
- tb_activity.v      one CPU, one program, fixed 400-cycle window, VCD + enable and clock-edge counters + trace
- toggle_count.py    counts 0<->1 toggles per module from a VCD (reusable, see --help)
- run_activity.sh    RTL (x RAM), RTL (preloaded RAM) and hierarchical gate netlist per program,
                     diffs the RTL and gate traces, runs toggle_count.py
- make_ram_init.py   random RAM preload (seed 8) -> ram_init.hex
- add_ram_init.py    adds the same preload to a gate netlist (sim only)
- synth_flat_prog.sh flattened synth with a given program in the ROM
- make_figures.py    pictures for docs/screenshots/ (waveform, test summary, v1 vs Eco bars)
- whatif/            two throwaway RAM modules used only for synthesis what-ifs
- results/           one results file per Eco step (v1_baseline, step1..step4), plus the
                     two tries that were not kept (step4a without its own clock gate,
                     try_fsm_encoding)

Toggle counts are a relative proxy. Not power in mW.
