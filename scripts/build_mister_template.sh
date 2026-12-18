#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Full MiSTer compile of the Template_MiSTer core (mister/WesternGun.qpf) with a
# local Quartus 17.0 (Lite is enough), the version MiSTer's template is made
# for. The project compiles in place, reading the board from rtl/
# (mister/files.qip). Opening mister/WesternGun.qpf in the Quartus
# GUI and pressing Compile gives the same RBF.
#
# Checks first that files.qip is current and that mister/sys/ is the pinned
# template (scripts/template_project.py --check), writes the P-ROM drafts as
# mister/westerngun_proms.hex (scripts/make_roms.py; they are built into the
# RBF), writes the sound board's engine memories (python -m model.sound.fixed.gen
# build/fx_gen: programs, tables, power-on state; they are built into the RBF),
# compiles, and fails on a failed compile, a P-ROM file Quartus did not
# read, or any negative slack. Writes
# build/release/YYYYMMDD/WesternGun_YYYYMMDD.rbf.
#
# Runs in Git Bash on Windows or bash on Linux.
# Usage: bash scripts/build_mister_template.sh
# Environment: QUARTUS_BIN (default /c/intelFPGA_lite/17.0/quartus/bin64 when
#              it exists, else quartus_sh on PATH), SEED (fitter seed, default 1),
#              PYTHON (default python3, else python)
set -e
ROOT=$(cd "$(dirname "$0")/.." && pwd)
PY=${PYTHON:-$(command -v python3 || command -v python)}
if [ -z "$QUARTUS_BIN" ] && [ -d /c/intelFPGA_lite/17.0/quartus/bin64 ]; then
    QUARTUS_BIN=/c/intelFPGA_lite/17.0/quartus/bin64
fi
[ -n "$QUARTUS_BIN" ] && PATH=$QUARTUS_BIN:$PATH
command -v quartus_sh >/dev/null || { echo "quartus_sh not found (set QUARTUS_BIN)" >&2; exit 1; }

"$PY" "$ROOT/scripts/template_project.py" --check
"$PY" "$ROOT/scripts/make_roms.py" --check
"$PY" "$ROOT/scripts/make_roms.py"
(cd "$ROOT" && "$PY" -m model.sound.fixed.gen build/fx_gen)

PRJ=$ROOT/mister
LOG=$ROOT/build/mister_template.log
mkdir -p "$ROOT/build"
cd "$PRJ"
rm -rf db incremental_db output_files
# --flow takes no --set: the seed goes into the .qsf first
: > "$LOG"
if [ -n "$SEED" ]; then quartus_sh --set "SEED=$SEED" WesternGun >> "$LOG" 2>&1; fi
quartus_sh --flow compile WesternGun >> "$LOG" 2>&1 || true
# quartus_sh --set writes the seed into the .qsf; put the tracked file back
git -C "$ROOT" checkout -- mister/WesternGun.qsf 2>/dev/null || true
grep -q "Full Compilation was successful" "$LOG" || { grep -m 20 "^Error" "$LOG"; echo "FAIL: see $LOG"; exit 1; }
if grep -i "westerngun_proms\|memory file" "$LOG" | grep -i "warning\|error" | grep -v "don't care"; then echo "FAIL: a memory file was not read whole"; exit 1; fi
grep "Worst-case.*slack" "$LOG" || true
if grep "Worst-case.*slack is -" "$LOG"; then echo "FAIL: negative slack"; exit 1; fi
STAMP=$(date +%Y%m%d)
OUT=$ROOT/build/release/$STAMP
mkdir -p "$OUT"
cp output_files/WesternGun.rbf "$OUT/WesternGun_$STAMP.rbf"
echo "PASS: $OUT/WesternGun_$STAMP.rbf"
