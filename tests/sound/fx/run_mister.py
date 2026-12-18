"""The MiSTer sound wrapper (rtl/mister/westerngun_sound.v) with the engine between its two
clocks: tests/sound/fx/tb_mister_sound.v. Every sample the engine makes reaches the audio
output once, in order, one each 192 kHz period, with no gap once started.

    python tests/sound/fx/run_mister.py [samples]      # default 600 (3.1 ms, the shot in it)

Needs Icarus Verilog (iverilog, vvp on PATH or in C:/iverilog/bin). Build output goes to
tests/build/fx_mister/ (not committed).
"""
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT))

from model.sound.fixed import gen                           # noqa: E402

BUILD = ROOT / "tests" / "build" / "fx_mister"
SOURCES = ([ROOT / "tests" / "sound" / "fx" / "tb_mister_sound.v", ROOT / "rtl" / "mister" / "westerngun_sound.v"]
           + [ROOT / "rtl" / "sound" / f"fx_{m}.v" for m in ("board", "core", "noise", "logic")])


def _tool(name):
    found = shutil.which(name)
    if found:
        return found
    win = Path("C:/iverilog/bin") / (name + ".exe")
    if win.exists():
        return str(win)
    raise SystemExit(f"{name} not found (Icarus Verilog)")


def main(argv):
    n = int(argv[0]) if argv else 600
    g = BUILD / "gen"
    gen.write(g)
    vvp = BUILD / "tb.vvp"
    subprocess.run([_tool("iverilog"), "-g2005", f"-DTB_SAMPLES={n}", "-I", str(g), "-I", str(ROOT / "rtl" / "sound"),
                    "-o", str(vvp)] + [str(s) for s in SOURCES], check=True)
    out = subprocess.run([_tool("vvp"), "-n", str(vvp)], capture_output=True, text=True)
    lines = [ln for ln in out.stdout.splitlines() if not ln.startswith("WARNING")]
    print("\n".join(lines[-12:]))
    if out.returncode or "PASS" not in lines:
        raise SystemExit("FAIL")


if __name__ == "__main__":
    main(sys.argv[1:])
