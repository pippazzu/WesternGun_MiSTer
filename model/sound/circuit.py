"""Fixed-step circuit solver used by the stepped model.

A block of the board is described as a small netlist (resistors, capacitors, sources,
switches, Norton amplifiers, diodes and NPN transistors) and advanced one time step at
a time. Each capacitor is integrated with one of these rules:

    "trap"  trapezoidal (default)
                          i[n+1] = (2C/h) (v[n+1] - v[n]) - i[n]
            Second order and without numerical damping, so high-Q resonances keep
            their Q and corner frequencies stay put.
    "be"    backward Euler
                          i[n+1] = (C/h) (v[n+1] - v[n])
            First order, but it never overshoots. Used only for a capacitor that a
            diode clamps abruptly (much faster than one step): the trapezoidal rule
            would then alternate from step to step.

so every step is a set of difference equations in the node voltages (modified nodal
analysis). A purely linear circuit is solved with one matrix product per step; diodes,
transistors and amplifiers are linearised around the current solution and solved by
Newton iteration, usually in two or three passes.

Switch states and Norton-amplifier output modes change the matrix. Each combination is
assembled once and cached.
"""
from dataclasses import dataclass, field

import numpy as np

GROUND = "0"
GMIN = 1e-12            # conductance from every node to ground, as in SPICE
NEWTON_TOL = 1e-6       # volts; far below anything the features resolve
NEWTON_MAX = 50
MODE_PASSES = 6         # solves per step while amplifier modes settle
EXP_LIMIT = 40.0        # junction exponent beyond which the exponential is extended linearly


def _exp_lin(x):
    """exp(x) for x <= EXP_LIMIT, continued as a straight line above it (keeps Newton finite)."""
    if x <= EXP_LIMIT:
        e = np.exp(x)
        return e, e
    e = np.exp(EXP_LIMIT)
    return e * (1 + x - EXP_LIMIT), e


@dataclass
class NortonAmp:
    """One LM3900 amplifier, reduced to what the board uses.

    Gain stage, as in the stand-in (models.lib): the inverting input is the base of the
    gain transistor, a Gummel-Poon NPN with its emitter grounded (added to the circuit as
    an NPN element by Circuit.norton). Its collector is the internal gain node c, loaded
    by a current source from the supply that gives i_load and turns off softly as c
    reaches the supply:
        i = i_load * tanh((v_supply - v_c) / v_soft)
    The compensation capacitor cc runs from c to the inverting input. In the linear range
    the stage's gain is (VAF + V_CE - V_BE) / VT, about 3000. With nothing but devices
    here, saturation (the transistor's collector-base junction conducting) and the upper
    limit come out of the equations, with no modes. That cc loads the gain node and not
    the stiff output matters: with the stage's output conductance it is a pole near
    130 kHz, which moves filter Q near the oscillation threshold (README).

    Output stage, in one of two modes:
      'follow'  the Darlington follower is on: v_out = v_c - drop. It only sources; the
                stage's soft pull-down sinks up to i_pulldown * tanh(v_out / v_soft).
      'sink'    the follower is off, and the output sinks through the pull-down and the
                output PNP (emitter at the output, base at c, BF pnp_bf), whose base
                current flows into c:
                    i_out = pnp_is (1 + 1/pnp_bf) (exp((v_out - v_c) / VT) - 1) + pull-down
                This is how the output falls fast: it is held one Veb above the falling
                gain node, and the PNP's base current slows the gain node down.
    The non-inverting input's mirrored current is not part of this element: blocks add it
    as a current source (or VCCS) out of the inverting input.
    """
    inm: str
    out: str
    IS: float
    BF: float
    BR: float
    VAF: float
    i_load: float
    v_supply: float
    drop: float
    vt: float
    pnp_is: float
    pnp_bf: float
    i_pulldown: float
    v_soft: float
    cc: float
    output: str = "follow"
    c: str = ""                 # gain node; Circuit.norton names it

    def load(self, v_c):
        """Current the load source pushes into the gain node, and its slope in v_c.
        models.lib stops the source at the supply (max(..., 0)) and leaves the node to
        the follower's collector-base junction above it; here the tanh simply goes on,
        sinking, which holds the node at the supply the same way (within millivolts)
        and keeps Newton's slope from vanishing there."""
        t = np.tanh((self.v_supply - v_c) / self.v_soft)
        return self.i_load * t, -self.i_load / self.v_soft * (1 - t * t)

    def pulldown(self, v_out):
        """Current the soft pull-down sinks (none below ground, as in models.lib), and its
        slope (at ground, the slope just above it)."""
        if v_out < 0:
            return 0.0, 0.0
        t = np.tanh(v_out / self.v_soft)
        return self.i_pulldown * t, self.i_pulldown / self.v_soft * (1 - t * t)

    def pnp(self, v_eb):
        """Output PNP: emitter current (into the output) and its slope in v_eb."""
        e, de = _exp_lin(v_eb / self.vt)
        k = self.pnp_is * (1 + 1 / self.pnp_bf)
        return k * (e - 1), k * de / self.vt


