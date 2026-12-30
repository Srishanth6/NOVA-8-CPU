#!/usr/bin/env bash
# Run the NOVA-8 Dual-Clock Mini-SoC SKY130 RTL-to-GDSII flow with LibreLane 3.1.1.
#
# Usage (from repository root):
#   bash soc/asic/run_flow.sh [run-tag]
#
# Run outputs go to soc/asic/runs/<tag>/ (gitignored).

set -euo pipefail

TAG=${1:-soc_sky130}
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

if [ -d "/workspace/asic_tools/mamba/envs/asic/bin" ]; then
  export PATH="/workspace/asic_tools/mamba/envs/asic/bin:$PATH"
fi

if [ -z "${PDK_ROOT:-}" ] && [ -d "/workspace/asic_tools/pdk/ciel/sky130/versions/18519922fbe66f4bb44388c662ab9bb1daa19f53" ]; then
  export PDK_ROOT="/workspace/asic_tools/pdk/ciel/sky130/versions/18519922fbe66f4bb44388c662ab9bb1daa19f53"
fi

RUN_DIR="$ROOT/soc/asic/runs/$TAG"

if command -v librelane >/dev/null 2>&1; then
  LL_CMD=(librelane)
else
  LL_CMD=(uvx --offline --from "librelane[tools]==3.1.1" librelane)
fi

"${LL_CMD[@]}" soc/asic/config.json --design-dir "$ROOT" --run-tag "$TAG" --overwrite --pdk-root "$PDK_ROOT"

echo ""
echo "Run finished. Results:"
echo "  GDS:     $ROOT/runs/$TAG/final/gds/nova8_axi_soc_top.gds"
echo "  metrics: $ROOT/runs/$TAG/final/metrics.json"
