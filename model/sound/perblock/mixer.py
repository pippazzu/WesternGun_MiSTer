"""Block M: everything that meets at the mixer base, and the output (trace sections 1, 2,
4-7).

    filter outputs (footsteps, pon, rock): stiff voltages from their blocks
      footsteps: 3.3 k + 0.1 uF each into FS_BUS, 220 k into MIX_B
      pon, rock: 0.1 uF + 47 k each into MIX_B
    shot: TR4's coupling node (block S) through 47 k into MIX_B
    scream: switch B's output side (block G, which holds the switch and its protection
      diodes) through 220 k while switch B is closed
    TR3: 390 k / 150 k bias, RB 50 ohm, C_bc, 5.6 k, 0.022 uF on the collector, 2.2 k
      and 22 uF on the emitter
    output: 10 uF + 22 k to pin 5; pin 9 (TTL) through 10 uF + 15 k; the mute (switch D,
      2.2 k and its 500 ohm) and its protection diode to ground; the 10 k load

One linear network, discretised exactly, with three ports: TR3's base-emitter junction
(base and collector currents together, the Early effect linearised at the operating
point), its base-collector junction (the reverse current, when a clamp edge saturates
it) and switch D's lower protection diode. Modes: switches B and D open or closed.
The upper protection diodes (to the switch supply) never conduct at the board's levels.
"""
import numpy as np

from .. import parts as P
from . import lm3900 as A
from .linear import Net, Step, rest_with_ports, solve_ports

FILTERS = ("fsl_a", "fsl_b", "fsr_a", "fsr_b", "pon", "rock")
FOOTSTEPS = FILTERS[:4]
R_STIFF = 1.0          # a filter output into the network: stiff (its own loop holds it)
INPUTS = ["one", "v15", *[f"f_{n}" for n in FILTERS], "v_gun", "v_scr", "ttl9", "probe"]
D_IS, D_N, D_RS = P.D1S2075["IS"], P.D1S2075["N"], 0.568


def _diode(v):
    """1S2075 with its series resistance: current and slope at v."""
    i = A.diode(v, RS=D_RS)
    g = (A.diode(v + 1e-6, RS=D_RS) - A.diode(v - 1e-6, RS=D_RS)) / 2e-6
    return i, g


