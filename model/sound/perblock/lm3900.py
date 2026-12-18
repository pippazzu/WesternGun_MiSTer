"""The LM3900 stand-in (tests/spice/models.lib, NORTON) as the per-block models use it.

The stand-in's gain transistor Q1 has its base at the inverting input s and its
collector at the gain node g, loaded by a 200 uA source; a Darlington follower drives
the output from g; a 1.3 mA pull-down and an output PNP sink. In a block, the amplifier
is in one of three regions, each linear (or with one junction left as a port):

  'n'  normal: Q1 active, linearised at its operating point (transconductance, input
       conductance and the Early effect as SPICE computes it); the follower on, the
       output one drop below g through the follower's output resistance.
  'h'  upper limit: Q1 carries less than the load's 200 uA, so g sits at the supply
       (the load source's tanh holds it there, about 500 ohms); the output a drop below.
       The inverting input is left to the network, with Q1's base current (and a clamp
       diode, if any) as the port.
  'l'  lower limit: Q1 saturated, g at its saturation voltage; the follower off, the
       output held by the pull-down or the PNP against the load's current (an input of
       the block: the load is outside). The inverting input is Q1's saturated base
       junction, the port.

Figures here come from models.lib through model/sound/parts.py.
"""
import math

from scipy.special import wrightomega

import numpy as np
from scipy.optimize import brentq

from .. import parts as P

VT = P.VT
IS, BF, BR, VAF = P.NORTON_IS, P.NORTON_BF, P.NORTON_BR, P.NORTON_VAF
I_LOAD = P.NORTON_IC0
I_PD = P.NORTON_PULLDOWN
V_SOFT = P.NORTON_V_SOFT
CC = P.NORTON_CC
DROP = P.NORTON_DROP
MIRROR_GAIN = P.NORTON_MIRROR_GAIN
# follower output resistance at the pull-down's current: the output transistor's
# 1/gm plus the driver's, divided by the output transistor's beta
R_FOLLOW = VT / I_PD + VT / (I_PD / BF) / BF
R_LOAD_SAT = V_SOFT / I_LOAD          # the load source's slope where it stops, at the supply
PNP_IS, PNP_BF = P.NORTON_PNP_IS, P.NORTON_PNP_BF


def q1(vbe, vbc):
    """Gummel-Poon collector and base currents of Q1 (forward Early effect only, as the
    stand-in's QNORN)."""
    ef, er = math.exp(vbe / VT), math.exp(vbc / VT)
    ic = IS * (ef - er) * (1 - vbc / VAF) - IS / BR * (er - 1)
    ib = IS / BF * (ef - 1) + IS / BR * (er - 1)
    return ic, ib


def q1_small_signal(vs, vg, h=1e-6):
    """Partial derivatives of Q1's currents in vs (base) and vg (collector)."""
    def f(a, b):
        return np.array(q1(a, a - b))
    d_s = (f(vs + h, vg) - f(vs - h, vg)) / (2 * h)
    d_g = (f(vs, vg + h) - f(vs, vg - h)) / (2 * h)
    return f(vs, vg), d_s, d_g


def v_on():
    """Inverting-input voltage at which Q1 carries the full load (the edge of 'h')."""
    return brentq(lambda v: q1(v, v - 4.0)[0] - I_LOAD, 0.4, 0.8)


def v_sat(vs):
    """Gain node with Q1 saturated by base voltage vs, sinking the load."""
    return brentq(lambda vg: q1(vs, vs - vg)[0] - I_LOAD, 1e-4, vs)


def saturated_base(vs):
    """Q1's base current with its base at vs and its collector wherever Q1 sinks exactly
    the load (saturated: the collector-base junction carries the excess). Below the
    voltage where Q1 can carry the load at all, the active base current."""
    if q1(vs, vs - 20.0)[0] <= I_LOAD:
        return q1(vs, vs - 20.0)[1]
    vg = brentq(lambda g: q1(vs, vs - g)[0] - I_LOAD, 1e-6, 20.0)
    return q1(vs, vs - vg)[1]


def saturated_base_table(v0=0.55, v1=0.75, n=2001):
    v = np.linspace(v0, v1, n)
    return v, np.array([saturated_base(x) for x in v])


def mirror_current(v_source, r_source):
    """Current the non-inverting input's mirror pulls out of the inverting input."""
    return MIRROR_GAIN * P.mirror_input(v_source, r_source)


def diode(v, IS_d=P.D1S2075["IS"], N=P.D1S2075["N"], RS=0.568 + P.TTL_R_OUT):
    """1S2075 (models.lib, RS included) in series with a TTL output's 50 ohm: current
    for v across both (v may be negative). Closed form through the Wright omega
    function: i + IS = (n VT / RS) w(ln(IS RS / n VT) + (v + IS RS) / n VT)."""
    nvt = N * VT
    if v <= 0:
        return IS_d * (math.exp(v / nvt) - 1)
    x = math.log(IS_d * RS / nvt) + (v + IS_d * RS) / nvt
    return nvt / RS * float(wrightomega(x).real) - IS_d


def held_output(i_in, vg=None):
    """Output voltage while the follower is off: the load pushes i_in into the output,
    the soft pull-down (models.lib: 1.3 mA tanh(v / 0.1 V)) and the output PNP (emitter
    at the output, base at the gain node vg) take it."""
    if i_in <= 0:
        return 0.0
    vg = v_sat(0.617) if vg is None else vg
    k = PNP_IS * (1 + 1 / PNP_BF)

    def taken(v):
        return I_PD * math.tanh(v / V_SOFT) + k * (math.exp(min((v - vg) / VT, 80)) - 1)
    return brentq(lambda v: taken(v) - i_in, 0.0, 3.0)


def stamp_normal(n, s, g, out, vs0, vg0, one="one"):
    """Add an amplifier in its normal region to network n: Q1 linearised at (vs0, vg0)
    from s (base) to g (collector), the load into g, the follower from g to out."""
    (ic0, ib0), d_s, d_g = q1_small_signal(vs0, vg0)
    n.vccs(g, "0", s, "0", d_s[0])
    n.g(g, "0", d_g[0])
    n.current(g, one, -(ic0 - d_s[0] * vs0 - d_g[0] * vg0))
    n.g(s, "0", d_s[1])
    n.vccs(s, "0", g, "0", d_g[1])
    n.current(s, one, -(ib0 - d_s[1] * vs0 - d_g[1] * vg0))
    n.current(g, one, I_LOAD)
    n.vccs("0", out, g, out, 1.0 / R_FOLLOW)
    n.current(out, one, -DROP / R_FOLLOW)


def normal_point(r_feedback, i_mirror, i_extra=0.0):
    """DC operating point (vs, vg) of an amplifier in its normal region with r_feedback
    from its output to its inverting input (the only DC path there), the mirror's
    current and any other current i_extra out of the inverting input."""
    from scipy.optimize import fsolve

    def eq(x):
        vs, vg = x
        ic, ib = q1(vs, vs - vg)
        return [(vg - DROP - vs) / r_feedback - i_mirror - ib - i_extra, ic - I_LOAD]
    return fsolve(eq, [0.61, 4.0], xtol=1e-13)
