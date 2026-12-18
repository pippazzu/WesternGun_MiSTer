"""The switched-linear twin (pwl.py) in the hardware's arithmetic.

pwl.PwlBlock solves each pass directly in double precision. The hardware instead keeps
the inverse M = (I + F G_s)^-1 of the present segments and changes it by a rank-one
correction at each segment crossing (Sherman-Morrison). This file is that algorithm,
operation by operation, in the formats below, so that the Verilog can match it bit
for bit.

Formats
-------
Fixed point (as hw.py, with FRAC = 40 fractional bits in 48-bit words: LSB 0.9 pV,
range +-128 V): the vectors of voltages that persist or come from outside: the
inputs e, p = P e, the observed values y (and so the capacitor states s), the start
point v0 of each solve and each part's coordinate there, w0 = t . v0 (t has entries 0
and +-1, so w0 is exact). The breakpoints of the PWL tables are fixed-point numbers
too, so the distance from v0 to a boundary is exact.

hw.py's 32 fractional bits were not enough here: in the AC check's impulse response
(a 0.1 uA pulse), pon's Q came out 1.4 % low with 32 bits, 1.0 % with 36 and 0.2 %
with 40 (tolerance 2 %), and moved by as much with any change in the rounding. With a
pulse 100 times larger every format gave the same Q within 0.01 %, so this is the
resolution of the state: pon decays by 1.3e-4 of its amplitude per step, and near the
end of the check its signal is only a few thousand LSB of 32 bits. The 27-bit
coefficients times 40- or 48-bit vectors take two multipliers either way.

Floating point with MANT significand bits (Fp; hidden bit included, round half to
even): device currents, M, the residual, the walk's steps and exits. Each operation
rounds once; sums run in a written-out order (Fp.matvec).

Currents are stored relative to each part's rest current i_ref (its current at the
block's DC state). The rest currents are constant, so they are folded into the
constant column of P and Y. Rounding then scales with how far a device is from rest,
not with its bias current: an LM3900's collector current (0.15 mA) and its load
cancel at the gain node, where one ulp of 0.15 mA in float would be 0.2 mV.

The solve
---------
    start   v0 = ports of the last step (fixed); the segments and M are the block's
            state (rebuilt, see below)
            i = PWL currents at v0:  per part  f_k + slope_k (w0 - x_k)
            res = (p - v0) - F i                     the residual at v0
            D = 0                                    the walk's displacement from v0
    pass    d = M res
            per part the line's exit: lam_j = ((x_boundary - w0) - t . D) / (t . d)
            the step: d if no exit in [0, 1], else lam d at the smallest
            i += slope (t . step) per part;  D += step
            no exit: done.  Else that part's segment moves, M changes by
            Sherman-Morrison, res = (1 - lam) res.  (A crossing at lam = 0 that
            would undo the last one is not taken: pwl.PwlBlock._solve.)
    end     y = Y e - Y_I i   (Y e fixed; Y_I i in Fp, then converted)

The state is read from the currents the walk carried (start currents plus slope times
displacement), never from currents re-evaluated at a rounded end point. The start
currents' rounding errors are in the residual, so the walk compensates them, and
what reaches y is consistent with the network. (Evaluating the currents at v0 + D
rounded to fixed point instead put the 2^-32 V rounding of the LM3900's input through
its open-loop gain into y: 20 uV per step, and the filters rang with 4 to 100 times
their Q.) The residual is evaluated afresh at every step's start, so an error in M or
in a walk doesn't accumulate from step to step (mixed-precision iterative
refinement). Within a walk the residual after a crossing is (1 - lam) res: along the
line the old segments' residual falls linearly, and the PWL function is continuous at
the boundary.

Refresh: rounding errors of the rank-one updates accumulate in M. Every REFRESH solves,
and whenever the mode changes, M is rebuilt from the mode's reference inverse M_ref (a
constant: every part on its reference segment, the one holding its rest point) by one
rank-one update per part off its reference segment.
"""
import math

