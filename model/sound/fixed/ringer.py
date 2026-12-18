"""A ringing filter (perblock/ringer.py) as core code.

The floating-point filter's six modes (amplifier region 'n', 'h', 'l' times the clamp
diode) each become a straight path of coefficient rows; 'h' and 'l' solve their ports
by Newton (newton.py). With the clamp, the diode is a port of its own (its 50.6 ohm in
K, its cathode's 0.2 V in p) beside Q1's base junction; the floating-point model sums the
two into one port. If the end of a step says the amplifier left its region, the step is
taken again in the new one (once), as there.

Ports read: clamp_<f> (0 or 1), il_<f> (the current the load pushes into the output, M's
last step, FI), probe_<f> (a test current into the inverting input, FI; 0 in the core).
Port written: f_<f> (the output, FV).
"""
import math

import numpy as np

from .. import parts as P
from ..perblock import lm3900 as A
from ..perblock import ringer as RF
from .isa import FI, FS, FV, Table
from .newton import exp_port, log_table, newton

HELD_STEP_BITS = 18         # held output's table: 2^-18 A steps
HELD_MAX = 4e-3
D_RS = 0.568 + P.TTL_R_OUT  # the clamp diode's series resistance with the TTL output's
L_STEP_BITS = 12            # saturated base's table: 2^-12 V steps


def held_table():
    n = int(math.ceil(HELD_MAX * 2 ** HELD_STEP_BITS)) + 1
    vals = [round(A.held_output(k * 2.0 ** -HELD_STEP_BITS) * 2 ** FV) if k else 0 for k in range(n)]
    return Table("held", x0=0, F=FI - HELD_STEP_BITS, values=vals)


def _ports(f: RF.Ringer, region, clamp):
    if region == "h":
        base = exp_port(A.IS / A.BF, A.VT, c=A.IS / A.BF + A.IS / A.BR)
    else:
        base = sat_base_port()
    ports = [base]
    if clamp:
        ports.append(exp_port(P.D1S2075["IS"], P.D1S2075["N"] * A.VT))
    return ports


L_RANGE = (0.45, 0.95)      # wider than the floating-point table's [0.55, 0.75]: Newton may
                            # pass outside it, where a flat table would mislead it
_L_TABLE = []


def sat_base_port():
    """Q1's saturated base current (lm3900.saturated_base) as a table of L."""
    from .newton import Port
    if not _L_TABLE:
        _L_TABLE.append(log_table("sat_base", A.saturated_base, *L_RANGE, L_STEP_BITS))
    return Port("tab", table=_L_TABLE[0])


def emit(p, name, f: RF.Ringer):
    """One step of filter `name` (a Ringer at its start) into program p."""
    z = p.states(f"{name}.z", [round(x * 2 ** FS) for x in f.z])
    region = p.state(f"{name}.region", {"n": 0, "h": 1, "l": 2}[f.region])
    vb = p.state(f"{name}.vb", round(f.vnow[0] * 2 ** FV))
    vd = p.state(f"{name}.vd", round((f.vnow[0] - RF.V_TTL_LOW) * 2 ** FV))
    ONE = p.cf(1.0)
    with p.scope():
        clamp = p.get(f"clamp_{name}")
        i_in = p.get(f"il_{name}")
        probe = p.get(f"probe_{name}")
        cf = p.flag()
        p.gt(clamp, 0, f=cf)
        with p.flags():
            vol = p.sel(p.gt(i_in, 0), p.tab(held_table(), i_in), 0, name="v_out_l")
        u = [ONE, vol, probe]
        ufrac = [FV, FV, FI]
        reg, nreg, passes = p.reg("pass_region"), p.reg("next_region"), p.reg("passes")
        p.mov(region, d=reg)
        p.mov(0, d=passes)
        zn = [p.reg(f"zn{k}") for k in range(4)]
        vs, vg, vo, ib = p.reg("vs"), p.reg("vg"), p.reg("vo"), p.reg("ib")
        top, after = p.new_label("pass"), p.new_label("after")
        p.label(top)
        lab = {(r, c): p.new_label(f"{name}_{r}{c}") for r in "nhl" for c in (0, 1)}
        with p.flags():
            p.bf(p.le(reg, 0), "_h_or_l_" + name)
            p.bt(cf, lab["n", 1])
            p.jmp(lab["n", 0])
            p.label("_h_or_l_" + name)
            p.bf(p.le(reg, p.const(1)), "_l_" + name)
            p.bt(cf, lab["h", 1])
            p.jmp(lab["h", 0])
            p.label("_l_" + name)
            p.bt(cf, lab["l", 1])
            p.jmp(lab["l", 0])
        for r in "nhl":
            for c in (0, 1):
                p.label(lab[r, c])
                with p.scope():
                    _path(p, f, f.modes[(r, c)], r, c, z, u, ufrac, zn, (vs, vg, vo, ib), vb, vd, vol, nreg)
                p.jmp(after)
        p.label(after)
        with p.flags():
            redo = p.fand(p.le(passes, 0), p.for_(p.lt(nreg, reg), p.lt(reg, nreg)))
            p.mov(p.const(1), d=passes)
            # the pass's own region decides the output; the next pass (if any) starts in nreg
            out = p.sel(p.ge(reg, p.const(2)), vol, vo, name="out")
            p.mov(nreg, d=reg)
            p.bt(redo, top)
        p.mov(nreg, d=region)
        for k in range(4):
            p.mov(zn[k], d=z[k])
        p.put(f"f_{name}", out)
        p.put(f"vs_{name}", vs)


