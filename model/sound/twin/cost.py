"""What the twin's arithmetic costs in hardware: operations and critical path per sample.

Runs the SPICE scenarios through the twin (hardware arithmetic) and records every solve:
the block, its mode, the Newton iterations, and every transcendental function call. From
that and the structure of each mode it derives, per sample:

- operations, by the unit that executes them: double add (add, subtract, compare),
  double multiply, double divide, square root, and fixed-point multiply-accumulate.
  The transcendental functions are expanded into the double operations hw.HwMath uses.
- the critical path: the length of the chain of dependent operations, in clock cycles,
  for the latencies in LATENCY. Each Newton iteration depends on the last, and each
  sample on the one before (state, and the output network's mix_b into the footsteps),
  so this is a lower bound on the time a sample takes, however many units there are.
- the backlog: the engine runs ahead into a sample FIFO, so a slow sample can borrow
  time from fast ones. The queue (Lindley's recursion) gives the FIFO depth a given clock
  needs, and the lowest clock at which the backlog stays bounded.

The order of every operation is hw.py's, so the critical path is that of the twin as
written; a different order (a tree instead of a running sum) would be a twin change.

    python -m model.sound.twin.cost                  # record all transient scenarios, then report
    python -m model.sound.twin.cost pon rock         # record some
    python -m model.sound.twin.cost --report         # report from the saved records

Writes results/cost/<scenario>.npz and results/cost/cost.md.
"""
import json
import sys
from collections import Counter
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np

from .. import check
from .board import TwinBoard, TwinConfig
from .devices import GainStage
from .hw import HwBlock, HwMath

HERE = Path(__file__).resolve().parent
OUT = HERE / "results" / "cost"
SCENARIOS = ("footsteps_left", "footsteps_right", "pon", "rock", "shot", "scream", "cactus", "mute")
FS = 192e3

# Latencies in clock cycles of fully pipelined IEEE double units on a Cyclone V at about
# 100-150 MHz (orders of magnitude of vendor floating-point cores; a deeper pipeline runs
# faster but lengthens every chain). Compare: a magnitude compare is an integer compare.
LATENCY = {"add": 8, "mul": 6, "div": 30, "sqrt": 30, "cmp": 1, "fix": 4, "cvt": 3}

# The transcendental functions as hw.HwMath computes them, in double operations:
# (adds, multiplies, divides, length of their dependent chain in operations by kind).
# exp: x*log2e, f = y - n, r = f - j/256, t = r*ln2, a degree-5 Horner (5 mul, 5 add),
# 1 + ..., the table product; ldexp and the table index are integer operations.
TRANSCENDENTAL = {
    "exp":   {"add": 8, "mul": 8, "div": 0, "chain": {"add": 8, "mul": 8}},
    # log: (mant - 1)*256, (mant - c)/c, degree-6 Horner, k*ln2, two adds
    "log":   {"add": 9, "mul": 8, "div": 1, "chain": {"add": 8, "mul": 7, "div": 1}},
    "log1p": {"add": 6, "mul": 6, "div": 0, "chain": {"add": 6, "mul": 6}},   # small argument: the series
    # tanh: exp(2a), + 1, 2 / (...), 1 - (...)
    "tanh":  {"add": 10, "mul": 8, "div": 1, "chain": {"add": 10, "mul": 8, "div": 1}},
    "sqrt":  {"sqrt": 1, "chain": {"sqrt": 1}},
}


def chain_latency(chain):
    return sum(LATENCY[k] * n for k, n in chain.items())


T_LAT = {f: chain_latency(c["chain"]) for f, c in TRANSCENDENTAL.items()}


# ---- tracing: operation counts and critical path of one Newton iteration ---------------

