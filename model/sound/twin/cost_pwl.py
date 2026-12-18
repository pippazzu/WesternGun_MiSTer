"""What the switched-linear twin costs in hardware, from its recorded solves.

Runs the transient scenarios with the twin in the hardware's arithmetic (pwl_hw.py) and
records every solve (block, ports m, linear solves, inputs ne, read-back rows ny, PWL
parts, and the rank-one updates of a rebuild of M if the solve rebuilt it). The cost
of a solve follows from the engine below; cost.py did the same for the Newton twin.

The engine per block has m lanes, one per row (port), each with a floating-point
multiplier and adder (pwl_hw.MANT-bit significand) and a fixed-point multiply-
accumulate unit. A solve, in pwl_hw.PwlHwBlock._solve's order:

    start     p = P e (fixed point, ne terms per row), p - v0, converted;  in parallel the
              PWL currents at v0 (per part: w0 - x_k, converted, times the slope, plus
              f_k; up to three parts per row);  F i;  r = (p - v0) - F i
              (a rebuild of M, if due, runs alongside: one rank-one update per part off
              its reference segment)
    pass      d = M r;  per part t . d and its exit (one divide each, in parallel); the
              smallest of them and the end;  the step lam d
    crossing  the part's slope change u = F[:, rows] ds;  M u;  1 + t^T M u;  its
              reciprocal times M u;  M minus the outer product (m entries per lane);
              meanwhile the currents and D move by the step, and the exits' numerators
              for the next pass are formed
    end       the last step's currents;  Y_I i;  converted;  Y e - (Y_I i);  the mode test

A dot product of length n takes n + L_mul + 3 L_add cycles: one product per cycle into
four interleaved accumulators (an adder with up to 4 cycles' latency stays busy), then
two levels of pairwise sums (pwl_hw.Fp.matvec defines this order).

    python -m model.sound.twin.cost_pwl              # record the scenarios, then report
    python -m model.sound.twin.cost_pwl --report     # report from the saved records

Writes results/cost/pwl_<scenario>.npz and results/cost/cost_pwl.md.
"""
import math
import sys
from concurrent.futures import ProcessPoolExecutor

import numpy as np

from .. import check
from .board import TwinBoard, TwinConfig
from .cost import FS, OUT, SCENARIOS, backlog
from .pwl_hw import MANT, REFRESH

# Latencies in cycles of the floating-point units (MANT-bit significand), the fixed-point
# multiply-accumulate pipeline (fix) and a conversion between the two (cvt). No such
# units exist yet; these are the two ends of what a Cyclone V should give at 100-150 MHz.
LATENCIES = {
    "short pipelines": {"add": 3, "mul": 3, "div": 12, "cmp": 1, "fix": 3, "cvt": 2},
    "medium pipelines": {"add": 4, "mul": 4, "div": 15, "cmp": 1, "fix": 3, "cvt": 2},
    "long pipelines": {"add": 5, "mul": 5, "div": 18, "cmp": 1, "fix": 4, "cvt": 3},
}
BLOCKS = ("footsteps", "pon", "rock", "noise_amp", "scream", "out")


class RecordingBoard(TwinBoard):
    instance = None

    def __init__(self, *a, **k):
        super().__init__(*a, twin=TwinConfig(pwl_hw=True), **k)
        self.rows = []
        self.n = 0
        RecordingBoard.instance = self

    def step(self, pins):
        out = super().step(pins)
        for bi, name in enumerate(BLOCKS):
            b = self.blocks()[name]
            for m, passes, ne, ny, parts, rebuild in b.log:
                self.rows.append((self.n, bi, m, passes, ne, ny, parts, rebuild))
            b.log.clear()
        self.n += 1
        return out


def record(name):
    check.run_scenario(name, board=RecordingBoard)
    b = RecordingBoard.instance
    OUT.mkdir(parents=True, exist_ok=True)
    np.savez_compressed(OUT / f"pwl_{name}.npz", rows=np.array(b.rows, dtype=np.int64), n=b.n)
    return name


def solve_cost(m, passes, ne, ny, parts, rebuild, L):
    """(cycles on the critical path, multiply-accumulates) of one solve (the module
    docstring's engine)."""
    add, mul, div, cmp, fix, cvt = (L[k] for k in ("add", "mul", "div", "cmp", "fix", "cvt"))
    dot = lambda n: n + mul + 3 * add
    update = add + mul + add + dot(m) + 2 * add + div + mul + add + m      # one rank-one update
    fixed = ne + fix + 1 + cvt                                             # p - v0, converted
    currents = 1 + cvt + mul + add + 2 * add                               # i at v0
    start = max(fixed, currents + dot(m)) + add
    if rebuild > 0:
        start = max(start, 2 * cmp + rebuild * update)
    pass_ = dot(m) + add + div + cmp + cmp * math.ceil(math.log2(parts + 1)) + mul
    end = add + mul + add + dot(m) + cvt + 1 + 2 * cmp
    cycles = start + passes * pass_ + (passes - 1) * update + end
    macs = (ne * m + 2 * parts + m * m + passes * (m * m + parts) + (passes - 1) * (2 * m * m + 4 * m)
            + max(rebuild, 0) * (2 * m * m + 4 * m) + ny * (ne + m))
    return cycles, macs