@dataclass
class NPN:
    """Gummel-Poon NPN without capacitances, as the SPICE stand-in uses it:
    transport current IS (exp(vbe/VT) - exp(vbc/VT)) / qb, where qb holds the forward
    Early effect (VAF) and the high-injection roll-off (IKF); base current from the two
    junctions with BF and BR. The base resistance RB is a separate resistor (Circuit.npn)."""
    IS: float
    BF: float
    BR: float
    VAF: float
    IKF: float
    vt: float

    def currents(self, vbe, vbc):
        """Collector and base current flowing into the device."""
        ef = _exp_lin(vbe / self.vt)[0]
        er = _exp_lin(vbc / self.vt)[0]
        q1 = 1 / (1 - vbc / self.VAF)
        q2 = self.IS * (ef - 1) / self.IKF
        qb = q1 * (1 + np.sqrt(1 + 4 * q2)) / 2
        i_t = self.IS * (ef - er) / qb
        ic = i_t - self.IS / self.BR * (er - 1)
        ib = self.IS / self.BF * (ef - 1) + self.IS / self.BR * (er - 1)
        return ic, ib


@dataclass
class Circuit:
    dt: float
    nodes: dict = field(default_factory=dict)
    resistors: list = field(default_factory=list)      # (a, b, conductance)
    capacitors: list = field(default_factory=list)     # (a, b, farads, rule)
    vsources: dict = field(default_factory=dict)       # name -> (a, b)
    isources: dict = field(default_factory=dict)       # name -> (a, b), current a -> b inside
    transconductances: list = field(default_factory=list)  # (a, b, ctrl_p, ctrl_n, gm)
    switches: dict = field(default_factory=dict)       # name -> (a, b, g_on, g_off)
    amps: dict = field(default_factory=dict)           # name -> NortonAmp
    diodes: list = field(default_factory=list)         # (anode, cathode, IS, n*Vt)
    npns: list = field(default_factory=list)           # (c, b_internal, e, NPN)

    # ---- building -----------------------------------------------------------------

    def _n(self, name):
        if name == GROUND:
            return -1
        if name not in self.nodes:
            self.nodes[name] = len(self.nodes)
        return self.nodes[name]

    def resistor(self, a, b, ohms):
        self.resistors.append((self._n(a), self._n(b), 1.0 / ohms))

    def capacitor(self, a, b, farads, rule="trap"):
        assert rule in ("trap", "be")
        self.capacitors.append((self._n(a), self._n(b), farads, rule))

    def vsource(self, name, a, b=GROUND):
        """Voltage source V(a) - V(b), value set each step with set()."""
        self.vsources[name] = (self._n(a), self._n(b))

    def isource(self, name, a, b=GROUND):
        """Current source pushing its value from node a through itself into node b."""
        self.isources[name] = (self._n(a), self._n(b))

    def vccs(self, a, b, ctrl_p, ctrl_n, gm):
        """Voltage-controlled current source: gm * (V(ctrl_p) - V(ctrl_n)) drawn out of
        node a, through the source, into node b."""
        self.transconductances.append((self._n(a), self._n(b), self._n(ctrl_p), self._n(ctrl_n), gm))

    def switch(self, name, a, b, r_on, r_off=1e10):
        self.switches[name] = (self._n(a), self._n(b), 1.0 / r_on, 1.0 / r_off)

    def norton(self, name, amp: NortonAmp):
        self._n(amp.inm)
        self._n(amp.out)
        amp.c = f"{name}.c"
        self.amps[name] = amp
        self.capacitor(amp.c, amp.inm, amp.cc)
        self.npn(amp.c, amp.inm, GROUND, amp.IS, amp.BF, amp.BR, amp.vt, VAF=amp.VAF)

    def diode(self, anode, cathode, IS, N, vt):
        self.diodes.append((self._n(anode), self._n(cathode), IS, N * vt))

    def npn(self, c, b, e, IS, BF, BR, vt, VAF=float("inf"), IKF=float("inf"), RB=0.0):
        if RB:
            b_int = f"{b}.int{len(self.npns)}"     # base behind its spreading resistance
            self.resistor(b, b_int, RB)
            b = b_int
        self.npns.append((self._n(c), self._n(b), self._n(e), NPN(IS, BF, BR, VAF, IKF, vt)))
        return b    # the internal base node, for parts that attach to it

    # ---- state ----------------------------------------------------------------------

    def start(self, values: dict, switch_on: dict | None = None):
        """Freeze the netlist, set source values and switch states, and solve the DC
        operating point (capacitors open) as the initial state."""
        self.n_nodes = len(self.nodes)
        self.vs_names = list(self.vsources)
        self.amp_names = list(self.amps)
        self.size = self.n_nodes + len(self.vs_names) + len(self.amp_names)
        self.value = {k: 0.0 for k in list(self.vsources) + list(self.isources)}
        self.value.update(values)
        self.on = {k: False for k in self.switches}
        self.on.update(switch_on or {})
        self._cache = {}
        nc = len(self.capacitors)
        # incidence of each capacitor: v_cap = K @ x, and K.T spreads currents to nodes
        self.K = np.zeros((nc, self.size))
        for k, (a, b, *_) in enumerate(self.capacitors):
            if a >= 0:
                self.K[k, a] = 1.0
            if b >= 0:
                self.K[k, b] = -1.0
        c_cap = np.array([c for _, _, c, _ in self.capacitors])
        self.trap = np.array([rule == "trap" for *_, rule in self.capacitors])
        self.g_cap = np.where(self.trap, 2.0, 1.0) * c_cap / self.dt   # companion conductances
        self.v_cap = np.zeros(nc)
        self.i_cap = np.zeros(nc)                          # i[n]; used by the trapezoidal rule
        self.x = np.zeros(self.size)
        return self.solve_dc()

    def solve_dc(self):
        """Make the DC operating point for the present values and switch states the
        circuit's state (capacitors open, no current in them)."""
        self.x = self._solve(dc=True)
        self.v_cap = self._cap_voltages(self.x)
        self.i_cap = np.zeros(len(self.capacitors))
        return self

    def set(self, **values):
        self.value.update(values)

    def set_switch(self, name, on: bool):
        self.on[name] = bool(on)

    def v(self, node):
        i = self.nodes[node]
        return self.x[i]

    # ---- assembly ---------------------------------------------------------------------

    def _amp_row(self, k):
        """MNA row of the k-th amplifier's output equation (after nodes and sources).
        Its unknown is the current into the amplifier's output."""
        return self.n_nodes + len(self.vs_names) + k

    def _mode_key(self, dc):
        return (dc, tuple(self.on[k] for k in self.switches), tuple(self.amps[k].output for k in self.amp_names))

    @staticmethod
    def _stamp_g(G, a, b, g):
        if a >= 0:
            G[a, a] += g
        if b >= 0:
            G[b, b] += g
        if a >= 0 and b >= 0:
            G[a, b] -= g
            G[b, a] -= g

    def _linear_matrix(self, dc):
        """Matrix of the linear part for the present switch/amplifier modes (cached)."""
        key = self._mode_key(dc)
        if key in self._cache:
            return self._cache[key]
        n = self.n_nodes
        G = np.zeros((self.size, self.size))
        for i in range(n):
            G[i, i] += GMIN
        for a, b, g in self.resistors:
            self._stamp_g(G, a, b, g)
        if not dc:
            for (a, b, *_), g in zip(self.capacitors, self.g_cap):
                self._stamp_g(G, a, b, g)
        for name, (a, b, g_on, g_off) in self.switches.items():
            self._stamp_g(G, a, b, g_on if self.on[name] else g_off)
        for a, b, cp, cn, gm in self.transconductances:
            for node, sign in ((a, 1), (b, -1)):
                if node < 0:
                    continue
                if cp >= 0:
                    G[node, cp] += sign * gm
                if cn >= 0:
                    G[node, cn] -= sign * gm
        for k, name in enumerate(self.vs_names):
            a, b = self.vsources[name]
            row = n + k
            if a >= 0:
                G[a, row] += 1
                G[row, a] += 1
            if b >= 0:
                G[b, row] -= 1
                G[row, b] -= 1
        for k, name in enumerate(self.amp_names):
            amp = self.amps[name]
            io, ic = self.nodes[amp.out], self.nodes[amp.c]
            row = self._amp_row(k)
            G[io, row] += 1              # output current (into the amplifier) is an unknown
            if amp.output == "sink":
                G[row, row] += 1         # current-defined; the sink is added in _stamp_devices
            else:
                G[row, io] += 1          # follower: v_out - v_c = -drop
                G[row, ic] -= 1
        has_nonlinear = bool(self.diodes or self.npns or self.amps)
        entry = (G, None if has_nonlinear else np.linalg.inv(G))
        self._cache[key] = entry
        return entry

    def _rhs(self, dc):
        n = self.n_nodes
        r = np.zeros(self.size)
        for name, (a, b) in self.isources.items():
            i = self.value[name]
            if a >= 0:
                r[a] -= i
            if b >= 0:
                r[b] += i
        for k, name in enumerate(self.vs_names):
            r[n + k] = self.value[name]
        for k, name in enumerate(self.amp_names):
            if self.amps[name].output == "follow":
                r[self._amp_row(k)] = -self.amps[name].drop
        if not dc and len(self.capacitors):
            history = self.g_cap * self.v_cap + np.where(self.trap, self.i_cap, 0.0)
            r += self.K.T @ history
        return r

    # ---- nonlinear devices -------------------------------------------------------------

    @staticmethod
    def _volt(x, node):
        return x[node] if node >= 0 else 0.0

    def _stamp_devices(self, G, r, x):
        """Add the nonlinear parts, linearised at x, to copies of G and r."""
        G = G.copy()
        r = r.copy()
        for k, name in enumerate(self.amp_names):
            amp = self.amps[name]
            row = self._amp_row(k)
            ic, io = self.nodes[amp.c], self.nodes[amp.out]
            # the load source pushes its current into the gain node
            i, g = amp.load(x[ic])
            G[ic, ic] -= g
            r[ic] += i - g * x[ic]
            if amp.output == "sink":
                # i_out = PNP emitter current + pull-down, linearised in v_out and v_c
                v_eb = x[io] - x[ic]
                i_e, g_e = amp.pnp(v_eb)
                i_pd, g_pd = amp.pulldown(x[io])
                G[row, io] -= g_e + g_pd
                G[row, ic] += g_e
                r[row] += i_e + i_pd - g_e * v_eb - g_pd * x[io]
                # the PNP's base current enters the gain node
                g_b = g_e / (amp.pnp_bf + 1)
                G[ic, io] -= g_b
                G[ic, ic] += g_b
                r[ic] += i_e / (amp.pnp_bf + 1) - g_b * v_eb
        for a, k, IS, nvt in self.diodes:
            vd = self._volt(x, a) - self._volt(x, k)
            e, de = _exp_lin(vd / nvt)
            i = IS * (e - 1)
            g = IS * de / nvt
            self._stamp_g(G, a, k, g)
            ieq = i - g * vd
            if a >= 0:
                r[a] -= ieq
            if k >= 0:
                r[k] += ieq
        for c, b, e_, q in self.npns:
            vb, vc, ve = self._volt(x, b), self._volt(x, c), self._volt(x, e_)
            vbe, vbc = vb - ve, vb - vc
            ic, ib = q.currents(vbe, vbc)
            # Jacobian by central differences in (vbe, vbc); h is far below any signal
            h = 1e-6
            d_be = [(p - m) / (2 * h) for p, m in zip(q.currents(vbe + h, vbc), q.currents(vbe - h, vbc))]
            d_bc = [(p - m) / (2 * h) for p, m in zip(q.currents(vbe, vbc + h), q.currents(vbe, vbc - h))]
            # chain rule to node voltages (vb, vc, ve): vbe = vb - ve, vbc = vb - vc
            dic = (d_be[0] + d_bc[0], -d_bc[0], -d_be[0])
            dib = (d_be[1] + d_bc[1], -d_bc[1], -d_be[1])
            die = tuple(-(p + q_) for p, q_ in zip(dic, dib))
            ie = -(ic + ib)
            v0 = (vb, vc, ve)
            for node, i0, d in ((c, ic, dic), (b, ib, dib), (e_, ie, die)):
                if node < 0:
                    continue
                for col, dv in zip((b, c, e_), d):
                    if col >= 0:
                        G[node, col] += dv
                r[node] -= i0 - sum(dv * v for dv, v in zip(d, v0))
        return G, r

    def _solve(self, dc=False):
        G, Ginv = self._linear_matrix(dc)
        r = self._rhs(dc)
        if Ginv is not None:
            return Ginv @ r
        # Plain Newton first. The DC operating point starts far from the solution, and a
        # rare transient step may not settle; those retry with the update limited to
        # 0.3 V per iteration, which converges slowly but surely.
        for damp, iterations in (((None, NEWTON_MAX),) if not dc else ()) + ((0.3, 1000),):
            x = self.x.copy()
            for _ in range(iterations):
                Gd, rd = self._stamp_devices(G, r, x)
                dx = np.linalg.solve(Gd, rd) - x
                self._limit_amp_steps(x, dx)
                dx *= self._junction_limit(x, dx)
                step = np.max(np.abs(dx[: self.n_nodes]))
                if damp is not None and step > damp:
                    dx *= damp / step
                x = x + dx
                if step < NEWTON_TOL:
                    return x
        raise RuntimeError("Newton iteration did not converge")

    def _junctions(self):
        """Every pn junction as (anode, cathode, IS, n*VT): the diodes and both junctions
        of each NPN."""
        for a, k, IS, nvt in self.diodes:
            yield a, k, IS, nvt
        for c, b, e, q in self.npns:
            yield b, e, q.IS, q.vt
            yield b, c, q.IS, q.vt

    def _junction_limit(self, x, dx):
        """Factor (at most 1) for the whole Newton step so that no junction's forward
        voltage rises further than SPICE's junction voltage limiting (pnjlim) allows.
        A junction pushed far into conduction by a linearised step would otherwise put
        its exponential out of range, and Newton would walk back one VT per iteration.
        The whole step is scaled, not single nodes, so the nodes stay consistent."""
        scale = 1.0
        for a, k, IS, nvt in self._junctions():
            v_old = self._volt(x, a) - self._volt(x, k)
            d = self._volt(dx, a) - self._volt(dx, k)
            v_new = v_old + d
            v_crit = nvt * np.log(nvt / (np.sqrt(2) * IS))
            if v_new <= v_crit or abs(d) <= 2 * nvt:
                continue
            if v_old > 0:
                arg = 1 + d / nvt
                v_lim = v_old + nvt * np.log(arg) if arg > 0 else v_crit
            else:
                v_lim = nvt * np.log(v_new / nvt)
            scale = min(scale, (v_lim - v_old) / d)
        return scale

    def _limit_amp_steps(self, x, dx):
        """Newton step limiting for the amplifiers (the same idea as SPICE's junction
        voltage limiting):
        - where a soft-limited source is flat (the load near the supply, the pull-down
          near ground) its slope says almost nothing, and an unlimited step overshoots
          into the flat part: at most 2 v_soft per iteration there;
        - the pull-down stops at ground with a kink in its slope; a step across ground
          lands on it, or Newton jumps back and forth over it;
        - the output PNP's emitter-base voltage rises by at most a few VT beyond what it
          is now once it conducts, so its exponential cannot run away."""
        for amp in self.amps.values():
            io, ic = self.nodes[amp.out], self.nodes[amp.c]
            if max(x[ic], x[ic] + dx[ic]) > amp.v_supply - 4 * amp.v_soft:
                dx[ic] = np.clip(dx[ic], -2 * amp.v_soft, 2 * amp.v_soft)
            if amp.output != "sink":
                continue
            if x[io] > 0 and min(x[io], x[io] + dx[io]) < 4 * amp.v_soft:
                dx[io] = np.clip(dx[io], -2 * amp.v_soft, 2 * amp.v_soft)
            if x[io] * (x[io] + dx[io]) < 0:
                dx[io] = -x[io]
            v_eb, d_eb = x[io] - x[ic], dx[io] - dx[ic]
            v_crit = amp.vt * np.log(amp.vt / (np.sqrt(2) * amp.pnp_is))   # SPICE's critical voltage
            if v_eb + d_eb > v_crit and d_eb > 2 * amp.vt:
                limited = amp.vt * np.log1p(d_eb / amp.vt) if v_eb > 0 else v_crit - v_eb
                dx[io] = dx[ic] + limited

    # ---- stepping ---------------------------------------------------------------------

    def _cap_voltages(self, x):
        return self.K @ x

    def _update_amp_modes(self, x):
        """Move each Norton amplifier's output stage to the mode its present solution
        calls for: the follower turns off when it would have to sink (it only sources, on
        top of the pull-down), and on again when the gain node rises a drop above the
        output. Returns True if any mode changed (the step is then solved again)."""
        changed = False
        for k, name in enumerate(self.amp_names):
            amp = self.amps[name]
            v_out, v_c = x[self.nodes[amp.out]], x[self.nodes[amp.c]]
            i_out = x[self._amp_row(k)]          # current into the amplifier's output
            if amp.output == "follow" and i_out > amp.pulldown(v_out)[0]:
                amp.output, changed = "sink", True
            elif amp.output == "sink" and v_out < v_c - amp.drop:
                amp.output, changed = "follow", True
        return changed

    def step(self):
        """Advance one time step. If an amplifier's output stage changes mode, the step is
        solved again in the new mode (a mode lasts many steps, so one or two passes
        suffice)."""
        for _ in range(MODE_PASSES):
            x = self._solve()
            if not self.amps or not self._update_amp_modes(x):
                break
        v_new = self._cap_voltages(x)
        self.i_cap = self.g_cap * (v_new - self.v_cap) - np.where(self.trap, self.i_cap, 0.0)
        self.v_cap = v_new
        self.x = x
        return x
