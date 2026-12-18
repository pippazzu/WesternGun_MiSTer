"""Block S, the shot (perblock/shot.py), as core code.

One network in two modes (switch A open, closed), TR4's forward and reverse transport
currents as ports, solved by Newton (newton.py).

Ports read: sw_a (0 or 1), noise (TR2's collector less its DC, FV), x_mix_b (M's last
step, FV). Written: v_gun (TR4's coupling node, FV) and the probes env, tr4_b, tr4_c,
gun_amp (FV).
"""
from .. import parts as P
from ..perblock import shot as SF
from .isa import FS, FV
from .linear_rows import Rows
from .newton import exp_port, newton

PROBES = (("env", "env"), ("tr4_b", "tb"), ("tr4_c", "tc"), ("gun_amp", "amp"))


def emit(p, s: SF.Shot):
    """One step of the shot (a Shot at its start) into program p."""
    steps = [s.modes[False], s.modes[True]]
    z = p.states("shot.z", [round(x * 2 ** FS) for x in s.z])
    v0 = [s.v[s.idx["bi"]], s.v[s.idx["bi"]] - s.v[s.idx["tc"]]]
    v = p.states("shot.vj", [round(x * 2 ** FV) for x in v0])
    IS = P.Q2SC458["IS"]
    ports = [exp_port(IS, P.VT, vmax=1.2), exp_port(IS, P.VT, vmax=1.2)]
    with p.scope():
        p.setmode(p.get("sw_a"))
        u = [p.cf(1.0), p.get("noise"), p.get("x_mix_b")]
        rows = Rows(steps, z, u, [FV, FV, FV])
        pv = [rows.port_p(p, j, FV, name=f"p{j}") for j in range(2)]
        e = lambda node: s.net.vec({node: 1.0})
        outs = [("v_gun", "o1")] + list(PROBES)
        # everything but the currents' part before the solve
        zpre = [rows.emit(p, "state", k, FS, parts=("z", "u")) for k in range(len(z))]
        opre = [rows.emit(p, "node", e(node), FV, parts=("z", "u")) for _, node in outs]
        rows.i = newton(p, ports, pv, v, {m: st.pk for m, st in enumerate(steps)}, 2)
        for (name, node), pre in zip(outs, opre):
            p.put(name, rows.emit(p, "node", e(node), FV, parts=("i",), init=pre, name=name))
        for k in range(len(z)):
            rows.emit(p, "state", k, FS, parts=("i",), init=zpre[k], d=z[k])
