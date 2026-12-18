"""The ports' Newton solve as core code (isa.py), shared by every block with junctions.

A block's ports (perblock/linear.py) are currents held over the step at their values at
its end: with p the port voltages the step would end at with no port current and K the
ports' impedance matrix (both from the block's network, K per mode),

    v = p + K f(v)

for the port voltages v (each port's own junction voltage; a series resistance is in
K's diagonal, an offset in p). The floating-point model solves it for the currents; the
cores solve it for the voltages, as SPICE does, from the last step's voltages:

    R = v - p - K f(v);   (I - K diag f'(v)) dv = R;   v <- v - dv

with each rise of a junction voltage above vcrit limited to 2 n VT (as SPICE limits a
junction's, with a fixed step: _limit). Every evaluation is followed by its update; the
iteration stops when every update |dv_j| is within TOL_V, or after NMAX evaluations. The
currents are f at the last evaluated v moved to the updated v to first order
(f + f' dv); v keeps the update (the next step starts from it). A test on R instead would never pass for a conducting
junction (R's floor, K f times the current's relative precision, is above any useful
tolerance), and accepting a start without its update makes the solution stick and slip.

Every port function is exponential: f(v) = 2^L(v) 2^-FI - c, with L either a v + b or a
table of v (a transistor with high injection, the LM3900's saturated base). So f' is
2^L ln2 L'. The Jacobian's columns are scaled by 1 / (1 + |K_ll| f'_l) = rho_l: then its
diagonal is 1 and the rest is -kappa_jl sigma_l, with kappa_jl = K_jl / |K_ll| fixed
per mode and sigma_l = 1 - rho_l in [0, 1). Everything stays in range for fixed point,
whatever the junctions' currents.
"""
import itertools
import math
from dataclasses import dataclass

import numpy as np

from .. import parts as P
from .isa import FD, FI, FL, FV, Table

NMAX = 12                   # evaluations at most
TOL_V = 2.0 ** -12          # an update this small ends the iteration
FP = 32                     # a port's conductance f' (A/V)
FC = 26                     # cofactors and determinant of the ports' solve
DET_MIN = 1 / 1024
INV_SB = 10                 # 1 / det (below 1024) as a second operand: 16 fraction bits
ES_SH = 20                  # e times a table slope, scaled into the view


@dataclass
class Port:
    kind: str = "exp"       # 'exp': L = alpha v + beta; 'tab': L = table(v)
    alpha: float = 0.0      # log2 per volt
    beta: float = 0.0       # log2 of the current at 0 V, in units of 2^-FI A
    c: float = 0.0          # offset (A)
    vmax: float = None      # exp: v taken at most vmax (the model's overflow guard)
    table: Table = None     # tab: L in FL fraction bits against v in FV
    nvt: float = P.VT       # the junction's n VT (limiting)
    vcrit: float = 0.4      # rises are limited above this

    def current(self, v):
        """f(v) in amperes (floating point, for the generator's checks)."""
        if self.kind == "exp":
            v = min(v, self.vmax) if self.vmax is not None else v
            return 2.0 ** (self.alpha * v + self.beta - FI) - self.c
        t = self.table
        x = np.arange(len(t.values)) * 2.0 ** (t.F - FV) + t.x0 * 2.0 ** -FV
        return 2.0 ** (np.interp(v, x, np.array(t.values) * 2.0 ** -FL) - FI) - self.c


def exp_port(i_s, n_vt, c=None, vmax=None, vcrit=0.4):
    """f = i_s (exp(v / n_vt) - 1) (or - c)."""
    return Port("exp", alpha=1 / (n_vt * math.log(2)), beta=math.log2(i_s) + FI,
                c=i_s if c is None else c, vmax=vmax, nvt=n_vt, vcrit=vcrit)


def log_table(name, func, v0, v1, step_bits, c=0.0):
    """Table of L(v) = log2((func(v) + c) 2^FI) on [v0, v1] in steps of 2^-step_bits V."""
    n = int(math.ceil((v1 - v0) * 2 ** step_bits)) + 1
    vs = v0 + np.arange(n) * 2.0 ** -step_bits
    vals = [round((math.log2(func(v) + c) + FI) * 2 ** FL) for v in vs]
    return Table(name, x0=round(v0 * 2 ** FV), F=FV - step_bits, values=vals)


