"""The Verilog board (rtl/sound/fx_board.v) against the fixed-point twin
(model/sound/fixed/board.py), sample by sample: every core's output ports, bit for bit.

    python tests/sound/fx/run.py board shot 0.05     # a scenario's start (seconds)
    python tests/sound/fx/run.py board shot          # the whole scenario
    python tests/sound/fx/run.py ac                  # the small-signal pulses (check.py's)
    python tests/sound/fx/run.py ac mixer 0.01       # one of them (a filter or mixer), 10 ms
    python tests/sound/fx/run.py cycles shot         # clocks per sample in the Verilog

Needs Icarus Verilog (iverilog, vvp on PATH or in C:/iverilog/bin). Build output goes to
tests/build/fx/ (not committed). Prints the first differing sample and port, if any.
"""
import os
import shutil
import subprocess
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT))

from model.sound import check as C                          # noqa: E402
from model.sound.board import pin_levels                    # noqa: E402
from model.sound.fixed import gen                           # noqa: E402
from model.sound.fixed.board import CORES, Board            # noqa: E402
from model.sound.fixed.isa import FI, W                     # noqa: E402

BUILD = ROOT / "tests" / "build" / "fx"
RTL = ROOT / "rtl" / "sound"
SOURCES = [ROOT / "tests" / "sound" / "fx" / "tb_fx_board.v"] + [RTL / f"fx_{m}.v" for m in ("board", "core", "noise", "logic")]


def _tool(name):
    found = shutil.which(name)
    if found:
        return found
    win = Path("C:/iverilog/bin") / (name + ".exe")
    if win.exists():
        return str(win)
    raise SystemExit(f"{name} not found (Icarus Verilog)")


def _signed(v, bits=W):
    return v - (1 << bits) if v >> (bits - 1) else v


def simulate(name, pins_rows, noise, probes=None, pins0=0):
    """Run the Verilog board: [[ports...] per sample], [clocks per sample]."""
    d = BUILD / name
    g = d / "gen"
    gen.write(g, pins=pins0)
    vvp = d / "board.vvp"
    subprocess.run([_tool("iverilog"), "-g2005", "-DFX_CHECK_WRITES", "-I", str(g), "-I", str(RTL),
                    "-o", str(vvp)] + [str(s) for s in SOURCES], check=True)
    (d / "pins.hex").write_text("".join(f"{p:02x}\n" for p in pins_rows))
    args = [_tool("vvp"), "-n", str(vvp), f"+N={len(pins_rows)}", f"+PINS={(d / 'pins.hex').as_posix()}",
            f"+OUT={(d / 'out.txt').as_posix()}"]
    if noise:
        args.append("+NOISE")
    if probes is not None:
        (d / "probes.hex").write_text("".join(f"{p:026x}\n" for p in probes))
        args.append(f"+PROBES={(d / 'probes.hex').as_posix()}")
    out = subprocess.run(args, capture_output=True, text=True)
    if "two writes" in out.stdout or out.returncode:
        print(out.stdout[-2000:], out.stderr[-2000:])
        raise SystemExit("simulation failed")
    rows, cycles = [], []
    for line in (d / "out.txt").read_text().split("\n"):
        if line.strip():
            f = line.split()
            rows.append([_signed(int(x, 16)) for x in f[:-1]])
            cycles.append(int(f[-1]))
    return rows, cycles


def port_names(board):
    return [(c, n) for c in CORES for n in board.progs[c].out_ports]


def twin(mp, pins, n, probe=None):
    """The twin's output ports over n samples (probe: [(mixer A, filter or None)])."""
    levels0 = {pin: pins[pin][0] for pin in pins}
    b = Board(mp, levels0)
    names = port_names(b)
    rows = []
    for k in range(n):
        a, f = probe[k] if probe else (0.0, None)
        b.step({pin: pins[pin][k] for pin in pins}, probe=a, probe_filter=f)
        rows.append([b.out[nm] for _, nm in names])
    return rows, names


def pins_byte(pins, k):
    return sum(int(bool(pins[6 + i][k])) << i for i in range(8))


def compare(tag, hw, tw, names):
    n = min(len(hw), len(tw))
    for k in range(n):
        if hw[k] != tw[k]:
            bad = [(names[j], hw[k][j], tw[k][j]) for j in range(len(names)) if hw[k][j] != tw[k][j]]
            print(f"{tag}: sample {k} differs: {bad[:6]}")
            return False
    print(f"{tag}: {n} samples, {n * len(names)} values, all identical")
    return True


def board(scenario, tstop=None):
    inputs, t_end, _, _ = C.reference.SCENARIOS[scenario][0]()
    pp = C.reference.params()
    noisy = scenario in C.reference.NOISY
    if not noisy:
        pp["noise_na"] = 0
    mp = C.params_from_spice(pp)
    t = np.arange(0, min(t_end, tstop or t_end), 1 / mp.fs)
    pins = pin_levels(inputs, t)
    rows = [pins_byte(pins, k) for k in range(len(t))]
    hw, cycles = simulate(scenario, rows, noisy, pins0=rows[0])
    tw, names = twin(mp, pins, len(t))
    ok = compare(scenario, hw, tw, names)
    c = np.array(cycles)
    print(f"{scenario}: clocks a sample mean {c.mean():.0f}, max {c.max()}, over 621: {int((c > 621).sum())}")
    return ok


def ac(only=None, tstop=0.05):
    """check.small_signal's pulses: each filter alone is a core of its own and is pulsed
    with the whole board at rest (the other blocks do not depend on it within a step: its
    output reaches them a sample later or not at all), and the mixer through its base.
    only: one filter's name or "mixer"; tstop: each response's length (seconds)."""
    mp = C.params_from_spice(C.reference.params())
    mp.noise_density = 0.0
    fs = mp.fs
    idle = {pin: np.zeros(1, bool) for pin in range(6, 14)}
    ok = True
    n = int(tstop * fs)
    cases = [(f, 1e-7, n) for f in gen.FILTERS] + [(None, 1e-6, n)]
    cases = [c for c in cases if only in (None, c[0] or "mixer")]
    for f, amp, n in cases:
        probe = [(amp if k == 0 else 0.0, f) for k in range(n)]
        word = []
        for a, ff in probe:
            if ff is None:
                word.append((round(a * 2.0 ** FI) & ((1 << 52) - 1)) << 52)
            else:
                v = round(a * 2.0 ** FI) & ((1 << 48) - 1)        # as board.step's probe_<f>
                word.append(((gen.FILTERS.index(ff) + 1) << 48) | v)
        pins = {pin: np.zeros(n, bool) for pin in range(6, 14)}
        hw, _ = simulate(f"ac_{f or 'mixer'}", [0] * n, False, probes=word)
        tw, names = twin(mp, pins, n, [(a, ff) for a, ff in probe])
        ok &= compare(f"ac {f or 'mixer'}", hw, tw, names)
    return ok


def main(argv):
    if not argv or argv[0] not in ("board", "ac", "cycles"):
        print(__doc__)
        return 2
    if argv[0] == "board":
        return 0 if board(argv[1], float(argv[2]) if len(argv) > 2 else None) else 1
    if argv[0] == "ac":
        return 0 if ac(argv[1] if len(argv) > 1 else None,
                       float(argv[2]) if len(argv) > 2 else 0.05) else 1
    return 0 if board(argv[1], float(argv[2]) if len(argv) > 2 else None) else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
