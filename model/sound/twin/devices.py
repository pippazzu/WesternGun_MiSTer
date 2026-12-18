"""The nonlinear devices of the board as the twin's Newton solver sees them.

Each Element maps its port voltages (voltages across the device) to the currents it
puts into the linear network, with their Jacobian. The device equations are the
stepped model's (model/sound/circuit.py: NortonAmp, NPN, diodes); the Jacobians here
are analytic, where circuit.py takes central differences. That changes only how
Newton converges, not the solution.

Every transcendental function goes through a math library: FloatMath (numpy, the
reference) or the hardware's (hw.py), whose functions are built from IEEE double
operations so that the Verilog can reproduce them bit for bit.
"""
import math

import numpy as np

from ..circuit import EXP_LIMIT


class FloatMath:
    """numpy's functions: the reference the hardware's functions are checked against."""
    exp = staticmethod(math.exp)
    log = staticmethod(math.log)
    log1p = staticmethod(math.log1p)
    tanh = staticmethod(math.tanh)
    sqrt = staticmethod(math.sqrt)


def exp_lin(m, x):
    """exp(x) up to EXP_LIMIT, continued as a straight line above it (circuit.py's
    _exp_lin); returns the value and its slope."""
    if x <= EXP_LIMIT:
        e = m.exp(x)
        return e, e
    e = m.exp(EXP_LIMIT)
    return e * (1.0 + (x - EXP_LIMIT)), e


class Element:
    """A nonlinear device seen from the linear network: port voltages in, currents out.

    ports:     (plus, minus) node index per port voltage (-1 is ground)
    columns:   per current, the MNA rows it enters as [(row, coefficient), ...]
    junctions: (port, IS, n*VT, critical voltage) of each pn junction, for Newton's
               voltage limiting
    """
    ports: list
    columns: list
    junctions: list = []

    def currents(self, m, v):
        """Currents (one per column) and their Jacobian d i / d v at port voltages v,
        with math library m."""
        raise NotImplementedError

    def clip(self, v, dv):
        """Element-specific Newton step limits (in place); none by default."""

    def seed(self, m, v, get):
        """Adjust Newton's start v (in place); get(x index) gives the value of an
        observed node or amplifier current in the solution v came from. Nothing by
        default."""


def _junction(port, IS, nvt):
    # SPICE's critical voltage, above which pnjlim limits a rising junction
    return port, IS, nvt, nvt * math.log(nvt / (math.sqrt(2) * IS))


class Diode(Element):
    def __init__(self, a, k, IS, nvt):
        self.ports = [(a, k)]
        self.columns = [[(a, 1.0), (k, -1.0)]]
        self.junctions = [_junction(0, IS, nvt)]
        self.IS, self.nvt = IS, nvt

    def currents(self, m, v):
        e, de = exp_lin(m, v[0] / self.nvt)
        return np.array([self.IS * (e - 1.0)]), np.array([[self.IS * de / self.nvt]])


def npn(m, q, vbe, vbc):
    """Gummel-Poon NPN without capacitances (circuit.NPN): (ic, ib) into the device
    and their derivatives in (vbe, vbc), analytically.

        ic = IS (ef - er) / qb - IS/BR (er - 1)
        ib = IS/BF (ef - 1) + IS/BR (er - 1)
        qb = q1 (1 + sqrt(1 + 4 q2)) / 2,  q1 = 1 / (1 - vbc/VAF),  q2 = IS (ef - 1) / IKF
    """
    vt = q.vt
    ef, def_ = exp_lin(m, vbe / vt)
    er, der = exp_lin(m, vbc / vt)
    q1 = 1.0 / (1.0 - vbc / q.VAF)
    dq1_bc = q1 * q1 / q.VAF
    if q.IKF == float("inf"):
        s, dq2_be = 1.0, 0.0
    else:
        q2 = q.IS * (ef - 1.0) / q.IKF
        s = m.sqrt(1.0 + 4.0 * q2)
        dq2_be = q.IS * def_ / (vt * q.IKF)
    qb = q1 * (1.0 + s) / 2.0
    dqb_be = q1 * dq2_be / s
    dqb_bc = dq1_bc * (1.0 + s) / 2.0
    it = q.IS * (ef - er) / qb
    dit_be = q.IS * def_ / (vt * qb) - it / qb * dqb_be
    dit_bc = -q.IS * der / (vt * qb) - it / qb * dqb_bc
    ic = it - q.IS / q.BR * (er - 1.0)
    ib = q.IS / q.BF * (ef - 1.0) + q.IS / q.BR * (er - 1.0)
    d = np.array([[dit_be, dit_bc - q.IS * der / (q.BR * vt)],
                  [q.IS * def_ / (q.BF * vt), q.IS * der / (q.BR * vt)]])
    return np.array([ic, ib]), d


