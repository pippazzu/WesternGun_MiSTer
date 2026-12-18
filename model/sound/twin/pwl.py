"""Switched-linear blocks: the twin without Newton iteration.

The Newton twin (dk.Block) is too slow for the FPGA: each iteration depends on the last,
and a sample needs about 12 400 cycles of dependent double operations (README, cost.py).
Here every nonlinear device is a continuous piecewise-linear (PWL) function of its port
voltages, so that while no device changes segment the block is linear:

    i = G_s v + c_s                    each device on its present segment s
    v = p - F i  =>  (I + F G_s) v = p - F c_s

A step follows the solution from the last step's port voltages to the new one
(Katzenelson's method, PwlBlock._solve): one linear solve per segment boundary that the
solution crosses, plus one. A step's result is the exact solution of the PWL circuit.

Every PWL function is one-dimensional: a device is a sum of parts, each a function of
one combination of its port voltages (a junction voltage, an LM3900 gain node), so
that crossing a boundary changes one part, and the hardware can update
(I + F G_s)^-1 by a rank-one correction. Transistors become such sums by a first-order
cut decomposition about their rest point (npn_parts). The breakpoints are fine where a
device is exponential and absent where it is nearly linear; at each device's rest point
the segment is the exact tangent (Part). The grid's spacing is the one choice the SPICE
features have to settle (README).

This file computes in floating point and solves each pass directly; the hardware's
arithmetic comes later.
"""
import math
from dataclasses import dataclass

import numpy as np

from .devices import Diode, FloatMath, GainStage, SinkOutput, Transistor, amp_load, npn
from .dk import Block

# ---- breakpoints ----------------------------------------------------------------------------

@dataclass(frozen=True)
class Grid:
    h_junction: float = 0.5      # forward-biased junction: spacing in n*VT ...
    i_low: float = 1e-11         # ... from this current (A; below it, one segment) ...
    i_high: float = 0.1          # ... to this one; beyond it the last segment continues
    h_soft: float = 0.25         # LM3900 soft limits (tanh): spacing in v_soft


V_REVERSE = -15.0                # reverse bias, one segment from here to 0 V: nearly linear


def _uniform(lo, hi, h):
    n = max(1, int(math.ceil((hi - lo) / h - 1e-9)))
    return list(np.linspace(lo, hi, n + 1))


def junction_axis(IS, nvt, g: Grid, center=None):
    """Breakpoints for a junction voltage: one segment in reverse bias, one from 0 V up
    to the current i_low (its secant is off by less than i_low), then every
    h_junction * n VT up to i_high. With `center` (a rest point inside that range), the
    fine breakpoints are placed so that it lies mid-segment."""
    lo = nvt * math.log(g.i_low / IS + 1.0)
    hi = nvt * math.log(g.i_high / IS + 1.0)
    h = g.h_junction * nvt
    if center is not None and lo < center < hi:
        k0 = math.floor((lo - center) / h - 0.5)
        k1 = math.ceil((hi - center) / h - 0.5)
        fine = [center + (k + 0.5) * h for k in range(k0, k1 + 1)]
    else:
        fine = _uniform(lo, hi, h)
    return np.array(sorted(set(round(p, 12) for p in [V_REVERSE, 0.0] + fine)))


def load_axis(amp, g: Grid):
    """Breakpoints for an LM3900 load on its gain node: only near the supply, where it
    turns off."""
    vs = amp.v_soft
    return np.array([-1.0] + _uniform(amp.v_supply - 6 * vs, amp.v_supply + 3 * vs, g.h_soft * vs))


def pulldown_axis(amp, g: Grid):
    """Breakpoints for an LM3900 output into its soft pull-down."""
    vs = amp.v_soft
    return np.array([-1.0, 0.0] + _uniform(0.0, 6 * vs, g.h_soft * vs)[1:] + [amp.v_supply])


# ---- PWL parts --------------------------------------------------------------------------------

