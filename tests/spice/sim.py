"""Build and run WNR00001 test benches through the ngspice shared library.

A bench is the board (wnr00001.cir) with ideal +5 V / +15 V supplies on pins 3/4, a
load on pin 5, and each logic input driven by a TTL-like source (0.2 V / 3.4 V behind
50 ohm, standing in for the main board's gate outputs).
"""
from pathlib import Path

import numpy as np

from ngspice import NgSpice

HERE = Path(__file__).resolve().parent
VOL, VOH = 0.2, 3.4
INPUT_PINS = (6, 7, 8, 9, 10, 11, 12, 13)

_spice = None


def board_params() -> set:
    """Parameter names declared on the WNR00001 subcircuit (ngspice silently ignores
    unknown instance parameters, so every override is checked against this)."""
    txt = (HERE / "wnr00001.cir").read_text()
    start = txt.index(".subckt WNR00001")
    head = txt[start:txt.index("\n\n", start)]
    decl = head.split("params:", 1)[1].replace("\n+", " ")
    return {kv.split("=")[0] for kv in decl.split()}


def spice() -> NgSpice:
    global _spice
    if _spice is None:
        _spice = NgSpice()
        _spice.codemodels("digital")
    return _spice


def ttl_pwl(edges, idle=0, tstop=1.0):
    """PWL for a logic waveform. edges: list of (time, level 0/1); idle: level at t=0."""
    pts = [(0.0, idle)]
    lvl = idle
    for t, l in sorted(edges):
        if l == lvl:
            continue
        pts.append((t, lvl))
        pts.append((t + 20e-9, l))
        lvl = l
    pts.append((tstop, lvl))
    return " ".join(f"{t:.9g} {VOH if l else VOL}" for t, l in pts)


def pulses(starts, width, high=1):
    """Edges for pulses of `width` starting at each time in `starts` (level `high`)."""
    e = []
    for s in starts:
        e += [(s, high), (s + width, 1 - high)]
    return e


def bench(inputs: dict, params: dict | None = None, rload=10e3, tstop=0.3,
          tstep=5e-6, seed=1, extra="", analysis=None) -> str:
    """inputs: {pin: (edges, idle)} for the pins that move; others sit at idle 0."""
    params = params or {}
    unknown = set(params) - board_params()
    if unknown:
        raise ValueError(f"not parameters of WNR00001: {sorted(unknown)}")
    lines = [
        "* WNR00001 bench",
        f".include {(HERE / 'models.lib').as_posix()}",
        f".include {(HERE / 'wnr00001.cir').as_posix()}",
        "V3 p3 0 5",
        "V4 p4 0 15",
        f"RL p5 0 {rload}",
    ]
    for pin in INPUT_PINS:
        edges, idle = inputs.get(pin, ([], 0))
        lines.append(f"Vin{pin} d{pin} 0 PWL({ttl_pwl(edges, idle, tstop)})")
        lines.append(f"Rin{pin} d{pin} p{pin} 50")
    plist = " ".join(f"{k}={v}" for k, v in params.items())
    lines.append(f"Xb 0 0 p3 p4 p5 p6 p7 p8 p9 p10 p11 p12 p13 WNR00001 {plist}")
    lines.append(f".options seed={seed} method=gear reltol=1e-4")
    lines.append(analysis or f".tran {tstep} {tstop} 0 {tstep}")
    lines.append(extra)
    lines.append(".end")
    return "\n".join(lines)


def run(netlist: str, vectors) -> dict:
    s = spice()
    s.load(netlist)
    s.run()
    try:
        out = {"time": s.vec("time")}
    except KeyError:
        out = {"frequency": s.vec("frequency").real}
    for v in vectors:
        out[v] = s.vec(v)
    return out


def resample(res: dict, fs: float, names) -> tuple[np.ndarray, dict]:
    """Put SPICE's variable-step output on a uniform grid (linear interpolation)."""
    t = res["time"]
    tu = np.arange(0, t[-1], 1 / fs)
    return tu, {n: np.interp(tu, t, res[n]) for n in names}
