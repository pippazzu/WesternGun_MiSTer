"""One ringing filter: an LM3900 with a bridged-T in its feedback (trace sections 1, 2, 6).

    s (inverting input) -- 100 k -- rm -- 100 k -- out
    s -- C outer -- cm -- C outer -- out,  rm -- C centre -- cm,  cm -- R ground -- GND
    s: the clamp diode's anode (cathode at a TTL output), the mirror's current out

The amplifier is lm3900.py's three regions; with the clamp diode conducting or not that
makes six modes, each a linear network discretised exactly (linear.py). In 'h' and 'l'
the inverting input's junctions are a port. The filter's output load (a coupling into
the footstep bus or the mixer) is in the mixer block; the output is stiff while the
follower drives it, and in 'l' the block hands the filter the voltage the load holds
the output at (an input, one step behind the load's current).
"""
import numpy as np
from scipy.optimize import fsolve

from . import lm3900 as A
from .linear import Net, Step, rest_with_ports

NODES = ["s", "rm", "cm", "g", "out"]
INPUTS = ["one", "v_out_l", "probe"]     # probe: a test current into s
V_TTL_LOW = 0.2
R_SAT = 100.0          # gain node to its saturation voltage in 'l'
R_HOLD = 1.0           # output to the voltage the load holds it at in 'l'


def _network(c_outer, c_mid, r_ground, i_mirror):
    n = Net(NODES, INPUTS)
    n.r("s", "rm", 100e3)
    n.r("rm", "out", 100e3)
    n.c("s", "cm", c_outer)
    n.c("cm", "out", c_outer)
    n.c("rm", "cm", c_mid)
    n.r("cm", "0", r_ground)
    n.c("g", "s", A.CC)
    n.current("s", "one", -i_mirror)
    n.current("s", "probe")
    return n


def operating_point(i_mirror, clamp, v_amp):
    """DC solution (vs, vg) with the amplifier in its normal region."""
    def eq(x):
        vs, vg = x
        ic, ib = A.q1(vs, vs - vg)
        vout = vg - A.DROP
        i_d = A.diode(vs - V_TTL_LOW) if clamp else 0.0
        return [(vout - vs) / 200e3 - i_mirror - ib - i_d, ic - A.I_LOAD]
    return fsolve(eq, [0.61, 5.0], xtol=1e-13)


