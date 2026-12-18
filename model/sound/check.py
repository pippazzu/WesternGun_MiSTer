"""Check the stepped model against the SPICE reference features.

Runs every SPICE scenario (same stimuli, same analysis code: tests/spice/reference.py
and features.py) through the model, and compares each feature listed in
tests/spice/results/summary.json with its tolerance. Small-signal features (filter
f0/Q, mixer transfer) come from impulse responses of the model at rest.

    python -m model.sound.check                 # all scenarios
    python -m model.sound.check pon rock        # some scenarios
    python -m model.sound.check --report        # rebuild the report from saved results

Writes model/sound/results/<scenario>.json and model/sound/results/check.md.
"""
import copy
import json
import math
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[2]
SPICE = ROOT / "tests" / "spice"
sys.path.insert(0, str(SPICE))
import features  # noqa: E402  (SPICE feature extraction)
import reference  # noqa: E402  (SPICE scenarios and their analysis)

from . import blocks  # noqa: E402
from . import parts as P  # noqa: E402
from .board import Board, Params, filter_supply, run  # noqa: E402

RESULTS = Path(__file__).resolve().parent / "results"
SUMMARY = json.loads((SPICE / "results" / "summary.json").read_text())


def params_from_spice(p: dict) -> Params:
    """Model parameters equivalent to a SPICE scenario's parameter set."""
    def ohms(v):
        v = str(v)
        return float(v[:-1]) * 1e3 if v.endswith("k") else float(v)
    trim = {k: ohms(p[k]) for k in ("vr1", "vr2", "vr5", "vr6", "vr7", "vr8")}
    return Params(amp15=bool(int(p["amp15"])), ic3_5=bool(int(p.get("ic3_5", 0))), sw15=bool(int(p["sw15"])),
                  c_mixc_base=bool(int(p["c_mixc_base"])), trimmers=trim,
                  ff_left_q=bool(int(p.get("ff2_ic", 0))), ff_right_q=bool(int(p.get("ff1_ic", 0))),
                  noise_density=P.NOISE_DENSITY if float(str(p["noise_na"]).rstrip("u") or 0) else 0.0)


def get(d, path):
    for k in path:
        d = d[k]
    return d


# ---- transient scenarios -------------------------------------------------------------

def run_scenario(name, seed=1, board=None, run=run):
    """A scenario's features. run: the model's simulation (the stepped model's by
    default); board: the stepped model's board class, if not its own."""
    inputs, tstop, vec, analyse = reference.SCENARIOS[name][0]()
    p = reference.params()
    if name not in reference.NOISY:
        p["noise_na"] = 0
    mp = params_from_spice(p)
    mp.seed = seed
    res = run(mp, inputs, tstop, probes=vec, **({"board": board} if board else {}))
    # analyse on the same 100 kHz grid as the SPICE features (tests/spice/reference.py)
    t, r = reference.sim.resample(res, 100e3, vec)
    return analyse(t, r)


# ---- small-signal features --------------------------------------------------------------

def impulse_response(circuit, set_input, read_output, amplitude, n, differential=False):
    """Response of a circuit at rest to a one-sample input pulse, minus its rest value.

    differential: minus the response of a copy of the circuit to no pulse, from the
    same start. For the twin, whose arithmetic holds it slightly off the stepped
    model's rest point, so that it drifts slowly from there through the long coupling
    time constants; the drift would swamp the response's low frequencies."""
    def run(c, a):
        rest = read_output(c)
        y = np.empty(n)
        for i in range(n):
            set_input(c, a if i == 0 else 0.0)
            c.step()
            y[i] = read_output(c) - rest
        return y
    if not differential:
        return run(circuit, amplitude)
    quiet = copy.deepcopy(circuit)
    return run(circuit, amplitude) - run(quiet, 0.0)


def transfer(y, amplitude, fs, fmax=20000.0):
    """|H(f)| = |FFT(y)| / amplitude for a one-sample pulse input (ohms for current in, volts
    out): the pulse's spectrum is amplitude * dt and the FFT sum is the integral / dt."""
    nfft = 1 << int(np.ceil(np.log2(len(y)))) + 2
    f = np.fft.rfftfreq(nfft, 1 / fs)
    h = np.abs(np.fft.rfft(y, nfft)) / amplitude
    m = (f > 10) & (f < fmax)
    return f[m], h[m]


