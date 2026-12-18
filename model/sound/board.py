"""WNR00001 stepped model: the whole board, one sample at a time.

    board = Board(Params())
    out = board.step(pins)        # pins: {6: bool, ..., 13: bool}
    out["p5"]                     # SOUND OUT (into the load), volts

run() drives the board with the same stimuli as the SPICE scenarios and returns the
same probe names, so tests/spice/features.py can analyse both alike.
"""
from dataclasses import dataclass, field

import numpy as np

from . import blocks
from . import parts as P
from .logic import Logic
from .noise import NoiseSource

# Probe names follow the SPICE bench (tests/spice/sim.py): board nodes are 'xb.<net>'.


@dataclass
class Params:
    fs: float = 192e3                # sample rate of the model (see README for the choice)
    scream_oversample: int = 2       # the oscillator's switching instants need a finer step
    amp15: bool = True               # LM3900s on +15 V (settled by the SPICE reference)
    ic3_5: bool = True               # ... but IC3 (the footstep filters) on +5 V (trace U1:
                                     # the real cabinet's footsteps alternate in pitch)
    sw15: bool = False               # MM5616 on +5 V   (idem)
    c_mixc_base: bool = False        # 0.022 uF on TR3's collector (trace reading)
    trimmers: dict = field(default_factory=lambda: {
        "vr1": 9330.0, "vr2": 9780.0, "vr5": 1790.0, "vr6": 1710.0,   # tests/spice/results/trimmer_defaults.json
        "vr7": 100e3, "vr8": 100e3})
    rload: float = 10e3              # monitor input (unknown; as in the SPICE bench)
    noise_density: float = P.NOISE_DENSITY   # V/sqrt(Hz) at TR2's collector (0: no noise)
    seed: int = 1
    ff_left_q: bool = False          # 74107 power-on states
    ff_right_q: bool = False


# What each bridged-T has to ground: a trimmer, or (left footsteps) the fixed 10 k
# fitted at VR3/VR4.
FILTER_GROUND = {"fsl_a": 10e3, "fsl_b": 10e3, "fsr_a": "vr2", "fsr_b": "vr1", "pon": "vr5", "rock": "vr6"}


def _ground_resistor(p: Params, name):
    r = FILTER_GROUND[name]
    return p.trimmers[r] if isinstance(r, str) else r


def filter_supply(p: Params, name):
    """The supply of the LM3900 a ringing filter is on: IC3 for the footsteps, IC4 for
    pon and rock (as tests/spice/wnr00001.cir chooses them)."""
    on15 = p.amp15 and not (p.ic3_5 and name in blocks.FOOTSTEPS)
    return P.V15 if on15 else P.VCC