class T:
    """A double value that counts the operations made on it and carries the time (in
    cycles) at which it is ready. Constants are plain floats (ready at 0); operations
    between constants are folded by the constants generator and cost nothing."""
    __slots__ = ("v", "t")
    ops = Counter()

    def __init__(self, v, t=0):
        self.v, self.t = float(v), t

    @staticmethod
    def _op(kind, a, b, v):
        ta = a.t if isinstance(a, T) else 0
        tb = b.t if isinstance(b, T) else 0
        T.ops[kind] += 1
        return T(v, max(ta, tb) + LATENCY[kind])

    @staticmethod
    def val(x):
        return x.v if isinstance(x, T) else float(x)

    def __add__(self, o): return T._op("add", self, o, self.v + T.val(o))
    def __radd__(self, o): return T._op("add", o, self, T.val(o) + self.v)
    def __sub__(self, o): return T._op("add", self, o, self.v - T.val(o))
    def __rsub__(self, o): return T._op("add", o, self, T.val(o) - self.v)
    def __mul__(self, o): return T._op("mul", self, o, self.v * T.val(o))
    def __rmul__(self, o): return T._op("mul", o, self, T.val(o) * self.v)
    def __truediv__(self, o): return T._op("div", self, o, self.v / T.val(o))
    def __rtruediv__(self, o): return T._op("div", o, self, T.val(o) / self.v)
    def __neg__(self): return T(-self.v, self.t)          # the sign bit
    def __abs__(self): return T(abs(self.v), self.t)

    def _cmp(self, o):
        T.ops["cmp"] += 1
        return T.val(o)

    def __lt__(self, o): return self.v < self._cmp(o)
    def __le__(self, o): return self.v <= self._cmp(o)
    def __gt__(self, o): return self.v > self._cmp(o)
    def __ge__(self, o): return self.v >= self._cmp(o)
    def __float__(self): return self.v


class TracedMath:
    """hw.HwMath on traced values: one call costs the function's operations (counted
    when the run's records are costed, not here) and its chain latency."""
    calls = Counter()

    @staticmethod
    def _f(name, x):
        TracedMath.calls[name] += 1
        return T(getattr(HwMath, name)(T.val(x)), (x.t if isinstance(x, T) else 0) + T_LAT[name])

    exp = staticmethod(lambda x: TracedMath._f("exp", x))
    log = staticmethod(lambda x: TracedMath._f("log", x))
    log1p = staticmethod(lambda x: TracedMath._f("log1p", x))
    tanh = staticmethod(lambda x: TracedMath._f("tanh", x))
    sqrt = staticmethod(lambda x: TracedMath._f("sqrt", x))


def _matvec(A, x):
    """hw.matvec on traced x: acc = acc + A[:, k] * x[k], left to right (the first
    term needs no add)."""
    acc = [None] * A.shape[0]
    for k in range(A.shape[1]):
        for r in range(A.shape[0]):
            prod = A[r, k] * x[k]
            acc[r] = prod if acc[r] is None else acc[r] + prod
    return acc


def _solve(J, b):
    """hw.solve on traced values: partial pivoting (a compare chain down the column),
    elimination, back substitution."""
    n = len(b)
    A = [list(row) for row in J]
    b = list(b)
    for col in range(n):
        cand = [A[r][col] for r in range(col, n)]
        t = max(c.t if isinstance(c, T) else 0 for c in cand) + LATENCY["cmp"] * (len(cand) - 1)
        T.ops["cmp"] += len(cand) - 1
        piv = col + int(np.argmax([abs(T.val(c)) for c in cand]))
        A[col], A[piv] = A[piv], A[col]
        b[col], b[piv] = b[piv], b[col]
        A[col] = [T(T.val(a), max(t, a.t if isinstance(a, T) else 0)) for a in A[col]]
        for r in range(col + 1, n):
            f = A[r][col] / A[col][col]
            for c in range(col + 1, n):
                A[r][c] = A[r][c] - f * A[col][c]
            b[r] = b[r] - f * b[col]
    x = [None] * n
    for r in range(n - 1, -1, -1):
        acc = b[r]
        for k in range(r + 1, n):
            acc = acc - A[r][k] * x[k]
        x[r] = acc / A[r][r]
    return x