class Ringer:
    def __init__(self, c_outer, c_mid, r_ground, v_amp, dt, i_mirror=None):
        self.v_amp = v_amp
        self.i_mirror = A.mirror_current(5.0, 560e3) if i_mirror is None else i_mirror
        self.v_on = A.v_on()
        self.vg_sat = A.v_sat(0.617)
        # saturated base: its current against its voltage, with the gain node where Q1
        # sinks exactly the load (lm3900.saturated_base)
        self.l_v, self.l_i = A.saturated_base_table()
        base = _network(c_outer, c_mid, r_ground, self.i_mirror)
        self.base = base
        self.ops = {}
        self.modes = {}
        e_s = base.vec({"s": 1.0})
        for clamp in (0, 1):
            vs0, vg0 = operating_point(self.i_mirror, clamp, v_amp)
            self.ops[clamp] = (vs0, vg0)
            self.modes[("n", clamp)] = Step(self._normal(clamp, vs0, vg0), dt)
            self.modes[("h", clamp)] = Step(self._high(), dt, ports=[(-e_s, e_s)])
            self.modes[("l", clamp)] = Step(self._low(), dt, ports=[(-e_s, e_s)])
        self.clamp = 0
        self.region = "n"
        self.z = None
        self.i_port = 0.0

    # ---- the modes' networks
    def _normal(self, clamp, vs0, vg0):
        n = self.base.copy()
        A.stamp_normal(n, "s", "g", "out", vs0, vg0)
        if clamp:
            v0 = vs0 - V_TTL_LOW
            i0 = A.diode(v0)
            gd = (A.diode(v0 + 1e-6) - A.diode(v0 - 1e-6)) / 2e-6
            n.g("s", "0", gd)
            n.current("s", "one", -(i0 - gd * vs0))
        return n

    def _high(self):
        n = self.base.copy()
        n.source("g", "one", A.R_LOAD_SAT, self.v_amp)
        n.vccs("0", "out", "g", "out", 1.0 / A.R_FOLLOW)
        n.current("out", "one", -A.DROP / A.R_FOLLOW)
        return n

    def _low(self):
        n = self.base.copy()
        n.source("g", "one", R_SAT, self.vg_sat)
        n.source("out", "v_out_l", R_HOLD)
        return n

    # ---- the port: Q1's base junction (and the clamp diode)
    def port_current(self, v, region, clamp):
        if region == "h":
            ib = A.q1(v, v - self.v_amp)[1]
        else:
            ib = float(np.interp(v, self.l_v, self.l_i))
        return ib + (A.diode(v - V_TTL_LOW) if clamp else 0.0)

    def _solve_port(self, st, p, region, clamp):
        k = float(st.pk[0, 0])
        p = float(p[0])
        lo, hi = 0.0, 1e-2
        lo = -1e-9
        for _ in range(80):
            m = 0.5 * (lo + hi)
            if m - self.port_current(p + k * m, region, clamp) > 0:
                hi = m
            else:
                lo = m
        return 0.5 * (lo + hi)

    # ---- running
    def start(self, clamp):
        """At rest with the clamp as given: in the normal region, or in 'h' where the
        normal region's rest would put the gain node at or above the supply (a clamped
        filter on +5 V rests near the top of its swing)."""
        self.clamp = clamp
        u = np.array([1.0, 0.0, 0.0])
        st = self.modes[("n", clamp)]
        z = st.rest(u)
        v = st.v(z, u)
        region, i = "n", 0.0
        if self._next_region("n", clamp, v, 0.0, 0.0) == "h":
            region = "h"
            st = self.modes[("h", clamp)]

            def port(vp):
                d = 1e-6
                return (self.port_current(vp, "h", clamp),
                        (self.port_current(vp + d, "h", clamp) - self.port_current(vp - d, "h", clamp)) / (2 * d))
            z, ia = rest_with_ports(st, u, [port])
            i = float(ia[0])
            v = st.v(z, u, ia)
        self.region, self.z, self.i_port, self.vnow = region, z, i, v
        return self.vnow

    def _advance(self, region, clamp, u):
        st = self.modes[(region, clamp)]
        i = 0.0
        if region != "n":
            i = self._solve_port(st, st.port_p(self.z, u), region, clamp)
        ia = np.array([i]) if region != "n" else None
        z = st.step(self.z, u, ia)
        return z, st.v(z, u, ia), i

    def _next_region(self, region, clamp, v, i, v_out_l):
        """The region the end-of-step solution says the amplifier is in."""
        vs, vg = v[0], v[3]
        if region == "n":
            if vg > self.v_amp - 0.05:
                return "h"
            if vg - A.DROP < v_out_l:
                return "l"
        elif region == "h":
            if vs > self.v_on:
                return "n"
        else:
            ib = i - (A.diode(vs - V_TTL_LOW) if clamp else 0.0)
            if ib < A.I_LOAD / A.BF:
                return "n"
        return region

    def step(self, clamp, v_out_l, probe=0.0):
        """One step with the clamp diode's cathode low (clamp) or not; v_out_l: the
        voltage the load holds the output at if the follower lets go. Returns the node
        voltages at the end of the step.

        The step is taken in the amplifier's region; if its end says the amplifier left
        that region during the step, the step is taken again in the new region (once)."""
        self.clamp = clamp
        u = np.array([1.0, v_out_l, probe])
        region = self.region
        z, v, i = self._advance(region, clamp, u)
        nxt = self._next_region(region, clamp, v, i, v_out_l)
        if nxt != region:
            region = nxt
            z, v, i = self._advance(region, clamp, u)
            nxt = self._next_region(region, clamp, v, i, v_out_l)
        self.z, self.i_port, self.region = z, i, nxt
        if region == "l":
            v = v.copy()
            v[4] = v_out_l
        self.vnow = v
        return v