import numpy as np

from .devices import SinkOutput
from .dk import R_ROW
from .hw import HwMode, mat_fixed
from .pwl import PwlBlock

MANT = 40                       # significand bits of the solve's floating point (hidden bit included)
REFRESH = 64                    # solves between rebuilds of M (and on every mode change)
FRAC = 40                       # fractional bits of the fixed-point vectors (hw.py: 32) ...
WORD = 48                       # ... and their width, sign included: +-128 V
ONE = 1 << FRAC
SCALE = 2.0 ** -FRAC


def to_fixed(x):
    """Double (or array) to fixed point, rounding half up."""
    return np.floor(np.asarray(x, dtype=float) * ONE + 0.5).astype(np.int64)


def check_range(x, what):
    if np.any(np.abs(x) >= 1 << (WORD - 1)):
        raise OverflowError(f"{what} out of the fixed-point range (+-{2.0 ** (WORD - 1 - FRAC):g} V)")


SPLIT = 134217729.0            # 2^27 + 1: Veltkamp's splitting constant for doubles
ACC = 4                         # interleaved accumulators of a dot product (see Fp.matvec)
E_MIN, E_MAX = -126, 128        # the 8-bit exponent's range: 2^-126 <= |x| < 2^128, or 0
TINY, TOO_BIG = 2.0 ** E_MIN, 2.0 ** E_MAX


