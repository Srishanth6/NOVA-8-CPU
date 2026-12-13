#!/bin/sh
# usage: eco/synth_flat_prog.sh <prog> [extra synth flags, e.g. -nofsm]
# flattened generic synth of nova8_top with programs/<prog>.hex in the ROM
p=$1; shift
R=""
for f in rtl/*.v; do R="$R read_verilog $f;"; done
yosys -q -p "$R chparam -set PROG_FILE \"programs/$p.hex\" nova8_top; synth -flatten -top nova8_top $*; tee -q -o /dev/stdout stat"
