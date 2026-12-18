# WNR00001 sound board – twin

Step 3 of the analogue method: the stepped model (`model/sound`) in the
form the hardware will compute, then in the arithmetic it will use. The Verilog
(step 4) must equal the twin step by step.

The twin solves the stepped model's own circuits (`blocks.py`), with the same
netlist, integration rules, device models and amplifier mode rules. What changes is
how a step is computed.

## How a block steps

Each block is in DK form (`dk.py`). Everything linear is folded into constant matrices,
one set per mode (switch states and amplifier output modes). A step finds only the
voltages across the nonlinear devices (the ports) by Newton:

```
e = [inputs, h, 1]                     h: capacitor histories
p = P e
Newton on the m ports, from the last step's port voltages:
    i, di/dv at v
    dv = -(I + F di/dv)^-1 (v - p + F i)      an m x m solve
    limit dv per junction;  v += dv           until max |dv| < 1 µV
y = Y e - Y_I i_lin                    capacitor voltages and the observed outputs
amplifier modes from y; if one changed, solve again in the new mode
h = 2 g v_cap - h (trapezoidal)   or   g v_cap (backward Euler)
```

The hardware needs only matrix-vector products, device functions and an m × m solve
(m = 2 to 20).

| Block | Ports m | Mean Newton iterations | Most iterations (scenarios) |
|---|---|---|---|
| Footsteps (4 filters + bus) | 12, +2 per sinking output | 1 to 3 | 12 |
| Pon, rock | 3, +2 when sinking | 1 to 2 | 14 |
| Noise amplifier | 2 | 1 to 3 | 3 |
| Scream oscillator (2 solves per sample) | 6, +2 when sinking | 4 to 5 | 30 |
| Output network | 8 | 2 to 3 | 12 |

## What differs from the stepped model, and why

| Change | Why |
|---|---|
| **Newton iterates to the tolerance (1 µV), capped at 50**, rather than a fixed count. | With 3, 4 or 6 fixed iterations every block failed: the rare hard steps (a clamp release, an oscillator edge, TR4 coming out of saturation) need 10–30 iterations, and an unconverged step left a state that diverged within a few steps. The hardware can iterate to a tolerance: it runs ahead of the DAC into a short sample FIFO, so only the average cost has to fit the sample period. The cap was not reached in any scenario. |
| **Step limiting per junction**, in port coordinates. | circuit.py scales the whole Newton step by one factor, which keeps node voltages consistent; then one clamping diode held every other port to a few percent of its step. Ports are independent unknowns here, so each junction is limited alone, as SPICE limits each device. |
| **Falling junctions** go to the voltage that carries their linearised current. | Newton approaches an exponential from above by about one n·VT per iteration. |
| **Flat regions of the amplifier's soft limits**: a step into one may go 2 v_soft into it, not only 2 v_soft from where it started. | A gain node rising from 8 V to the supply took 30 iterations. |
| **Mode passes** start from the previous pass, and a newly sinking output's PNP starts at the voltage that carries the excess current. If the modes still want to change after the last pass, they stay as solved. | A follower-to-sink switch otherwise started the PNP reverse-biased and did not converge. |
| **The state after a solve is the last iteration's companion circuit** (currents i + di/dv · dv). | KCL holds in every node, and no exponential is evaluated at an unconverged port voltage. Converged, it is the solution, exactly as in circuit.py. |

None of these changes the solution of a converged step, only how Newton reaches it.

## Checks

```
python -m model.sound.twin.compare pon rock      # step by step against the stepped model
python -m model.sound.twin.check                 # SPICE features, as model/sound/check.py
python -m model.sound.twin.check --report        # rebuild <out>/check.md
```

`compare` runs the stepped model and, before each of its blocks steps, steps the twin's
block from the same state and inputs. Free-running trajectories can't be compared
sample by sample, because the scream oscillator amplifies any difference during its
switching.

## Arithmetic (`hw.py`)

`dk.Block` computes in floating point; `hw.HwBlock` overrides its arithmetic with the
hardware's. Everything below is defined operation by operation, so the Verilog can
match it bit for bit.