class Fp:
    """Floating point with `bits` significand bits (hidden bit included): every
    operation is the exact result rounded once to nearest, ties to even, as a
    hardware unit computes it. bits >= 53: IEEE double.

    The exact result is held as a double and its exact error (error-free
    transformations: TwoSum, Dekker's TwoProduct, the division's remainder), so the
    rounding is correct for any bits < 53: rounding the double alone would round
    twice. The exponent has 8 bits: results below 2^-126 become 0 (no subnormals),
    and 2^128 or more is an error. Table values below 2^-126 (the tails of reverse-
    biased junctions, down to 1e-135 A) are 0 for the same reason."""

    exponents = None               # set to [lo, hi] to record the range of results' exponents

    def __init__(self, bits):
        self.bits = bits
        self.unit = float(1 << bits)

    def _track(self, e, nonzero):
        if np.any(nonzero):
            ex = Fp.exponents
            ex[0] = min(ex[0], int(np.min(e[nonzero])))
            ex[1] = max(ex[1], int(np.max(e[nonzero])))

    # rounding of an exact value s + err (|err| at most half an ulp of s in double)
    def _round(self, s, err):
        m, e = np.frexp(s)
        sc = m * self.unit
        tr = np.trunc(sc)
        q = np.round(sc)
        mid = (np.abs(sc - tr) == 0.5) & (err != 0.0)
        if np.any(mid):
            away = np.sign(err) == np.sign(s)
            q = np.where(mid, np.where(away, tr + np.sign(sc), tr), q)
        if Fp.exponents is not None:
            self._track(e, q != 0)
        r = np.ldexp(q, e - self.bits)
        return self._range(r)

    @staticmethod
    def _range(r):
        """Flush results below 2^E_MIN to zero (no subnormals); a result of 2^E_MAX or
        more is an error."""
        a = np.abs(r)
        if np.any(a >= TOO_BIG):
            raise OverflowError("floating-point result out of range")
        return np.where(a < TINY, 0.0, r)

    def _round1(self, s, err):
        if s == 0.0:
            return 0.0
        m, e = math.frexp(s)
        if Fp.exponents is not None:
            Fp.exponents[0], Fp.exponents[1] = min(Fp.exponents[0], e), max(Fp.exponents[1], e)
        sc = m * self.unit
        tr = float(math.trunc(sc))
        if abs(sc - tr) == 0.5 and err != 0.0:
            q = tr + math.copysign(1.0, sc) if (err > 0) == (s > 0) else tr
        else:
            q = float(round(sc))
        r = math.ldexp(q, e - self.bits)
        if abs(r) < TINY:
            return 0.0
        if abs(r) >= TOO_BIG:
            raise OverflowError("floating-point result out of range")
        return r

    @staticmethod
    def _two_sum(a, b):
        s = a + b
        bb = s - a
        return s, (a - (s - bb)) + (b - bb)

    @staticmethod
    def _two_prod(a, b):
        p = a * b
        ca, cb = SPLIT * a, SPLIT * b
        ah = ca - (ca - a)
        bh = cb - (cb - b)
        al, bl = a - ah, b - bh
        return p, ((ah * bh - p) + ah * bl + al * bh) + al * bl

    # ---- vector operations (numpy arrays, elementwise) ----

    def cvt(self, x):
        """Round values that are exact in double (fixed point times 2^-FRAC, table
        values computed in double)."""
        x = np.asarray(x, dtype=float)
        return self._range(x) if self.bits >= 53 else self._round(x, np.zeros_like(x))

    def add(self, a, b):
        if self.bits >= 53:
            return a + b
        return self._round(*self._two_sum(np.asarray(a, float), np.asarray(b, float)))

    def mul(self, a, b):
        if self.bits >= 53:
            return a * b
        a, b = np.broadcast_arrays(np.asarray(a, float), np.asarray(b, float))
        if self.bits <= 26:             # the product of two such significands is exact in double
            return self._round(a * b, np.zeros(a.shape))
        return self._round(*self._two_prod(a, b))

    def div(self, a, b):
        if self.bits >= 53:
            return a / b
        a, b = np.broadcast_arrays(np.asarray(a, float), np.asarray(b, float))
        q = a / b
        p, e = self._two_prod(q, b)
        rem = (a - p) - e                # a - q b exactly (Sterbenz)
        return self._round(q, rem * np.sign(b))

    def matvec(self, A, x):
        """A @ x as a pipelined unit sums: column k goes into accumulator k mod ACC
        (acc_j = acc_j + A[:, k] x[k]), then (acc_0 + acc_1) + (acc_2 + acc_3). Every
        operation rounded; a zero term changes no sum, so it is skipped here."""
        acc = [np.zeros(A.shape[0]) for _ in range(ACC)]
        for k in range(A.shape[1]):
            if x[k] != 0.0:
                acc[k % ACC] = self.add(acc[k % ACC], self.mul(A[:, k], x[k]))
        return self.add(self.add(acc[0], acc[1]), self.add(acc[2], acc[3]))

    # ---- scalar operations (floats) ----

    def cvt1(self, x):
        return float(x) if self.bits >= 53 else self._round1(float(x), 0.0)

    def add1(self, a, b):
        if self.bits >= 53:
            return a + b
        return self._round1(*self._two_sum(a, b))

    def mul1(self, a, b):
        if self.bits >= 53:
            return a * b
        if self.bits <= 26:
            return self._round1(a * b, 0.0)
        return self._round1(*self._two_prod(a, b))

    def div1(self, a, b):
        if self.bits >= 53:
            return a / b
        q = a / b
        p, e = self._two_prod(q, b)
        return self._round1(q, ((a - p) - e) * math.copysign(1.0, b))