def _path(p, f, st, r, c, z, u, ufrac, zn, outs, vb, vd, vol, nreg):
    """Rows of one mode; the region test sets nreg."""
    vs, vg, vo, ib = outs
    nz = len(z)
    Dm = st.Ad - np.eye(nz)
    HA = st.Hz @ st.Ad
    HB = st.Hz @ st.Bd + st.Hu
    zterms = lambda row: [(z[j], row[j], FS) for j in range(nz)]
    uterms = lambda row: [(u[j], row[j], ufrac[j]) for j in range(len(u))]
    if r == "n":
        for k in range(nz):
            p.mac(zterms(Dm[k]) + uterms(st.Bd[k]), FS, init=z[k], d=zn[k])
        for node, d in ((0, vs), (3, vg), (4, vo)):
            p.mac(zterms(HA[node]) + uterms(HB[node]), FV, d=d)
        p.mov(vs, d=vb)
        p.sub(vs, p.cf(RF.V_TTL_LOW), d=vd)
        with p.flags():
            fh = p.gt(vg, p.cf(f.v_amp - 0.05))
            fl = p.lt(p.sub(vg, p.cf(A.DROP)), vol)
            p.sel(fh, p.const(1), p.sel(fl, p.const(2), 0), d=nreg)
        return
    ports = _ports(f, r, c)
    k = float(st.pk[0, 0])
    ps = p.mac([(z[j], st.pa[0, j], FS) for j in range(nz)]
               + [(u[j], st.pb[0, j], ufrac[j]) for j in range(len(u))], FV, name="p_s")
    if c:
        pd = p.sub(ps, p.cf(RF.V_TTL_LOW), name="p_d")
        K = np.array([[k, k], [k, k - D_RS]])
        fi = newton(p, ports, [ps, pd], [vb, vd], {0: K}, 1)
        itot = p.add(fi[0], fi[1], name="i_port")
    else:
        fi = newton(p, ports, [ps], [vb], {0: np.array([[k]])}, 1)
        itot = fi[0]
    p.mov(fi[0], d=ib)
    HI = st.Hz @ st.Di + st.Hi
    for kk in range(nz):
        p.mac(zterms(Dm[kk]) + uterms(st.Bd[kk]) + [(itot, st.Di[kk, 0], FI)], FS, init=z[kk], d=zn[kk])
    for node, d in ((0, vs), (3, vg), (4, vo)):
        p.mac(zterms(HA[node]) + uterms(HB[node]) + [(itot, HI[node, 0], FI)], FV, d=d)
    with p.flags():
        if r == "h":
            p.sel(p.gt(vs, p.cf(f.v_on)), 0, p.const(1), d=nreg)
        else:
            p.sel(p.lt(ib, p.cf(A.I_LOAD / A.BF, FI)), 0, p.const(2), d=nreg)
