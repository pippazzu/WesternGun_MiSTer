"""The twin's solver: the stepped model's circuits in DK form.

The stepped model (model/sound/circuit.py) solves every block's whole node-voltage
system by Newton iteration, re-factoring a matrix of up to 50 unknowns each time.
Hardware can't do that at 192 kHz; it can multiply by constant matrices. The DK method
(Yeh, Abel and Smith; Holters and Zoelzer) moves everything linear into constants, one
set per mode (switch states and amplifier output modes):

    G x + N_I i(v) = r          the stepped model's equations, with the nonlinear
    v = N_V x                   devices as currents i of their port voltages v

    x = G^-1 r - G^-1 N_I i
    v = P r - F i               P = N_V G^-1,   F = N_V G^-1 N_I

so a step only has to find the m port voltages (2 to 20 per block) by Newton,

    g(v) = v - P r + F i(v) = 0,        J = I + F di/dv,

and then reads back what it needs of x (capacitor voltages, outputs) with one more
product. Block is a block in this form, with its state reduced to what the hardware
keeps.

Netlist, integration rules, device models and amplifier mode rules are the stepped
model's. Newton runs to the stepped model's tolerance, with a cap. What differs is only
how Newton gets there (step limiting in port coordinates, starting points), so a
converged step gives the stepped model's solution: compare.py checks this from
identical states.
"""
import copy

import numpy as np

from ..circuit import Circuit, NEWTON_TOL
from .devices import FloatMath, amp_pulldown, elements, limit

# Scales that keep every entry of the step's vectors a voltage of a few volts, so that
# the hardware can hold them all in one fixed-point format (hw.py):
R_IN = 1e5      # current-source inputs enter as i * R_IN (the mirrors: 25 uA -> 2.5 V)
R_ROW = 100.0   # amplifier output currents are read back as i * R_ROW (scream clamp: 0.3 A -> 30 V)


class Mode:
    """Everything constant for one combination of switch states and amplifier output
    modes, built from the circuit while it is in that mode.

    The step's right-hand side is linear in the extended input
        e = [inputs, s, 1]
    (source values, current sources as i * R_IN; s the capacitor states in volts, see
    Block), r = R e. With M = G^-1 every quantity a step needs is a constant matrix
    times e, corrected by the device currents i:
        p  = P e            P  = N_V M R        (port voltages without the devices)
        y  = Y e - Y_I i    Y  = O M R,  Y_I = O M N_I
    where O picks the rows of x the step reads back: the capacitor voltages (for the
    state) and the observed nodes and amplifier currents (as i * R_ROW).
    """

    def __init__(self, c: Circuit, observed: list):
        G, _ = c._linear_matrix(dc=False)
        self.elements = list(elements(c))
        n, size, nc = c.n_nodes, c.size, len(c.capacitors)
        inputs = list(c.vsources) + list(c.isources)

        R = np.zeros((size, len(inputs) + nc + 1))
        for j, name in enumerate(c.vs_names):
            R[n + j, inputs.index(name)] = 1.0
        for name, (a, b) in c.isources.items():
            if a >= 0:
                R[a, inputs.index(name)] -= 1.0 / R_IN
            if b >= 0:
                R[b, inputs.index(name)] += 1.0 / R_IN
        R[:, len(inputs):len(inputs) + nc] = c.K.T * c.g_cap      # history h = g s
        for k, name in enumerate(c.amp_names):
            if c.amps[name].output == "follow":
                R[c._amp_row(k), -1] = -c.amps[name].drop

        ports = [p for el in self.elements for p in el.ports]
        cols = [col for el in self.elements for col in el.columns]
        self.m = len(ports)
        N_V = np.zeros((self.m, size))
        for k, (a, b) in enumerate(ports):
            if a >= 0:
                N_V[k, a] += 1.0
            if b >= 0:
                N_V[k, b] -= 1.0
        N_I = np.zeros((size, self.m))
        for k, col in enumerate(cols):
            for row, coef in col:
                if row >= 0:
                    N_I[row, k] += coef
        row_scale = np.array([R_ROW if x >= n else 1.0 for x in observed])
        O = np.vstack([c.K, np.eye(size)[observed] * row_scale[:, None]])

        M = np.linalg.inv(G)
        self.P = N_V @ M @ R
        self.F = N_V @ M @ N_I
        self.Y = O @ M @ R
        self.Y_I = O @ M @ N_I
        # port voltages from the observed values (every port node is observed)
        self.N_V_obs = N_V[:, observed]
        self.slices = []
        k = 0
        for el in self.elements:
            self.slices.append(slice(k, k + len(el.ports)))
            k += len(el.ports)

    def currents(self, m, v):
        i = np.empty(self.m)
        Di = np.zeros((self.m, self.m))
        for el, s in zip(self.elements, self.slices):
            i[s], Di[s, s] = el.currents(m, v[s])
        return i, Di


