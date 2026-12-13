#!/bin/sh
# NOVA-8 Eco: run every check and measurement for the current RTL.
# Run from the project root:  sh eco/measure.sh <tag>
# Writes eco/results/<tag>.md (small, kept in git) and logs in eco/logs/.
#   1. make test  (all testbenches, counts PASS lines)
#   2. make gls   (gate-level lockstep sim of all 7 programs)
#   3. synth/synth.ys (Yosys generic synth, hierarchical + flat, check),
#      reports go to eco/logs/measure_<tag>/ so the committed synth/*.txt
#      (made with Yosys 0.71 for v1) are not overwritten
#   4. synth_ice40 of the whole CPU and of data_ram alone
#   5. eco/run_activity.sh + eco/step_summary.py (toggles, clock edges)
set -e
TAG=${1:?usage: sh eco/measure.sh <tag>}
mkdir -p eco/results eco/logs
OUT=eco/logs/measure_$TAG
mkdir -p $OUT

make clean > /dev/null
if make test > $OUT/test.log 2>&1; then T=PASS; else T=FAIL; fi
if make gls  > $OUT/gls.log  2>&1; then G=PASS; else G=FAIL; fi
for f in sim/tb_*.log; do
    n=$(grep -c '^PASS' $f || true); m=$(grep -c '^FAIL' $f || true)
    echo "$(basename $f .log) $n $m"
done > $OUT/counts.txt
grep -h 'lockstep compare' sim/tb_gls_*.log > $OUT/lockstep.txt || true

sed "s#synth/nova8_#$OUT/nova8_#" synth/synth.ys > $OUT/synth.ys
yosys -q -l $OUT/report.log -p "script $OUT/synth.ys" > /dev/null
R=""
for f in rtl/*.v; do R="$R read_verilog $f;"; done
yosys -q -p "$R synth_ice40 -top nova8_top; tee -q -o $OUT/ice40_cpu.txt stat" > /dev/null
yosys -q -p "read_verilog rtl/data_ram.v; synth_ice40 -top data_ram; tee -q -o $OUT/ice40_ram.txt stat" > /dev/null

sh eco/run_activity.sh > $OUT/activity.log 2>&1
python3 eco/step_summary.py $TAG $T $G $OUT > eco/results/$TAG.md
cat eco/results/$TAG.md
