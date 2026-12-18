"""Check the per-block model against the SPICE reference features.

The same scenarios, analysis and tolerances as the stepped model's check
(model/sound/check.py, tests/spice/results/summary.json); only the board differs.
Small-signal features: the ringing filters' impulse responses in their normal region
(a test current into the inverting input), and the mixer's from a test current into
the base with the whole board at rest (shot and scream blocks attached).

    python -m model.sound.perblock.check                 # all scenarios
    python -m model.sound.perblock.check pon rock        # some scenarios
    python -m model.sound.perblock.check --report        # rebuild the report

Writes model/sound/perblock/results/<scenario>.json and check.md.
"""
import json
import sys
from pathlib import Path

import numpy as np

from .. import blocks
from .. import check as C
from ..board import filter_supply
from .. import parts as P
from .board import Board, run
from .ringer import Ringer

RESULTS = Path(__file__).resolve().parent / "results"
IDLE = {pin: False for pin in range(6, 14)}


def impulse(step, read, amplitude, n):
    """Response to a one-sample test current, minus the response without it."""
    y = np.empty((2, n))
    for k, a in enumerate((amplitude, 0.0)):
        sim = step()
        for i in range(n):
            y[k, i] = read(sim(a if i == 0 else 0.0))
    return y[0] - y[1]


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
            return lambda a: f.step(0, 0.0, -a)
        y = impulse(filt, lambda v: v[4], amp, int(1.0 * fs))
        f0, h0, f_lo, f_hi = C.features.resonance(*C.transfer(y, amp, fs))
        out["filters"][vr] = {"f0_hz": f0, "q": f0 / (f_hi - f_lo), "peak_ohms": h0}

    def board():
        b = Board(p)
        return lambda a: b.step(IDLE, probe=a)
    y = impulse(board, lambda o: o["p5"], amp, int(0.5 * fs))
    _, h0, f_lo, f_hi = C.features.resonance(*C.transfer(y, amp, fs, 30000.0))
    out["mixer_from_base_current"] = {"p5": {"peak_ohms": h0, "f_low_3db_hz": f_lo, "f_high_3db_hz": f_hi}}
    return out


def main(argv):
    RESULTS.mkdir(exist_ok=True)
    if "--report" not in argv:
        names = [a for a in argv if not a.startswith("--")] or ["ac"] + sorted({r["scenario"] for r in C.SUMMARY} - {"ac"})
        for name in names:
            feats = small_signal() if name == "ac" else C.run_scenario(name, run=run)
            (RESULTS / f"{name}.json").write_text(json.dumps(feats, indent=1, default=float))
            print(name, "done", flush=True)
    C.report(RESULTS)


if __name__ == "__main__":
    main(sys.argv[1:])
