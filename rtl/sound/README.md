# WNR00001 sound board – Verilog

Approach step 4: the twin (`model/sound/twin`, switched-linear blocks in the
hardware's arithmetic, `pwl_hw.py`) in Verilog, bit for bit. Its constants come from
`python -m model.sound.twin.constants`, which writes them to `model/sound/twin/gen/`
(build output, not committed).

This is the **reference engine**: every value it computes is the twin's, but each
floating-point operation is a single-cycle function, and a block's lanes all work in the
same clock. It defines the results that the 150 MHz engine (pipelined units, the cost
model's lanes, memories in block RAM) must reproduce, and it is what that engine will be
checked against. It has not been synthesised.

## Files

| File | What |
|---|---|
| `fp48.vh` | The arithmetic: the 48-bit float (40-bit significand, 8-bit exponent) add, multiply, divide, and the conversions to and from fixed point, each the exact result rounded once to nearest even, flushed below 2⁻¹²⁶; the fixed-point products' rounding. |
| `pwl_engine.v` | One block, parameterised by the generator's dimensions: the step, the mode passes, the solve (P e and Y e, the start currents and residual, the walk, Sherman–Morrison, rebuilds of M every 64 solves), the amplifiers' mode test, the capacitor states. One lane per row; a matrix-vector product takes one column per clock into four interleaved accumulators, a rank-one update one column per clock, the parts one per clock. |
| `noise_hw.v` | The integer noise source (`noise_hw.py`). |
| `sound_logic.v` | The 74107 toggles and the 74121 one-shots (`model/sound/logic.py`). |
| `wnr00001_sound.v` | The board: the logic, the noise source and six engines, wired and sequenced as `model/sound/board.py`; the SPICE bench's probes. |

## Checks

```
python tests/sound/run_rtl.py fp                 # fp48.vh against pwl_hw.Fp
python tests/sound/run_rtl.py block ac_pon 3000  # one block against PwlHwBlock, step by step
python tests/sound/run_rtl.py board shot 0.03    # the board on the start of a scenario
python tests/sound/run_rtl.py check              # every scenario in full, then the 56 features
```

They need Icarus Verilog (`iverilog`, `vvp` on PATH or in `C:/iverilog/bin`). Build output
goes to `tests/build/sound/` (not committed).

`check` runs every transient SPICE scenario through the Verilog board and through the
Python twin and compares the 22 probes at every sample; for the AC check it pulses each
lone filter and the output network (with and without the pulse, as
`model/sound/check.small_signal` does) and compares the read-out at every step. Then it
derives the 56 SPICE features from the Verilog's output alone and compares them with the
twin's (`model/sound/twin/results/pwl_hw`).

## Results (2026-11-29)

| Check | Result |
|---|---|
| `fp48.vh` against `pwl_hw.Fp`: random operands, near cancellations, far-apart magnitudes, values near the flush | 111 194 operations, all identical |
| The board, all eight transient scenarios in full (shot, footsteps left and right, scream, pon, rock, cactus, mute): 22 probes at every sample | 405 120 samples, 8 912 640 values, all identical |
| The AC check: each of the six lone filters for 1 s, the output network for 0.5 s, with and without the pulse | 2 496 000 values, all identical |
| The 56 SPICE features, derived from the Verilog's output alone | 56 of 56 within tolerance, and every feature equal to the twin's (`model/sound/twin/results/pwl_hw`) |

The tables are in `results/`: `bitexact.md` (each run), `check.md` (the features against
SPICE), and the features as JSON. The full `check` takes about 7 hours in Icarus (about
70–260 ms per board sample, depending on the load; 15 runs at a time).

## Choices

| Choice | Why |
|---|---|
| The adder with guard, round and sticky bits; the quotient from two native 64-bit divisions with the remainder as a sticky bit; normalising by a binary search for the leading one. | Each gives the exactly rounded result. The first version computed exact sums in 128-bit integers and scanned for the leading bit: 3 ms per operation in Icarus, and Icarus's division above 64 bits lost bits. These take about 30 µs. |
| A zero term of a matrix-vector product is skipped, as `Fp.matvec` does. | Adding a zero changes no sum (zero is always +0), so skipping is only faster. |
| Each block's state at power-on comes from `<block>.start.hex` in the working directory. | The twin starts every scenario from its DC state with that scenario's pins. All but one start alike; the mute scenario powers on with pin 6 high, which moves the output network's operating point. The core will start from the all-low state the generator writes. |
| The noise source's seed is the generator's (`--seed`, default 1). | How the noise-driven features should be compared is open; the hardware only needs a seed, and seed 1 is the realisation the check compares. |