def newton(p, ports, pv, v, K_by_mode, n_modes, late=None):
    """Emit the solve. pv, v: registers with the ports' p and the warm start (updated to
    the solution); K_by_mode: {mode: K (ohms)} for the modes this code runs in (the MODE
    register selects). Returns the registers with the currents (FI).

    late: emits the code that completes pv (the mixer's wait for the filters' outputs
    and their columns). An iteration's evaluation and its Newton matrix (the cofactors
    and 1 / det) depend on v alone, so the first iteration's run before it, and only
    the residual and what follows wait for pv. The arithmetic is the same either way.

    The scaled Jacobian is also balanced by a constant diagonal per mode (a similarity,
    so the solution is the same): a transistor's ports can couple very unevenly (TR4's
    collector moves 300 times more with the transport current than its base does)."""
    n = len(ports)
    ONE_D = p.cf(1.0, FD)
    modes = sorted(K_by_mode)
    kappa, bal = {}, {}
    for m in modes:
        K = np.asarray(K_by_mode[m], float)
        assert K.shape == (n, n) and all(K[j, j] < 0 for j in range(n)), (p.P.name, m, K)
        k = K / np.abs(np.diag(K))[None, :]
        bal[m] = _balance(k)
        kappa[m] = k * bal[m][:, None] / bal[m][None, :]
    _check_pivots(p.P.name, kappa, n)

    def by_mode(fn):
        return [fn(m) if m in K_by_mode else [] for m in range(n_modes)]

    def km(fn):                     # one constant per mode (None: a mode never run here)
        return [fn(m) if m in K_by_mode else None for m in range(n_modes)]

    # the update's floor: 2^-12 V, and for a port that hardly conducts its current's LSB
    # through K. The currents are returned at the updated voltage to first order
    # (f + f' dv), which leaves (dv / n VT)^2 / 2 of a junction's current (below 5e-5 of
    # it), and the voltage still to go is second order in the last update (a few uV).
    # A tighter floor changes the board's outputs by under 25 uV and costs an iteration
    # in two steps during the shot.
    tol = [p.cf(TOL_V + 2 * max(abs(K_by_mode[m][j, j]) for m in modes) * 2.0 ** -FI)
           for j in range(n)]
    # dv = x rho / bal: rho / bal below 2^bits
    bits = [max(0, math.ceil(math.log2(max(1 / bal[m][l] for m in modes) + 1e-12))) for l in range(n)]
    cof = {m: _cofactor_polys(kappa[m], n) for m in modes}
    left = p.reg("newton_left")
    p.mov(p.const(NMAX), d=left)
    ONE = p.const(1)
    top, done = p.new_label("newton"), p.new_label("solved")
    f = [p.reg(f"f{j}") for j in range(n)]
    e = [p.reg(f"e{j}") for j in range(n)]
    slope = [p.reg(f"slope{j}") if port.kind == "tab" else None for j, port in enumerate(ports)]
    dvx = [p.reg(f"dv{j}") for j in range(n)]

    def iteration(small, flags, late=None, spent=None):
        """Evaluate at v, take the update (limited), set `small` if every update is
        (or, with the flag `spent`, if the evaluations are used up)."""
        for j, port in enumerate(ports):
            if port.kind == "exp":
                vc = p.min(v[j], p.cf(port.vmax)) if port.vmax is not None else v[j]
                L = p.add(p.scale(vc, port.alpha, FV, FL), p.cf(port.beta, FL))
            else:
                L = p.tab(port.table, v[j])
                p.tabs(port.table, v[j], d=slope[j])
            p.exp2(L, FL, 0, d=e[j])
            p.sub(e[j], p.cf(port.c, FI), d=f[j])
        # ---- the Newton step's matrix: t_l = |K_ll| f'_l, rho = 1 / (1 + t), sigma = 1 - rho
        rho, sigma = [], []
        for l, port in enumerate(ports):
            if port.kind == "exp":
                k = port.alpha * math.log(2)
                t = p.scale(e[l], km(lambda m: abs(K_by_mode[m][l, l]) * k), FI, FD)
            else:
                # the slope is in FL units per table step 2^(F - FV) V: scale e first, then
                # multiply by the slope (e times the slope would overflow the view)
                k = math.log(2) * 2.0 ** -FL * 2.0 ** (FV - port.table.F)
                ek = p.scale(e[l], km(lambda m: abs(K_by_mode[m][l, l]) * k), FI, FD)
                t = p.mul(ek, slope[l], 0)
            r = p.rcp(p.add(ONE_D, t), FD, FD, name=f"rho{l}")
            rho.append(r)
            sigma.append(p.sub(ONE_D, r))
        if n > 1:
            rhob = [p.scale(rho[l], km(lambda m: 1 / bal[m][l]), FD, FD) for l in range(n)]
            C, inv = _cramer(p, cof, by_mode, sigma, n)
        else:
            rhob = rho
        if late is not None:
            late()
        # minus the residual, each row scaled by its balance: the solve gives -dv
        Rb = []
        for j in range(n):
            d = p.sub(pv[j], v[j])
            Rb.append(p.mac_moded(by_mode(lambda m: [(d, bal[m][j], FV)]
                                          + [(f[l], bal[m][j] * K_by_mode[m][j, l], FI) for l in range(n)]),
                                  FV, name=f"R{j}"))
        p.sub(left, ONE, d=left)
        x = _solve(p, C, inv, Rb, n) if n > 1 else Rb
        for l, port in enumerate(ports):
            fs = flags[l]
            ndv = p.mul(x[l], rhob[l], 26 - bits[l], sb=FD - 26 + bits[l])
            p.le(p.abs(ndv), tol[l], f=fs)
            p.fand(small if l else fs, fs, f=small)
            _limit(p, port, v[l], ndv, dvx[l])
            p.add(v[l], dvx[l], d=v[l])
        if spent is not None:
            p.for_(small, p.le(left, 0, f=spent), f=small)

    with p.flags():
        small, spent = p.flag(), p.flag()
        flags = [p.flag() for _ in range(n)]
        # the first iteration outside the loop: it shares its block with the code before
        # (a block's rows that do not wait for the currents run beside it)
        with p.scope():
            iteration(small, flags, late)
        p.bt(small, done)
        # the loop: one branch an iteration, back while neither small nor used up
        p.label(top)
        with p.scope():
            iteration(small, flags, spent=spent)
        p.bf(small, top)
        p.label(done)
    # the currents at the updated voltages, to first order: f + f' dv, f' = e ln2 L'
    out = []
    for l, port in enumerate(ports):
        if port.kind == "exp":
            fp = p.scale(e[l], port.alpha * math.log(2), FI, FP)
        else:
            # f' = e ln2 slope 2^-sh, sh = FL - (FV - F); e slope 2^-ES_SH stays in the
            # 36-bit view up to 30 mA
            sh = FL - (FV - port.table.F)
            fp = p.scale(p.mul(e[l], slope[l], ES_SH), math.log(2) * 2.0 ** (ES_SH - sh), FI, FP)
        out.append(p.add(f[l], p.mul(fp, dvx[l], FP + 26 - FI, sb=FV - 26), name=f"i{l}"))
    return out