def cost_rows(rows, n, L):
    """Per sample: the critical paths and the multiply-accumulates.

    Two chains. The scream oscillator's only input is the noise, so it depends on no
    other block and can run ahead into its own FIFO: its chain is its own steps. The
    rest: the filters and the shot amplifier in parallel, then the output network
    (which needs this sample's filter outputs and scream coupling, and gives the
    footsteps their mix_b for the next sample)."""
    path = np.zeros((len(BLOCKS), n))
    macs = np.zeros(n)
    passes = np.zeros((len(BLOCKS), n))
    for s, bi, m, p, ne, ny, parts, rebuild in rows:
        c, k = solve_cost(m, p, ne, ny, parts, rebuild, L)
        path[bi, s] += c
        macs[s] += k
        passes[bi, s] += p
    out, scream = BLOCKS.index("out"), BLOCKS.index("scream")
    rest = np.max(np.delete(path, [out, scream], axis=0), axis=0) + path[out]
    return {"rest": rest, "scream": path[scream]}, path, macs, passes


def report():
    loaded = {}
    for name in SCENARIOS:
        f = OUT / f"pwl_{name}.npz"
        if f.exists():
            d = np.load(f)
            loaded[name] = (d["rows"], int(d["n"]))
    lines = ["# WNR00001 switched-linear twin: hardware cost", "",
             "From `python -m model.sound.twin.cost_pwl` (engine and latencies: its docstring). "
             f"Arithmetic: pwl_hw.py, {MANT}-bit significands, M rebuilt every {REFRESH} solves and on mode changes.", "",
             "## Linear solves per 192 kHz sample (mean / max over the scenarios)", "",
             "| Scenario | " + " | ".join(BLOCKS) + " |", "|---|" + "---|" * len(BLOCKS)]
    any_L = next(iter(LATENCIES.values()))
    for name, (rows, n) in loaded.items():
        _, _, _, passes = cost_rows(rows, n, any_L)
        lines.append(f"| {name} | " + " | ".join(f"{p.mean():.2f} / {p.max():.0f}" for p in passes) + " |")
    for title, L in LATENCIES.items():
        res = [cost_rows(rows, n, L) for rows, n in loaded.values()]
        chains = {k: [r[0][k] for r in res] for k in ("rest", "scream")}
        path = np.concatenate([r[1] for r in res], axis=1)
        macs = np.concatenate([r[2] for r in res])
        lines += ["", f"## {title} ({', '.join(f'{k} {v}' for k, v in L.items())})", "",
                  "| Block | critical path mean | 99.9 % | max (cycles per sample) |", "|---|---|---|---|"]
        for bi, name in enumerate(BLOCKS):
            p = path[bi]
            lines.append(f"| {name} | {p.mean():.0f} | {np.percentile(p, 99.9):.0f} | {p.max():.0f} |")
        for k, label in (("rest", "everything but the scream (filters, shot amplifier, then out)"),
                         ("scream", "the scream oscillator alone")):
            c = np.concatenate(chains[k])
            lines.append(f"| **chain: {label}** | **{c.mean():.0f}** | {np.percentile(c, 99.9):.0f} | {c.max():.0f} |")
        lines += ["", "| Clock | cycles per sample | rest: mean / available, FIFO | scream: mean / available, FIFO | MAC lanes needed (mean) |",
                  "|---|---|---|---|---|"]
        for mhz in (100, 150, 200):
            period = mhz * 1e6 / FS
            cells = []
            for k in ("rest", "scream"):
                c = np.concatenate(chains[k])
                depth = f"{max(backlog(x, period) for x in chains[k]):.0f} samples" if c.mean() < period else "unbounded"
                cells.append(f"{c.mean() / period:.2f}, {depth}")
            lines.append(f"| {mhz} MHz | {period:.0f} | {cells[0]} | {cells[1]} | {macs.mean() / period:.1f} |")
        lines.append("")
        lines.append(f"Multiply-accumulates per sample, mean: {macs.mean():.0f}.")
    (OUT / "cost_pwl.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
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