def trace_iteration(md, v0, p0, t_p):
    """One Newton iteration of mode md (an HwMode) at port voltages v0, with p ready at
    t_p. Returns (operation counts without the transcendental functions, the
    transcendental calls, the cycle at which the next iteration's v is ready)."""
    T.ops.clear()
    TracedMath.calls.clear()
    m = md.m
    v = [T(x, 0) for x in v0]
    p = [T(x, t_p) for x in p0]
    i = [None] * m
    Di = [[0.0] * m for _ in range(m)]
    for el, s in zip(md.elements, md.slices):
        ii, dd = el.currents(TracedMath, np.array(v[s], dtype=object))
        for a in range(s.stop - s.start):
            i[s.start + a] = ii[a]
            for b in range(s.stop - s.start):
                Di[s.start + a][s.start + b] = dd[a, b]
    Fi = _matvec(md.F, i)
    g = [(v[r] - p[r]) + Fi[r] for r in range(m)]
    J = [[None] * m for _ in range(m)]
    for s in md.slices:
        for col in range(s.start, s.stop):
            acc = [None] * m
            for k in range(s.start, s.stop):
                for r in range(m):
                    prod = md.F[r, k] * Di[k][col]
                    acc[r] = prod if acc[r] is None else acc[r] + prod
            for r in range(m):
                J[r][col] = acc[r]
    for r in range(m):
        J[r][r] = J[r][r] + 1.0
    dv = [-x for x in _solve(J, g)]
    # the companion currents (needed only after the last iteration, for y) and the
    # convergence test; then the step limits (their transcendental calls are recorded
    # per iteration in the run) and v + dv
    t_conv = max(d.t for d in dv) + LATENCY["cmp"] * m
    T.ops["cmp"] += m
    for r in range(m):
        T.ops["cmp"] += 4               # the junction and element limits' tests
    v_new = [v[r] + dv[r] for r in range(m)]
    t_next = max(max(x.t for x in v_new), t_conv) + 4 * LATENCY["cmp"]
    ops = Counter(T.ops)
    return ops, Counter(TracedMath.calls), t_next


def solve_overheads(md, ny, ne):
    """Operations and latency of a solve outside the Newton iterations:
    p = P e and y = Y e (fixed point), y -= Y_I i_lin (double, then converted), the
    companion currents and the mode test."""
    m = md.m
    comp = sum((s.stop - s.start) ** 2 for s in md.slices)
    ops = Counter({"fix": md.Pq.size + md.Yq.size, "fix_nz": int(np.count_nonzero(md.Pq) + np.count_nonzero(md.Yq)),
                   "mul": ny * m + comp, "add": ny * (m - 1) + comp, "cvt": m + ny})
    t_p = ne * 1 + LATENCY["fix"] + LATENCY["cvt"]            # one MAC per coefficient of a row
    t_y = (LATENCY["mul"] + LATENCY["add"]) * 2 + m * LATENCY["add"] + LATENCY["cvt"] + LATENCY["fix"]
    n_amps = sum(isinstance(el, GainStage) for el in md.elements)
    t_mode = (T_LAT["tanh"] + 2 * LATENCY["cmp"]) if n_amps else 0
    return ops, t_p, t_y + t_mode


# ---- recording a run ------------------------------------------------------------------

class CountingMath:
    """HwMath that counts its calls, split into the devices' own calls (Newton's
    currents) and the others (step limits, seeds, mode tests)."""

    def __init__(self):
        self.device = False
        self.calls = Counter()

    def __getattr__(self, name):
        f = getattr(HwMath, name)

        def counted(x):
            self.calls[("dev_" if self.device else "oth_") + name] += 1
            return f(x)
        return counted


class CountingBlock(HwBlock):
    """HwBlock that records every solve: (mode, iterations, iterations whose step
    limits called a transcendental function, the calls)."""

    def __init__(self, *a, **k):
        self.math = CountingMath()
        self.solves = []
        self.mode_ids = {}
        self.mode_info = []
        super().__init__(*a, **k)

    def _build_mode(self, md):
        hm = super()._build_mode(md)
        orig = hm.currents

        def currents(m, v):
            self.math.device = True
            try:
                return orig(m, v)
            finally:
                self.math.device = False
        hm.currents = currents
        hm.index = len(self.mode_info)
        ne = hm.Pq.shape[1]
        ny = hm.Yq.shape[0]
        v0 = hm.N_V_obs @ self.y * 2.0 ** -32
        ops, t_p, t_tail = solve_overheads(hm, ny, ne)
        it_ops, it_calls, t_it = trace_iteration(hm, v0, np.zeros(hm.m), 0)
        self.mode_info.append({"m": hm.m, "ne": ne, "ny": ny, "solve_ops": dict(ops), "t_p": t_p,
                               "t_tail": t_tail, "iter_ops": dict(it_ops), "iter_calls": dict(it_calls),
                               "t_iter": t_it, "F_nz": int(np.count_nonzero(hm.F)),
                               "elements": [type(e).__name__ for e in hm.elements]})
        return hm

    def _p(self, md, e):
        self._cur = [md.index, 0, 0, Counter()]
        self._mark = Counter(self.math.calls)
        self.solves.append(self._cur)
        return super()._p(md, e)

    def _newton_step(self, md, v, p, i, Di):
        new = self.math.calls - self._mark
        self._mark = Counter(self.math.calls)
        cur = self._cur
        if cur[1] > 0 and any(k.startswith("oth_") for k in new):
            cur[2] += 1                 # the previous iteration's limits called something
        cur[1] += 1
        cur[3].update(new)
        return super()._newton_step(md, v, p, i, Di)


