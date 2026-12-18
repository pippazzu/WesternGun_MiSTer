"""WNR00001 SPICE reference: fixed input scenarios -> feature data per sound.

Usage:
    python reference.py                 # every scenario, default parameters
    python reference.py shot scream     # selected scenarios
    python reference.py --alt           # also the alternative readings (trace U1/U5, switch Ron)
    python reference.py --solver        # also re-run deterministic scenarios at reltol=1e-3
    python reference.py --alt --solver --recompute   # re-analyse saved waveforms only

Writes results/features/<scenario>.json. Raw waveforms go to
results/raw/*.npz, which is not committed.

Features are levels, frequencies, envelopes and RMS, never phase.
"""
import json
import sys
from pathlib import Path

import numpy as np

import features as F
import sim

RES = Path(__file__).resolve().parent / "results"
RAW = RES / "raw"
FEAT = RES / "features"

# Default parameters of the reference. vr1/vr2/vr5/vr6 are read from
# results/trimmer_defaults.json, written by `python sweep_vr.py --thresholds`
# (threshold of oscillation x 1.2, capped at the trimmer's 10 k).
# ic3_5 = 1: IC3 (the footstep filters) on +5 V, the other LM3900 (IC4) on +15 V (trace
# U1: the real cabinet's footsteps alternate in pitch, which they do only with IC3 on
# +5 V; the scream oscillates only with IC4 on +15 V).
DEFAULTS = {"amp15": 1, "ic3_5": 1, "sw15": 0, "c_mixc_base": 0, "vr7": "100k", "vr8": "100k",
            "noise_na": "0.1u"}
TRIMMERS = json.loads((RES / "trimmer_defaults.json").read_text()) if (RES / "trimmer_defaults.json").exists() else {}

ALTERNATIVES = {
    "amp15_0": {"amp15": 0},            # U1: LM3900s on +5 V
    "ic3_5_0": {"ic3_5": 0},            # U1: IC3 on +15 V like IC4 (the reading before the cabinet footage)
    "sw15_1": {"sw15": 1},              # U1: MM5616 on +15 V
    "c_mixc_base_1": {"c_mixc_base": 1},  # U5: 0.022 uF base to GND
}

OUT_NODES = ["p5", "xb.mix_c"]


def params(over=None):
    p = {**DEFAULTS, **TRIMMERS}
    p.update(over or {})
    return p


def out_features(t, res, t0, t1, ring_starts=(), hp_hz=150.0, win=0.005, at_ms=(), spec_t1=None):
    """Features of the board output (pin 5 into the load, and TR3's collector).

    win: RMS window. Noise-driven sounds use 10-20 ms windows, because 5 ms windows of
    noise vary too much from one noise seed to the next. at_ms: also report the RMS at
    these times after t0. spec_t1: end of the spectrum window (default t1)."""
    f = {}
    for n in OUT_NODES:
        tc, r = F.rms_envelope(t, res[n], t0, t1, win)
        g = {"envelope": F.envelope_shape(tc, r),
             "spectrum": F.spectrum_bands(t, res[n], t0, spec_t1 or t1)}
        if at_ms:
            g["rms_at_ms"] = {str(m): float(np.interp(m / 1e3, tc, r)) for m in at_ms}
        if ring_starts:
            g["rings"] = [F.ring(t, res[n], s, dur=0.06, hp_hz=hp_hz) for s in ring_starts]
        f[n.replace("xb.", "")] = g
    return f


# ----------------------------------------------------------------------------------
# Scenarios. Each returns (inputs, tstop, vectors, analyse(t, res) -> dict).
# ----------------------------------------------------------------------------------

def sc_footsteps(side):
    pin = 7 if side == "left" else 8
    n = "fsl" if side == "left" else "fsr"
    # main-board footstep output idles high and pulses low; the 74107 toggles on the
    # rising edge (end of each low pulse): steps at 25.5 ms and 225.5 ms.
    steps = [0.0255, 0.2255]
    inputs = {pin: (sim.pulses([s - 0.0055 for s in steps], 0.0055, high=0), 1)}
    vec = OUT_NODES + [f"xb.{n}_a_out", f"xb.{n}_b_out", f"xb.{n}_q"]

    def analyse(t, r):
        # power-on state ff_ic = 0 -> Q low -> filter A clamped; step 1 releases A.
        return {
            "step_times_s": steps,
            # high-pass corners ~f0/3 (filter A ~1.17 kHz, B ~2.0 kHz)
            "filter_a": F.ring(t, r[f"xb.{n}_a_out"], steps[0], dur=0.15, hp_hz=400),
            "filter_b": F.ring(t, r[f"xb.{n}_b_out"], steps[1], dur=0.15, hp_hz=600),
            "out": out_features(t, r, 0.02, 0.42, ring_starts=steps, hp_hz=400),
        }
    return inputs, 0.43, vec, analyse


