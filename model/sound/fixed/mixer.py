"""Block M, the mixer and the output (perblock/mixer.py), as core code.

One network in four modes (switches B and D), three ports solved by Newton (newton.py):
TR3's transport current (a table of L against v_be: the Gummel-Poon current with its
Early factor and high injection, as the floating-point model's), switch D's lower
diode (its series resistance in K) and TR3's reverse current.

Ports read: sw_b, sw_d, ttl9 (0 or 1), f_<filter> (the filters' outputs, this step, FV),
x_v_gun, x_v_scr (S's and G's last step, FV), probe_m (a test current into the base,
FI; 0 in the core). Written: mix_b, p5, il_<filter> (the current each filter's load
pushes into its output, FI), and the probes mix_c, mix_e, fs_bus.
"""
import copy

import numpy as np

from .. import parts as P
from ..perblock import mixer as MF
from .isa import FI, FS, FV
from .linear_rows import Rows
from .newton import Port, exp_port, log_table, newton

T_RANGE = (0.0, 1.4)        # TR3's transport table, volts
T_STEP_BITS = 10


def _transport_port(m: MF.Mixer):
    IS, VAF, IKF = (P.Q2SC458[k] for k in ("IS", "VAF", "IKF"))
    q1 = 1 / (1 - m.vbc0 / VAF)
    c = IS / q1 * 1.000001          # the current tends to -IS/q1 far below
    t = log_table("tr3", lambda v: m.funcs[0](v)[0], *T_RANGE, T_STEP_BITS, c=c)
    return Port("tab", table=t, c=c)


def _merge_v15(st):
    """The step with the 15 V input's columns folded into the constant's ('one')."""
    s = copy.copy(st)
    io, iv = MF.INPUTS.index("one"), MF.INPUTS.index("v15")
    for attr in ("Bd", "Hu", "pb"):
        a = getattr(st, attr).copy()
        a[:, io] += P.V15 * a[:, iv]
        a[:, iv] = 0
        setattr(s, attr, a)
    return s


def emit(p, m: MF.Mixer):
    """One step of M (a Mixer at its start, mode as started) into program p."""
    keys = [(b, d) for b in (False, True) for d in (False, True)]
    steps = [m.modes[k] for k in keys]
    IN = MF.INPUTS
    steps = [_merge_v15(st) for st in steps]
    z = p.states("mix.z", [round(x * 2 ** FS) for x in m.z])
    vb0 = m.v[m.base.idx["bi"]] - m.v[m.base.idx["mix_e"]]
    vd0 = -m.v[m.base.idx["sw_d_in"]]
    vr0 = m.v[m.base.idx["bi"]] - m.v[m.base.idx["mix_c"]]
    v = p.states("mix.vj", [round(x * 2 ** FV) for x in (vb0, vd0, vr0)])
    D = P.D1S2075
    ports = [_transport_port(m),
             exp_port(D["IS"], D["N"] * P.VT),
             exp_port(P.Q2SC458["IS"], P.VT, vmax=1.2)]
    Ks = []
    for st in steps:
        K = st.pk.copy()
        K[1, 1] -= MF.D_RS
        Ks.append(K)
    with p.scope():
        mode = p.add(p.shl(p.get("sw_b"), 1), p.get("sw_d"))
        p.setmode(mode)
        # everything but the filters' outputs first (the rows' other columns, and the
        # first Newton iteration's evaluation): the filter cores run meanwhile
        u, ufrac, late = [], [], []
        for k, name in enumerate(IN):
            if name == "one":
                u.append(p.cf(1.0))
            elif name == "v15":
                u.append(0)             # merged into 'one'
            elif name.startswith("f_"):
                u.append(p.reg(name))   # read after the wait
                late.append(k)
            elif name in ("v_gun", "v_scr"):
                u.append(p.get("x_" + name))
            elif name == "ttl9":
                with p.flags():
                    u.append(p.sel(p.gt(p.get("ttl9"), 0), p.cf(P.TTL_HIGH), p.cf(P.TTL_LOW), name="v_ttl9"))
            elif name == "probe":
                u.append(p.get("probe_m"))
            else:
                raise ValueError(name)
            ufrac.append(FI if name == "probe" else FV)
        early = [k for k in range(len(IN)) if k not in late]
        rows = Rows(steps, z, u, ufrac)
        e = lambda node: m.base.vec({node: 1.0})
        outs = [("mix_b", e("mix_b"), FV), ("p5", e("p5"), FV)]
        for f in MF.FILTERS:
            if f in MF.FOOTSTEPS:
                vec = (e(f"o_{f}") - e(f"fo_{f}")) / 3.3e3
            else:
                vec = (e("mix_b") - e(f"o_{f}")) / 47e3
            outs.append((f"il_{f}", vec, FI))
        outs += [(probe, e(probe), FV) for probe in ("mix_c", "mix_e", "fs_bus")]
        rowkeys = [("port", j, FV) for j in range(3)] + [("state", k, FS) for k in range(len(z))] \
            + [("node", vec, frac) for _, vec, frac in outs]
        part = [rows.emit(p, kind, key, frac, parts=("z", "u"), uidx=early) for kind, key, frac in rowkeys]

        def filters_in():
            """The wait for the filters, and their columns of every row."""
            p.wait()
            for k in late:
                p.get(IN[k], d=u[k])
            for (kind, key, frac), pre in zip(rowkeys, part):
                rows.emit(p, kind, key, frac, parts=("u",), uidx=late, init=pre, d=pre)

        pv, zpart, opart = part[:3], part[3:3 + len(z)], part[3 + len(z):]
        # the first iteration's evaluation at the warm start runs before the wait
        rows.i = newton(p, ports, pv, v, dict(enumerate(Ks)), 4, late=filters_in)
        for (name, vec, frac), pre in zip(outs, opart):
            p.put(name, rows.emit(p, "node", vec, frac, parts=("i",), init=pre, name=name))
        for k in range(len(z)):
            rows.emit(p, "state", k, FS, parts=("i",), init=zpart[k], d=z[k])