class Mixer:
    def __init__(self, dt, rload=10e3, c_mixc_base=False):
        nodes = (["fs_bus"] + [f"fo_{n}" for n in FILTERS] + [f"o_{n}" for n in FILTERS]
                 + ["mix_b", "bi", "mix_c", "mix_e", "out_c1", "p5", "pin9", "cac_c1", "sw_d_in"])
        n = Net(nodes, INPUTS)
        for f in FILTERS:
            n.source(f"fo_{f}", f"f_{f}", R_STIFF)
        for f in FOOTSTEPS:
            n.r(f"fo_{f}", f"o_{f}", 3.3e3)
            n.c(f"o_{f}", "fs_bus", 0.1e-6)
        n.r("fs_bus", "mix_b", 220e3)
        for f in ("pon", "rock"):
            n.c(f"fo_{f}", f"o_{f}", 0.1e-6)
            n.r(f"o_{f}", "mix_b", 47e3)
        n.source("mix_b", "v_gun", 47e3)
        n.source("mix_b", "v15", 390e3)
        n.r("mix_b", "0", 150e3)
        n.current("mix_b", "probe")
        n.r("mix_b", "bi", P.Q2SC458["RB"])
        # TR3's collector-base junction at its operating point (as in the earlier model)
        n.c("bi", "mix_c", P.junction_cap(P.Q2SC458_CJC, P.Q2SC458_VJC, P.Q2SC458_MJC, 7.94 - 3.43))
        n.source("mix_c", "v15", 5.6e3)
        n.c("mix_b" if c_mixc_base else "mix_c", "0", 0.022e-6)
        n.c("mix_e", "0", 22e-6)
        n.r("mix_e", "0", 2.2e3)
        n.c("mix_c", "out_c1", 10e-6)
        n.r("out_c1", "p5", 22e3)
        n.r("p5", "0", rload)
        n.source("pin9", "ttl9", P.TTL_R_OUT)
        n.c("pin9", "cac_c1", 10e-6)
        n.r("cac_c1", "p5", 15e3)
        n.r("p5", "sw_d_in", 2.2e3)
        self.base = n
        self.dt = dt
        self.c_mixc_base = c_mixc_base
        # TR3's operating point decides its Early factor and output conductance: found
        # with both linearised at a guess, then once more at the result
        self.vbc0, self.ic0 = 3.43 - 7.94, 1.0e-3
        for _ in range(3):
            self._build()
            z, i = self.rest(dict(sw_b=False, sw_d=False))
            v = self.modes[(False, False)].v(z, self._u0(), i)
            vb, vc = v[self.base.idx["bi"]], v[self.base.idx["mix_c"]]
            self.vbc0, self.ic0 = vb - vc, i[0]
        self.z = z
        self.i = i
        self.v = v
        self.sw = (False, False)

    def _build(self):
        """TR3 as the stand-in's Gummel-Poon NPN: the port's current is the transport
        current IS (exp(vbe/VT) - 1) / qb, with qb's forward Early factor and its
        high-injection term (IKF) exact in vbe and the collector-base voltage taken at
        the operating point; the base current is the transport current times qb / BF at
        the operating point; the Early effect's dependence on v_cb is a linearised
        output conductance."""
        n0 = self.base
        IS, BF, VAF, IKF = (P.Q2SC458[k] for k in ("IS", "BF", "VAF", "IKF"))
        q1 = 1 / (1 - self.vbc0 / VAF)

        def qb(it):
            q2 = it * q1 / IKF      # IS (exp(vbe/VT) - 1) / IKF, from the transport current
            return q1 / 2 * (1 + np.sqrt(1 + 4 * q2))

        def transport(v):
            ef = IS * (np.exp(v / A.VT) - 1)
            q2 = ef / IKF
            root = np.sqrt(1 + 4 * q2)
            qbv = q1 / 2 * (1 + root)
            dqb = q1 / root / IKF * IS * np.exp(v / A.VT) / A.VT
            it = ef / qbv
            return it, (IS * np.exp(v / A.VT) / A.VT * qbv - ef * dqb) / qbv ** 2

        kb = qb(self.ic0) / BF                     # base current per transport current
        self.kb = kb
        go = self.ic0 / VAF * q1                   # d ic / d v_cb
        e_b, e_c, e_e, e_d = (n0.vec({x: 1.0}) for x in ("bi", "mix_c", "mix_e", "sw_d_in"))
        BR = P.Q2SC458["BR"]
        ports = [(-kb * e_b - e_c + (1 + kb) * e_e, e_b - e_e),   # TR3's transport current
                 (e_d, -e_d),                                     # switch D's diode
                 (-e_b / BR + (1 + 1 / BR) * e_c - e_e, e_b - e_c)]   # TR3 saturating
        self.modes = {}
        for sw_b in (False, True):
            for sw_d in (False, True):
                n = n0.copy()
                n.vccs("mix_c", "mix_e", "mix_c", "bi", go)
                n.current("mix_c", "one", go * (-self.vbc0))
                n.current("mix_e", "one", -go * (-self.vbc0))
                if sw_b:
                    n.source("mix_b", "v_scr", 220e3)
                if sw_d:
                    n.r("sw_d_in", "0", P.SW_RON)
                self.modes[(sw_b, sw_d)] = Step(n, self.dt, ports)
        def reverse(v):
            e = IS * np.exp(min(v, 1.2) / A.VT)
            return e - IS, e / A.VT
        self.funcs = [transport, _diode, reverse]

    def _u0(self, **kw):
        u = np.zeros(len(INPUTS))
        u[INPUTS.index("one")] = 1.0
        u[INPUTS.index("v15")] = P.V15
        u[INPUTS.index("ttl9")] = kw.get("ttl9", P.TTL_LOW)
        for f in FILTERS:
            u[INPUTS.index(f"f_{f}")] = kw.get(f, 2.44)
        u[INPUTS.index("v_gun")] = kw.get("v_gun", 3.43)
        u[INPUTS.index("v_scr")] = kw.get("v_scr", 3.43)
        return u

    def rest(self, sw, **kw):
        st = self.modes[(sw["sw_b"], sw["sw_d"])]
        return rest_with_ports(st, self._u0(**kw), self.funcs)

    def start(self, sw, **kw):
        self.sw = (sw["sw_b"], sw["sw_d"])
        self.z, self.i = self.rest(sw, **kw)
        self.v = self.modes[self.sw].v(self.z, self._u0(**kw), self.i)
        return self.v

    def step(self, u, sw_b, sw_d):
        """One step with inputs u (vector in INPUTS order)."""
        self.sw = (sw_b, sw_d)
        st = self.modes[self.sw]
        p = st.port_p(self.z, u)
        self.i = solve_ports(st.pk, p, self.funcs, self.i)
        self.z = st.step(self.z, u, self.i)
        self.v = st.v(self.z, u, self.i)
        return self.v

    def node(self, name):
        return self.v[self.base.idx[name]]

    def load_current(self, f):
        """Current a filter's output delivers into its load (negative: the load pushes
        current into the output)."""
        if f in FOOTSTEPS:
            return (self.node(f"fo_{f}") - self.node(f"o_{f}")) / 3.3e3
        return (self.node(f"o_{f}") - self.node("mix_b")) / 47e3
