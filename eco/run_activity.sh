#!/bin/sh
# NOVA-8 Eco baseline: switching-activity runs for every test program.
# Run from the project root:  sh eco/run_activity.sh [prog ...]
#
# For each program:
#   rtl_<p>      RTL sim, RAM starts as x (like v1 tests)
#   rtlinit_<p>  RTL sim, RAM preloaded from eco/ram_init.hex
#   gate_<p>     hierarchical Yosys gate netlist, same RAM preload
# Traces of rtlinit and gate are diffed (must be identical), then
# eco/toggle_count.py counts toggles per module, split at the HLT time.
set -e
WINDOW=${WINDOW:-400}
PROGS=${*:-"smoke arith countdown memcopy fib branch misc"}
mkdir -p eco/vcd eco/logs eco/netlist eco/toggles
[ -f eco/ram_init.hex ] || python3 eco/make_ram_init.py
R=""
for f in rtl/*.v; do R="$R read_verilog $f;"; done
# Eco step 2 adds gated clocks; tb_activity.v then counts their edges too
G=""; [ -f rtl/clock_gate.v ] && G="-DGATED"
grep -q gclk_opr rtl/nova8_top.v && G="$G -DOPRGATE"

val() { grep "^$1 " "$2" | awk '{print $2}'; }

for p in $PROGS; do
    # RTL, x RAM and preloaded RAM
    for v in rtl rtlinit; do
        D=""; [ $v = rtlinit ] && D="-DRAMINIT"
        iverilog -g2012 -Wall $D $G -Ptb_activity.WINDOW=$WINDOW \
            -DPROGFILE=\"programs/$p.hex\" -DVCDFILE=\"eco/vcd/${v}_$p.vcd\" \
            -o eco/vcd/${v}_$p.vvp rtl/*.v eco/tb_activity.v 2> eco/logs/${v}_$p.iverilog.log
        vvp -n eco/vcd/${v}_$p.vvp 2>&1 | grep -v "conflict with an escaped" > eco/logs/${v}_$p.log
    done
    # gate netlist (hierarchy kept so toggles can be split per module)
    yosys -q -p "$R chparam -set PROG_FILE \"programs/$p.hex\" nova8_top; synth -top nova8_top; tee -q -o eco/netlist/gate_hier_$p.stat stat; write_verilog -noattr eco/netlist/gate_hier_$p.v"
    python3 eco/add_ram_init.py eco/netlist/gate_hier_$p.v eco/netlist/gate_hier_${p}_init.v eco/ram_init.hex > /dev/null
    iverilog -g2012 -DGATE $G -Ptb_activity.WINDOW=$WINDOW -DVCDFILE=\"eco/vcd/gate_$p.vcd\" \
        -o eco/vcd/gate_$p.vvp eco/netlist/gate_hier_${p}_init.v eco/tb_activity.v 2> eco/logs/gate_$p.iverilog.log
    vvp -n eco/vcd/gate_$p.vvp > eco/logs/gate_$p.log 2>&1

    # RTL vs gate must behave the same, cycle by cycle
    grep '^TRACE' eco/logs/rtlinit_$p.log > eco/logs/trace_rtlinit_$p.txt
    grep '^TRACE' eco/logs/gate_$p.log    > eco/logs/trace_gate_$p.txt
    grep '^TRACE' eco/logs/rtl_$p.log     > eco/logs/trace_rtl_$p.txt
    m1=$(diff eco/logs/trace_rtlinit_$p.txt eco/logs/trace_gate_$p.txt | grep -c '^<' || true)
    m2=$(diff eco/logs/trace_rtl_$p.txt eco/logs/trace_rtlinit_$p.txt | grep -c '^<' || true)

    for v in rtl rtlinit gate; do
        L=eco/logs/${v}_$p.log
        s=$(( $(val T_START $L) + 1 )); h=$(val T_HALT $L); e=$(val T_END $L)
        python3 eco/toggle_count.py eco/vcd/${v}_$p.vcd --start $s --split $h --end $e \
            --csv eco/toggles/${v}_$p.csv > eco/toggles/${v}_$p.txt
    done
    echo "$p: HLT_CYCLE=$(val HLT_CYCLE eco/logs/rtl_$p.log) gate=$(val HLT_CYCLE eco/logs/gate_$p.log) idle=$(val IDLE_IN_HALT eco/logs/rtl_$p.log) trace_mismatch(rtlinit-gate)=$m1 (rtl-rtlinit)=$m2"
done
