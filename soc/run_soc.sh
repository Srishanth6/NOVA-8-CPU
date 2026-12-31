#!/usr/bin/env bash
set -euo pipefail

if [ -d "/home/box/tools/oss-cad-suite/bin" ]; then
  export PATH="/home/box/tools/oss-cad-suite/bin:$PATH"
fi

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

mkdir -p soc/sim

RTL_FILES=(
  rtl/alu.v
  rtl/clock_gate.v
  rtl/data_ram.v
  rtl/instr_rom.v
  rtl/ir.v
  rtl/pc.v
  rtl/reg_file.v
  soc/rtl/nova8_soc_control.v
  soc/rtl/nova8_axi4lite_bridge.v
  soc/rtl/axi4lite_decoder.v
  soc/rtl/axi4lite_timer.v
  soc/rtl/nova8_soc_core.v
  soc/rtl/nova8_axi_soc_top.v
  soc/rtl/axi4lite_peripheral/cdc_sync.v
  soc/rtl/axi4lite_peripheral/async_fifo.v
  soc/rtl/axi4lite_peripheral/axi4lite_slave.v
  soc/rtl/axi4lite_peripheral/axi4lite_async_fifo_top.v
)

echo "============================================================"
echo "NOVA-8 + AXI4-Lite-Async-FIFO Dual-Clock Mini-SoC Verification"
echo "============================================================"

echo "[1/5] Assemble NOVA-8 SoC firmware (soc/programs/soc_echo.asm)"
python3 assembler.py soc/programs/soc_echo.asm -o soc/programs/soc_echo.hex

echo "[2/5] Verilator -Wall lint check"
verilator --lint-only -Wall --top-module nova8_axi_soc_top "${RTL_FILES[@]}"
echo "LINT: 0 warnings"

echo "[3/5] Verilator SVA end-to-end SoC simulation (4 clock ratios)"
if ! verilator --binary --assert --timing -j 0 \
  --Mdir soc/sim/obj_soc \
  --top-module tb_nova8_axi_soc \
  "${RTL_FILES[@]}" \
  soc/tb/axi4lite_sva_checker.sv \
  soc/tb/tb_nova8_axi_soc.sv \
  > soc/sim/verilator_build.log 2>&1; then
  cat soc/sim/verilator_build.log
  exit 1
fi

./soc/sim/obj_soc/Vtb_nova8_axi_soc +ratio=fast_to_slow +aclk_half=5.0  +pclk_half=13.5 | tee soc/sim/run_fast_to_slow.log
./soc/sim/obj_soc/Vtb_nova8_axi_soc +ratio=slow_to_fast +aclk_half=13.5 +pclk_half=5.0  | tee soc/sim/run_slow_to_fast.log
./soc/sim/obj_soc/Vtb_nova8_axi_soc +ratio=same_clk     +aclk_half=5.0  +pclk_half=5.0  | tee soc/sim/run_same_clk.log
./soc/sim/obj_soc/Vtb_nova8_axi_soc +ratio=extreme_8to1 +aclk_half=2.5  +pclk_half=20.0 | tee soc/sim/run_extreme_8to1.log

for f in soc/sim/run_fast_to_slow.log soc/sim/run_slow_to_fast.log soc/sim/run_same_clk.log soc/sim/run_extreme_8to1.log; do
  grep -q "^RESULT: PASS" "$f" || { echo "FAILED: $f"; exit 1; }
done

echo "[3b/5] Icarus Verilog directed tests for the AXI4-Lite FIFO peripheral"
PERIPH_RTL=(
  soc/rtl/axi4lite_peripheral/cdc_sync.v
  soc/rtl/axi4lite_peripheral/async_fifo.v
  soc/rtl/axi4lite_peripheral/axi4lite_slave.v
  soc/rtl/axi4lite_peripheral/axi4lite_async_fifo_top.v
)
for t in tb_soft_reset_gap tb_domain_reset tb_enable_tx_valid; do
  iverilog -g2012 -Wall -o soc/sim/${t}.vvp "${PERIPH_RTL[@]}" soc/tb/${t}.sv
  vvp soc/sim/${t}.vvp | tee soc/sim/${t}.log
  grep -q "SUMMARY: .* 0 failed" soc/sim/${t}.log || { echo "FAILED: ${t}"; exit 1; }
done

echo "[4/5] Icarus Verilog end-to-end SoC simulation"
iverilog -g2012 -Wall -o soc/sim/tb_soc.vvp "${RTL_FILES[@]}" soc/tb/tb_nova8_axi_soc_iverilog.v
vvp soc/sim/tb_soc.vvp | tee soc/sim/run_iverilog.log
grep -q "^RESULT: ALL TESTS PASSED" soc/sim/run_iverilog.log

echo "[5/5] Yosys synthesis check (nova8_axi_soc_top)"
yosys -q -l soc/sim/yosys_soc.log -p "read_verilog ${RTL_FILES[*]}; synth -top nova8_axi_soc_top; stat"
# stat lists every module, then a "design hierarchy" total that includes submodules
CELLS=$(awk '/=== design hierarchy ===/ {h=1; next} h && $2=="cells" {c=$1} END {print c}' soc/sim/yosys_soc.log)
LATCHES=$(grep -c '\$dlatch' soc/sim/yosys_soc.log || true)
FFS=$(awk '/^=== / {h=($0 ~ /design hierarchy/); if (h) s=0} h && $2 ~ /^\$_[AS]*DFF/ {s+=$1} END {print s+0}' soc/sim/yosys_soc.log)
echo "YOSYS: ${CELLS} cells | ${FFS} FFs | ${LATCHES} latches"

echo "============================================================"
echo "ALL MINI-SOC CHECKS PASSED"
echo "============================================================"