| Part | Format | Why |
|---|---|---|
| Linear products: p = P e, y = Y e, the state update | Fixed point: 40-bit words, 32 fractional bits (LSB 0.23 nV, range ±128 V). Coefficients have 27 bits with a shift per row. Each row is summed exactly and rounded once, half up. | Every entry is a voltage. Capacitor states are kept as h/g (volts); current inputs are scaled by 100 kΩ and amplifier current read-backs by 100 Ω. An exact sum doesn't depend on the order of the additions. The 27-bit coefficients fit the FPGA's 27 × 27 multipliers. |
| Newton kernel and device equations | IEEE double, in a written-out order: matrix-vector products by columns, LU with partial pivoting, analytic Jacobians | Device currents run from 1e-14 A to 0.3 A and Jacobian entries from 1e-9 to 1e4, beyond any practical fixed-point format. |
| exp, log, log1p, tanh | 256-entry tables plus short polynomials, built from double operations; sqrt is IEEE | Within 5e-14 relative error of libm. libm itself can't be reproduced in Verilog. |
| Conversions | Fixed to double is exact; double to fixed is floor(x · 2^32 + 0.5) | |

**Fractional bits.** With 22 fractional bits (LSB 0.24 µV), all 48 transient features
passed, but the small-signal check failed: filter Q came out 10–30 % low, and pon's
"resonance" at 10.6 Hz. After an impulse, the pon filter's 33 nF state should move
about 2.5e-8 V per step, a tenth of that LSB, so it stuck. The same deadband would
distort every decaying tail at low level. At 32 bits all 15 small-signal features pass.
The twin runs its products as two exact 46-bit halves, so they stay exact in numpy's
int64.

**Measurement.** The twin's small-signal check subtracts a run without the impulse from
the run with it (`check.impulse_response(differential=True)`). The stepped model's
check is unchanged.

## Results (2026-11-24)

| | Floating point (`Block`) | Hardware arithmetic (`HwBlock`) |
|---|---|---|
| Step by step against the stepped model, all 8 transient scenarios | within 5.3e-10 V | within 1 µV on most values; at most 0.38 mV on a footstep filter's gain node when its clamp releases, 6.9 µV on TR4's collector (shot), 3.9 µV on pon's output |
| Newton converged on every step (cap 50) | yes | yes |
| SPICE features | 56 of 56 (`results/float/check.md`) | 56 of 56 (`results/hw/check.md`) |

The largest step differences come from the gain nodes, which sit inside the
amplifiers' open-loop gain of about 3000, so a sub-µV difference at the input shows up
amplified there. Closest feature margins, the same as the stepped model's: scream
pin 5 peak RMS +0.78 dB (±1.04), scream spectral centroid +0.7 % (±1.0 %), shot RMS at
90 ms +0.82 dB (±1.15), rock Q +1.0 % (±2.0 %).

## Hardware cost (2026-11-26)

```
python -m model.sound.twin.cost          # record the 8 transient scenarios, write results/cost/cost.md
```

`cost.py` records every solve of every scenario (block, mode, Newton iterations,
transcendental calls) and traces one Newton iteration per mode through hw.py's own
order of operations, counting each double operation and the time its result is ready.
Latencies are those of pipelined IEEE double cores on a Cyclone V at 100–150 MHz
(add 8, multiply 6, divide 30 cycles). Full table: `results/cost/cost.md`.

| Per 192 kHz sample, mean over all scenarios | |
|---|---|
| Newton iterations (all blocks) | 16.8 (max 56) |
| Double adds / multiplies / divides | 8 000 / 7 700 / 1 000 |
| Fixed-point MACs | 2 800 (1 200 nonzero) |
| **Critical path** | **12 400 cycles** (max 59 500) |
| Cycles available at 100 MHz | 521 |

Critical path by block, mean: scream 9 600 (two solves per sample, 4–5 iterations of
about 1 000 cycles each), footsteps 3 100, output network 2 800, the others under 900.
The output network adds to the slowest of the rest, because the footsteps need its mix_b.

**The twin as written can't run in the MiSTer's FPGA.** Each Newton iteration depends
on the one before and each sample on the one before, so this is a lower bound however
many units there are. It needs about 2.4 GHz on average, 24 times a realistic engine
clock. The sample FIFO only smooths the iteration counts; it doesn't shorten the mean.
Throughput is a second, smaller problem: one unit of each kind would need 8 000 cycles
per sample.

What a better implementation of the same arithmetic could recover: tree sums, and
reciprocal-and-multiply in place of the solver's divisions, would shorten an iteration
by perhaps 1.5–2 times. A narrower floating-point format with 1–2 cycle units might
give 3–4 times more. Together that still falls short by a factor of 3 or more. So the
gap has to be closed by the algorithm: fewer dependent operations per sample, not a
faster engine.

