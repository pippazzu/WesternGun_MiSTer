"""Find, for each trimmed ringing filter, the trimmer value at which it starts to oscillate.

The manual says VR1/VR2 (right footsteps), VR5 (pon) and VR6 (rock) are turned until
"no oscillation occurs" with a long reverberation, i.e. just on the stable side of this
threshold. The threshold does not depend on how a particular board was set, so it is a
feature in its own right; the default trimmer setting is then derived from it.

Usage: python sweep_vr.py [amp15]   -> writes results/vr_sweep_amp15_<n>.json
"""
import json, sys
import numpy as np
from pathlib import Path
import sim, features as F
from reference import DEFAULTS

IC3_5 = DEFAULTS["ic3_5"]   # IC3's supply (trace U1), as in the reference

# trimmer: (input pin, idle level, output node, extra params so the release is the first edge)
FILTERS = {
    "vr1": (8, 1, "xb.fsr_b_out", {"ff1_ic": 1}),
    "vr2": (8, 1, "xb.fsr_a_out", {"ff1_ic": 0}),
    "vr5": (11, 0, "xb.pon_out", {}),
    "vr6": (13, 0, "xb.rock_out", {}),
}
T_REL = 0.0105   # footsteps: rising edge at 10.5 ms; pon/rock: 5 ms pulse ending at 10.5 ms
VALUES = [500, 1000, 2000, 3000, 4000, 5000, 7000, 10000]


def stimulus(pin, idle):
    if idle == 1:  # footsteps: low pulse, toggle on its rising edge
        return {pin: (sim.pulses([0.005], 0.0055, high=0), 1)}
    return {pin: (sim.pulses([0.0055], 0.005), 0)}


def measure(vr, value, amp15=1, dur=0.07):
    pin, idle, node, extra = FILTERS[vr]
    p = {"amp15": amp15, "ic3_5": IC3_5, "noise_na": 0, vr: value, **extra}
    r = sim.run(sim.bench(stimulus(pin, idle), p, tstop=T_REL + dur), [node])
    t, v = sim.resample(r, 200e3, [node])
    return F.ring(t, v[node], T_REL, dur=dur - 0.002)


def oscillates(f):
    # Stable: the envelope still falls between 50-60 % and 85-95 % of the 70 ms window
    # (by more than 5 %). Oscillating: it holds or grows (clipping limits it).
    # A ring that has fallen below 2 % of its peak is stable whatever the ratio says
    # (the ratio of two numerical-noise levels means nothing).
    return f["late_over_peak"] > 0.02 and f["mid_over_late"] < 1.05


# Search over the trimmer's whole useful range; both ends are checked first.
BRACKETS = {"vr1": (500, 10000), "vr2": (500, 10000), "vr5": (500, 10000), "vr6": (500, 10000)}
MARGIN = 1.2      # default setting: 20 % more resistance than the threshold ...
VR_MAX = 10000    # ... but a 10 k trimmer cannot go above 10 k


def bisect(vr, amp15=1, rel=0.02):
    lo, hi = BRACKETS[vr]
    assert oscillates(measure(vr, lo, amp15)), f"{vr} stable at {lo}"
    if oscillates(measure(vr, hi, amp15)):
        return hi, hi  # oscillates over the whole trimmer range
    while hi / lo > 1 + rel:
        mid = (lo * hi) ** 0.5
        if oscillates(measure(vr, round(mid), amp15)):
            lo = mid
        else:
            hi = mid
        print(vr, "bracket", round(lo), round(hi), file=sys.stderr, flush=True)
    return lo, hi


# Small-signal resonance of each filter in its released state: probe parameter,
# output node, extra parameters that put the filter's diode clamp off.
AC = {
    "vr1": ("ac_fsr_b", "xb.fsr_b_out", {"ff1_ic": 0}),
    "vr2": ("ac_fsr_a", "xb.fsr_a_out", {"ff1_ic": 1}),
    "vr3": ("ac_fsl_b", "xb.fsl_b_out", {"ff2_ic": 0}),
    "vr4": ("ac_fsl_a", "xb.fsl_a_out", {"ff2_ic": 1}),
    "vr5": ("ac_pon", "xb.pon_out", {}),
    "vr6": ("ac_rock", "xb.rock_out", {}),
}


def ac_resonance(vr, value=None, amp15=1, extra_params=None):
    """f0, Q (-3 dB bandwidth) and peak transimpedance (V/A) from a 1 A AC test current
    into the filter's - input. vr3/vr4 are the fixed 10 k resistors (value ignored)."""
    probe, node, extra = AC[vr]
    p = {"amp15": amp15, "ic3_5": IC3_5, "noise_na": 0, probe: 1, **extra, **(extra_params or {})}
    if value is not None and vr in FILTERS:
        p[vr] = value
    r = sim.run(sim.bench({}, p, analysis=".ac dec 2000 20 20000"), [node])
    f0, h0, f_lo, f_hi = F.resonance(r["frequency"], np.abs(r[node]))
    return {"f0_hz": f0, "q": f0 / (f_hi - f_lo), "peak_ohms": h0}


def thresholds(amp15=1):
    out = {}
    for vr in BRACKETS:
        lo, hi = bisect(vr, amp15)
        thr = (lo * hi) ** 0.5
        default = min(round(thr * MARGIN, -1), VR_MAX)
        out[vr] = {"threshold_ohms": round(thr), "bracket_ohms": [round(lo), round(hi)],
                   "default_ohms": default, "at_default": measure(vr, default, amp15),
                   "ac_at_default": ac_resonance(vr, default, amp15)}
        print(vr, out[vr], file=sys.stderr, flush=True)
    return out


if __name__ == "__main__" and "--thresholds" in sys.argv:
    res = thresholds(1)
    for fixed in ("vr3", "vr4"):
        res[fixed] = {"fixed_ohms": 10000, "ac": ac_resonance(fixed)}
    Path("results").mkdir(exist_ok=True)
    Path("results/vr_thresholds.json").write_text(json.dumps(res, indent=1))
    Path("results/trimmer_defaults.json").write_text(
        json.dumps({k: v["default_ohms"] for k, v in res.items() if "default_ohms" in v}, indent=1))
elif __name__ == "__main__":
    amp15 = int(sys.argv[1]) if len(sys.argv) > 1 else 1
    out = {}
    for vr in FILTERS:
        out[vr] = []
        for val in VALUES:
            f = measure(vr, val, amp15)
            out[vr].append({"ohms": val, **f})
            print(vr, val, {k: round(v, 4) for k, v in f.items()}, file=sys.stderr, flush=True)
    Path("results").mkdir(exist_ok=True)
    Path(f"results/vr_sweep_amp15_{amp15}.json").write_text(json.dumps(out, indent=1))