class CountingConfig(TwinConfig):
    @property
    def block(self):
        return CountingBlock


class RecordingBoard(TwinBoard):
    instance = None

    def __init__(self, *a, **k):
        super().__init__(*a, twin=CountingConfig(), **k)
        self.rows = []
        self.n = 0
        RecordingBoard.instance = self

    def step(self, pins):
        out = super().step(pins)
        for bi, (name, b) in enumerate(self.named_blocks()):
            for mode, iters, lim, calls in b.solves:
                self.rows.append((self.n, bi, mode, iters, lim,
                                  *[calls.get(k, 0) for k in CALL_KEYS]))
            b.solves = []
        self.n += 1
        return out

    def named_blocks(self):
        return [("footsteps", self.footsteps), *self.ringers.items(), ("noise_amp", self.noise_amp),
                ("scream", self.scream), ("out", self.out)]


FUNCS = ("exp", "log", "log1p", "tanh", "sqrt")
CALL_KEYS = [p + f for p in ("dev_", "oth_") for f in FUNCS]


def record(name):
    check.run_scenario(name, board=RecordingBoard)
    b = RecordingBoard.instance
    OUT.mkdir(parents=True, exist_ok=True)
    np.savez_compressed(OUT / f"{name}.npz", rows=np.array(b.rows, dtype=np.int64), n=b.n)
    info = {n: blk.mode_info for n, blk in b.named_blocks()}
    (OUT / f"{name}.modes.json").write_text(json.dumps(info, indent=1))
    return name


# ---- costing --------------------------------------------------------------------------

UNITS = ("add", "mul", "div", "sqrt", "fix", "fix_nz")


def cost_rows(rows, n, info, names):
    """Per sample: operations by unit, and the critical path in cycles."""
    ops = {u: np.zeros(n) for u in UNITS}
    iters = np.zeros(n)
    path_block = {name: np.zeros(n) for name in names}
    for row in rows:
        s, bi, mode, it, lim = row[:5]
        calls = dict(zip(CALL_KEYS, row[5:]))
        mi = info[names[bi]][mode]
        iters[s] += it
        so, io = mi["solve_ops"], mi["iter_ops"]
        for u in ("add", "mul", "div", "fix", "fix_nz"):
            ops[u][s] += so.get(u, 0) + it * io.get(u, 0)
        ops["add"][s] += it * io.get("cmp", 0)
        for k, c in calls.items():
            f = TRANSCENDENTAL[k[4:]]
            for u in ("add", "mul", "div", "sqrt"):
                ops[u][s] += c * f.get(u, 0)
        oth = [k for k in CALL_KEYS if k.startswith("oth_") and calls[k]]
        t_lim = max((T_LAT[k[4:]] for k in oth), default=0)
        path_block[names[bi]][s] += mi["t_p"] + it * mi["t_iter"] + lim * t_lim + mi["t_tail"]
    parallel = np.max([path_block[k] for k in names if k != "out"], axis=0)
    path = parallel + path_block["out"]
    return ops, iters, path, path_block


def backlog(service, period):
    """Lindley's recursion: the most samples the engine falls behind the DAC."""
    w, worst = 0.0, 0.0
    for s in service:
        w = max(0.0, w + s - period)
        worst = max(worst, w)
    return worst / period


