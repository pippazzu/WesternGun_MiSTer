"""Reduce results/features/*.json to the key numbers per sound and their tolerances.

Writes results/summary.json and results/summary.md (Markdown table).

Tolerance per feature = max(floor, 3 x measured spread), where the spread is
  - deterministic scenarios: |default - reltol 1e-3 run| (solver sensitivity);
  - noisy scenarios (shot, scream): max - min over the three noise seeds.
Floors: frequency 1 %, level 0.5 dB, time 5 %, band power share 0.03 (absolute).
"""
import json
import math
from pathlib import Path

RES = Path(__file__).resolve().parent / "results"
FEAT = RES / "features"

FLOOR = {"hz": ("rel", 0.01), "v": ("db", 0.5), "s": ("rel", 0.05), "share": ("abs", 0.03),
         "q": ("rel", 0.02), "ohms": ("db", 0.5)}


def load(name):
    return json.loads((FEAT / f"{name}.json").read_text())


def get(d, path):
    for k in path:
        d = d[k]
    return d


def tol(kind, values):
    """values: the default value(s) plus the comparison value(s)."""
    mode, floor = FLOOR[kind]
    vals = [v for v in values if v is not None]
    if len(vals) < 2 or any(isinstance(v, float) and math.isnan(v) for v in vals):
        return mode, floor
    lo, hi = min(vals), max(vals)
    if mode == "rel":
        mid = abs(sum(vals) / len(vals)) or 1
        return mode, max(floor, 3 * (hi - lo) / mid)
    if mode == "db":
        if lo <= 0:
            return mode, floor
        return mode, max(floor, 3 * 20 * math.log10(hi / lo))
    return mode, max(floor, 3 * (hi - lo))


# (sound, scenario, label, path inside "features", kind)
ROWS = [
    ("Footsteps L", "footsteps_left", "filter A ring frequency", ["filter_a", "freq_hz"], "hz"),
    ("Footsteps L", "footsteps_left", "filter A decay tau", ["filter_a", "tau_s"], "s"),
    ("Footsteps L", "footsteps_left", "filter A ring peak", ["filter_a", "peak_v"], "v"),
    ("Footsteps L", "footsteps_left", "filter B ring frequency", ["filter_b", "freq_hz"], "hz"),
    ("Footsteps L", "footsteps_left", "filter B decay tau", ["filter_b", "tau_s"], "s"),
    ("Footsteps L", "footsteps_left", "filter B ring peak", ["filter_b", "peak_v"], "v"),
    ("Footsteps L", "footsteps_left", "pin 5 peak RMS (5 ms)", ["out", "p5", "envelope", "peak_rms_v"], "v"),
    ("Footsteps R", "footsteps_right", "filter A ring frequency", ["filter_a", "freq_hz"], "hz"),
    ("Footsteps R", "footsteps_right", "filter A decay tau", ["filter_a", "tau_s"], "s"),
    ("Footsteps R", "footsteps_right", "filter A ring peak", ["filter_a", "peak_v"], "v"),
    ("Footsteps R", "footsteps_right", "filter B ring frequency", ["filter_b", "freq_hz"], "hz"),
    ("Footsteps R", "footsteps_right", "filter B decay tau", ["filter_b", "tau_s"], "s"),
    ("Footsteps R", "footsteps_right", "filter B ring peak", ["filter_b", "peak_v"], "v"),
    ("Footsteps R", "footsteps_right", "pin 5 peak RMS (5 ms)", ["out", "p5", "envelope", "peak_rms_v"], "v"),
    ("Pon", "pon", "ring frequency", ["release", "freq_hz"], "hz"),
    ("Pon", "pon", "decay tau", ["release", "tau_s"], "s"),
    ("Pon", "pon", "ring peak (filter output)", ["release", "peak_v"], "v"),
    ("Pon", "pon", "pin 5 peak RMS (5 ms)", ["out", "p5", "envelope", "peak_rms_v"], "v"),
    ("Pon", "pon", "pin 5 time to -6 dB", ["out", "p5", "envelope", "t_minus6db_s"], "s"),
    ("Rock", "rock", "ring frequency", ["release", "freq_hz"], "hz"),
    ("Rock", "rock", "decay tau", ["release", "tau_s"], "s"),
    ("Rock", "rock", "ring peak (filter output)", ["release", "peak_v"], "v"),
    ("Rock", "rock", "pin 5 peak RMS (5 ms)", ["out", "p5", "envelope", "peak_rms_v"], "v"),
    ("Shot", "shot", "IC6 pulse width", ["gate_width_s"], "s"),
    ("Shot", "shot", "ENV peak", ["env_peak_v"], "v"),
    ("Shot", "shot", "ENV time to 90 %", ["env_t90_s"], "s"),
    ("Shot", "shot", "ENV at 100 ms", ["env_at_ms", "100"], "v"),
    ("Shot", "shot", "ENV decay tau", ["env_decay_tau_s"], "s"),
    ("Shot", "shot", "pin 5 peak RMS (20 ms)", ["out", "p5", "envelope", "peak_rms_v"], "v"),
    ("Shot", "shot", "pin 5 RMS at 50 ms", ["out", "p5", "rms_at_ms", "50"], "v"),
    ("Shot", "shot", "pin 5 RMS at 90 ms", ["out", "p5", "rms_at_ms", "90"], "v"),
    ("Shot", "shot", "pin 5 time to -20 dB", ["out", "p5", "envelope", "t_minus20db_s"], "s"),
    ("Shot", "shot", "pin 5 spectral centroid", ["out", "p5", "spectrum", "centroid_hz"], "hz"),
    ("Scream", "scream", "IC7 pulse width", ["gate_width_s"], "s"),
    ("Scream", "scream", "oscillator frequency", ["oscillator", "freq_hz"], "hz"),
    ("Scream", "scream", "oscillator duty", ["oscillator", "duty"], "share"),
    ("Scream", "scream", "pin 5 peak RMS (10 ms)", ["out", "p5", "envelope", "peak_rms_v"], "v"),
    ("Scream", "scream", "pin 5 spectral centroid", ["out", "p5", "spectrum", "centroid_hz"], "hz"),
    ("Cactus", "cactus", "pin 5 peak RMS (5 ms)", ["out", "p5", "envelope", "peak_rms_v"], "v"),
    ("Cactus", "cactus", "pin 5 spectral centroid", ["out", "p5", "spectrum", "centroid_hz"], "hz"),
    ("Mute", "mute", "pin 5 peak RMS, pon muted", ["out", "p5", "envelope", "peak_rms_v"], "v"),
]

