"""WNR00001 per-block model: the whole board, one sample at a time.

    board = Board(Params())
    out = board.step(pins)        # pins: {6: bool, ..., 13: bool}
    out["p5"]                     # SOUND OUT (into the load), volts

The blocks (the per-block split) and what passes between them each step:

    L logic (model/sound/logic.py) -> clamps, switches A, B, D
    N noise (model/sound/noise.py) -> TR2's collector
    F, P, R the six ringing filters (ringer.py) -> their outputs; in 'l' each takes the
            voltage its load holds it at, from M's load current one step behind
    S shot (shot.py): noise amplifier, ENV, TR4 -> TR4's coupling node behind 47 k
            (to M one step behind)
    G scream (scream.py) -> switch B's output side behind 220 k (to M one step behind)
    M mixer and output (mixer.py): every coupling into the mixer base -> MIX_B (to S
            and G one step behind), the filters' load currents, pin 5

Params and the probe names are the stepped model's (model/sound/board.py), so the same
scenarios and feature analysis apply.
"""
import numpy as np

from .. import blocks
from .. import parts as P
from ..board import Params, _ground_resistor, filter_supply, pin_levels
from ..logic import Logic
from ..noise import NoiseSource
from . import lm3900 as A
from .mixer import FILTERS, INPUTS, Mixer
from .ringer import Ringer
from .scream import Scream
from .shot import Shot

__all__ = ["Board", "Params", "run"]

_IN = {name: INPUTS.index(name) for name in INPUTS}


class Board:
    def __init__(self, p: Params, pins: dict | None = None):
        """pins: input levels at power-on (default all low). The board starts from its
        DC operating point with those inputs."""
        self.p = p
        pins = pins or {pin: False for pin in range(6, 14)}
        dt = 1.0 / p.fs
        self.logic = Logic(dt, p.ff_left_q, p.ff_right_q)
        self.filters = {n: Ringer(*blocks.FILTERS[n], _ground_resistor(p, n), filter_supply(p, n), dt)
                        for n in FILTERS}
        self.shot = Shot(dt, p.trimmers["vr8"])
        self.scream = Scream(dt, p.trimmers["vr7"])
        self.noise = NoiseSource(p.noise_density, P.NOISE_HP_HZ, p.fs, p.seed, P.NOISE_NT)
        self.mixer = Mixer(dt, p.rload, p.c_mixc_base)

        s = self.logic.start(pins)
        for n, f in self.filters.items():
            f.start(int(s["clamp"][n]))
        outs = {n: f.vnow[4] for n, f in self.filters.items()}
        ttl9 = P.TTL_HIGH if pins[9] else P.TTL_LOW
        # S and G meet the mixer base through capacitors: no current at DC, so their
        # coupling nodes sit at the base's level
        mix_b = 3.43
        for _ in range(20):
            self.mixer.start({"sw_b": False, "sw_d": s["sw_d"]}, **outs, v_gun=mix_b, v_scr=mix_b, ttl9=ttl9)
            mix_b, prev = self.mixer.node("mix_b"), mix_b
            if abs(mix_b - prev) < 1e-12:
                break
        self.shot.start(mix_b)
        self.scream.start(P.NOISE_C_DC, mix_b)
        self.u = self.mixer._u0(**outs, v_gun=mix_b, v_scr=mix_b, ttl9=ttl9)

    def step(self, pins: dict, probe=0.0) -> dict:
        """Advance one sample with the inputs at `pins`; returns the probes. probe: a
        test current into the mixer base (small-signal checks).

        M takes the filters' outputs of this step; everything else passes one step
        late: the filters, S and G take M's last step, and M takes S's and G's last
        step. So S and G run beside the filters and M in the hardware."""
        s = self.logic.step(pins)
        m, u = self.mixer, self.u
        mix_b = m.node("mix_b")                      # M's last step
        for n, f in self.filters.items():
            i_in = -m.load_current(n)
            f.step(int(s["clamp"][n]), A.held_output(i_in) if i_in > 0 else 0.0)
            u[_IN[f"f_{n}"]] = f.vnow[4]
        u[_IN["ttl9"]] = P.TTL_HIGH if pins[9] else P.TTL_LOW
        u[_IN["probe"]] = probe
        m.step(u, s["sw_b"], s["sw_d"])              # with S's and G's last step
        noise = self.noise.sample()
        self.shot.step(s["sw_a"], noise, mix_b)
        self.scream.step(P.NOISE_C_DC + noise, s["sw_b"], mix_b)
        u[_IN["v_gun"]] = self.shot.node("o1")
        u[_IN["v_scr"]] = self.scream.b
        return self._probes(s, P.NOISE_C_DC + noise)

    def _probes(self, s, noise_c):
        """Board voltages under the SPICE bench's names."""
        m = self.mixer
        probes = {"p5": m.node("p5")}
        for net in ("mix_b", "mix_c", "mix_e", "fs_bus"):
            probes["xb." + net] = m.node(net)
        for net, node in (("env", "env"), ("tr4_b", "tb"), ("tr4_c", "tc"), ("gun_amp", "amp")):
            probes["xb." + net] = self.shot.node(node)
        for n, f in self.filters.items():
            probes[f"xb.{n}_out"] = f.vnow[4]
        probes["xb.sw_b_out"] = self.scream.b
        probes["xb.scr_out"] = self.scream.out
        probes["xb.noise_c"] = noise_c
        for name, level in (("gun_gate", s["sw_a"]), ("scr_gate", s["sw_b"]),
                            ("fsl_q", s["q"]["left"]), ("fsr_q", s["q"]["right"])):
            probes["xb." + name] = P.TTL_HIGH if level else P.TTL_LOW
        return probes


def run(p: Params, inputs: dict, tstop: float, probes=None) -> dict:
    """Simulate `tstop` seconds; returns {'time': ..., probe: array, ...} (as
    model/sound/board.py's run)."""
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
