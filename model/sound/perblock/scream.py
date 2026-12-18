"""Block G: the scream (trace section 5).

IC4 amp 2 is a relaxation oscillator. Its + input is the LM3900's current mirror: the
diode-connected input transistor takes the currents of 2.2 M from Vcc, 1 M from the
output and VR7 from the noise (through 0.1 uF), and the mirror pulls the same current,
times 1 / (1 + 2 / BF), out of the - input. The - input takes 560 k from the RC node
(100 k from the output, 1000 pF to ground). The output switches low when the RC
node's current through 560 k (from the base voltage V_M) exceeds the mirrored current
(MARGIN_FALL), and high when the excess falls below what keeps Q1 saturated
(MARGIN_RISE). While the output is high the - input is not held by Q1: the mirror's
output transistor saturates and sets it (_minus).

Between switchings, the RC node, the noise coupling and the mirror's input are exact
(first-order, the output moving linearly within a sub-step, SUB sub-steps a step). The
comparator does not switch the instant the currents cross: the excess must first
charge Q1's base and the compensation capacitor. The model integrates the excess beyond the
threshold (never below zero) and switches when it reaches Q_FALL or Q_RISE, read off
SPICE's noiseless waveforms where the output has visibly left its level; this also
averages the noise over those microseconds as the circuit does. After a switching the
output follows its edge, measured in SPICE (characterize_scream.py) from the same
trigger: the fall is slow, the output sinking through its PNP into the coupling
capacitor, clamped by switch B's protection diodes.

Switch B's two sides (0.1 uF coupling, the protection diodes, 500 ohm, 220 k into the
mixer base) are solved implicitly each sub-step (backward Euler, a scalar diode solve
per node). The block hands the mixer switch B's output (block M takes its 220 k).
"""
import json
import math
from pathlib import Path

import numpy as np

from .. import parts as P
from . import lm3900 as A

V_M = 0.611                 # the - input (Q1's base) at the switchings, from SPICE
V_M_LOW = 0.618             # ... while Q1 is saturated (output low), SPICE's mean
MARGIN_FALL = 0.0           # current excess (A) above which the fall builds up
MARGIN_RISE = 1.4e-6        # ... and below which the rise does
Q_FALL = 10e-12             # charge (C) the excess must bring before the output falls
Q_RISE = 3.3e-12            # ... and the shortfall before it rises (both from SPICE)
MIRROR_GAIN = A.MIRROR_GAIN
DATA = Path(__file__).resolve().parent / "data" / "scream_edges.json"
SUB = 2                     # sub-steps per step
D_RS = 0.568


def mirror_v(i):
    """The mirror input's voltage at current i (diode-connected QNORN, two bases)."""
    return A.VT * math.log(max(i, 1e-12) / (A.IS * (1 + 2 / A.BF)) + 1)


def _diode(v):
    """Protection diode (1S2075 with its RS): current and slope at v."""
    if v < -1:
        return 0.0, 0.0
    i = A.diode(v, RS=D_RS)
    nvt = P.D1S2075["N"] * A.VT
    return i, 1 / (nvt / (i + P.D1S2075["IS"]) + D_RS)


def _clamp_node(g, i_rhs, v):
    """Solve g v - i_rhs + d(v - Vsw) - d(-v) = 0 (the switch's protection diodes, to
    its supply and to ground) by Newton from v, steps limited to 0.1 V."""
    for _ in range(60):
        iu, gu = _diode(v - P.VCC)
        il, gl = _diode(-v)
        dv = -(g * v - i_rhs + iu - il) / (g + gu + gl)
        dv = max(-0.1, min(0.1, dv))
        v += dv
        if abs(dv) < 1e-10:
            break
    return v