class Transistor(Element):
    """NPN; ports (vbe, vbc), currents (ic into the collector, ib into the base); the
    emitter takes -(ic + ib)."""

    def __init__(self, c, b, e, q):
        self.ports = [(b, e), (b, c)]
        self.columns = [[(c, 1.0), (e, -1.0)], [(b, 1.0), (e, -1.0)]]
        self.junctions = [_junction(0, q.IS, q.vt), _junction(1, q.IS, q.vt)]
        self.q = q

    def currents(self, m, v):
        return npn(m, self.q, v[0], v[1])


def amp_load(m, amp, v_c):
    """Current the LM3900's load source pushes into the gain node, and its slope
    (circuit.NortonAmp.load)."""
    t = m.tanh((amp.v_supply - v_c) / amp.v_soft)
    return amp.i_load * t, -amp.i_load / amp.v_soft * (1.0 - t * t)


def amp_pulldown(m, amp, v_out):
    """Current the soft pull-down sinks, and its slope (circuit.NortonAmp.pulldown)."""
    if v_out < 0:
        return 0.0, 0.0
    t = m.tanh(v_out / amp.v_soft)
    return amp.i_pulldown * t, amp.i_pulldown / amp.v_soft * (1.0 - t * t)


class GainStage(Element):
    """An LM3900's gain stage: the gain transistor (emitter grounded, base at the
    inverting input) and the load source into its collector, the gain node c. Ports
    (vbe, vbc); currents (ic - i_load) out of c and ib out of the input. v_c = vbe - vbc."""

    def __init__(self, c, b, q, amp):
        self.ports = [(b, -1), (b, c)]
        self.columns = [[(c, 1.0)], [(b, 1.0)]]
        self.junctions = [_junction(0, q.IS, q.vt), _junction(1, q.IS, q.vt)]
        self.q, self.amp = q, amp

    def currents(self, m, v):
        i, d = npn(m, self.q, v[0], v[1])
        i_load, g_load = amp_load(m, self.amp, v[0] - v[1])
        i[0] -= i_load
        d[0, 0] -= g_load
        d[0, 1] += g_load
        return i, d

    def clip(self, v, dv):
        # Near the supply the load turns off (tanh), and a linear step overshoots it:
        # inside that region v_c moves at most 2 v_soft per iteration, as in circuit.py.
        # circuit.py also limits a step from below into the region to 2 v_soft, so a
        # gain node rising from 8 V to the supply took 30 iterations. Here such a step
        # may go up to 2 v_soft into the region. Same solution, fewer iterations.
        amp = self.amp
        vs = amp.v_soft
        edge = amp.v_supply - 4.0 * vs
        vc, dvc = v[0] - v[1], dv[0] - dv[1]
        if vc > edge:
            new = min(max(dvc, -2.0 * vs), 2.0 * vs)
        elif vc + dvc > edge:
            new = min(dvc, edge + 2.0 * vs - vc)
        else:
            return
        dv[1] = dv[0] - new