def small_signal(board=Board, wrap=lambda block, circuit: circuit, differential=False):
    """wrap(block name, circuit) swaps the solver of a lone filter (the twin's);
    differential: see impulse_response."""
    p = params_from_spice(reference.params())
    fs = p.fs
    out = {"filters": {}}
    ground = {"vr4": ("fsl_a", 10e3), "vr3": ("fsl_b", 10e3), "vr2": ("fsr_a", p.trimmers["vr2"]),
              "vr1": ("fsr_b", p.trimmers["vr1"]), "vr5": ("pon", p.trimmers["vr5"]),
              "vr6": ("rock", p.trimmers["vr6"])}
    for vr, (name, rg) in ground.items():
        c = wrap(name, blocks.ringing_filter(1 / fs, name, rg, filter_supply(p, name)))
        mirror = c.value[f"{name}.mirror"]
        amp = 1e-7
        y = impulse_response(c, lambda c, a: c.set(**{f"{name}.mirror": mirror - a}),
                             lambda c: c.v(f"{name}.out"), amp, int(1.0 * fs), differential)
        f0, h0, f_lo, f_hi = features.resonance(*transfer(y, amp, fs))
        out["filters"][vr] = {"f0_hz": f0, "q": f0 / (f_hi - f_lo), "peak_ohms": h0}
    o = board(p).out
    amp = 1e-7
    y = impulse_response(o, lambda o, a: o.set(probe=a), lambda o: o.v("p5"), amp, int(0.5 * fs),
                         differential)
    _, h0, f_lo, f_hi = features.resonance(*transfer(y, amp, fs, 30000.0))
    out["mixer_from_base_current"] = {"p5": {"peak_ohms": h0, "f_low_3db_hz": f_lo, "f_high_3db_hz": f_hi}}
    return out


# ---- comparison --------------------------------------------------------------------------

def within(row, model_value):
    ref = row["reference"]
    mode, tol = row["tolerance"]["mode"], row["tolerance"]["value"]
    if ref is None or model_value is None:
        return ref is None and model_value is None, None
    if mode == "rel":
        d = (model_value - ref) / abs(ref)
        return abs(d) <= tol, f"{d * 100:+.1f} %"
    if mode == "db":
        if ref <= 0 or model_value <= 0:
            return False, "n/a"
        d = 20 * math.log10(model_value / ref)
        return abs(d) <= tol, f"{d:+.2f} dB"
    d = model_value - ref
    return abs(d) <= tol, f"{d:+.3f}"


def report(results=RESULTS):
    from summarize import fmt, fmt_tol  # tests/spice/summarize.py
    lines = ["| Sound | Feature | SPICE | Model | Difference | Tolerance | |", "|---|---|---|---|---|---|---|"]
    n_pass = n_all = 0
    for row in SUMMARY:
        path = results / f"{row['scenario']}.json"
        if not path.exists():
            continue
        feats = json.loads(path.read_text())
        try:
            mv = get(feats, row["path"])
        except (KeyError, TypeError):
            mv = None
        ok, diff = within(row, mv)
        n_all += 1
        n_pass += ok
        lines.append(f"| {row['sound']} | {row['feature']} | {fmt(row['reference'], row['kind'])} | "
                     f"{fmt(mv, row['kind'])} | {diff or '–'} | "
                     f"{fmt_tol(row['tolerance']['mode'], row['tolerance']['value'])} | {'pass' if ok else '**FAIL**'} |")
    text = f"{n_pass} of {n_all} features within tolerance.\n\n" + "\n".join(lines) + "\n"
    (results / "check.md").write_text(text, encoding="utf-8")
    print(text.split("\n")[0])
    return n_pass, n_all


def main(argv, board=Board, wrap=lambda block, circuit: circuit, results=RESULTS, differential=False):
    results.mkdir(exist_ok=True)
    if "--report" not in argv:
        names = [a for a in argv if not a.startswith("--")] or ["ac"] + sorted({r["scenario"] for r in SUMMARY} - {"ac"})
        for name in names:
            feats = small_signal(board, wrap, differential) if name == "ac" else run_scenario(name, board=board)
            (results / f"{name}.json").write_text(json.dumps(feats, indent=1, default=float))
            print(name, "done", flush=True)
    report(results)


if __name__ == "__main__":
    main(sys.argv[1:])
