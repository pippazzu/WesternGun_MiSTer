"""Block G, the scream (perblock/scream.py), as core code.

The floating-point oscillator, sub-step for sub-step, in fixed point:

- The mirror's input p: three fixed-point iterations from the last value, as there, with
  VT ln(i / IS') through log2.
- The RC node over a sub-step of length h with the output ramping from o_s to o_e and
  the inverting input at m is exactly
      rc' = k rc + (1 - k) rp (o_s / 100 k + m / 560 k) + rp / 100 k (o_e - o_s) g(h),
      k = exp(-h / tau),  g(h) = 1 - (tau / h)(1 - k)
  (the model's _rc). For the whole sub-step k and g are constants; for the two parts of
  a sub-step with a switching they are read from tables of the part's length.
- The comparator's charge, the switching instant (a reciprocal), the edges measured in
  SPICE (the same tables, on a time grid of 0.1 us / 2^16 ticks).
- Switch B's two nodes: the model solves each by Newton; here each solution is a table
  of v against w = (the node's current without the diodes) / (its conductance), one per
  conductance, within 0.1 mV of the exact solution on [-4, 14] V.

Ports read: noise (TR2's collector less its DC, FV), sw_b (0 or 1), x_mix_b (M's last
step, FV). Written: v_scr (switch B's output side), scr_out (the oscillator's output).
"""
import math

import numpy as np
from scipy.optimize import brentq

from .. import parts as P
from ..perblock import lm3900 as A
from ..perblock import scream as SF
from .isa import FD, FI, FV, Table

TICK = 0.1e-6 / 2 ** 16     # time unit (s): the edge tables' 0.1 us is 2^16 ticks
FQ = 60                     # charge: 2^-60 C
W_RANGE, W_STEP_BITS = (-4.0, 14.0), 6
HT_STEP_BITS = 12           # k(h), g(h) tables: 2^12 ticks a step


def _tick(t):
    return round(t / TICK)


def _clamp_table(name, g):
    def solve(w):
        f = lambda v: g * v - g * w + SF._diode(v - P.VCC)[0] - SF._diode(-v)[0]
        return brentq(f, -6, 20, xtol=1e-13)
    n = int((W_RANGE[1] - W_RANGE[0]) * 2 ** W_STEP_BITS) + 1
    ws = W_RANGE[0] + np.arange(n) * 2.0 ** -W_STEP_BITS
    return Table(name, x0=round(W_RANGE[0] * 2 ** FV), F=FV - W_STEP_BITS,
                 values=[round(solve(w) * 2 ** FV) for w in ws])


def _edge_table(name, values):
    return Table(name, x0=0, F=16, values=[round(v * 2 ** FV) for v in values])


def _h_tables(tau, h):
    n = int(math.ceil(_tick(h) / 2 ** HT_STEP_BITS)) + 2
    hs = np.arange(n) * 2.0 ** HT_STEP_BITS * TICK
    k = np.exp(-hs / tau)
    g = np.array([1 - tau / x * (1 - math.exp(-x / tau)) if x > 0 else 0.0 for x in hs])
    one_minus_k = Table("rc_1mk", x0=0, F=HT_STEP_BITS, values=[round((1 - x) * 2 ** FD) for x in k])
    gt = Table("rc_g", x0=0, F=HT_STEP_BITS, values=[round(x * 2 ** FD) for x in g])
    return one_minus_k, gt