class SinkOutput(Element):
    """An LM3900 output with the follower off: the output PNP (emitter at the output,
    base at c) and the soft pull-down. Ports (v_eb = out - c, v_out); currents (PNP
    emitter current, pull-down current), both into the amplifier's output row; the PNP's
    base current also leaves c."""

    def __init__(self, out, c, row, amp):
        self.ports = [(out, c), (out, -1)]
        self.columns = [[(row, -1.0), (c, -1.0 / (amp.pnp_bf + 1))], [(row, -1.0)]]
        self.amp, self.row, self.out = amp, row, out
        self.k = amp.pnp_is * (1.0 + 1.0 / amp.pnp_bf)
        self.v_crit = amp.vt * math.log(amp.vt / (math.sqrt(2) * amp.pnp_is))

    def currents(self, m, v):
        amp = self.amp
        e, de = exp_lin(m, v[0] / amp.vt)
        i_pd, g_pd = amp_pulldown(m, amp, v[1])
        return np.array([self.k * (e - 1.0), i_pd]), np.array([[self.k * de / amp.vt, 0.0], [0.0, g_pd]])

    def seed(self, m, v, get):
        # Right after the follower turns off, v is the follower's solution: v_eb is
        # still -drop (PNP off) while the output sinks more than the pull-down takes.
        # Newton would need many iterations to bring the junction up from there; start
        # it at the voltage that carries that excess. In a step that was already in
        # this mode the excess is the PNP's own current, and nothing changes.
        excess = get(self.row) - amp_pulldown(m, self.amp, get(self.out))[0]
        if excess > 0:
            v[0] = max(v[0], self.amp.vt * m.log1p(excess / self.k))

    def clip(self, v, dv):
        # The pull-down bends within 4 v_soft of ground and stops there with a kink:
        # inside that region the output moves at most 2 v_soft per iteration, a step
        # from above may go to 2 v_soft (circuit.py limits it to 2 v_soft as well, which
        # is slow, see GainStage.clip), and a step across ground lands on it.
        vs = self.amp.v_soft
        if 0 < v[1] < 4.0 * vs:
            dv[1] = min(max(dv[1], -2.0 * vs), 2.0 * vs)
        elif v[1] >= 4.0 * vs and v[1] + dv[1] < 4.0 * vs:
            dv[1] = max(dv[1], 2.0 * vs - v[1])
        if v[1] * (v[1] + dv[1]) < 0:
            dv[1] = -v[1]

    def limit_pnp(self, m, v, dv):
        # the PNP's emitter-base voltage rises by a few VT at most once it conducts
        vt = self.amp.vt
        if v[0] + dv[0] > self.v_crit and dv[0] > 2.0 * vt:
            dv[0] = vt * m.log1p(dv[0] / vt) if v[0] > 0 else self.v_crit - v[0]


def elements(c):
    """The circuit's nonlinear devices as Elements, for its present amplifier modes."""
    gain = {c.nodes[a.c]: a for a in c.amps.values()}
    for a, k, IS, nvt in c.diodes:
        yield Diode(a, k, IS, nvt)
    for col, b, e, q in c.npns:
        if col in gain:
            assert e < 0, "an LM3900 gain transistor has its emitter grounded"
            yield GainStage(col, b, q, gain[col])
        else:
            yield Transistor(col, b, e, q)
    for k, name in enumerate(c.amp_names):
        amp = c.amps[name]
        if amp.output == "sink":
            yield SinkOutput(c.nodes[amp.out], c.nodes[amp.c], c._amp_row(k), amp)


def limit(m, elements, slices, v, dv):
    """Newton step limiting in port coordinates (in place on dv): each element's own
    limits, then each junction on its own.

    circuit.py scales the whole step by one factor, so that the node voltages stay
    consistent; then one clamping diode holds every other port to a few percent of its
    step. Port voltages are independent unknowns here, so each junction is limited
    alone, as SPICE limits each device:
    - rising above the critical voltage: pnjlim, as in circuit.py;
    - falling while forward-biased: Newton's step from above an exponential is about
      one n*VT per iteration, however far the junction overshot. Instead the step goes
      to the voltage at which the junction carries the current of its linearisation,
      i + g dv, when that is positive. The exponential is convex, so this lies below
      Newton's step, and at the solution both agree.
    """
    for el, s in zip(elements, slices):
        el.clip(v[s], dv[s])
        if isinstance(el, SinkOutput):
            el.limit_pnp(m, v[s], dv[s])
    for el, s in zip(elements, slices):
        for port, IS, nvt, v_crit in el.junctions:
            k = s.start + port
            v_old, d = v[k], dv[k]
            v_new = v_old + d
            if d > 0:
                if v_new <= v_crit or d <= 2.0 * nvt:
                    continue
                if v_old > 0:
                    arg = 1.0 + d / nvt
                    v_lim = v_old + nvt * m.log(arg) if arg > 0 else v_crit
                else:
                    v_lim = nvt * m.log(v_new / nvt)
                dv[k] = v_lim - v_old
            elif v_old > 0:
                e, de = exp_lin(m, v_old / nvt)
                i_lin = IS * (e - 1.0) + IS * de / nvt * d
                if i_lin > 0:
                    dv[k] = nvt * m.log1p(i_lin / IS) - v_old