class Block:
    """One analogue block of the board in the form the hardware will compute it.

    State: the capacitor states s, the observed values y of the last step, and the
    amplifier output modes. s is the capacitor's history h divided by its companion
    conductance g, a voltage: s = v + i/g (trapezoidal), s = v (backward Euler). A step:

        e = [inputs, s, 1]
        p = P e                                   (the mode's constants)
        Newton on the ports, from the last step's port voltages, until the largest
        update is below tol (at most max_iters):
            i, di/dv at v;  dv = -(I + F di/dv)^-1 (v - p + F i);  limit;  v += dv
        y = Y e - Y_I i_lin     (i_lin = i + di/dv dv: the last companion circuit)
        amplifier modes from y; if one changed, solve again in the new mode
        s = 2 v_cap - s  (trapezoidal),  v_cap  (backward Euler)

    Built from a started Circuit of the stepped model (blocks.py), whose netlist,
    integration rules, element models and mode rules it shares, and whose DC state
    is its start. `outputs` are the nodes the board reads (v()); the ports' nodes and
    the amplifiers' nodes and currents are observed as well, for the solver.

    This class computes in floating point (numpy). hw.HwBlock overrides the arithmetic
    hooks (the methods under "arithmetic") with the hardware's.
    """

    math = FloatMath

    def __init__(self, circuit: Circuit, outputs, max_iters=50, mode_passes=6, tol=NEWTON_TOL):
        self.c = c = copy.deepcopy(circuit)       # netlist; its own state is not used
        self.max_iters, self.mode_passes, self.tol = max_iters, mode_passes, tol
        self.inputs = list(c.vsources) + list(c.isources)
        self.in_scale = np.array([1.0] * len(c.vsources) + [R_IN] * len(c.isources))
        self.nc = len(c.capacitors)
        self.trap = c.trap
        # observed x entries: outputs, every node a port can touch, amplifier rows
        need = {c.nodes[o] for o in outputs}
        for name, amp in c.amps.items():
            need |= {c.nodes[amp.out], c.nodes[amp.c], c._amp_row(c.amp_names.index(name))}
        saved = {k: a.output for k, a in c.amps.items()}
        for mode in ("follow", "sink"):
            for a in c.amps.values():
                a.output = mode
            for el in elements(c):
                need |= {i for port in el.ports for i in port if i >= 0}
        for k, a in c.amps.items():
            a.output = saved[k]
        self.observed = sorted(need)
        self.pos = {x: j for j, x in enumerate(self.observed)}
        self.names = {name: self.pos[i] for name, i in c.nodes.items() if i in self.pos}
        self.y_scale = np.array([R_ROW if x >= c.n_nodes else 1.0 for x in self.observed])
        self._modes = {}
        self.stats = {"iters": {}, "passes": {}, "unconverged": 0}
        self.load(circuit)

    # ---- state ---------------------------------------------------------------------

    def load(self, circuit: Circuit):
        """Take the state of a Circuit of the same netlist (its present step)."""
        self.value = dict(circuit.value)
        self.on = dict(circuit.on)
        self.amp_modes = {k: a.output for k, a in circuit.amps.items()}
        s = np.where(self.trap, circuit.v_cap + circuit.i_cap / circuit.g_cap, circuit.v_cap)
        y = circuit.x[self.observed] * self.y_scale
        self._set_state(s, y)

    def set(self, **values):
        self.value.update(values)

    def set_switch(self, name, on: bool):
        self.on[name] = bool(on)

    def v(self, node):
        """Last step's voltage of an observed node."""
        return self._physical(self.y, self.names[node])

    # ---- solving ---------------------------------------------------------------------

    def mode(self) -> Mode:
        key = (tuple(self.on[k] for k in self.c.switches), tuple(self.amp_modes[k] for k in self.c.amp_names))
        if key not in self._modes:
            c = self.c
            c.on.update(self.on)
            for k, a in c.amps.items():
                a.output = self.amp_modes[k]
            self._modes[key] = self._build_mode(Mode(c, self.observed))
        return self._modes[key]

    def _solve(self, e, start):
        """One solve in the present mode, Newton starting from the observed values
        `start`. Returns the new [capacitor voltages, observed values]."""
        md = self.mode()
        p = self._p(md, e)
        v = self._ports(md, start)
        get = lambda x_index: self._physical(start, self.pos[x_index])
        for el, s in zip(md.elements, md.slices):
            el.seed(self.math, v[s], get)
        for it in range(1, self.max_iters + 1):
            i, Di = md.currents(self.math, v)
            dv = self._newton_step(md, v, p, i, Di)
            # the devices' linearisation at v, carried to this iteration's solution:
            # the companion circuit's currents
            i_lin = self._companion(i, Di, dv, md.slices)
            converged = max(abs(d) for d in dv) < self.tol
            if converged:
                break
            limit(self.math, md.elements, md.slices, v, dv)
            v = v + dv
        if not converged:
            self.stats["unconverged"] += 1
        self.stats["iters"][it] = self.stats["iters"].get(it, 0) + 1
        # The state is the last iteration's companion circuit: consistent in every node
        # (KCL holds), and no exponential is evaluated at a port voltage that a stopped
        # Newton may have left too high. Converged, it is the solution.
        return self._y(md, e, i_lin)

    def _new_modes(self, y):
        """Output-stage modes the solution y calls for (circuit.py's rule): the
        follower turns off when it would have to sink more than the pull-down takes,
        and on again when the gain node rises a drop above the output."""
        modes = {}
        for k, name in enumerate(self.c.amp_names):
            amp = self.c.amps[name]
            out = self._physical(y, self.pos[self.c.nodes[amp.out]])
            gain = self._physical(y, self.pos[self.c.nodes[amp.c]])
            i_out = self._physical(y, self.pos[self.c._amp_row(k)])
            mode = self.amp_modes[name]
            if mode == "follow" and i_out > amp_pulldown(self.math, amp, out)[0]:
                mode = "sink"
            elif mode == "sink" and out < gain - amp.drop:
                mode = "follow"
            modes[name] = mode
        return modes

    def step(self):
        """Advance one step. When an amplifier's output stage changes mode, the step is
        solved again in the new mode, starting from the previous pass's solution (the
        stepped model starts each pass from the last step). If the modes still want to
        change after the last pass, they stay as solved, so that state and mode always
        agree; the next step decides again."""
        e = self._extended_input()
        start = self.y
        for passes in range(1, self.mode_passes + 1):
            yy = self._solve(e, start)
            start = yy[self.nc:]
            new = self._new_modes(start)
            if new == self.amp_modes or passes == self.mode_passes:
                break
            self.amp_modes = new
        self.stats["passes"][passes] = self.stats["passes"].get(passes, 0) + 1
        self._set_state(self._next_state(yy[:self.nc]), start)
        return self.y

    # ---- arithmetic (floating point; hw.HwBlock overrides these) ---------------------

    def _build_mode(self, md: Mode):
        return md

    def _set_state(self, s, y):
        self.s, self.y = s, y

    def _physical(self, y, j):
        """Observed value j of y in physical units (volts; amplifier currents in A)."""
        return y[j] / self.y_scale[j]

    def _extended_input(self):
        u = np.array([self.value[k] for k in self.inputs]) * self.in_scale
        return np.concatenate([u, self.s, [1.0]])

    def _p(self, md, e):
        return md.P @ e

    def _ports(self, md, y):
        return md.N_V_obs @ y

    def _newton_step(self, md, v, p, i, Di):
        return -np.linalg.solve(np.eye(md.m) + md.F @ Di, v - p + md.F @ i)

    def _companion(self, i, Di, dv, slices):
        return i + Di @ dv

    def _y(self, md, e, i_lin):
        return md.Y @ e - md.Y_I @ i_lin

    def _next_state(self, v_cap):
        return np.where(self.trap, 2 * v_cap - self.s, v_cap)
