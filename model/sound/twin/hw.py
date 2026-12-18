"""The twin's hardware arithmetic: what the Verilog computes, bit for bit.

Two number formats, each where it fits:

Fixed point, for the linear products (p = P e, y = Y e, the state update). Every entry
of e and y is a voltage within +-128 V (dk.py scales currents to volts), held as a
signed integer with FRAC = 32 fractional bits (LSB 0.23 nV; 22 bits left slow
high-Q states stuck in a deadband, see the README). Each row of a constant
matrix is stored as signed integers of at most COEF_BITS bits with a shift per row,
chosen so that the row's largest entry uses the full width. A row's products are summed
exactly (no rounding until the end) and rounded once, half up:
    y_r = (sum_c Cq[r, c] e_c + 2^(sh_r - 1)) >> sh_r
so the result does not depend on the order of the sum.

IEEE double, for the Newton kernel and the device equations. Device currents run from
1e-14 A to 0.3 A and the Jacobian's entries from 1e-9 to 1e4, beyond any practical
fixed-point format. Every operation is an IEEE double operation (round to nearest even)
in an order written out here; nothing goes through BLAS or libm. The transcendental
functions (HwMath) are built from such operations and constant tables.

Conversions: fixed to double is exact (the integers have far fewer than 53 bits);
double to fixed rounds half up: floor(x * 2^FRAC + 0.5).
"""
import math

import numpy as np

from .dk import Block, Mode

FRAC = 32                      # fractional bits of the fixed-point vectors
WORD = 40                      # their width, sign included: +-2^(WORD-1-FRAC) = +-128 V
COEF_BITS = 27                 # width of a matrix coefficient, sign included
SHIFT_MAX = 52                 # rows whose entries are all below 2^-26 lose relative precision
ONE = 1 << FRAC
SCALE = 2.0 ** -FRAC


# ---- transcendental functions from IEEE double operations ------------------------------

TABLE_BITS = 8
_N = 1 << TABLE_BITS
LN2 = 0.6931471805599453       # ln 2, rounded to double
LOG2E = 1.4426950408889634     # 1 / ln 2, rounded to double
EXP_TABLE = [2.0 ** (j / _N) for j in range(_N)]            # 2^(j/256)
LOG_TABLE = [math.log1p(j / _N) for j in range(_N)]         # ln(1 + j/256)
EXP_MIN = -700.0               # below this exp() returns 0 (no subnormal results)
TANH_MAX = 20.0                # beyond this tanh() is +-1 (1 - tanh(20) < 1e-17)


class HwMath:
    """exp, log, log1p, tanh and sqrt as the hardware computes them. Against libm over
    the arguments the devices use, the relative error is below 5e-14 (exp loses some
    bits in its range reduction at large arguments): far below anything the circuit
    resolves. What matters is that they are defined, operation by operation."""

    @staticmethod
    def exp(x):
        if x < EXP_MIN:
            return 0.0
        y = x * LOG2E
        n = math.floor(y)
        f = y - n                       # exact, in [0, 1)
        j = math.floor(f * _N)          # table index
        r = f - j / _N                  # exact, in [0, 1/256)
        t = r * LN2
        p = 1.0 + t * (1.0 + t * (0.5 + t * (1.0 / 6.0 + t * (1.0 / 24.0 + t * (1.0 / 120.0)))))
        return math.ldexp(EXP_TABLE[j] * p, n)

    @staticmethod
    def _log_poly(u):
        # ln(1 + u) for |u| < 1/256: the series to u^6 (error below 1e-17)
        return u * (1.0 + u * (-0.5 + u * (1.0 / 3.0 + u * (-0.25 + u * (0.2 + u * (-1.0 / 6.0))))))

    @staticmethod
    def log(x):
        mant, k = math.frexp(x)         # x = mant 2^k, mant in [0.5, 1)
        mant, k = mant * 2.0, k - 1     # mant in [1, 2)
        j = math.floor((mant - 1.0) * _N)
        c = 1.0 + j / _N
        u = (mant - c) / c              # in [0, 1/256)
        return k * LN2 + (LOG_TABLE[j] + HwMath._log_poly(u))

    @staticmethod
    def log1p(x):
        if abs(x) < 1.0 / _N:
            return HwMath._log_poly(x)
        return HwMath.log(1.0 + x)

    @staticmethod
    def tanh(x):
        a = abs(x)
        if a > TANH_MAX:
            t = 1.0
        else:
            t = 1.0 - 2.0 / (HwMath.exp(2.0 * a) + 1.0)
        return t if x >= 0 else -t

    sqrt = staticmethod(math.sqrt)      # IEEE square root, correctly rounded


# ---- fixed point ------------------------------------------------------------------------

def to_fixed(x):
    """Double (or array of doubles) to fixed point, rounding half up."""
    return np.floor(np.asarray(x, dtype=float) * ONE + 0.5).astype(np.int64)


