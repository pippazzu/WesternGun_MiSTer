"""The WNR00001 board on fixed-point cores: the hardware twin of the per-block model.

    board = Board(Params())
    out = board.step(pins)          # pins: {6: bool, ..., 13: bool}; probes in volts

Nine cores, each running its program once a step (isa.Core, the Verilog's reference):

    F_<filter>  one per ringing filter: fsl_a, fsl_b, fsr_a, fsr_b, pon, rock (ringer.py)
    S           the shot                                                   (shot.py)
    G           the scream                                                 (scream.py)
    M           the mixer and the output                                   (mixer.py)

with the logic (model/sound/logic.py, already integer) and the noise (noise.py). As in
the floating-point board, M takes the filters' outputs of the same step and everything
else passes one step late (the x_ ports): so the filters, S and G run side by side, then
M once the filters are done. A step takes the longer of (slowest filter + M), S and G;
one filter a core keeps that within the 621 clocks a sample (sched.py).

Programs and their start images come from a floating-point board (perblock/board.py)
at its start, with the same parameters and pins.
"""
from .. import parts as P
from ..board import Params, pin_levels
from ..logic import Logic
from ..perblock import board as FB
from ..perblock.mixer import FILTERS
from . import asm, isa
from . import mixer as XM
from . import ringer as XR
from . import scream as XG
from . import shot as XS
from .isa import FI, FV
from .noise import Noise

__all__ = ["Board", "Params", "run", "build"]

GROUPS = {f"F_{n}": (n,) for n in FILTERS}
CORES = tuple(GROUPS) + ("S", "G", "M")


def build(fb: FB.Board):
    """The programs from a floating-point board at its start."""
    progs = {}
    for core, names in GROUPS.items():
        p = asm.Prog(core)
        for n in names:
            XR.emit(p, n, fb.filters[n])
        p.end()
        progs[core] = p.finish()
    for core, emit, block in (("S", XS.emit, fb.shot), ("G", XG.emit, fb.scream), ("M", XM.emit, fb.mixer)):
        p = asm.Prog(core)
        emit(p, block)
        p.end()
        progs[core] = p.finish()
    return progs


def q(x, frac=FV):
    return round(x * 2.0 ** frac)


class Board:
    def __init__(self, p: Params, pins: dict | None = None, progs=None):
        pins = pins or {pin: False for pin in range(6, 14)}
        fb = FB.Board(p, pins)
        self.progs = progs or build(fb)
        self.cores = {c: isa.Core(self.progs[c]) for c in CORES}
        self.logic = Logic(1.0 / p.fs, p.ff_left_q, p.ff_right_q)
        self.logic.start(pins)
        self.noise = Noise(p.noise_density, P.NOISE_HP_HZ, p.fs, p.seed, P.NOISE_NT)
        m = fb.mixer
        self.x = {"x_mix_b": q(m.node("mix_b")), "x_v_gun": q(fb.shot.node("o1")),
                  "x_v_scr": q(fb.scream.b)}
        for n in FILTERS:
            self.x[f"il_{n}"] = q(-m.load_current(n), FI)
        self.out = {}
        self.counts = {c: 0 for c in CORES}

    def step(self, pins: dict, probe=0.0, probe_filter=None) -> dict:
        """One sample. probe: a test current (A) into the mixer base, or with probe_filter
        into that filter's inverting input."""
        s = self.logic.step(pins)
        noise = self.noise.sample()
        o = {}
        x = self.x
        for core, names in GROUPS.items():
            ins = {}
            for n in names:
                ins[f"clamp_{n}"] = int(s["clamp"][n])
                ins[f"il_{n}"] = x[f"il_{n}"]
                ins[f"probe_{n}"] = q(probe, FI) if probe_filter == n else 0
            self.counts[core] = self.cores[core].run(ins, o)
        ins = {"sw_b": int(s["sw_b"]), "sw_d": int(s["sw_d"]), "ttl9": int(pins[9]),
               "x_v_gun": x["x_v_gun"], "x_v_scr": x["x_v_scr"],
               "probe_m": q(probe, FI) if probe_filter is None else 0}
        for n in FILTERS:
            ins[f"f_{n}"] = o[f"f_{n}"]
        self.counts["M"] = self.cores["M"].run(ins, o)
        self.counts["S"] = self.cores["S"].run({"sw_a": int(s["sw_a"]), "noise": noise, "x_mix_b": x["x_mix_b"]}, o)
        self.counts["G"] = self.cores["G"].run({"noise": noise, "sw_b": int(s["sw_b"]), "x_mix_b": x["x_mix_b"]}, o)
        x["x_mix_b"], x["x_v_gun"], x["x_v_scr"] = o["mix_b"], o["v_gun"], o["v_scr"]
        for n in FILTERS:
            x[f"il_{n}"] = o[f"il_{n}"]
        self.out = o
        return self._probes(s, noise)

    def _probes(self, s, noise):
        o, v = self.out, lambda k: o[k] * 2.0 ** -FV
        probes = {"p5": v("p5")}
        for net in ("mix_b", "mix_c", "mix_e", "fs_bus", "env", "tr4_b", "tr4_c", "gun_amp"):
            probes["xb." + net] = v(net)
        for n in FILTERS:
            probes[f"xb.{n}_out"] = v(f"f_{n}")
        probes["xb.sw_b_out"] = v("v_scr")
        probes["xb.scr_out"] = v("scr_out")
        probes["xb.noise_c"] = P.NOISE_C_DC + noise * 2.0 ** -FV
        for name, level in (("gun_gate", s["sw_a"]), ("scr_gate", s["sw_b"]),
                            ("fsl_q", s["q"]["left"]), ("fsr_q", s["q"]["right"])):
            probes["xb." + name] = P.TTL_HIGH if level else P.TTL_LOW
        return probes


def run(p: Params, inputs: dict, tstop: float, probes=None) -> dict:
    """As perblock/board.py's run."""
    import numpy as np
    dt = 1.0 / p.fs
    t = np.arange(0, tstop, dt)
    pins = pin_levels(inputs, t)
    board = Board(p, {pin: pins[pin][0] for pin in pins})
    rec = None
    for n in range(len(t)):
        out = board.step({pin: pins[pin][n] for pin in pins})
        if rec is None:
            names = probes or list(out)
            rec = {k: np.empty(len(t)) for k in names}
        for k in rec:
            rec[k][n] = out[k]
    rec["time"] = t + dt
    return rec