def sc_shot():
    inputs = {10: ([(0.02, 1), (0.021, 0)], 0)}
    vec = OUT_NODES + ["xb.gun_gate", "xb.env", "xb.gun_amp", "xb.tr4_c"]

    def analyse(t, r):
        env = r["xb.env"]
        ip = int(np.argmax(env))
        tt, ee = F.window(t, env, t[ip], t[ip] + 0.3)
        sel = (ee < 0.6 * env[ip]) & (ee > 0.05 * env[ip])
        tau = -1 / np.polyfit(tt[sel], np.log(ee[sel]), 1)[0] if sel.sum() > 10 else None
        t90 = np.nonzero(env > 0.9 * env[ip])[0]
        return {
            "gate_width_s": F.pulse_width(t, r["xb.gun_gate"]),
            # ENV rises to a plateau, so the time of its maximum means little; the time
            # to 90 % and the values at fixed times are the features.
            "env_peak_v": float(env[ip]),
            "env_t90_s": float(t[t90[0]] - 0.02) if len(t90) else None,
            "env_at_ms": {str(m): float(np.interp(0.02 + m / 1e3, t, env))
                          for m in (5, 10, 20, 40, 70, 100, 150, 300)},
            "env_decay_tau_s": tau,
            "noise_amp_rms_v": float(np.std(F.window(t, r["xb.gun_amp"], 0.0, 0.02)[1])),
            "noise_amp_spectrum": F.spectrum_bands(t, r["xb.gun_amp"], 0.0, 0.02),
            "out": out_features(t, r, 0.02, 0.5, win=0.02, at_ms=(10, 30, 50, 70, 90, 110, 130),
                                spec_t1=0.14),
        }
    return inputs, 0.5, vec, analyse


def sc_scream():
    inputs = {12: ([(0.02, 1), (0.021, 0)], 0)}
    vec = OUT_NODES + ["xb.scr_gate", "xb.scr_out", "xb.sw_b_out"]

    def analyse(t, r):
        return {
            "gate_width_s": F.pulse_width(t, r["xb.scr_gate"]),
            "oscillator": F.square_features(t, r["xb.scr_out"], 0.0, 0.02),
            "out": out_features(t, r, 0.02, 0.2, win=0.01, at_ms=(10, 50, 100, 120),
                                spec_t1=0.13),
        }
    return inputs, 0.2, vec, analyse


def sc_ring(name, pin, node, hp_hz):
    # 5 ms high pulse: clamp at 20 ms, release at 25 ms.
    inputs = {pin: ([(0.02, 1), (0.025, 0)], 0)}
    vec = OUT_NODES + [node]

    def analyse(t, r):
        return {
            "clamp": F.ring(t, r[node], 0.02, dur=0.005, hp_hz=hp_hz),
            "release": F.ring(t, r[node], 0.025, dur=0.12, hp_hz=hp_hz),
            "out": out_features(t, r, 0.02, 0.15, ring_starts=[0.025], hp_hz=hp_hz),
        }
    return inputs, 0.15, vec, analyse


def sc_cactus():
    # Main board: 32V square (~246 Hz) while A7's ~23 ms pulse lasts (NOR output).
    f32 = 15734.0 / 64
    edges, t, lvl = [], 0.02, 1
    while t < 0.043:
        edges.append((t, lvl))
        lvl ^= 1
        t += 0.5 / f32
    edges.append((0.043, 1))
    inputs = {9: (edges, 1)}

    def analyse(t, r):
        return {"square_hz": f32, "out": out_features(t, r, 0.02, 0.1)}
    return inputs, 0.1, OUT_NODES, analyse


def sc_mute():
    inputs, tstop, vec, _ = sc_ring("pon", 11, "xb.pon_out", 80)
    inputs = {**inputs, 6: ([], 1)}

    def analyse(t, r):
        return {"out": out_features(t, r, 0.02, 0.15, ring_starts=[0.025], hp_hz=80)}
    return inputs, tstop, vec, analyse


def sc_idle():
    nodes = ["xb.noise_c", "xb.noise_e", "xb.mix_b", "xb.mix_c", "xb.mix_e", "xb.env",
             "xb.fsl_a_out", "xb.fsl_b_out", "xb.fsr_a_out", "xb.fsr_b_out",
             "xb.pon_out", "xb.rock_out", "xb.gun_amp", "xb.tr4_b", "xb.tr4_c"]

    def analyse(t, r):
        m = t > 0.01
        return {"mean_v": {n.replace("xb.", ""): float(r[n][m].mean()) for n in nodes},
                "scream_oscillator_free_running": F.square_features(t, r["xb.scr_out"], 0.01, 0.03)}
    return {}, 0.03, nodes + ["xb.scr_out"], analyse