AC_ROWS = [
    ("Filters (AC)", f"{vr} {lab}", ["filters", vr, key], kind)
    for vr, name in (("vr4", "L-A"), ("vr3", "L-B"), ("vr2", "R-A"), ("vr1", "R-B"), ("vr5", "pon"), ("vr6", "rock"))
    for lab, key, kind in ((f"{name} f0", "f0_hz", "hz"), (f"{name} Q", "q", "q"))
] + [
    ("Mixer (AC)", "base current -> pin 5, peak", ["mixer_from_base_current", "p5", "peak_ohms"], "ohms"),
    ("Mixer (AC)", "low -3 dB corner", ["mixer_from_base_current", "p5", "f_low_3db_hz"], "hz"),
    ("Mixer (AC)", "high -3 dB corner", ["mixer_from_base_current", "p5", "f_high_3db_hz"], "hz"),
]


def fmt(v, kind):
    if v is None:
        return "–"
    if isinstance(v, float) and math.isnan(v):
        return "nan"
    if kind == "hz":
        return f"{v:.1f} Hz"
    if kind == "s":
        return f"{v * 1e3:.2f} ms"
    if kind == "v":
        return f"{v:.3f} V"
    if kind == "ohms":
        return f"{v / 1e3:.1f} kΩ"
    return f"{v:.3f}"


def fmt_tol(mode, t):
    return {"rel": f"±{t * 100:.1f} %", "db": f"±{t:.2f} dB", "abs": f"±{t:.3f}"}[mode]


def main():
    out, lines = [], []
    alts = ["amp15_0", "ic3_5_0", "sw15_1", "c_mixc_base_1"]
    lines.append("| Sound | Feature | Reference | Tolerance | LM3900s on +5 V | IC3 on +15 V | MM5616 on +15 V | 0.022 µF on base |")
    lines.append("|---|---|---|---|---|---|---|---|")
    cache = {}
    for sound, sc, label, path, kind in ROWS:
        d = cache.setdefault(sc, load(sc))
        defaults = [get(e["features"], path) for e in d["default"]]
        ref = defaults[0]
        cmp_ = defaults[1:] if len(defaults) > 1 else (
            [get(d["solver_reltol_1e-3"]["features"], path)] if "solver_reltol_1e-3" in d else [])
        mode, t = tol(kind, [ref] + cmp_)
        alt_v = {a: get(d[f"alt_{a}"]["features"], path) if f"alt_{a}" in d else None for a in alts}
        out.append({"sound": sound, "scenario": sc, "feature": label, "path": path, "kind": kind,
                    "reference": ref, "spread_values": cmp_, "tolerance": {"mode": mode, "value": t},
                    "alternatives": alt_v})
        lines.append(f"| {sound} | {label} | {fmt(ref, kind)} | {fmt_tol(mode, t)} | "
                     + " | ".join(fmt(alt_v[a], kind) for a in alts) + " |")
    ac = load("ac")
    for sound, label, path, kind in AC_ROWS:
        ref = get(ac["default"], path)
        mode, t = FLOOR[kind]
        alt_v = {a: get(ac[f"alt_{a}"], path) for a in alts if f"alt_{a}" in ac}
        out.append({"sound": sound, "scenario": "ac", "feature": label, "path": path, "kind": kind,
                    "reference": ref, "tolerance": {"mode": mode, "value": t}, "alternatives": alt_v})
        lines.append(f"| {sound} | {label} | {fmt(ref, kind)} | {fmt_tol(mode, t)} | "
                     + " | ".join(fmt(alt_v.get(a), kind) for a in alts) + " |")
    (RES / "summary.json").write_text(json.dumps(out, indent=1))
    (RES / "summary.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"wrote {RES / 'summary.md'} ({len(lines) - 2} features)")


if __name__ == "__main__":
    main()
