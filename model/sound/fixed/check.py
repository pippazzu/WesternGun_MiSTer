"""Check the fixed-point twin against the SPICE reference features, and against the
floating-point per-block model.

The same scenarios, analysis and tolerances as model/sound/check.py; the board is the
cores' (board.py). Small-signal features: each filter's impulse response through its
probe input (a filter core alone, clamp open), and the mixer's through the base probe
with the whole board at rest (half the difference of a +1 uA and a -1 uA pulse:
small_signal says why).

    python -m model.sound.fixed.check                 # all scenarios
    python -m model.sound.fixed.check pon rock        # some scenarios
    python -m model.sound.fixed.check --report        # rebuild the report
    python -m model.sound.fixed.check --compare pon   # waveforms against the float model

Writes model/sound/fixed/results/<scenario>.json and check.md.
"""
import json
import sys
from pathlib import Path

import numpy as np

from .. import blocks
from .. import check as C
from ..board import filter_supply
from .. import parts as P
from ..perblock import board as FB
from ..perblock.check import IDLE, impulse
from ..perblock.ringer import Ringer
from . import asm, isa
from . import ringer as XR
from .board import Board, run
from .isa import FI, FV

RESULTS = Path(__file__).resolve().parent / "results"


def small_signal():
    p = C.params_from_spice(C.reference.params())
    p.noise_density = 0.0
    fs, amp = p.fs, 1e-7
    out = {"filters": {}}
    ground = {"vr4": ("fsl_a", 10e3), "vr3": ("fsl_b", 10e3), "vr2": ("fsr_a", p.trimmers["vr2"]),
              "vr1": ("fsr_b", p.trimmers["vr1"]), "vr5": ("pon", p.trimmers["vr5"]),
              "vr6": ("rock", p.trimmers["vr6"])}
    for vr, (name, rg) in ground.items():
        def filt():
            f = Ringer(*blocks.FILTERS[name], rg, filter_supply(p, name), 1 / fs)
            f.start(0)
            pr = asm.Prog(name)
            XR.emit(pr, name, f)
            pr.end()
            core = isa.Core(pr.finish())

            def step(a):
                o = {}
                core.run({f"clamp_{name}": 0, f"il_{name}": 0, f"probe_{name}": round(-a * 2.0 ** FI)}, o)
                return o[f"f_{name}"] * 2.0 ** -FV
            return step
        y = impulse(filt, lambda v: v, amp, int(1.0 * fs))
        f0, h0, f_lo, f_hi = C.features.resonance(*C.transfer(y, amp, fs))
        out["filters"][vr] = {"f0_hz": f0, "q": f0 / (f_hi - f_lo), "peak_ohms": h0}

    # The mixer's pulse is ten times the floating-point check's, and the response is half
    # the difference of a positive and a negative pulse. At 0.1 uA the cores' rounding
    # (a few 1e-8 V at pin 5) is a visible part of the response's tail. At 1 uA a single
    # pulse is no longer small enough: the floating-point model's low corner moves by
    # 0.25 %, and the cores' (whose solve takes one Newton update for so small a change,
    # its error second order in the change) by 0.7 %, past the tolerance. The symmetric
    # difference cancels every even-order term: the floating-point model then gives its
    # 0.1 uA features within 0.2 % (peak) and 0.03 % (corners).
    amp_m = 1e-6
    n = int(0.5 * fs)

    def board_run(a):
        b = Board(p)
        return np.array([b.step(IDLE, probe=a if i == 0 else 0.0)["p5"] for i in range(n)])
    y = (board_run(amp_m) - board_run(-amp_m)) / 2
    _, h0, f_lo, f_hi = C.features.resonance(*C.transfer(y, amp_m, fs, 30000.0))
    out["mixer_from_base_current"] = {"p5": {"peak_ohms": h0, "f_low_3db_hz": f_lo, "f_high_3db_hz": f_hi}}
    return out


def compare(name, tstop=None):
    """Largest differences between the twin's and the float model's probes."""
    inputs, t_end, vec, _ = C.reference.SCENARIOS[name][0]()
    pp = C.reference.params()
    if name not in C.reference.NOISY:
        pp["noise_na"] = 0
    mp = C.params_from_spice(pp)
    t_end = tstop or t_end
    a = FB.run(mp, inputs, t_end, probes=vec)
    b = run(mp, inputs, t_end, probes=vec)
    rows = {}
    for k in vec:
        d = np.abs(a[k] - b[k])
        rows[k] = (float(d.max()), float(np.sqrt(np.mean(d ** 2))), float(np.std(a[k])))
    return rows


def main(argv):
    RESULTS.mkdir(exist_ok=True)
    if "--compare" in argv:
        for name in [a for a in argv if not a.startswith("--")]:
            for k, (mx, rms, sig) in compare(name).items():
                print(f"{name:16s} {k:14s} max {mx:.3e} V  rms {rms:.3e} V  (signal rms {sig:.3f} V)")
        return
    if "--report" not in argv:
        names = [a for a in argv if not a.startswith("--")] or ["ac"] + sorted({r["scenario"] for r in C.SUMMARY} - {"ac"})
        for name in names:
            feats = small_signal() if name == "ac" else C.run_scenario(name, run=run)
            (RESULTS / f"{name}.json").write_text(json.dumps(feats, indent=1, default=float))
            print(name, "done", flush=True)
    C.report(RESULTS)


if __name__ == "__main__":
    main(sys.argv[1:])