class PartTable:
    """A pwl.Part as the hardware stores it: fixed-point breakpoints x_k, and per
    segment the current at its left end relative to the rest current, f_k - i_ref,
    and its slope (Fp, one per output of the part). The rest point's segment keeps its
    tangent (pwl.Part). Its reference segment is the one holding the rest point (for a
    part without one, an output stage that only sinks after the start, the one
    starting at w = 0; its i_ref is 0)."""

    def __init__(self, part, s, fp):
        self.part, self.name = part, part.name
        self.cols = [s.start + k for k, tk in enumerate(part.t) if tk != 0]
        self.sign = [int(part.t[k - s.start]) for k in self.cols]
        assert all(abs(x) == 1 for x in self.sign)
        self.rows = [s.start + o for o in part.outs]
        x = to_fixed(part.axis)
        self.x = x.tolist()
        xf = x * SCALE
        f = np.array([part._value_at(j, xf[j]) for j in range(len(xf))], dtype=float).reshape(len(xf), -1)
        slope = (f[1:] - f[:-1]) / (xf[1:] - xf[:-1])[:, None]
        self.nseg = len(self.x) - 1
        if part.rest is not None:
            self.ref = part.rest
            self.i_ref = np.asarray(part._exact(part.bias)[0], dtype=float).reshape(-1)
        else:
            self.ref = self.locate_w(0)
            self.i_ref = np.zeros(len(self.rows))
        self.f = fp.cvt(f[:-1] - self.i_ref)    # segment k: f_k - i_ref at x_k ...
        self.slope = fp.cvt(slope)              # ... and its slope (both from double)

    def w(self, v):
        """t . v, exact (fixed point)."""
        return sum(sg * int(v[c]) for c, sg in zip(self.cols, self.sign))

    def dw(self, d, fp):
        """t . d in Fp (one rounded subtraction for a two-port coordinate)."""
        c = self.cols
        if len(c) == 1:
            return self.sign[0] * d[c[0]]
        return fp.add1(self.sign[0] * d[c[0]], self.sign[1] * d[c[1]])

    def locate_w(self, w):
        k = int(np.searchsorted(self.x, w, side="right")) - 1
        return min(max(k, 0), self.nseg - 1)


class PwlHwMode:
    """A mode's constants: P and Y in hw.HwMode's fixed point, with the rest currents
    folded into their constant column (P - F i_ref, Y - Y_I i_ref); F and Y_I in Fp;
    and the reference inverse M_ref = (I + F G_ref)^-1 (in double, rounded to Fp)."""

    def __init__(self, md, tables, fp):
        self.md, self.tables = md, tables
        self.elements, self.slices, self.m = md.elements, md.slices, md.m
        i_ref = np.zeros(md.m)
        G = np.zeros((md.m, md.m))
        for tb in tables:
            i_ref[tb.rows] += tb.i_ref
            G[np.ix_(tb.rows, tb.cols)] += np.outer(tb.slope[tb.ref], tb.sign)
        self.i_ref = i_ref
        md.P = md.P.copy()
        md.Y = md.Y.copy()
        md.P[:, -1] -= md.F @ i_ref
        md.Y[:, -1] -= md.Y_I @ i_ref
        h = HwMode(md)
        self.Pq, self.P_sh, self.Yq, self.Y_sh, self.N_V_obs = h.Pq, h.P_sh, h.Yq, h.Y_sh, h.N_V_obs
        self.F = fp.cvt(md.F)
        self.Y_I = fp.cvt(md.Y_I)
        self.M_ref = fp.cvt(np.linalg.inv(np.eye(md.m) + self.F @ G))