class Part:
    """A continuous PWL function of one coordinate w = t . v (v: the element's port
    voltages), giving some of the element's currents (`outs`): linear interpolation
    of exact(w) between breakpoints, continued beyond the first and last.

    Rest point: interpolating between exact values gives every segment its secant
    slope, so at a device's rest point the small-signal slope (a transistor's gm or
    output conductance) could be off by up to e^(h/2) - 1. With `bias` (w at rest),
    the rest point's segment takes its end values from the tangent there, so that the
    device is exactly linearised at rest; the function stays continuous. Without
    this, rock's Q came out 14 % high and the mixer's low corner 3.6 % (README)."""

    def __init__(self, exact, axis, t, outs, bias=None):
        self._exact = exact             # w -> (currents at outs, their derivatives in w)
        self.axis = np.asarray(axis, dtype=float)
        self.t = np.asarray(t, dtype=float)
        self.outs = list(outs)
        self.bias = bias
        self.rest = None if bias is None else self._segment(bias)
        self._lin = {}

    def _segment(self, w):
        return int(np.clip(np.searchsorted(self.axis, w, side="right") - 1, 0, len(self.axis) - 2))

    def _value(self, j):
        return self._value_at(j, self.axis[j])

    def _value_at(self, j, x):
        """The table's value at breakpoint j, placed at x (pwl_hw.py rounds the
        breakpoints to fixed point)."""
        if self.rest is not None and j in (self.rest, self.rest + 1):
            i, d = self._exact(self.bias)
            return i + d * (x - self.bias)
        return self._exact(x)[0]

    def locate(self, v):
        """Segment holding port voltages v."""
        return self._segment(self.t @ v)

    def exit(self, seg, a, b):
        """Where the line v = a + lam b, lam in [0, 1], leaves segment seg: (lam, the
        segment it enters), or (inf, None) if it doesn't."""
        w, dw = self.t @ a, self.t @ b
        if dw > 0 and seg < len(self.axis) - 2:
            return max(0.0, (self.axis[seg + 1] - w) / dw), seg + 1
        if dw < 0 and seg > 0:
            return max(0.0, (self.axis[seg] - w) / dw), seg - 1
        return math.inf, None

    def linear(self, seg):
        """(slope, c): currents at outs = slope (t . v) + c on segment seg."""
        if seg not in self._lin:
            x0, x1 = self.axis[seg], self.axis[seg + 1]
            f0, f1 = self._value(seg), self._value(seg + 1)
            slope = (f1 - f0) / (x1 - x0)
            self._lin[seg] = (slope, f0 - slope * x0)
        return self._lin[seg]


def _along(f, v0, t):
    """exact(w) for a Part: f(v) = (currents, d currents / d v) along the direction t
    through v0, i.e. at v = v0 + (w - t . v0) t (t a unit coordinate vector)."""
    t = np.asarray(t, dtype=float)
    v0 = np.asarray(v0, dtype=float)

    def exact(w):
        i, D = f(v0 + (w - t @ v0) * t)
        return np.asarray(i, dtype=float), np.asarray(D, dtype=float) @ t
    return exact


def npn_parts(q, v0, g: Grid):
    """A transistor's (ic, ib)(v_be, v_bc) as the sum of one-dimensional functions
    about its rest point v0 = (x0, y0), the first-order cut decomposition

        f(x, y) ~ f(x, y0) + f(x0, y) - f(x0, y0).

    Exact at the rest point (value and slopes) and for every term of the Gummel-Poon
    equations that depends on one junction alone. The one product of the two, the
    Early effect on the forward current, is linearised at the rest point: the output
    conductance stays the rest point's. (Interpolating f on a triangulated 2-D grid
    instead also passed every feature, but a solution moving along one coordinate
    crosses a cell edge and a diagonal per cell, and the scream oscillator needed 25
    linear solves per sample: README.)"""
    f = lambda v: npn(FloatMath, q, v[0], v[1])
    x0, y0 = v0
    fx = _along(f, v0, [1.0, 0.0])
    fy_full = _along(f, v0, [0.0, 1.0])
    rest = f(v0)[0]

    def fy(w):
        i, d = fy_full(w)
        return i - rest, d
    return [Part(fx, junction_axis(q.IS, q.vt, g, center=x0), [1.0, 0.0], [0, 1], x0),
            Part(fy, junction_axis(q.IS, q.vt, g, center=y0), [0.0, 1.0], [0, 1], y0)]


def pwl_parts(el, g: Grid, v_bias):
    """The PWL parts of an Element. v_bias: its port voltages at the block's rest point
    (DC), or None if it doesn't exist there (an output stage that only sinks later)."""
    m = FloatMath
    f = lambda v: el.currents(m, v)
    rest = lambda t: None if v_bias is None else float(np.dot(t, v_bias))
    if isinstance(el, Diode):
        b = rest([1.0])
        return [Part(_along(f, [0.0], [1.0]), junction_axis(el.IS, el.nvt, g, center=b), [1.0], [0], b)]
    if isinstance(el, (Transistor, GainStage)):
        assert v_bias is not None, "transistors exist at DC"
        parts = npn_parts(el.q, v_bias, g)
        if isinstance(el, GainStage):
            # the load source, a function of the gain node v_c = v_be - v_bc, out of
            # the gain node (ic's row)
            def load(w):
                i, d = amp_load(m, el.amp, w)
                return np.array([-i]), np.array([-d])
            t = [1.0, -1.0]
            parts.append(Part(load, load_axis(el.amp, g), t, [0], rest(t)))
        return parts
    if isinstance(el, SinkOutput):
        # the PNP on v_eb, the pull-down on v_out; each depends on its own port only
        return [Part(lambda w: tuple(x[:1] for x in _along(f, [0.0, 0.0], [1.0, 0.0])(w)),
                     junction_axis(el.k, el.amp.vt, g), [1.0, 0.0], [0], rest([1.0, 0.0])),
                Part(lambda w: tuple(x[1:] for x in _along(f, [0.0, 0.0], [0.0, 1.0])(w)),
                     pulldown_axis(el.amp, g), [0.0, 1.0], [1], rest([0.0, 1.0]))]
    raise TypeError(type(el))