class Board:
    def __init__(self, p: Params, pins: dict | None = None):
        """pins: input levels at power-on (default all low). The board starts from its
        DC operating point with those inputs, as the SPICE reference does."""
        self.p = p
        pins = pins or {pin: False for pin in range(6, 14)}
        dt = 1.0 / p.fs
        v_amp = P.V15 if p.amp15 else P.VCC
        v_sw = P.V15 if p.sw15 else P.VCC
        self.v_sw = v_sw
        self.logic = Logic(dt, p.ff_left_q, p.ff_right_q)
        self.footsteps = blocks.footstep_filters(
            dt, {n: _ground_resistor(p, n) for n in blocks.FOOTSTEPS}, filter_supply(p, "fsl_a"))
        self.ringers = {n: blocks.ringing_filter(dt, n, _ground_resistor(p, n), filter_supply(p, n))
                        for n in ("pon", "rock")}
        # the circuit that holds each filter
        self.filter_block = {**{n: self.footsteps for n in blocks.FOOTSTEPS}, **self.ringers}
        self.noise_amp = blocks.noise_amplifier(dt, p.trimmers["vr8"], v_amp, P.NOISE_C_DC)
        self.scream = blocks.scream_oscillator(dt / p.scream_oversample, p.trimmers["vr7"], v_amp, v_sw, P.NOISE_C_DC)
        self.noise = NoiseSource(p.noise_density, P.NOISE_HP_HZ, p.fs, p.seed, P.NOISE_NT)

        s = self.logic.start(pins)
        self._apply_logic(s)
        for f in (self.footsteps, *self.ringers.values()):
            f.solve_dc()
        self.out = blocks.output_network(dt, p.rload, v_sw, p.c_mixc_base)
        self.out.start(self._output_sources(pins[9]), {sw: s[sw] for sw in ("sw_a", "sw_b", "sw_d")})
        # The footstep bus and the mixer base meet through 220 k, which carries no current
        # at DC: the bus sits at the base's level. Settle the two blocks on it.
        while abs(self.footsteps.value["mix_b"] - self.out.v("mix_b")) > 1e-9:
            self.footsteps.set(mix_b=self.out.v("mix_b"))
            self.footsteps.solve_dc()
            self.out.set(fs_bus=self.footsteps.v("fs_bus"))
            self.out.solve_dc()

    def _apply_logic(self, s):
        for name, f in self.filter_block.items():
            f.set(**{f"{name}.ttl": P.TTL_LOW if s["clamp"][name] else P.TTL_HIGH})

    def _output_sources(self, pin9):
        v = {"v5": P.VCC, "v15": P.V15, "vsw": self.v_sw,
             "gun_amp": self.noise_amp.v("out"), "sw_b_in": self.scream.v("sw_b_in"),
             "pin9_drv": P.TTL_HIGH if pin9 else P.TTL_LOW,
             "fs_bus": self.footsteps.v("fs_bus")}
        v.update({n: f.v(f"{n}.out") for n, f in self.ringers.items()})
        return v

    def step(self, pins: dict) -> dict:
        """Advance one sample with the inputs at `pins`; returns the probes."""
        s = self.logic.step(pins)
        self._apply_logic(s)
        self.footsteps.set(mix_b=self.out.v("mix_b"))     # the output network's last step
        for f in (self.footsteps, *self.ringers.values()):
            f.step()

        noise_c = P.NOISE_C_DC + self.noise.sample()
        self.noise_amp.set(noise_c=noise_c)
        self.noise_amp.step()
        self.scream.set(noise_c=noise_c)
        for _ in range(self.p.scream_oversample):
            self.scream.step()

        o = self.out
        o.set(**self._output_sources(pins[9]))
        for sw in ("sw_a", "sw_b", "sw_d"):
            o.set_switch(sw, s[sw])
        o.step()
        return self._probes(s, noise_c)

    def _probes(self, s, noise_c):
        """Board voltages under the SPICE bench's names."""
        o = self.out
        probes = {"p5": o.v("p5")}
        for net in ("mix_b", "mix_c", "mix_e", "env", "tr4_b", "tr4_c", "sw_b_out", "fs_bus"):
            probes["xb." + net] = o.v(net)
        for n, f in self.filter_block.items():
            probes[f"xb.{n}_out"] = f.v(f"{n}.out")
        probes["xb.gun_amp"] = self.noise_amp.v("out")
        probes["xb.scr_out"] = self.scream.v("out")
        probes["xb.noise_c"] = noise_c
        for name, level in (("gun_gate", s["sw_a"]), ("scr_gate", s["sw_b"]),
                            ("fsl_q", s["q"]["left"]), ("fsr_q", s["q"]["right"])):
            probes["xb." + name] = P.TTL_HIGH if level else P.TTL_LOW
        return probes


def pin_levels(inputs: dict, t: np.ndarray) -> dict:
    """Logic level of every input pin at each time, from the SPICE scenario format
    {pin: (edges [(time, level), ...], idle level)}."""
    levels = {}
    for pin in range(6, 14):
        edges, idle = inputs.get(pin, ([], 0))
        lv = np.full(len(t), bool(idle))
        for when, level in sorted(edges):
            lv[t >= when] = bool(level)
        levels[pin] = lv
    return levels


def run(p: Params, inputs: dict, tstop: float, probes=None, board=Board) -> dict:
    """Simulate `tstop` seconds; returns {'time': ..., probe: array, ...}.
    board: the board class, or any callable (params, start pins) -> board.

    Step n takes the inputs as they are at t[n] and advances the board to t[n] + dt, so
    each result is stamped with the end of its step: an input edge shows its first
    effect one step after it, as it would in the circuit."""
    dt = 1.0 / p.fs
    t = np.arange(0, tstop, dt)
    pins = pin_levels(inputs, t)
    board = board(p, {pin: pins[pin][0] for pin in pins})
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
