"""Block S: the shot (trace sections 3, 4).

    noise (TR2's collector, block N) -- 0.1 uF -- VR8 -- IC4 amp 1 (-), 1 M feedback,
      + input 2.2 M from Vcc: an inverting amplifier, linear (normal region)
    IC4 amp 1 out -- 0.1 uF -- 47 k -- TR4 base; 220 k from ENV, 82 k and 2200 pF to GND
    ENV: switch A (IC6's pulse) from Vcc through 2.2 k; 4.7 uF and 47 k to GND
    TR4 collector: 4.7 k from ENV; 1 uF -- 47 k -- MIX_B (block M, one step behind)

One linear network, discretised exactly, with TR4's two junctions as ports: the
transport form of the stand-in's 2SC458 (forward and reverse currents with BF, BR;
RB as a resistor). The Early effect and high injection are left out (a few per cent
of a noise-driven current). Modes: switch A open or closed. Block M takes TR4's
coupling node through its 47 k.
"""
import numpy as np

from .. import parts as P
from . import lm3900 as A
from .linear import Net, Step, rest_with_ports, solve_ports

NODES = ["nc", "c1", "sum", "g", "amp", "c2", "tb", "bi", "tc", "o1", "env"]
INPUTS = ["one", "noise", "mix_b"]


def _junction(v):
    IS = P.Q2SC458["IS"]
    e = np.exp(min(v, 1.2) / A.VT)
    return IS * (e - 1), IS * e / A.VT


class Shot:
    def __init__(self, dt, vr8=100e3):
        i_m = A.mirror_current(5.0, 2.2e6)
        vs0, vg0 = A.normal_point(1e6, i_m)
        n = Net(NODES, INPUTS)
        n.source("nc", "noise", 1.0)            # TR2's collector, AC part (stiff)
        n.c("nc", "c1", 0.1e-6)
        n.r("c1", "sum", vr8)
        n.r("sum", "amp", 1e6)
        n.current("sum", "one", -i_m)
        A.stamp_normal(n, "sum", "g", "amp", vs0, vg0)
        n.c("g", "sum", A.CC)
        n.c("amp", "c2", 0.1e-6)
        n.r("c2", "tb", 47e3)
        n.r("env", "tb", 220e3)
        n.r("tb", "0", 82e3)
        n.c("tb", "0", 2200e-12)
        n.r("tb", "bi", P.Q2SC458["RB"])
        n.r("env", "tc", 4.7e3)
        n.c("tc", "o1", 1e-6)
        n.source("o1", "mix_b", 47e3)
        n.c("env", "0", 4.7e-6)
        n.r("env", "0", 47e3)
        BF, BR = P.Q2SC458["BF"], P.Q2SC458["BR"]
        e_b, e_c = n.vec({"bi": 1.0}), n.vec({"tc": 1.0})
        ports = [(-e_b / BF - e_c, e_b),                          # forward transport current
                 (-e_b / BR + (1 + 1 / BR) * e_c, e_b - e_c)]     # reverse
        self.modes = {}
        for sw in (False, True):
            m = n.copy()
            if sw:
                m.source("env", "one", 2.2e3 + P.SW_RON, P.VCC)
            self.modes[sw] = Step(m, dt, ports)
        self.net = n
        self.funcs = [_junction, _junction]
        self.idx = n.idx

    def start(self, mix_b):
        u = np.array([1.0, 0.0, mix_b])
        self.z, self.i = rest_with_ports(self.modes[False], u, self.funcs)
        self.v = self.modes[False].v(self.z, u, self.i)
        return self.v

    def step(self, sw_a, noise, mix_b):
        st = self.modes[sw_a]
        u = np.array([1.0, noise, mix_b])
        self.i = solve_ports(st.pk, st.port_p(self.z, u), self.funcs, self.i)
        self.z = st.step(self.z, u, self.i)
        self.v = st.v(self.z, u, self.i)
        return self.v

    def node(self, name):
        return self.v[self.idx[name]]