def _limit(p, port, v, ndv, d):
    """The update taken, into d: -dv with a rise limited as SPICE limits a junction's, to
    2 n VT above vcrit (v + min(-dv, max(2 n VT, vcrit - v))). SPICE's pnjlim lets a rise
    grow as n VT ln(1 + rise / n VT); a fixed step keeps the logarithm off the
    iteration's critical path. A step's own moves are far below 2 n VT: only a jump (a
    switch) takes an iteration or two more."""
    cap = p.max(p.sub(p.cf(port.vcrit), v), p.cf(2 * port.nvt))
    return p.min(ndv, cap, d=d)


def _balance(kappa, sweeps=30):
    """s making kappa_jl s_j / s_l as even as possible (Osborne's balancing of the
    off-diagonal magnitudes), s_0 = 1."""
    n = len(kappa)
    s = np.ones(n)
    a = np.abs(np.array(kappa, float))
    np.fill_diagonal(a, 0)
    for _ in range(sweeps):
        for j in range(n):
            b = a * s[:, None] / s[None, :]
            row, col = b[j].sum(), b[:, j].sum()
            if row > 0 and col > 0:
                s[j] *= math.sqrt(col / row)
    return s / s[0]


def _cofactor_polys(kappa, n):
    """The cofactors C_ji and the determinant of A = I - offdiag(kappa) diag(sigma) as
    polynomials in sigma (multilinear: Moebius over the corners of [0, 1]^n):
    ({(j, i): {subset: coefficient}}, {subset: coefficient})."""
    off = np.array(kappa, float) * (1 - np.eye(n))

    def corner(S):
        A = np.eye(n) - off * np.array([1.0 if i in S else 0.0 for i in range(n)])[None, :]
        C = np.empty((n, n))
        for j, i in itertools.product(range(n), range(n)):
            minor = np.delete(np.delete(A, j, 0), i, 1)
            C[j, i] = (-1) ** (i + j) * (np.linalg.det(minor) if n > 1 else 1.0)
        return C, np.linalg.det(A)

    subsets = [S for size in range(n + 1) for S in itertools.combinations(range(n), size)]
    vals = {S: corner(S) for S in subsets}

    def moebius(get):
        c = {}
        for S in subsets:
            c[S] = get(vals[S]) - sum(c[T] for T in c if set(T) < set(S))
        return {S: v for S, v in c.items() if abs(v) > 1e-15}

    C = {(j, i): moebius(lambda cv: cv[0][j, i]) for j, i in itertools.product(range(n), range(n))}
    return C, moebius(lambda cv: cv[1])


