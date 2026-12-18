"""Check single blocks against their own SPICE benches (ngspice via tests/spice/sim.py).

    filters   each ringing filter clamped, released, clamped and released again, with a
              0.1 uF + 47 k load into a fixed mixer base: the output, sample by sample
    scream    the oscillator with switch B closed into a fixed mixer base, no noise:
              period, duty and switch B's output

The whole board is checked against the 56 reference features by check.py.

    python -m model.sound.perblock.check_blocks
"""
import json
import sys
from pathlib import Path

import numpy as np

from .. import blocks
from . import lm3900 as A
from .characterize_scream import bench as scream_bench
from .ringer import Ringer
from .scream import Scream

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tests" / "spice"))
import sim  # noqa: E402

RESULTS = Path(__file__).resolve().parent / "results"
FS = 192e3
MIX_B = 3.4317
# clamp schedule: clamped, released at 10 ms, clamped at 30 ms, released at 50 ms
EDGES = (0.010, 0.030, 0.050)
GROUND = {"fsl_a": 10e3, "fsr_b": 9330.0, "pon": 1770.0, "rock": 1710.0}


def filter_bench(c_outer, c_mid, r_ground):
    e = EDGES
    pwl = (f"0 0.2 {e[0]} 0.2 {e[0] + 2e-8} 3.4 {e[1]} 3.4 {e[1] + 2e-8} 0.2 "
           f"{e[2]} 0.2 {e[2] + 2e-8} 3.4 0.1 3.4")
    return f"""* one ringing filter
.include {(sim.HERE / 'models.lib').as_posix()}
VA vamp 0 15
VC vcc5 0 5
VM mix_b 0 {MIX_B}
Vq qd 0 PWL({pwl})
Rq qd q 50
D1 sum q D1S2075
R1 sum rm 100k
R2 rm out 100k
C1 sum cm {c_outer}
C2 cm out {c_outer}
C3 rm cm {c_mid}
RG cm 0 {r_ground}
RP vcc5 p 560k
X1 p sum out vamp 0 NORTON
Co out o1 0.1u
Ro o1 mix_b 47k
.options method=gear reltol=1e-4
.tran 1u 0.1 0 1u
.end"""


def check_filter(s, name):
    c_outer, c_mid = blocks.FILTERS[name]
    s.load(filter_bench(c_outer, c_mid, GROUND[name]))
    s.run()
    t_s, v_s = s.vec("time"), s.vec("out")
    f = Ringer(c_outer, c_mid, GROUND[name], 15.0, 1 / FS)
    f.start(1)
    n = int(0.1 * FS)
    out = np.empty(n)
    v_cap = f.vnow[4] - MIX_B                  # the load's capacitor, out side minus o1
    for k in range(n):
        t = k / FS
        clamp = int(t < EDGES[0] or EDGES[1] <= t < EDGES[2])
        i_in = (MIX_B + v_cap - out[k - 1]) / 47e3 if k else 0.0
        out[k] = f.step(clamp, A.held_output(i_in) if i_in > 0 else 0.0)[4]
        v_cap -= (MIX_B + v_cap - out[k]) / 47e3 / FS / 0.1e-6
    t = (np.arange(n) + 1) / FS
    ref = np.interp(t, t_s, v_s)
    # each phase, skipping the two samples at an edge (the step's alignment)
    bounds = (0.0, *EDGES, 0.1)
    phases = {}
    for a, b, what in zip(bounds, bounds[1:], ("clamped", "released", "clamped again", "released again")):
        m = (t > a + 2 / FS) & (t < b)
        d = out[m] - ref[m]
        phases[what] = {"max_err_v": float(np.abs(d).max()), "rms_err_v": float(np.sqrt(np.mean(d ** 2))),
                        "spice_range_v": [float(ref[m].min()), float(ref[m].max())]}
    return phases


def check_scream(s):
    s.load(scream_bench())
    s.run()
    t, o, b = s.vec("time"), s.vec("scr_out"), s.vec("sw_b_out")
    m = t > 0.01
    up = np.nonzero((o[:-1] < 7) & (o[1:] >= 7) & m[:-1])[0]
    spice = {"period_us": float(np.mean(np.diff(t[up])) * 1e6), "duty": float(np.mean(o[m] > 7)),
             "sw_b_out_rms_v": float(np.std(np.interp(np.arange(0.01, t[-1], 1 / FS), t, b)))}
    g = Scream(1 / FS)
    g.start(7.85, MIX_B)
    n = int(t[-1] * FS)
    o_m, b_m = np.empty(n), np.empty(n)
    for k in range(n):
        b_m[k] = g.step(7.85, True, MIX_B)
        o_m[k] = g.out
    tm = (np.arange(n) + 1) / FS
    m = tm > 0.01
    up = np.nonzero((o_m[:-1] < 7) & (o_m[1:] >= 7) & m[:-1])[0]
    tc = tm[up] + (7 - o_m[up]) / (o_m[up + 1] - o_m[up]) / FS
    model = {"period_us": float(np.mean(np.diff(tc)) * 1e6), "duty": float(np.mean(o_m[m] > 7)),
             "sw_b_out_rms_v": float(np.std(b_m[m]))}
    return {"spice": spice, "model": model}


def main():
    s = sim.spice()
    res = {"filters": {n: check_filter(s, n) for n in GROUND}, "scream": check_scream(s)}
    RESULTS.mkdir(exist_ok=True)
    (RESULTS / "blocks.json").write_text(json.dumps(res, indent=1))
    for n, ph in res["filters"].items():
        print(n, "  ".join(f"{k}: max {v['max_err_v']:.3f} V rms {v['rms_err_v']:.4f} V" for k, v in ph.items()))
    sc = res["scream"]
    print("scream", "  ".join(f"{k}: SPICE {sc['spice'][k]:.4g} model {sc['model'][k]:.4g}" for k in sc["spice"]))


if __name__ == "__main__":
    main()
