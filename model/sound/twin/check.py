"""Check the twin against the SPICE features, exactly as model/sound/check.py checks the
stepped model (same scenarios, same analysis, same tolerances).

    python -m model.sound.twin.check                       # all scenarios
    python -m model.sound.twin.check scream shot           # some scenarios
    python -m model.sound.twin.check --float --out results/float   # floating point
    python -m model.sound.twin.check --max-iters 20 --out results/cap20
    python -m model.sound.twin.check --pwl --out results/pwl          # switched-linear devices
    python -m model.sound.twin.check --pwl --grid h_junction=1.0 --out results/pwl_h1
    python -m model.sound.twin.check --pwl --grid-scream h_junction=2.0 --out results/pwl_s2   # one block
    python -m model.sound.twin.check --pwl-hw --out results/pwl_hw    # ... in the hardware's arithmetic
    python -m model.sound.twin.check --pwl-hw --mant 32 --refresh 16 --out results/x
    python -m model.sound.twin.check --pwl-hw --numpy-noise --out results/x     # with model/sound's noise source
    python -m model.sound.twin.check --report

Writes <out>/<scenario>.json and <out>/check.md (default out: model/sound/twin/results/hw).
"""
import sys
from dataclasses import replace
from functools import partial
from pathlib import Path

from .. import check
from .board import TwinBoard, TwinConfig
from .pwl import PwlBlock
from .pwl_hw import PwlHwBlock

HERE = Path(__file__).resolve().parent
OPTIONS = ("--max-iters", "--passes", "--out", "--grid", "--mant", "--refresh")


def grid(spec, base):
    """A Grid from 'k=v,k=v' over base."""
    return replace(base, **{k: float(v) for k, v in (kv.split("=") for kv in spec.split(","))})


def main(argv):
    is_opt = lambda a: a in OPTIONS or a.startswith("--grid-")
    opt = {a: argv[i + 1] for i, a in enumerate(argv) if is_opt(a)}
    rest = [a for i, a in enumerate(argv) if not is_opt(a) and (i == 0 or not is_opt(argv[i - 1]))]
    cfg = TwinConfig(int(opt.get("--max-iters", 50)), int(opt.get("--passes", 6)), "--float" not in rest,
                     "--pwl" in rest or "--pwl-hw" in rest, "--pwl-hw" in rest)
    cfg.hw_noise = False if "--numpy-noise" in rest else None
    rest = [a for a in rest if a not in ("--float", "--pwl", "--pwl-hw", "--numpy-noise")]
    if "--mant" in opt:
        PwlHwBlock.mant = int(opt["--mant"])
    if "--refresh" in opt:
        PwlHwBlock.refresh = int(opt["--refresh"])
    if "--grid" in opt:             # e.g. --grid h_junction=1.0,h_soft=0.5 (every block)
        PwlBlock.grid = grid(opt["--grid"], PwlBlock.grid)
    for a, spec in opt.items():     # e.g. --grid-scream h_junction=2.0 (one block)
        if a.startswith("--grid-"):
            cfg.grids[a[len("--grid-"):]] = grid(spec, PwlBlock.grid)
    out = HERE / opt.get("--out", "results/hw")

    def wrap(name, circuit):        # the lone filters of the small-signal check
        return cfg.block(circuit, [f"{name}.out"], cfg.max_iters, cfg.mode_passes)

    check.main(rest, board=partial(TwinBoard, twin=cfg), wrap=wrap, results=out, differential=True)


if __name__ == "__main__":
    main(sys.argv[1:])