def quantise_rows(A):
    """Coefficients and per-row shifts for matrix A (see the module docstring)."""
    Cq = np.zeros(A.shape, dtype=np.int64)
    sh = np.zeros(A.shape[0], dtype=np.int64)
    for r, row in enumerate(A):
        big = np.max(np.abs(row))
        if big == 0:
            continue
        s = min(COEF_BITS - 1 - math.frexp(big)[1], SHIFT_MAX)
        if np.max(np.abs(np.rint(row * 2.0 ** s))) >= 1 << (COEF_BITS - 1):
            s -= 1                      # the largest entry rounded up to 2^26
        Cq[r] = np.rint(row * 2.0 ** s).astype(np.int64)
        sh[r] = s
    assert np.all(np.abs(Cq) < 1 << (COEF_BITS - 1))
    return Cq, sh


SPLIT = 20


def mat_fixed(Cq, sh, e):
    """One rounding per row of an exact integer sum (the module docstring). Entries
    have 40 bits, so e is split into a signed high part and a 20-bit low part; each
    partial sum stays below 2^52 (coefficients below 2^26, at most 64 terms), and the
    two are combined exactly in Python integers."""
    assert Cq.shape[1] <= 64
    hi = Cq @ (e >> SPLIT)
    lo = Cq @ (e & ((1 << SPLIT) - 1))
    out = []
    for h, l, s in zip(hi.tolist(), lo.tolist(), sh.tolist()):
        acc = (h << SPLIT) + l
        out.append((acc + (1 << (s - 1))) >> s if s > 0 else acc << -s)
    return np.array(out, dtype=np.int64)


def check_range(x, what):
    lim = 1 << (WORD - 1)
    if np.any(np.abs(x) >= lim):
        raise OverflowError(f"{what} out of the fixed-point range (+-{2.0 ** (WORD - 1 - FRAC):g} V)")


# ---- double-precision kernels, written out in the order the hardware runs them -----------

def matvec(A, x):
    """A @ x as columns accumulated left to right: acc = acc + A[:, k] * x[k]."""
    acc = np.zeros(A.shape[0])
    for k in range(A.shape[1]):
        acc = acc + A[:, k] * x[k]
    return acc


def solve(J, b):
    """J x = b by Gaussian elimination with partial pivoting (the first row with the
    largest |pivot|), then back substitution."""
    n = len(b)
    A = J.copy()
    b = b.copy()
    for col in range(n):
        piv = col + int(np.argmax(np.abs(A[col:, col])))
        if piv != col:
            A[[col, piv]] = A[[piv, col]]
            b[[col, piv]] = b[[piv, col]]
        for r in range(col + 1, n):
            f = A[r, col] / A[col, col]
            A[r, col + 1:] = A[r, col + 1:] - f * A[col, col + 1:]
            b[r] = b[r] - f * b[col]
    x = np.zeros(n)
    for r in range(n - 1, -1, -1):
        acc = b[r]
        for k in range(r + 1, n):
            acc = acc - A[r, k] * x[k]
        x[r] = acc / A[r, r]
    return x


class HwMode:
    """A Mode's constants as the hardware stores them."""

    def __init__(self, md: Mode):
        self.elements, self.slices, self.m = md.elements, md.slices, md.m
        self.currents = md.currents
        self.Pq, self.P_sh = quantise_rows(md.P)
        self.Yq, self.Y_sh = quantise_rows(md.Y)
        self.F = md.F.copy()                      # doubles
        self.Y_I = md.Y_I.copy()                  # doubles
        self.N_V_obs = md.N_V_obs.astype(np.int64)
        assert np.all(np.abs(md.N_V_obs - self.N_V_obs) == 0)


class HwBlock(Block):
    """dk.Block with the hardware's arithmetic. The state (s, y) is fixed point."""

    math = HwMath

    def _build_mode(self, md):
        return HwMode(md)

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

    def _p(self, md, e):
        return mat_fixed(md.Pq, md.P_sh, e) * SCALE

    def _ports(self, md, y):
        return (md.N_V_obs @ y) * SCALE

    def _newton_step(self, md, v, p, i, Di):
        g = (v - p) + matvec(md.F, i)
        J = np.zeros((md.m, md.m))
        for s in md.slices:                       # J = I + F Di, Di block diagonal
            for col in range(s.start, s.stop):
                acc = np.zeros(md.m)
                for k in range(s.start, s.stop):
                    acc = acc + md.F[:, k] * Di[k, col]
                J[:, col] = acc
        J[np.diag_indices(md.m)] += 1.0
        return -solve(J, g)

    def _companion(self, i, Di, dv, slices):
        i_lin = i.copy()
        for s in slices:
            for a in range(s.start, s.stop):
                acc = 0.0
                for k in range(s.start, s.stop):
                    acc = acc + Di[a, k] * dv[k]
                i_lin[a] = i[a] + acc
        return i_lin

    def _y(self, md, e, i_lin):
        y = mat_fixed(md.Yq, md.Y_sh, e) - to_fixed(matvec(md.Y_I, i_lin))
        check_range(y, "output")
        return y

    def _next_state(self, v_cap):
        return np.where(self.trap, 2 * v_cap - self.s, v_cap)