def report():
    lines = ["# WNR00001 twin: hardware cost", "",
             "From `python -m model.sound.twin.cost`. Latencies (cycles): "
             + ", ".join(f"{k} {v}" for k, v in LATENCY.items())
             + "; transcendental chains: " + ", ".join(f"{k} {v}" for k, v in T_LAT.items()) + ".", ""]
    total = {u: [] for u in UNITS}
    paths, all_iters = [], []
    per_block = {}
    lines += ["## Per scenario (per 192 kHz sample)", "",
              "| Scenario | Samples | Newton iterations mean / max | add mean / max | mul mean / max | div mean / max | fixed MAC (dense) mean | critical path mean / max (cycles) |",
              "|---|---|---|---|---|---|---|---|"]
    for name in SCENARIOS:
        f = OUT / f"{name}.npz"
        if not f.exists():
            continue
        d = np.load(f)
        info = json.loads((OUT / f"{name}.modes.json").read_text())
        names = list(info)
        ops, iters, path, pb = cost_rows(d["rows"], int(d["n"]), info, names)
        for u in UNITS:
            total[u].append(ops[u])
        paths.append(path)
        all_iters.append(iters)
        for k, v in pb.items():
            per_block.setdefault(k, []).append(v)
        lines.append(f"| {name} | {int(d['n'])} | {iters.mean():.1f} / {iters.max():.0f} | "
                     f"{ops['add'].mean():.0f} / {ops['add'].max():.0f} | {ops['mul'].mean():.0f} / {ops['mul'].max():.0f} | "
                     f"{ops['div'].mean():.0f} / {ops['div'].max():.0f} | {ops['fix'].mean():.0f} | "
                     f"{path.mean():.0f} / {path.max():.0f} |")
    lines += ["", "## Critical path by block (cycles per sample, all scenarios)", "",
              "| Block | mean | 99.9 % | max |", "|---|---|---|---|"]
    for k, v in per_block.items():
        v = np.concatenate(v)
        lines.append(f"| {k} | {v.mean():.0f} | {np.percentile(v, 99.9):.0f} | {v.max():.0f} |")

    lines += ["", "## Modes (structure)", "",
              "| Block | m | inputs+states (ne) | read back (ny) | F nonzero | cycles per Newton iteration | ops per iteration (add+cmp / mul / div) |",
              "|---|---|---|---|---|---|---|"]
    seen = {}
    for name in SCENARIOS:
        f = OUT / f"{name}.modes.json"
        if f.exists():
            for blk, modes in json.loads(f.read_text()).items():
                for mi in modes:
                    seen[(blk, mi["m"])] = mi
    for (blk, m), mi in sorted(seen.items()):
        io = mi["iter_ops"]
        lines.append(f"| {blk} | {m} | {mi['ne']} | {mi['ny']} | {mi['F_nz']} of {m * m} | {mi['t_iter']} | "
                     f"{io.get('add', 0) + io.get('cmp', 0)} / {io.get('mul', 0)} / {io.get('div', 0)} |")

    path = np.concatenate(paths)
    ops = {u: np.concatenate(total[u]) for u in UNITS}
    lines += ["", "## Engine sizing", "",
              "Throughput bound: cycles per sample with one fully pipelined unit of each kind "
              "(the busiest unit sets it). Latency bound: the critical path. With the FIFO, a "
              "clock works if the backlog stays bounded; the depth is the worst backlog.", "",
              "| Clock | cycles per sample | throughput bound, mean (1 unit each) | critical path mean | backlog (samples), latency-bound | FIFO delay |",
              "|---|---|---|---|---|---|"]
    busiest = np.max([ops["add"], ops["mul"], ops["div"]], axis=0)
    for mhz in (100, 150, 200, 300, 400, 600):
        period = mhz * 1e6 / FS
        worst = max(backlog(p, period) for p in paths)
        depth = "unbounded" if path.mean() >= period else f"{worst:.0f}"
        delay = "–" if path.mean() >= period else f"{worst / FS * 1e3:.2f} ms"
        lines.append(f"| {mhz} MHz | {period:.0f} | {busiest.mean():.0f} | {path.mean():.0f} | {depth} | {delay} |")
    need = path.mean() * FS / 1e6
    lines += ["", f"The critical path alone needs at least **{need:.0f} MHz** on average "
              f"(mean {path.mean():.0f} cycles per sample at 192 kHz). Operations per sample, mean: "
              f"add {ops['add'].mean():.0f}, mul {ops['mul'].mean():.0f}, div {ops['div'].mean():.0f}, "
              f"sqrt {ops['sqrt'].mean():.0f}, fixed MAC {ops['fix'].mean():.0f} dense "
              f"({ops['fix_nz'].mean():.0f} nonzero).", ""]
    (OUT / "cost.md").write_text("\n".join(lines), encoding="utf-8")
    print("\n".join(lines))


def main(argv):
    if "--report" not in argv:
        names = [a for a in argv if not a.startswith("--")] or list(SCENARIOS)
        with ProcessPoolExecutor(len(names)) as pool:
            for name in pool.map(record, names):
                print(name, "recorded", flush=True)
    report()


if __name__ == "__main__":
    main(sys.argv[1:])