# ---- the block ----------------------------------------------------------------------------------

class PwlBlock(Block):
    """dk.Block with PWL devices: a solve is a few linear solves, no Newton.

    Records, for cost.py and the README: `log`, one (m, linear solves, ne, ny, parts,
    rank-one updates of a rebuild of M, -1 if none: pwl_hw.py) per solve
    (cleared by the reader); stats["passes_pwl"] (histogram of linear solves per solve)
    and stats["crossings"] (segment changes per device part)."""

    grid = Grid()
    part_grids = {}              # element label (as in stats["crossings"]) -> Grid, over grid
    max_passes = 500             # never reached in the scenarios

    def __init__(self, *a, **k):
        self._parts = {}
        super().__init__(*a, **k)
        self._rest = self.y.copy()      # the started circuit's DC state: the rest point
        self.log = []
        self.stats.update({"passes_pwl": {}, "crossings": {}})

    def set_rest(self, circuit):
        """Take the rest point (where each part's segment is the exact tangent) from
        another started circuit of the same netlist, before any solve. The tables are
        constants in hardware, so the twin's board takes them from the power-on state
        with every input low, whatever the board starts in (TwinBoard)."""
        assert not self._parts, "the PWL tables are already built"
        self._rest = self._rest_value(circuit.x[self.observed] * self.y_scale)

    def _rest_value(self, y):
        return np.asarray(y, dtype=float)

    def _label(self, el):
        names = {i: n for n, i in self.c.nodes.items()}
        return type(el).__name__ + "(" + ",".join(f"{names.get(a, 'gnd')}-{names.get(b, 'gnd')}"
                                                  for a, b in el.ports) + ")"

    def _element_parts(self, el):
        key = (type(el).__name__, tuple(el.ports))
        if key not in self._parts:
            node = lambda i: self._physical(self._rest, self.pos[i]) if i >= 0 else 0.0
            v_bias = np.array([node(a) - node(b) for a, b in el.ports])
            if isinstance(el, SinkOutput):
                v_bias = None           # follows at DC; it has no rest point
            label = self._label(el)
            parts = pwl_parts(el, self.part_grids.get(label, self.grid), v_bias)
            for j, part in enumerate(parts):
                part.name = f"{label}#{j}"
            self._parts[key] = parts
        return self._parts[key]

    def _solve(self, e, start):
        """Katzenelson's method. Any port voltages v0 are the exact solution of the PWL
        circuit for p0 = v0 + F i(v0). Along p = p0 + t (p - p0), t from 0 to 1, the
        solution moves on a straight line while no part changes segment. A pass solves
        with the present segments for t = 1 and walks the line from the present point
        towards that solution; where the line first leaves a part's segment, that part
        moves to the next segment and the next pass starts there. The pass whose line
        stays inside every segment ends the solve."""
        md = self.mode()
        p = self._p(md, e)
        v = self._ports(md, start)
        parts = [(s, part) for el, s in zip(md.elements, md.slices) for part in self._element_parts(el)]
        segs = [part.locate(v[s]) for s, part in parts]
        I = np.eye(md.m)
        for n in range(1, self.max_passes + 1):
            G = np.zeros((md.m, md.m))
            c = np.zeros(md.m)
            for (s, part), seg in zip(parts, segs):
                slope, cp = part.linear(seg)
                rows = [s.start + o for o in part.outs]
                G[rows, s] += np.outer(slope, part.t)
                c[rows] += cp
            v1 = np.linalg.solve(I + md.F @ G, p - md.F @ c)
            d = v1 - v
            lam, k, nxt = 1.0, None, None
            for idx, ((s, part), seg) in enumerate(zip(parts, segs)):
                lk, nk = part.exit(seg, v[s], d[s])
                if lk < lam:
                    lam, k, nxt = lk, idx, nk
            if k is None:
                v = v1
                break
            v = v + lam * d
            name = parts[k][1].name
            self.stats["crossings"][name] = self.stats["crossings"].get(name, 0) + 1
            segs[k] = nxt
        else:
            raise RuntimeError(f"PWL solve did not end in {self.max_passes} passes")
        self.stats["passes_pwl"][n] = self.stats["passes_pwl"].get(n, 0) + 1
        self.log.append((md.m, n, md.P.shape[1], md.Y.shape[0], len(parts), -1))
        return self._y(md, e, G @ v + c)