SCENARIOS = {
    "idle": (sc_idle, True),
    "footsteps_left": (lambda: sc_footsteps("left"), False),
    "footsteps_right": (lambda: sc_footsteps("right"), False),
    "pon": (lambda: sc_ring("pon", 11, "xb.pon_out", 80), False),      # f0 ~249 Hz
    "rock": (lambda: sc_ring("rock", 13, "xb.rock_out", 1000), False),  # f0 ~3.6 kHz
    "shot": (sc_shot, True),
    "scream": (sc_scream, True),
    "cactus": (sc_cactus, False),
    "mute": (sc_mute, False),
}
NOISY = {"shot", "scream", "idle"}  # run with several noise seeds


def run_one(name, over=None, seed=1, reltol=None, tag="default", recompute=False):
    """Run one scenario (or, with recompute, re-analyse its saved waveforms)."""
    fn, _ = SCENARIOS[name]
    inputs, tstop, vec, analyse = fn()
    p = params(over)
    if name not in NOISY:
        p["noise_na"] = 0
    raw = RAW / f"{name}__{tag}__seed{seed}.npz"
    if recompute:
        d = np.load(raw)
        t, r = d["t"], {k: d[k.replace(".", "_")] for k in vec}
    else:
        net = sim.bench(inputs, p, tstop=tstop, seed=seed)
        if reltol:
            net = net.replace("reltol=1e-4", f"reltol={reltol}")
        res = sim.run(net, vec)
        t, r = sim.resample(res, 100e3, vec)
        RAW.mkdir(parents=True, exist_ok=True)
        np.savez_compressed(raw, t=t, **{k.replace(".", "_"): v for k, v in r.items()})
    return {"params": p, "seed": seed, "reltol": reltol or "1e-4", "features": analyse(t, r)}


def run_ac(over=None):
    """Small-signal features: each filter's resonance (released state) and the mixer's
    transfer from a test current into its base node to pin 5 and TR3's collector."""
    import sweep_vr as S
    p = params(over)
    filt = {vr: S.ac_resonance(vr, p.get(vr), int(p["amp15"]),
                               {k: v for k, v in p.items() if k in ("amp15", "sw15", "c_mixc_base")})
            for vr in S.AC}
    q = {**p, "noise_na": 0, "ac_mix": 1}
    r = sim.run(sim.bench({}, q, analysis=".ac dec 400 10 30000"), ["p5", "xb.mix_c"])
    f = r["frequency"]
    mix = {}
    for n in ("p5", "xb.mix_c"):
        h = np.abs(r[n])
        f_pk, h_pk, f_lo, f_hi = F.resonance(f, h)
        mix[n.replace("xb.", "")] = {
            "peak_ohms": h_pk, "f_peak_hz": f_pk, "f_low_3db_hz": f_lo, "f_high_3db_hz": f_hi,
            "ohms_at_hz": {str(x): float(np.interp(x, f, h)) for x in (100, 300, 1000, 3000, 10000)},
        }
    return {"params": p, "filters": filt, "mixer_from_base_current": mix}


def main(argv):
    alt = "--alt" in argv
    solver = "--solver" in argv
    rec = "--recompute" in argv  # re-analyse saved waveforms instead of simulating
    names = [a for a in argv if not a.startswith("--")] or ["ac", *SCENARIOS]
    FEAT.mkdir(parents=True, exist_ok=True)
    if "ac" in names and not rec:
        entry = {"default": run_ac()}
        if alt:
            for an, ov in ALTERNATIVES.items():
                entry[f"alt_{an}"] = run_ac(ov)
        (FEAT / "ac.json").write_text(json.dumps(entry, indent=1))
        print("ac done", file=sys.stderr, flush=True)
        names = [n for n in names if n != "ac"]
    for name in names:
        path = FEAT / f"{name}.json"
        entry = {}
        seeds = (1, 2, 3) if name in NOISY else (1,)
        entry["default"] = [run_one(name, seed=s, recompute=rec) for s in seeds]
        print(name, "done", file=sys.stderr, flush=True)
        if solver and name not in NOISY:
            entry["solver_reltol_1e-3"] = run_one(name, reltol="1e-3", tag="reltol1e-3", recompute=rec)
        if alt:
            for an, ov in ALTERNATIVES.items():
                entry[f"alt_{an}"] = run_one(name, ov, tag=an, recompute=rec)
                print(name, an, "done", file=sys.stderr, flush=True)
        path.write_text(json.dumps(entry, indent=1))


if __name__ == "__main__":
    main(sys.argv[1:])