## Switched-linear twin (2026-11-26)

Newton has to go: each iteration waits for the last. `pwl.py` replaces every nonlinear
device with a continuous piecewise-linear (PWL) function of its port voltages. While no
device changes segment, the block is linear:

```
i = G_s v + c_s                (I + F G_s) v = p - F c_s
```

A step follows the solution from the last step's port voltages to the new one
(Katzenelson's method). Each linear solve walks a straight line until the first
segment boundary, moves that device to its next segment, and solves again. The solve
whose line stays inside every segment ends the step, with the exact solution of the
PWL circuit. Every part is one-dimensional, so a crossing changes `I + F G_s` by a
rank-one term, which the hardware can apply to the stored inverse (Sherman–Morrison)
instead of factorising.

```
python -m model.sound.twin.check --pwl --out results/pwl            # SPICE features
python -m model.sound.twin.check --pwl --grid-out h_junction=2.0 --out results/x   # one block's grid
python -m model.sound.twin.cost_pwl                                 # hardware cost, results/cost/cost_pwl.md
```

**56 of 56 features** (`results/pwl/check.md`, floating point). The closest margins
are close to the Newton twin's: scream centroid +0.8 % (Newton +0.7 %, ±1.0 %), cactus
centroid −0.7 % (−0.7 %), shot RMS at 90 ms +0.78 dB (+0.82, ±1.15), rock Q +1.0 %
(+1.0 %, ±2.0 %).

| Choice | Why (measured) |
|---|---|
| **The device tables interpolate the stepped model's own device equations**, with breakpoints every 0.5 n·VT on forward junctions (1e-11 A to 0.1 A), every v_soft/4 in the LM3900's soft limits. Reverse bias is one segment (−15 to 0 V), and so is weak forward bias below 1e-11 A (its secant is off by less than that current). | The model's devices, so only the interpolation is new. Reverse bias was seven segments at first; one gives the same 56 features, and a sweep from off to on no longer crosses them. |
| **The segment holding each device's rest point is its exact tangent** (the grid is centred on it). | Interpolation alone gives a secant slope, so gm at rest could be off by up to e^(h/2) − 1: 52 of 56 passed, with rock Q +14.5 %, pon Q +3.0 %, mixer low corner +3.6 %, cactus centroid −1.2 %. |
| **Transistors as sums of one-dimensional parts**, by the cut decomposition about the rest point, f(x, y0) + f(x0, y) − f(x0, y0), plus the LM3900 load as a function of its gain node. Exact at the rest point, and for every term that depends on one junction; the Early effect's product of the two is linearised there. | A triangulated 2-D table also passed 56 of 56, but a solution moving along one coordinate crosses a cell edge and a diagonal per cell. The scream needed 25 solves per sample; the 1-D parts, 16 on the same grid. |
| **Katzenelson's path**, not a jump to the segments that hold the solution. | Jumping cycled in the scream oscillator: 4 478 of about 58 000 solves didn't converge in the pon scenario. The path always ends; at most 109 solves per sample in all scenarios. |
| **Junction segments of 1 n·VT in the scream oscillator and the output network**; 0.5 elsewhere. | Crossings scale with 1/h. At 2 n·VT the scream's frequency came out 33 % low, and the output network missed pon's −6 dB time by 5.1 % (±5 %). The filters cross a segment on a few percent of their steps, so their finer grid costs nothing. |
| **The scream oscillator's grid per element** (`board.PWL_PART_GRIDS`): fine spacing only above 10 nA; the LM3900 soft limits one segment per v_soft; the amplifier's transistors 2 n·VT; the protection diodes on IC5 switch B 2 n·VT above 0.1 mA; the current mirror's diodes 1 n·VT. | The oscillator sweeps every junction from off to on twice a period, so its crossings were spread over all nine parts; the protection diodes alone, clamping the coupling capacitor at up to 40 mA on each edge, crossed 22 %. Each change was checked alone and together against the scream features. Against the uniform 1 n·VT grid the features moved by less than their margins: frequency +1.0 % (was +0.5 %, ±3.9 %), peak RMS +0.08 dB (+0.63, ±1.04), centroid +0.8 % (+0.9 %, ±1.0 %). Each element's coarser grid left these exactly as they were, and so did i_low anywhere from 1e-11 to 1e-8 A. Not taken: i_low from 1e-7 to 1e-4 A moved the centroid by up to 1.8 % (it failed at 1e-7, 1e-6 and 1e-5 A, though not at 1e-4), soft limits at 2 v_soft failed the centroid (+1.2 %), and at 3 n·VT on the transistors or 2 n·VT on the mirror's diodes the walk cycled (500 solves without an end). |

### Cost (`results/cost/cost_pwl.md`)

Linear solves per sample, mean: 1.0 in the filters and the shot amplifier, 1.0–2.2 in
the output network (most during the shot and the scream: TR4 in and out of
saturation), **5.6–5.8 in the scream oscillator** (two steps per sample, each sweeping
every junction twice a period; 10.5–10.9 with the uniform 1 n·VT grid). Most per
sample: 48 in the scream (was 109), 63 in the footsteps.

The scream oscillator's only input is the noise, so it depends on no other block and
can run ahead into its own FIFO. The cost therefore splits into two chains:

| Mean cycles per 192 kHz sample | IEEE double cores | Short-latency float (assumed: add/mul 3, divide 12) |
|---|---|---|
| Everything but the scream (filters, shot amplifier in parallel, then the output network) | 466 | 278 |
| The scream oscillator alone | 1 072 (2 094 with the uniform grid) | 524 (1 009) |
| Newton twin, for comparison (cost.py) | 12 424 | – |
| Available at 100 / 150 / 200 MHz | 521 / 781 / 1 042 | 521 / 781 / 1 042 |

With short-latency arithmetic, everything fits at 150 MHz: the rest of the board with a
FIFO that peaks at 80 samples (0.4 ms, during the shot), the scream oscillator with 6.
At 100 MHz the rest fits (FIFO 6 737 samples, 35 ms) but the scream oscillator is 0.6 %
short (524 of 521 cycles). With IEEE double cores nothing fits at 100 MHz, and the
scream only at about 200 MHz. The throughput is about 5 200 multiply-accumulates per
sample: 7 lanes at 150 MHz.

## The switched-linear twin's arithmetic (`pwl_hw.py`, 2026-11-29)

`pwl.PwlBlock` solves each linear pass directly in double precision. `pwl_hw.PwlHwBlock`
is what the hardware will run, operation by operation: it keeps the inverse
M = (I + F G)⁻¹ of the present segments and changes it by one rank-one correction per
crossing (Sherman–Morrison). It never factorises a matrix.

```
start   v0 = the ports of the last step (fixed point); the segments and M of the last solve
        i  = the PWL currents at v0: per part f_k + slope_k (w0 − x_k)
        r  = (p − v0) − F i                     the residual at v0
pass    d = M r                                 how v moves along the path (t from 0 to 1)
        each part's exit: ((x_boundary − w0) − t·D) / (t·d); the nearest, or t = 1
        step = that much of d;  i += slope (t·step) for every part;  D += step
        at a boundary: that part moves to its next segment, M −= (M u)(tᵀM) / (1 + tᵀMu)
end     y = Y e − Y_I i
```

| Choice | Why (measured) |
|---|---|
| **Fixed point for every vector that persists or comes from outside** (e, p, y, the capacitor states, the start ports): 48-bit words with **40 fractional bits** (LSB 0.9 pV, range ±128 V). P and Y as in `hw.py` (27-bit coefficients with a shift per row, exact sums rounded once). | `hw.py`'s 32 bits were not enough. In the AC check's impulse response (a 0.1 µA pulse), pon's Q came out 1.4 % low with 32 bits, 1.0 % with 36 and 0.2 % with 40 (tolerance 2 %), and moved by as much with any change in the rounding. With a pulse 100 times larger every format gave the same Q within 0.01 %, so this is the resolution of the state, not the dynamics: pon decays by only 1.3e-4 of its amplitude per step. The Newton twin's Q there (31.33 against the float twin's 31.30) was luck of the rounding. A 27-bit coefficient times a 40- or a 48-bit vector takes two multipliers either way. |
| **Floating point with a 40-bit significand** for the currents, M, the residual and the walk; each operation is the exact result rounded once to nearest, ties to even. | Each rank-one update loses about cond(I + F G) of M's accuracy, and in the scream oscillator that reaches 10⁶. Against an exact inverse, over the scream scenario, the scream's M was off by up to 2.6e-4 with 34 bits, 1.3e-4 with 36 and 6.6e-6 with 40. At 34 bits the error flipped the sign of 1 + tᵀMu twice (see "turns" below), and with 32 bits or fewer the walk ran away (outputs beyond ±128 V, or no end) within 4 ms. Rebuilding M every 4 or 16 solves instead of 64 left the error where it was: it is lost within an update, not gathered over many. The filters alone would do with 24 bits (IEEE single); one format serves every block. |
| **Device currents relative to each part's rest current**; the rest currents are folded into the constant column of P and Y. | An LM3900's collector current (0.15 mA) and its load cancel at the gain node, whose transresistance is 18 MΩ: one rounding of 0.15 mA there would be millivolts. Relative to rest, the rounding scales with the signal. |
| **The state is read from the currents the walk carried** (the start currents plus slope times displacement), not from currents evaluated again at the end point. | Evaluating them at the end point rounded to fixed point put that rounding (0.1 nV at an LM3900's input) through the open-loop gain into y, about 20 µV per step: the filters rang with 4 to 100 times their Q. The start currents' rounding is in the residual, so the walk compensates it, as the Newton twin's companion currents did. |
| **The residual is computed from the devices at every step's start.** | So an error in M or in a walk doesn't carry over: each step refines from the true residual (mixed-precision iterative refinement). Recomputing it after every crossing as well changed nothing at 24–32 bits. |
| **M rebuilt every 64 solves and on every mode change**, from the mode's reference inverse (all parts on their rest segment, a constant) by one update per part off its rest segment. | See the drift figures under Results. |
| **The path turns where det(I + F G) changes sign**, which the update's 1 + tᵀMu shows: t then runs backwards until the next turn. | Katzenelson's walk only runs forwards, which is right while the determinant keeps its sign. On the float twin's trajectories it always did (0 turns in double precision), but from the slightly different states of the quantised twin the float walk crossed back and forth at one boundary, and once around four parts, without end. |
| **Dot products in four interleaved accumulators**, then pairwise sums. | The order a pipelined adder (up to 4 cycles) can sum in, one product per cycle. The order is part of the definition, since float sums depend on it. |

```
python -m model.sound.twin.check --pwl-hw --out results/pwl_hw     # SPICE features
python -m model.sound.twin.compare shot scream --pwl-hw            # against the float PWL twin, step by step
```

### Results (2026-11-29)

**56 of 56 features** (`results/pwl_hw/check.md`). Every feature is within a hair of
the float PWL twin's; the largest move is the shot envelope's decay, −0.4 % against
−0.2 % (±5 %). The closest margins are the float twin's: scream centroid +0.8 %
(±1.0 %), cactus centroid −0.7 % (±1.0 %), shot RMS at 90 ms +0.78 dB (±1.15), pon
peak RMS −0.31 dB (±0.50).

Step by step against the float PWL twin, from the quantised twin's own states (shot,
scream and left footsteps scenarios):

| Block | Largest difference in one step |
|---|---|
| Filters | 0.64 µV at an output; 0.34 mV at a footstep filter's gain node when its clamp releases (inside the open-loop gain, as in the Newton twin) |
| Shot amplifier | 67 nV |
| Output network | 5.7 µV, at TR4's collector during the shot |
| Scream oscillator | 1.75 mV, at the clamp node during an edge |

No path turned, and the float walk ended from every quantised state in these three
scenarios. M's drift after 64 solves in one mode, against a rebuild at the same
segments: none in the filters and the scream oscillator (they cross no boundary between
rebuilds), 5.5e-8 (largest entry) in the output network during the shot. The
smallest |1 + tᵀMu| was 0.049 (scream), 0.033 (footsteps), 0.22 (output network).

## The rest of the board in the hardware's arithmetic (2026-11-29)

With `--pwl-hw` the board runs nothing in floating point outside the solve's own format:

| Part | In the hardware's arithmetic | Why (measured) |
|---|---|---|
| **Noise source** (`noise_hw.py`) | A 64-bit xorshift generator; each value the sum of twelve 16-bit uniforms minus their mean (Irwin–Hall: standard deviation 65 536, tails stopping at 6 σ); interpolated exactly in 24ths, since the model's step is 25/24 of the reference's 5 µs; scaled to fixed point by one 27-bit coefficient; the 789 Hz high-pass with 27-bit coefficients, rounded once per sample. | Against numpy's source over 3 s: RMS 29.14 mV against 29.08, kurtosis 3.08 against 3.18, densities in five bands from 0.2 to 90 kHz within 2 % (`python -m model.sound.twin.noise_hw`). Features over noise seeds: below. |
| **Logic** (`model/sound/logic.py`, unchanged) | Already integer: pin edges per sample, the 74107 toggles, the 74121 pulses as counters of round(t_w / dt) samples (IC6 15 012, IC7 21 892). | Nothing to quantise. Its two shortcuts (the input filters' 2 µs delay, the pulse width rounded to a sample) were justified in the stepped model. |
| **Wiring between blocks** (unchanged) | A block's observed values are fixed-point numbers; read as doubles (exact, below 2⁴⁷ LSB) and written into the next block's inputs, they arrive unchanged. The constants (supplies, TTL levels, mirror currents) are rounded to fixed point once. | Exact by construction; the constants generator's lock-step check confirms it bit for bit. |
| **Amplifier mode test** (`PwlHwBlock._new_modes`) | The follower turns off when its output current exceeds the pull-down's, now taken from the pull-down's PWL table (the one its sinking output uses), evaluated in the 40-bit format and rounded to fixed point; it turns on again when the gain node is more than the drop (a fixed-point constant) above the output. | `dk.Block` used the pull-down's tanh in double. |
| **Exponent range** | 8 bits: results below 2⁻¹²⁶ become 0, 2¹²⁸ or more is an error. | Over the shot and the left footsteps, results other than those tails stayed below 2⁴⁹. Table values below 2⁻¹²⁶ (reverse-biased junctions' currents, down to 1e-135 A) are 0. |

**56 of 56 features** with all of it (`results/pwl_hw/check.md`, noise seed 1). The
seven scenarios without noise gave exactly the same features as before, to the last
digit: the mode test from the table switched where tanh did, and nothing reached the
flush. With the integer noise source, the scream moved to frequency +1.3 % (±3.9 %),
centroid +0.9 % (±1.0 %), peak RMS +0.08 dB (±1.04), and the shot's pin 5 RMS at 90 ms
to +0.28 dB (±1.15).

### Noise realisations

The noise-driven features depend on the noise realisation by more than two of their
tolerances, with either noise source. Differences from SPICE seed 1, quantised twin:

| Feature (tolerance) | numpy noise, seeds 1–4 | integer noise, seeds 1–4 |
|---|---|---|
| Scream pin 5 spectral centroid (±1.0 %) | +0.8, +1.0, +1.0 **fail**, +1.2 **fail** | +0.9, +1.1 **fail**, +0.9, +0.7 |
| Scream pin 5 peak RMS (±1.04 dB) | +0.08, +1.08 **fail**, −0.01, −0.24 | +0.08, −0.03, +0.06, +1.04 **fail** |
| Scream oscillator frequency (±3.9 %) | +1.0, +1.1, +0.5, +1.0 | +1.3, +1.2, +0.9, +1.3 |
| Shot, all ten features | all pass | all pass (centroid −5.9 to +0.8 %, ±23 %) |

SPICE's own seeds 1–3 spread by +0.3 % (centroid) and ±0.2 dB (peak RMS), and the
tolerances were built from that spread; the model's spread is wider, and its centroid
sits about 1 % above SPICE seed 1 on average. Seed 1, which the check has always used,
passes with both sources. How to compare noise-driven features is an open question
(recommended: means over several seeds on both sides); until then the check stays on
seed 1.

## Engine clock (2026-11-29)

```
python -m model.sound.twin.cost_pwl              # record the 8 transient scenarios, write results/cost/cost_pwl.md
```

`cost_pwl.py` now follows `pwl_hw.py`'s solve: the residual at the start (the PWL
currents, then F i), each pass's step and the currents it carries, the rank-one
updates, the rebuilds of M, and dot products in four interleaved accumulators. One
lane per port, each with a floating-point multiplier and adder of the 40-bit format and
a fixed-point multiply-accumulate unit. No such units exist yet, so three sets of
latencies span what a Cyclone V should give at 150 MHz:

| Mean cycles per 192 kHz sample | Short pipelines (add/mul 3, divide 12) | Medium (4, 15) | Long (5, 18) |
|---|---|---|---|
| Everything but the scream (filters, shot amplifier, then the output network) | 282 | 341 | 404 |
| The scream oscillator alone | 593 | 729 | 869 |
| Share of the period at 150 MHz (781 cycles): rest / scream | 36 % / 76 % | 44 % / 93 % | 52 % / 111 % |
| FIFO depth at 150 MHz: rest / scream (samples) | 126 / 6 | 2 962 / 21 | 6 077 / – |

**The engine clock is 150 MHz**, with floating-point units of 3 cycles (add, multiply)
and a 12-cycle divide as the target for the Verilog: both chains fit, the scream with
24 % to spare, and the FIFOs stay below 0.7 ms. Units of 4 and 15 cycles still fit, but
the scream would have 7 % to spare and the rest of the board would need 15 ms of FIFO,
which the sound would lag by. With 5 and 18 cycles the scream does not fit at 150 MHz;
it would need 200 MHz, or dot products with two multipliers per lane. 100 MHz is
short with every set (the scream needs 114 % of the period even with short
pipelines): the solve now also forms the residual and carries the currents, which the
earlier sketch did not count. The throughput is about 5 200 multiply-accumulates per
sample, 6.7 lanes' worth at 150 MHz.

## Constants for the Verilog (`constants.py`, 2026-11-29)

```
python -m model.sound.twin.constants                # writes gen/ (build output, not committed) and checks it
python -m model.sound.twin.constants --steps 6000   # a longer lock-step check
```

The generator builds the board with the SPICE reference's parameters and writes what
each block's engine needs, in the formats above:

| Per | Constants | Format |
|---|---|---|
| Mode (bit j: switch j closed; bit switches + k: amplifier k sinking) | P and Y (rest currents folded in); their row shifts | 27-bit coefficients |
| | F, Y_I, and the reference inverse M_ref (every part on its rest segment) | 48-bit floats: sign, 8-bit exponent (bias 127), 39 fraction bits |
| | which observed values are the ports (N_V), and each PWL part's rows, columns and signs | small integers |
| PWL part | breakpoints; per segment the current at its left end (relative to rest) and the slope; the rest segment | fixed point (48 bits, 40 fractional); floats |
| Amplifier | where its output, gain node and output current are in y; the drop; the pull-down table | indices; fixed point; floats |
| Block | inputs and their scales, capacitors (trapezoidal or not), observed values, the start state at power-on | names; fixed point |
| Board | the noise source (seed state, the 25/24 step, scale and high-pass coefficients); the one-shots' widths; TTL levels | integers; fixed point |

`gen/constants.json` holds everything, with the structure; `gen/<block>.<matrix>.hex`
the matrices and tables one word per line, mode after mode, for `$readmemh`. There
are 32 modes (footsteps 16, output network 8, the others 2 each), about 2.3 Mbit in
all, 1.8 Mbit of it the footsteps' (up to 20 ports): 41 % of the DE10-Nano's block RAM.

The self-check: the floating-point operations against exact rational arithmetic
(9 000 random additions, multiplications and divisions, including near cancellations
and far-apart magnitudes); every emitted value decoded back to the twin's own, bit for
bit; and `ConstStepper`, which steps a block from the decoded constants alone, in
lock-step with the twin's six blocks through the first 31 ms of every transient
scenario (each scenario's input arrives at 20 ms): before each step it takes the twin
block's state, and afterwards the observed values, the capacitor states, the output
modes, the segments and M must agree bit for bit.

All of it passes: in each scenario 42 000 block steps, 21 000 to 27 000 boundary
crossings and about 690 rebuilds of M, in seven or eight of the 32 modes, every one
bit for bit.

The first run found a difference in the mute scenario. The twin took the PWL tables'
rest points from the state the board powered on in, and the mute scenario powers on
with pin 6 high, which moves the output network's operating point; its tables were not
the generated ones. In hardware the tables are constants, so the twin now always takes
them from the power-on state with every input low (`TwinBoard`, both PWL twins). Mute's
feature moved by less than the report shows, and all 56 still pass in both twins.

## Not established

- How the noise-driven features should be compared (one realisation, or means over
  seeds: see "Noise realisations").
- The floating-point units' latencies at 150 MHz: the clock above assumes 3-cycle
  adders and multipliers and a 12-cycle divider for the 40-bit format. Real latencies
  come with the Verilog.

## Next

The Verilog: `rtl/sound/README.md`. The reference engine there reproduces this twin bit
for bit; the 150 MHz engine (pipelined floating-point units of 3 cycles for add and
multiply, 12 for divide; the lanes; block RAM) follows, checked against it.
