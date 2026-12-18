"""Compare the twin's blocks with the stepped model's, one step at a time.

    python -m model.sound.twin.compare pon rock          # every step, hardware arithmetic
    python -m model.sound.twin.compare scream --every 4  # every 4th step
    python -m model.sound.twin.compare rock --float      # floating point
    python -m model.sound.twin.compare shot --pwl-hw     # quantised PWL against float PWL

The stepped model runs the scenario. Before each of its blocks takes a step, the
twin's version of that block loads the same state and inputs and takes the step too,
and the observed values of both are compared.

With --pwl-hw the board runs the switched-linear twin in the hardware's arithmetic
(pwl_hw.py), with its own state (segments, the drifting inverse M) carried from step
to step, and before each of its blocks steps, a floating-point PwlBlock loads the
same state and inputs and takes the step too.

This tests one step at a time on the model's own trajectory. Running the twin free
instead would compare trajectories, and the scream oscillator amplifies any difference
during its switching (it is a relaxation oscillator), so its waveform drifts from the
model's by whole steps however exact each step is. Trajectories are compared by their
features (check.py).
"""
import sys
import time

import numpy as np

from ..board import Board, pin_levels
from ..check import params_from_spice, reference
from .board import BLOCKS, OUTPUTS, TwinBoard, TwinConfig
from .dk import Block
from .hw import HwBlock
from .pwl_hw import SCALE
from .pwl import PwlBlock


def _blocks(board):
    return {"footsteps": board.footsteps, **board.ringers, "noise_amp": board.noise_amp,
            "scream": board.scream, "out": board.out}


def compare(name, every=1, tstop=None, block=HwBlock):
    """Largest difference of an observed value per block over the scenario, and the
    twin's iteration statistics."""
    inputs, t_end, _, _ = reference.SCENARIOS[name][0]()
    p = reference.params()
    if name not in reference.NOISY:
        p["noise_na"] = 0
    mp = params_from_spice(p)
    t = np.arange(0, tstop or t_end, 1 / mp.fs)
    pins = pin_levels(inputs, t)
    board = Board(mp, {pin: pins[pin][0] for pin in pins})
    worst = {b: (0.0, None, None) for b in BLOCKS}
    twins = {}
    clock = {"n": 0}

    def shadow(block_name, circuit):
        twin = twins[block_name] = block(circuit, OUTPUTS[block_name])
        real_step = circuit.step
        where = {j: next((k for k, v in circuit.nodes.items() if v == x), f"row {x}")
                 for j, x in enumerate(twin.observed)}

        def step():
            if clock["n"] % every:
                return real_step()
            twin.load(circuit)
            twin.step()
            y = np.array([twin._physical(twin.y, j) for j in range(len(twin.observed))])
            x = real_step()
            d = np.abs(x[twin.observed] - y)
            j = int(np.argmax(d))
            if d[j] > worst[block_name][0]:
                worst[block_name] = (float(d[j]), where[j], t[clock["n"]])
            return x
        circuit.step = step

    for b, blk in _blocks(board).items():
        shadow(b, blk)
    t0 = time.time()
    for n in range(len(t)):
        clock["n"] = n
        board.step({pin: pins[pin][n] for pin in pins})
    return worst, {b: tw.stats for b, tw in twins.items()}, time.time() - t0


def compare_pwl(name, every=1, tstop=None):
    """Largest difference per block between the quantised PWL twin and the float PWL
    twin, one step at a time on the quantised twin's own trajectory (module docstring)."""
    inputs, t_end, _, _ = reference.SCENARIOS[name][0]()
    p = reference.params()
    if name not in reference.NOISY:
        p["noise_na"] = 0
    mp = params_from_spice(p)
    t = np.arange(0, tstop or t_end, 1 / mp.fs)
    pins = pin_levels(inputs, t)
    cfg = TwinConfig(pwl_hw=True)
    board = TwinBoard(mp, {pin: pins[pin][0] for pin in pins}, twin=cfg)
    worst = {b: (0.0, None, None) for b in BLOCKS}
    ref_failed = {b: 0 for b in BLOCKS}
    clock = {"n": 0}

    def shadow(block_name, blk):
        ref = PwlBlock(blk.c, OUTPUTS[block_name], cfg.max_iters, cfg.mode_passes)
        if block_name in cfg.grids:
            ref.grid = cfg.grids[block_name]
        ref.part_grids = cfg.part_grids.get(block_name, {})
        real_step = blk.step
        where = {j: next((k for k, v in blk.c.nodes.items() if v == x), f"row {x}")
                 for j, x in enumerate(blk.observed)}

        def step():
            if clock["n"] % every:
                return real_step()
            ref.value, ref.on, ref.amp_modes = dict(blk.value), dict(blk.on), dict(blk.amp_modes)
            ref.s, ref.y = blk.s * SCALE, blk.y * SCALE
            try:
                ref.step()
            except RuntimeError:        # the float walk cycled from this state (README)
                ref_failed[block_name] += 1
                return real_step()
            x = real_step()
            d = np.abs((blk.y - to_int(ref.y)) * SCALE) / blk.y_scale
            j = int(np.argmax(d))
            if d[j] > worst[block_name][0]:
                worst[block_name] = (float(d[j]), where[j], t[clock["n"]])
            return x
        blk.step = step

    to_int = lambda y: np.floor(np.asarray(y) / SCALE + 0.5).astype(np.int64)
    for b, blk in board.blocks().items():
        shadow(b, blk)
    t0 = time.time()
    for n in range(len(t)):
        clock["n"] = n
        board.step({pin: pins[pin][n] for pin in pins})
    stats = {b: dict(blk.stats, ref_failed=ref_failed[b]) for b, blk in board.blocks().items()}
    return worst, stats, time.time() - t0


def main(argv):
    every = int(argv[argv.index("--every") + 1]) if "--every" in argv else 1
    names = [a for i, a in enumerate(argv) if not a.startswith("--") and (i == 0 or argv[i - 1] != "--every")]
    if "--pwl-hw" in argv:
        for name in names:
            worst, stats, secs = compare_pwl(name, every)
            print(f"== {name} ({secs:.0f} s), quantised PWL against float PWL")
            for b in BLOCKS:
                d, node, at = worst[b]
                s = stats[b]
                where = f"at {node}, {at * 1e3:.3f} ms" if node else ""
                print(f"  {b:10s} max diff {d:.2e} {where}")
                print(f"  {'':10s} linear solves {dict(sorted(s['passes_pwl'].items()))}, refreshes "
                      f"{s['refreshes']}, drift of M {s['drift']:.1e}, smallest |1 + t.Mu| {s['min_denominator']:.2e}, turns {s['turns']}, "
                      f"steps where the float walk didn't end {s['ref_failed']}")
        return
    for name in names:
        worst, stats, secs = compare(name, every, block=Block if "--float" in argv else HwBlock)
        print(f"== {name} ({secs:.0f} s)")
        for b in BLOCKS:
            d, node, at = worst[b]
            s = stats[b]
            where = f"at {node}, {at * 1e3:.3f} ms" if node else ""
            print(f"  {b:10s} max diff {d:.2e} {where}")
            print(f"  {'':10s} iterations {dict(sorted(s['iters'].items()))}, passes "
                  f"{dict(sorted(s['passes'].items()))}, unconverged {s['unconverged']}")


if __name__ == "__main__":
    main(sys.argv[1:])
