#!/bin/sh
# Run the NOVA-8 SKY130 RTL-to-GDSII flow with LibreLane.
#
# Needs:
#   - LibreLane 3.1.1 with its tool wheels (pip install "librelane[tools]==3.1.1")
#   - the sky130A PDK (LibreLane/ciel downloads the version it expects on the first run)
#   - klayout on PATH for the layout picture (optional)
#
# Usage, from the repository root:
#   sh asic/run_flow.sh [run-tag]
#
# The run directory goes to asic/runs/<tag>/ (not committed).

set -e

TAG=${1:-sky130}
ROOT=$(cd "$(dirname "$0")/.." && pwd)

cd "$ROOT"
librelane asic/config.json --design-dir "$ROOT" --run-tag "$TAG" --overwrite

RUN=asic/runs/$TAG
echo
echo "Run finished. Results:"
echo "  GDS:     $RUN/final/gds/nova8_top.gds"
echo "  metrics: $RUN/final/metrics.json"

# layout picture of the final GDS (KLayout, batch mode)
if command -v klayout >/dev/null 2>&1; then
    PDK=${PDK_ROOT:-$HOME/.ciel}/sky130A
    if [ -f "$PDK/libs.tech/klayout/tech/sky130A.lyp" ]; then
        sed "s#/workspace/asic_tools/pdk/sky130A#$PDK#" asic/render_gds.rb > /tmp/nova8_render_gds.rb
        klayout -z -nc -r /tmp/nova8_render_gds.rb -rd gds="$RUN/final/gds/nova8_top.gds" \
            -rd out="$RUN/final/nova8_top_layout.png" -rd w=4000 -rd h=4000
        echo "  layout:  $RUN/final/nova8_top_layout.png"
    fi
fi