def emit(p, s: SF.Scream):
    """One step (SF.SUB sub-steps) of the scream (a Scream at its start) into program p."""
    h = s.h
    tau, rp = s.tau, s.rp
    st = {k: p.state("scr." + k, round(getattr(s, k) * 2 ** FV)) for k in ("rc", "out", "p", "m", "q1", "a", "b", "qc")}
    high = p.state("scr.high", int(s.high))
    armed = p.state("scr.armed", int(s.armed))
    t_edge = p.state("scr.t_edge", _tick(s.t_edge))
    q = p.state("scr.q", round(s.q * 2 ** FQ))
    rise, fall = _edge_table("rise", s.rise), _edge_table("fall", s.fall)
    t1mk, tg = _h_tables(tau, h)
    g_open, g_closed = 0.1e-6 / h, 0.1e-6 / h + 1 / P.SW_RON
    g_b = 1 / P.SW_RON + 1 / 220e3
    tab_open, tab_closed, tab_b = (_clamp_table("clamp_a0", g_open), _clamp_table("clamp_a1", g_closed),
                                   _clamp_table("clamp_b", g_b))
    vr7 = s.vr7
    G_SUM = 1 / 2.2e6 + 1 / 1e6 + 1 / vr7
    IS_M = A.IS * (1 + 2 / A.BF)
    IS_Q = A.IS * (1 + 1 / A.BR)
    VTL = A.VT * math.log(2)
    H = _tick(h)
    k_h = math.exp(-h / tau)
    g_h = 1 - tau / h * (1 - k_h)

    def mirror_v(ip):
        """VT ln(ip / IS') (FV) from ip (FI), at least 1 unit."""
        lg = p.log2(p.max(ip, p.const(1)), 0, FV)
        return p.mac([(lg, VTL, FV)], FV, init=p.cf(-VTL * math.log2(IS_M * 2 ** FI)))

    def mirror(out, c1):
        """(mirrored current FI, p FV), three iterations from st['p'] (the model's)."""
        pp = st["p"]
        for _ in range(3):
            ip = p.mac([(pp, -G_SUM, FV), (out, 1 / 1e6, FV), (c1, 1 / vr7, FV)], FI,
                       init=p.cf(P.VCC / 2.2e6, FI))
            pp = mirror_v(ip)
        return p.mac([(ip, A.MIRROR_GAIN, FI)], FI), pp

    def margin(rc, im):
        return p.mac([(rc, 1 / 560e3, FV)], FI, init=p.sub(p.cf(-SF.V_M / 560e3, FI), im))

    def minus(rc, im, fhigh):
        """The inverting input (model's _minus); V_M_LOW while the output is low."""
        mm = p.cf(0.03)
        for _ in range(3):
            short = p.sub(im, p.mac([(rc, 1 / 560e3, FV), (mm, -1 / 560e3, FV)], FI))
            lg = p.log2(short, 0, FV)       # short <= 0: most negative, so V_M below
            val = p.mac([(lg, -VTL, FV)], FV, init=p.add(st["p"], p.cf(VTL * math.log2(IS_Q * 2 ** FI))))
            mm = p.min(p.cf(SF.V_M), val)
        return p.sel(fhigh, mm, p.cf(SF.V_M_LOW))

    def edge(fhigh, t):
        return p.sel(fhigh, p.tab(rise, t), p.tab(fall, t))

    def rc_full(rc, o_s, o_e, m):
        return p.mac([(rc, k_h - 1, FV), (o_s, (1 - k_h) * rp / 100e3, FV), (m, (1 - k_h) * rp / 560e3, FV),
                      (o_e, rp / 100e3 * g_h, FV), (o_s, -rp / 100e3 * g_h, FV)], FV, init=rc)

    def rc_part(rc, o_s, o_e, m, hp):
        """The RC node after hp ticks (a register)."""
        omk = p.tab(t1mk, hp)
        g = p.tab(tg, hp)
        a0 = p.mac([(o_s, rp / 100e3, FV), (m, rp / 560e3, FV)], FV)
        r1 = p.add(rc, p.mul(p.sub(a0, rc), omk, 26, sb=FD - 26))
        return p.add(r1, p.mac([(p.mul(p.sub(o_e, o_s), g, 26, sb=FD - 26), rp / 100e3, FV)], FV))

    with p.scope():
        noise_c = p.add(p.get("noise"), p.cf(P.NOISE_C_DC), name="noise_c")
        swb = p.get("sw_b")
        mix_b = p.get("x_mix_b")
        sub = p.reg("sub")
        p.mov(p.const(SF.SUB), d=sub)
        top = p.new_label("scr_sub")
        p.label(top)
        with p.scope():
            fh = p.flag()
            p.gt(high, 0, f=fh)
            o0 = st["out"]
            c1 = p.sub(noise_c, st["q1"], name="c1")
            im0, _ = mirror(o0, c1)
            m0 = margin(st["rc"], im0)
            p.mov(minus(st["rc"], im0, fh), d=st["m"])
            o1 = edge(fh, p.add(t_edge, p.const(H)))
            rc1 = rc_full(st["rc"], o0, o1, st["m"])
            im1, p1 = mirror(o1, c1)
            m1 = margin(rc1, im1)
            # thresholds: falling while high (excess above MARGIN_FALL), rising while low
            thr = p.sel(fh, p.cf(SF.MARGIN_FALL, FI), p.cf(SF.MARGIN_RISE, FI))
            qtrig = p.sel(fh, p.cf(SF.Q_FALL, FQ), p.cf(SF.Q_RISE, FQ))
            d0, d1 = p.sub(m0, thr), p.sub(m1, thr)
            sd0 = p.sel(fh, d0, p.sub(0, d0))
            sd1 = p.sel(fh, d1, p.sub(0, d1))
            with p.flags():
                arm_now = p.for_(p.lt(sd0, 0), p.lt(sd1, 0))
                p.sel(p.for_(p.gt(armed, 0), arm_now), p.const(1), 0, d=armed)
            q0 = p.mov(q)
            qn = p.max(0, p.mac([(sd0, 0.5 * h, FI), (sd1, 0.5 * h, FI)], FQ, init=q0))
            with p.flags():
                p.sel(p.gt(armed, 0), qn, q0, d=q)
            cross = p.flag()
            p.ge(q, qtrig, f=cross)
            new_t = p.add(t_edge, p.const(H))
            skip = p.new_label("scr_nocross")
            p.bf(cross, skip)
            # ---- a switching inside this sub-step, at fraction f
            num = p.sub(qtrig, q0)
            den = p.sub(q, q0)
            # f = num / den in FD: 2^50 / den (full precision as the first operand) times
            # num (below Q_FALL, 2^24 units, so a whole second operand)
            rden = p.rcp(den, 0, 50)
            f = p.mul(rden, num, 50 - FD)
            f = p.max(0, p.min(f, p.cf(1.0, FD)))
            hp1 = p.mul(p.const(H), f, FD - 6, sb=6)
            om = p.add(o0, p.mul(p.sub(o1, o0), f, FD - 6, sb=6))
            rcm = rc_part(st["rc"], o0, om, st["m"], hp1)
            # the new edge
            p.sub(p.const(1), high, d=high)
            p.mov(0, d=armed)
            p.mov(0, d=q)
            p.gt(high, 0, f=fh)
            p.mov(minus(rcm, im0, fh), d=st["m"])
            hp2 = p.sub(p.const(H), hp1)
            o_new0 = edge(fh, 0)
            p.mov(edge(fh, hp2), d=o1)
            p.mov(rc_part(rcm, o_new0, o1, st["m"], hp2), d=rc1)
            _, pnew = mirror(o1, c1)
            p.mov(pnew, d=p1)
            p.mov(hp2, d=new_t)
            p.label(skip)
            p.mov(new_t, d=t_edge)
            p.mov(rc1, d=st["rc"])
            p.mov(o1, d=st["out"])
            p.mov(p1, d=st["p"])
            # the noise coupling: q1 -> (noise_c - p) with exp(-h / tau_c1)
            kq = math.exp(-h / s.tau_c1)
            p.mac([(st["q1"], kq - 1, FV), (noise_c, 1 - kq, FV), (st["p"], kq - 1, FV)], FV,
                  init=st["q1"], d=st["q1"])
            # switch B: its input side a, then (closed) its output side b
            fsw = p.flag()
            p.gt(swb, 0, f=fsw)
            dq = p.sub(st["out"], st["qc"])
            wa_open = p.mac([(dq, g_open / g_open, FV)], FV)
            wa_closed = p.mac([(dq, g_open / g_closed, FV), (st["b"], (1 / P.SW_RON) / g_closed, FV)], FV)
            a_new = p.sel(fsw, p.tab(tab_closed, wa_closed), p.tab(tab_open, wa_open))
            p.mov(a_new, d=st["a"])
            p.sub(st["out"], st["a"], d=st["qc"])
            wb = p.mac([(st["a"], (1 / P.SW_RON) / g_b, FV), (mix_b, (1 / 220e3) / g_b, FV)], FV)
            p.sel(fsw, p.tab(tab_b, wb), mix_b, d=st["b"])
            p.sub(sub, p.const(1), d=sub)
            with p.flags():
                p.bt(p.gt(sub, 0), top)
        p.put("v_scr", st["b"])
        p.put("scr_out", st["out"])