class Scream:
    def __init__(self, dt, vr7=100e3):
        d = json.loads(DATA.read_text())
        self.edge_dt = d["dt_us"] * 1e-6
        self.fall = np.array(d["fall"])
        self.rise = np.array(d["rise"])
        self.h = dt / SUB
        self.vr7 = vr7
        self.rp = 1 / (1 / 100e3 + 1 / 560e3)
        self.tau = self.rp * 1000e-12
        self.tau_c1 = vr7 * 0.1e-6
        self.start(P.NOISE_C_DC, 3.43)

    def _out_at(self, t_edge):
        tab = self.rise if self.high else self.fall
        x = t_edge / self.edge_dt
        if x >= len(tab) - 1:
            return float(tab[-1])
        i = int(x)
        return float(tab[i] + (tab[i + 1] - tab[i]) * (x - i))

    def _mirror(self, out, c1):
        """Mirrored current and the mirror input's voltage (fixed point, from the last)."""
        p = self.p
        for _ in range(3):
            ip = (P.VCC - p) / 2.2e6 + (out - p) / 1e6 + (c1 - p) / self.vr7
            p = mirror_v(ip)
        return MIRROR_GAIN * ip, p

    def _minus(self, rc, im, p):
        """The - input. Output low: Q1's saturated base. Output high: Q1 is off and the
        mirror's output transistor saturates, its collector-base junction carrying what
        the 560 k does not bring: m = p - VT ln((I_m - i_rc) / (IS (1 + 1/BR))), up to
        V_M where Q1 takes over."""
        if not self.high:
            return V_M_LOW
        m = 0.03
        for _ in range(3):
            short = im - (rc - m) / 560e3
            m = V_M if short <= 0 else min(V_M, p - A.VT * math.log(short / (A.IS * (1 + 1 / A.BR))))
        return m

    def _rc(self, rc, o0, o1, h):
        """RC node over h with the output moving linearly from o0 to o1 and the - input
        at self.m (exact for a ramp)."""
        k = math.exp(-h / self.tau)
        a0 = self.rp * (o0 / 100e3 + self.m / 560e3)
        slope = self.rp * (o1 - o0) / 100e3 / h
        # x' = (a0 + slope t - x) / tau
        return (a0 - slope * self.tau) + slope * h + (rc - a0 + slope * self.tau) * k

    def start(self, noise_c, mix_b):
        """Power-on, with TR2's collector at noise_c and the mixer base at mix_b. The
        oscillator has no rest point: start it just after a rise, the RC node a little
        below its lowest swing, the couplings and switch B at rest."""
        self.high = True            # which edge the output last took
        self.t_edge = 0.0           # time since it
        self.armed = False          # the next switching may happen (see _sub)
        self.q = 0.0                # charge towards it
        self.out = self._out_at(0.0)
        self.rc = 1.6
        self.p = 0.55               # the mirror's input
        self.m = V_M                # the - input
        self.q1 = noise_c - self.p  # 0.1 uF from the noise: noise_c - c1
        self.a = self.b = mix_b     # switch B's input and output sides
        self.qc = self.out - self.a  # its coupling capacitor

    def _margin(self, rc, out, c1):
        im, p = self._mirror(out, c1)
        return (rc - V_M) / 560e3 - im, p

    def step(self, noise_c, sw_b, mix_b):
        """One step (SUB sub-steps) with TR2's collector at noise_c (absolute, its DC
        included), switch B closed or not. Returns switch B's output side."""
        for _ in range(SUB):
            self._sub(noise_c, sw_b, mix_b)
        return self.b

    def _sub(self, noise_c, sw_b, mix_b):
        h = self.h
        o0 = self.out
        c1 = noise_c - self.q1
        m0, _ = self._margin(self.rc, o0, c1)
        im0, _ = self._mirror(o0, c1)
        self.m = self._minus(self.rc, im0, self.p)
        o1 = self._out_at(self.t_edge + h)
        rc1 = self._rc(self.rc, o0, o1, h)
        m1, p = self._margin(rc1, o1, c1)
        # Right after a switching the margin is still on the far side of the next
        # threshold; the next switching is armed once it has passed it. Then the excess
        # beyond the threshold is integrated (never below zero) until it reaches Q.
        thr, q_trig = (MARGIN_FALL, Q_FALL) if self.high else (MARGIN_RISE, Q_RISE)
        sign = 1.0 if self.high else -1.0
        if not self.armed:
            self.armed = sign * (m0 - thr) < 0 or sign * (m1 - thr) < 0
        q0 = self.q
        if self.armed:
            self.q = max(0.0, q0 + sign * (0.5 * (m0 + m1) - thr) * h)
        crossed = self.q >= q_trig
        if crossed:
            f = min(max((q_trig - q0) / (self.q - q0), 0.0), 1.0)
            # up to the switching, then the new edge for the rest of the sub-step
            om = o0 + (o1 - o0) * f
            rcm = self._rc(self.rc, o0, om, f * h) if f > 0 else self.rc
            self.high = not self.high
            self.armed, self.q = False, 0.0
            self.m = self._minus(rcm, im0, self.p)
            self.t_edge = 0.0
            o_new0 = self._out_at(0.0)
            o1 = self._out_at((1 - f) * h)
            self.t_edge = (1 - f) * h
            rc1 = self._rc(rcm, o_new0, o1, (1 - f) * h) if f < 1 else rcm
            _, p = self._margin(rc1, o1, c1)
        else:
            self.t_edge += h
        self.rc = rc1
        self.out = o1
        self.p = p
        # the noise coupling: 0.1 uF from TR2's collector into VR7, the mirror's input
        # at p (exact for constant p)
        kq = math.exp(-h / self.tau_c1)
        self.q1 = (noise_c - p) + (self.q1 - (noise_c - p)) * kq
        # switch B's input side: C (dout - da)/h = diodes + (a - b)/R (backward Euler)
        cg = 0.1e-6 / h
        g_ab = 1 / P.SW_RON if sw_b else 0.0
        a_free_i = cg * (self.out - self.qc) + g_ab * self.b
        self.a = _clamp_node(cg + g_ab, a_free_i, self.a)
        self.qc = self.out - self.a
        if sw_b:
            g_bm = 1 / 220e3
            self.b = _clamp_node(g_ab + g_bm, g_ab * self.a + g_bm * mix_b, self.b)
        else:
            self.b = mix_b
        return self.b