def _cramer(p, cof, by_mode, sigma, n):
    """The solve of A x = R (A = I - offdiag(kappa) diag(sigma)) by Cramer's rule, up to R:
    the cofactors and the determinant are polynomials in sigma with constant
    coefficients per mode (macs on the sigma products), then one reciprocal (of the
    determinant, checked above DET_MIN at generation). Returns ({(j, i): C_ji}, 1 / det).
    A clamped ringer's two ports are close to singular (both conduct; their split is set
    by 50 ohms against kilohms): its determinant comes down to 1/200."""
    mono = {(l,): sigma[l] for l in range(n)}
    for size in range(2, n + 1):
        for S in itertools.combinations(range(n), size):
            mono[S] = p.mul(mono[S[:-1]], sigma[S[-1]], 2 * FD - 9 - FD, sb=9)
    modes = sorted(cof)

    def poly(get):
        const = {get(cof[m]).get((), 0.0) for m in modes}
        assert len(const) == 1, const
        terms = by_mode(lambda m: [(mono[S], c, FD) for S, c in get(cof[m]).items() if S])
        return p.mac_moded(terms, FC, init=p.cf(const.pop(), FC))

    C = {(j, i): poly(lambda c: c[0][j, i]) for j, i in itertools.product(range(n), range(n))}
    return C, p.rcp(poly(lambda c: c[1]), FC, FC)


def _solve(p, C, inv, R, n):
    """x with A x = R (R in FV), from _cramer's cofactors and 1 / det."""
    x = []
    for i in range(n):
        num = None
        for j in range(n):
            t = p.mul(R[j], C[j, i], FV + FC - 8 - FV, sb=8)
            num = t if num is None else p.add(num, t)
        x.append(p.mul(num, inv, FC - INV_SB, sb=INV_SB))
    return x


def _check_pivots(name, kappa, n, grid=11):
    """The scaled Jacobian I + offdiag(-kappa sigma) over sigma in [0, 1]^n: entries below
    8 (the multiplier's view), the determinant above DET_MIN (its reciprocal fits FC as a
    second operand) and the cofactors below 256 (their format)."""
    if n == 1:
        return
    s = np.linspace(0, 1, grid)
    for m, kp in kappa.items():
        off = np.array(kp, float) * (1 - np.eye(n))
        assert np.max(np.abs(off)) < 8, (name, m, kp)
        for sig in itertools.product(s, repeat=n):
            A = np.eye(n) - off * np.array(sig)[None, :]
            det = np.linalg.det(A)
            cof = np.linalg.inv(A).T * det
            assert det > DET_MIN and np.max(np.abs(cof)) < 256, (name, m, sig, det, cof)