class PwlHwBlock(PwlBlock):
    """PwlBlock in the hardware's arithmetic (module docstring). State: hw.HwBlock's
    fixed-point (s, y), plus the segments and M of the last solve."""

    mant = MANT
    refresh = REFRESH

    # ---- fixed-point state (as hw.HwBlock, with FRAC fractional bits) -----------------

    def _set_state(self, s, y):
        s, y = np.asarray(s), np.asarray(y)
        self.s = s if s.dtype == np.int64 else to_fixed(s)
        self.y = y if y.dtype == np.int64 else to_fixed(y)

    def _physical(self, y, j):
        return float(y[j]) * SCALE / self.y_scale[j]

    def _extended_input(self):
        u = to_fixed(np.array([self.value[k] for k in self.inputs]) * self.in_scale)
        e = np.concatenate([u, self.s, [ONE]])
        check_range(e, "input")
        return e

    def _next_state(self, v_cap):
        return np.where(self.trap, 2 * v_cap - self.s, v_cap)

    def _rest_value(self, y):
        return to_fixed(y)

    def __init__(self, *a, **k):
        self.fp = Fp(self.mant)
        self._hold = None                       # (mode, segments, M, solves since rebuild)
        self._pulldowns = {}
        super().__init__(*a, **k)
        self.stats.update({"refreshes": 0, "drift": 0.0, "min_denominator": math.inf, "turns": 0})

    def load(self, circuit):
        super().load(circuit)
        self._hold = None

    # ---- the amplifiers' output modes, in fixed point ------------------------------------

    def _pulldown(self, k):
        """Amplifier k's pull-down as the PWL table its sinking output uses, scaled like
        its output current in y (times R_ROW): fixed-point breakpoints, Fp values."""
        if k not in self._pulldowns:
            c = self.c
            amp = c.amps[c.amp_names[k]]
            el = SinkOutput(c.nodes[amp.out], c.nodes[amp.c], c._amp_row(k), amp)
            part = self._element_parts(el)[1]
            x = to_fixed(part.axis)
            xf = x * SCALE
            f = np.array([float(part._value_at(j, xf[j])[0]) for j in range(len(x))]) * R_ROW
            slope = (f[1:] - f[:-1]) / (xf[1:] - xf[:-1])
            self._pulldowns[k] = (x.tolist(), self.fp.cvt(f[:-1]), self.fp.cvt(slope), to_fixed(amp.drop))
        return self._pulldowns[k]

    def _new_modes(self, y):
        """dk.Block's rule in fixed point: the follower turns off when its output
        current exceeds the pull-down's (the pull-down's PWL table, evaluated in Fp and
        rounded to fixed point), and on again when the gain node is more than the drop
        above the output (exact). Block uses the pull-down's tanh in double."""
        fp = self.fp
        modes = {}
        for k, name in enumerate(self.c.amp_names):
            amp = self.c.amps[name]
            out = int(y[self.pos[self.c.nodes[amp.out]]])
            gain = int(y[self.pos[self.c.nodes[amp.c]]])
            i_out = int(y[self.pos[self.c._amp_row(k)]])
            x, f, slope, drop = self._pulldown(k)
            mode = self.amp_modes[name]
            if mode == "follow":
                j = min(max(int(np.searchsorted(x, out, side="right")) - 1, 0), len(x) - 2)
                i_pd = fp.add1(f[j], fp.mul1(slope[j], fp.cvt1((out - x[j]) * SCALE)))
                if i_out > int(to_fixed(i_pd)):
                    mode = "sink"
            elif out < gain - int(drop):
                mode = "follow"
            modes[name] = mode
        return modes

    def _build_mode(self, md):
        tables = [PartTable(part, s, self.fp) for el, s in zip(md.elements, md.slices)
                  for part in self._element_parts(el)]
        return PwlHwMode(md, tables, self.fp)

    # ---- the solve ---------------------------------------------------------------------

    def _currents(self, md, segs, w0):
        fp = self.fp
        i = np.zeros(md.m)
        for tb, k, w in zip(md.tables, segs, w0):
            dx = fp.cvt1((w - tb.x[k]) * SCALE)
            for o, row in enumerate(tb.rows):
                i[row] = fp.add1(i[row], fp.add1(tb.f[k, o], fp.mul1(tb.slope[k, o], dx)))
        return i

    def _update(self, md, M, tb, old, new):
        """Sherman-Morrison: part tb moves from segment old to new, so I + F G changes
        by u t^T with u = F[:, rows] (slope change)."""
        fp = self.fp
        ds = fp.add(tb.slope[new], -tb.slope[old])
        u = np.zeros(md.m)
        for o, row in enumerate(tb.rows):
            u = fp.add(u, fp.mul(md.F[:, row], ds[o]))
        Mu = fp.matvec(M, u)
        c = tb.cols
        tM = tb.sign[0] * M[c[0]] if len(c) == 1 else fp.add(tb.sign[0] * M[c[0]], tb.sign[1] * M[c[1]])
        den = fp.add1(1.0, tb.dw(Mu, fp))
        self.stats["min_denominator"] = min(self.stats["min_denominator"], abs(den))
        g = fp.div(Mu, den)
        return fp.add(M, -fp.mul(g[:, None], tM[None, :])), den

    def _rebuild(self, md, segs):
        M = md.M_ref
        for tb, k in zip(md.tables, segs):
            if k != tb.ref:
                M, _ = self._update(md, M, tb, tb.ref, k)
        return M

    def _solve(self, e, start):
        fp = self.fp
        md = self.mode()
        p = mat_fixed(md.Pq, md.P_sh, e)
        v0 = md.N_V_obs @ start
        w0 = [tb.w(v0) for tb in md.tables]
        hold = self._hold
        if hold is not None and hold[0] is md and hold[3] < self.refresh:
            _, segs, M, since = hold
            segs = list(segs)
            rebuilt = None
        else:
            segs = [tb.locate_w(w) for tb, w in zip(md.tables, w0)]
            if hold is not None and hold[0] is md:
                fresh = self._rebuild(md, hold[1])
                self.stats["drift"] = max(self.stats["drift"], float(np.max(np.abs(hold[2] - fresh))))
            M = self._rebuild(md, segs)
            since = 0
            rebuilt = sum(k != tb.ref for tb, k in zip(md.tables, segs))
            self.stats["refreshes"] += 1
        i = self._currents(md, segs, w0)
        res = fp.add(fp.cvt((p - v0) * SCALE), -fp.matvec(md.F, i))
        D = np.zeros(md.m)
        t, sigma = 0.0, 1.0             # the path's parameter, and the way it runs
        for n in range(1, self.max_passes + 1):
            d = fp.matvec(M, res)       # dv/dt on the present segments
            if sigma < 0:
                d = -d
            lam, k, nxt = (fp.add1(1.0, -t), None, None) if sigma > 0 else (math.inf, None, None)
            for j, (tb, seg) in enumerate(zip(md.tables, segs)):
                dw = tb.dw(d, fp)
                if dw > 0 and seg < tb.nseg - 1:
                    b, nj = tb.x[seg + 1], seg + 1
                elif dw < 0 and seg > 0:
                    b, nj = tb.x[seg], seg - 1
                else:
                    continue
                lj = max(fp.div1(fp.add1(fp.cvt1((b - w0[j]) * SCALE), -tb.dw(D, fp)), dw), 0.0)
                if lj < lam:
                    lam, k, nxt = lj, j, nj
            if lam == math.inf:
                raise RuntimeError("PWL path runs backwards without an end")
            step = fp.mul(d, lam)
            for tb, seg in zip(md.tables, segs):
                ds = tb.dw(step, fp)
                if ds != 0.0:
                    for o, row in enumerate(tb.rows):
                        i[row] = fp.add1(i[row], fp.mul1(tb.slope[seg, o], ds))
            D = fp.add(D, step)
            if k is None:
                break
            t = fp.add1(t, sigma * lam)
            tb = md.tables[k]
            self.stats["crossings"][tb.name] = self.stats["crossings"].get(tb.name, 0) + 1
            M, den = self._update(md, M, tb, segs[k], nxt)
            segs[k] = nxt
            if den < 0:                 # det(I + F G) changes sign: the path turns
                sigma = -sigma
                self.stats["turns"] += 1
        else:
            raise RuntimeError(f"PWL solve did not end in {self.max_passes} passes")
        self.stats["passes_pwl"][n] = self.stats["passes_pwl"].get(n, 0) + 1
        self.log.append((md.m, n, md.Pq.shape[1], md.Yq.shape[0], len(md.tables),
                         -1 if rebuilt is None else rebuilt))
        self._hold = (md, segs, M, since + 1)
        y = mat_fixed(md.Yq, md.Y_sh, e) - to_fixed(fp.matvec(md.Y_I, i))
        check_range(y, "output")
        return y
