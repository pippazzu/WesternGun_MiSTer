# WNR00001 sound board – fixed-point twin and its hardware

The per-block model (`model/sound/perblock`) in the arithmetic the FPGA uses, with Monaco
GP's conventions (fixed-point formats, `mul(a, b, s) = (a b + 2^(s-1)) >> s`,
coefficients m / 2^s with |m| < 2^26), and the Verilog that runs it
(`rtl/sound/fx_*.v`) bit for bit.

The board runs on nine small cores, all the same machine (`isa.py`) with their own
program: one per ringing filter (`F_fsl_a`, `F_fsl_b`, `F_fsr_a`, `F_fsr_b`, `F_pon`,
`F_rock`), the shot `S`, the scream `G` and the mixer `M`. The programs are written
block by block from the floating-point model (`ringer.py`, `shot.py`, `scream.py`,
`mixer.py`, with `linear_rows.py` and `newton.py`), so they read like it. The logic is
the model's own (already integer); the noise is `noise.py`.

As in the floating-point board, M takes the filters' outputs of the same step and every
other value passes one step late. So in a step the six filters, S and G start together,
and M starts with them and waits (`wait`) for the filters' outputs.

## Running

```
python -m model.sound.fixed.check                 # the 56 features (about 15 min serial)
python -m model.sound.fixed.check pon rock        # some scenarios
python -m model.sound.fixed.check --report        # rebuild results/check.md
python -m model.sound.fixed.check --compare pon   # waveforms against the float model
python -m model.sound.fixed.gen OUTDIR            # the Verilog's memories and fx_gen.vh
python tests/sound/fx/run.py board shot 0.03      # the Verilog against the twin, bit for bit
python tests/sound/fx/run.py ac                   # the same for the filters' and mixer's probes
python tests/sound/fx/budget.py                    # the MiSTer FIFO through the busiest sounds
```

`run.py` needs Icarus Verilog (`iverilog`, `vvp`); it runs about 4 samples a second.

## Results

`results/check.md`: the twin against SPICE's 56 features, 55 within tolerance (the
footsteps' pin 5 level as in the per-block model, `../perblock/README.md`). The waveforms differ from
the floating-point model's by about 1e-6 V at the mixer's base and 2e-5 V at the shot's
coupling node (the ports' Newton tolerance, `newton.TOL_V` = 2^-12 V, and the rows'
rounding).

The mixer's small-signal features are measured with a 1 uA pulse (ten times the
floating-point check's) and as half the difference of a positive and a negative pulse;
`check.small_signal` says why.

## The cores (`isa.py`, `sched.py`, `rtl/sound/fx_core.v`)

Registers of 52 bits; a 36 x 27-bit multiplier (two DSP blocks) shared by `mul`, the
tables' interpolation and the special functions (2^x, log2, 1/x); a `mac` unit with L
lanes, each its own 27 x 36 multiplier (one DSP block a lane, L = 1 in the filters, S
and G, 4 in M). Instructions issue in order, one a cycle at most, with no interlocks:
`sched.py` reorders each basic block and gives each instruction its delay from the one
before, keeping every dependency with the hardware's fixed latencies. `isa.Core.run`
runs the program in its written order; the Verilog runs the scheduled one, and both
give the same bits.

Alone on the DE10-nano (`tests/sound/fx/synth.sh`, Quartus 17.0): about 20,700 ALMs, 381
M10K blocks, 48 DSP blocks, about 124 MHz in the slow corner (119.27 MHz needed). In the
whole MiSTer core it meets 119.27 MHz with 0.155 ns to spare (slow 100 C model).

`gen.py` writes each core's code, coefficients, tables, special-function tables and
register file at power-on (`<core>.*.hex`), and `fx_gen.vh` (fields, sizes, table
descriptors, ports, signals, the noise's and logic's constants). All of it is build
output, not committed: the RBF build runs `gen.py` first.

## Cycles

A step must take 621 clocks of clk_snd (119.27 MHz) at 192 kHz on average. A step takes
the longest of the filters + the rest of M after its `wait`, S and G. The latencies
(`sched.LAT`: the ALU 2, `mul` 6, tables 8, special functions 9, the multiplier's input at
3, 5 and 4; `shl` 3; a mac's tail one cycle longer in M, whose four lanes shift in two
steps) are the shortest the core meets timing with in the whole MiSTer core; the
schedule overlaps the basic blocks (an instruction may issue before the one ahead of
the block has written), and within a block keeps the shorter of two list schedules.

M does before its `wait` everything that does not need the filters' outputs: the rows'
other columns, and its first Newton iteration up to the residual (the ports'
evaluation at the last step's voltages, the Newton matrix's cofactors and 1 / det,
`newton.py`). After the wait come the filters' columns, the residual and the update
(92 clocks), each further iteration (121), and the outputs (53). M's part before the
wait (159 clocks) is shorter than the footstep filters' usual step.

| Sound (the whole scenario) | Mean | Most |
|---|---|---|
| quiet, footsteps, pon, rock, cactus, mute | 492-494 | 645-1184 |
| scream | 520 | 942 |
| shot | 517 | 1305 |

G (the scream) takes about 486 clocks every step, even at rest: that is the mean's
floor. The shot drives TR3 in and out of saturation with its noise, so M's Newton solve
takes about three evaluations a sample during it and some steps take more than 621
clocks. With both gunmen walking M also waits for the footstep filters (about 190
clocks a step), and a shot's samples then take about 620 clocks on average. The MiSTer
wrapper (`rtl/mister/westerngun_sound.v`) runs the board up to 4096 samples ahead of
the output, which absorbs a shot every 100 ms or slower, sustained while both walk
(`tests/sound/fx/budget.py`). A shot every 80 ms (the one-shot's own limit), sustained,
is about 3 % too slow and empties it after about 0.6 s.

## Files

| File | |
|---|---|
| `isa.py` | the machine: instructions, arithmetic, interpreter |
| `asm.py` | the program builder: registers, constants, coefficient rows, tables |
| `sched.py` | the static schedule (issue order and delays) |
| `linear_rows.py` | a block's exactly discretised network as coefficient rows |
| `newton.py` | the ports' Newton solve |
| `ringer.py`, `shot.py`, `scream.py`, `mixer.py` | the blocks |
| `noise.py` | the noise source in integer arithmetic |
| `board.py` | the board: nine cores, logic, noise, the exchanges |
| `check.py` | the 56 features, and waveforms against the floating-point model |
| `gen.py` | the Verilog's memories and parameters |
| `rtl/sound/fx_core.v` | a core |
| `rtl/sound/fx_board.v` | the board: cores, logic (`fx_logic.v`), noise (`fx_noise.v`), the step sequence |
| `tests/sound/fx/` | the Verilog against the twin; `budget.py`, the MiSTer FIFO's clock budget |
