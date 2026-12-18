#!/usr/bin/env bash
# Synthesise the sound board on the fixed-point cores (rtl/sound/fx_board.v) alone for
# the DE10-nano (5CSEBA6U23I7) with Quartus 17.0 and print its ALMs, DSP blocks, M10Ks,
# the slow-corner Fmax and each core's resources. Writes the cores' memories first
# (python -m model.sound.fixed.gen). Build output goes to tests/build/fx_synth (not
# committed).
# Usage: bash tests/sound/fx/synth.sh [period_ns]   (default 8.0, 125 MHz)
#        Environment: QUARTUS_BIN as in scripts/build_mister_template.sh, PYTHON
set -e
PERIOD=${1:-8.0}
ROOT=$(cd "$(dirname "$0")/../../.." && (pwd -W 2>/dev/null || pwd))
PY=${PYTHON:-$(command -v python3 || command -v python)}
if [ -z "$QUARTUS_BIN" ] && [ -d /c/intelFPGA_lite/17.0/quartus/bin64 ]; then
    QUARTUS_BIN=/c/intelFPGA_lite/17.0/quartus/bin64
fi
[ -n "$QUARTUS_BIN" ] && PATH=$QUARTUS_BIN:$PATH
OUT=$ROOT/tests/build/fx_synth
GEN=$OUT/gen
rm -rf "$OUT"; mkdir -p "$GEN"
(cd "$ROOT" && "$PY" -m model.sound.fixed.gen "$GEN")
cd "$OUT"
{
    echo 'set_global_assignment -name FAMILY "Cyclone V"'
    echo 'set_global_assignment -name DEVICE 5CSEBA6U23I7'
    echo 'set_global_assignment -name TOP_LEVEL_ENTITY fx_synth_top'
    echo "set_global_assignment -name SEARCH_PATH $ROOT/rtl/sound"
    echo "set_global_assignment -name SEARCH_PATH $GEN"
    echo "set_global_assignment -name VERILOG_FILE $ROOT/tests/sound/fx/synth_top.v"
    for f in fx_board fx_core fx_logic fx_noise; do
        echo "set_global_assignment -name VERILOG_FILE $ROOT/rtl/sound/$f.v"
    done
    echo 'set_global_assignment -name SDC_FILE fx.sdc'
    echo 'set_global_assignment -name OPTIMIZATION_MODE "HIGH PERFORMANCE EFFORT"'
    for p in o ready_o pins_in rst_in step_in; do
        echo "set_instance_assignment -name VIRTUAL_PIN ON -to $p"
        echo "set_instance_assignment -name VIRTUAL_PIN ON -to $p[*]"
    done
} > fx.qsf
echo "create_clock -name clk -period $PERIOD [get_ports clk]" > fx.sdc
echo 'PROJECT_REVISION = "fx"' > fx.qpf
quartus_sh --flow compile fx > compile.log 2>&1 || { grep -m 20 "^Error" compile.log; exit 1; }
echo "== totals"
grep -h -E "Logic utilization|DSP Blocks|Total block memory bits|Total RAM Blocks" fx.fit.summary
echo "== Fmax (slow corner)"
grep -A4 "Slow 1100mV 100C Model Fmax Summary" fx.sta.rpt | grep MHz || true
grep -A4 "Slow 1100mV -40C Model Fmax Summary" fx.sta.rpt | grep MHz || true
grep "Worst-case.*slack" compile.log || true
echo "== by core (ALMs, M10Ks, DSPs)"
grep -E "^; +\|(fx_board|fx_core|fx_noise|fx_logic):" fx.fit.rpt \
  | awk -F';' '{n=$2; gsub(/^ +| +$/,"",n); a=$3; gsub(/ /,"",a); d=$13; gsub(/ /,"",d); r=$10; gsub(/ /,"",r); print n "  ALMs " a "  M10K " r "  DSP " d}' | head -40
