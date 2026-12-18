# WNR00001 sound board – per-block model

One model per block, in the style of the Monaco GP and Speed Race sound work, in place of
the general switched-linear solver.
Linear parts become exact digital filters; each nonlinear part is either a small closed
form or a table measured in SPICE. The bar is unchanged: the SPICE reference
(`tests/spice`) and its 56 features.

The trace, the part stand-ins (`tests/spice/models.lib`), the scenarios and the feature
analysis are the stepped model's (`model/sound`); `Params`, the logic and the noise
source are reused from it.

## Running

```
python -m model.sound.perblock.check                 # the 56 features, ~10 min serial
python -m model.sound.perblock.check pon rock        # some scenarios
python -m model.sound.perblock.check --report        # rebuild results/check.md
python -m model.sound.perblock.check_blocks          # blocks against their own SPICE benches
python -m model.sound.perblock.characterize_scream   # re-measure data/scream_edges.json
```

The last two need ngspice (KiCad 10's DLL, as for `tests/spice`).

## Blocks

Every block runs at 192 kHz (the scream oscillator in two sub-steps). Blocks exchange
values once a step, as listed. M takes the filters' outputs of the same step; every
other value passes one step late: the filters, S and G take M's previous step, and M
takes S's and G's previous step. So in the hardware S and G run beside the filters and
M. Making S's and G's values late moved five features by 0.09 dB at most.

| Block | File | Parts | Takes | Gives |
|---|---|---|---|---|
| L | `../logic.py` | input inverters, 74107s, 74121s | pins 6–13 | clamps, switches A, B, D |
| N | `../noise.py` | TR1/TR2 (shaped noise stand-in) | – | TR2's collector |
| F, P, R | `ringer.py` | the six ringing filters (IC3, IC4 amps 3–4) | clamp; in region 'l' the voltage the load holds the output at (from M) | the output, stiff |
| S | `shot.py` | IC4 amp 1, ENV, TR4 and its collector coupling | switch A, noise, MIX_B | TR4's coupling node, behind 47 k |
| G | `scream.py` | IC4 amp 2, its RC, the noise coupling, switch B and its diodes | switch B, noise, MIX_B | switch B's output, behind 220 k |
| M | `mixer.py` | all couplings into MIX_B (footstep 3.3 k + 0.1 µF, FS_BUS, 220 k; pon/rock 0.1 µF + 47 k), TR3, the output, pin 9, switch D | the filter outputs, S's and G's nodes, pin 9 | MIX_B, the filters' load currents, pin 5 |

This differs from the split first proposed in one way: the filters' output
couplings sit in M, not with the filters, so that everything meeting at the mixer base
is in one network. The filters hand M their stiff outputs. When a release drives a
footstep filter's output below what its pull-down can hold against the coupling, the
filter is in region 'l' and its output is held by the load: the filter then takes that
voltage from M's load current of the previous step (`lm3900.held_output`).

### How each block is built

- `linear.py`: a nodal network C v' + G v = B u (Norton sources only). C's range is the
  state (the capacitor charges); a step holds the inputs and is exact (matrix
  exponential). Modes (switches, amplifier regions) change G and B but never C, so the
  state carries over. Nonlinear junctions are ports: currents held over the step at
  their end-of-step values, solved by Newton (by bisection for one port).
- `lm3900.py`: the Norton amplifier in three regions, as in the stand-in: 'n' (Q1
  linearised at its operating point, the follower on), 'h' (gain node at the supply)
  and 'l' (Q1 saturated, the output held by its load). The saturated base current is a
  table computed from the stand-in's Gummel-Poon parameters.
- `ringer.py`: one filter, six modes (region × clamp). If the end of a step says the
  amplifier changed region, the step is taken again in the new region.
- `shot.py`: one network; TR4's two junctions are ports (forward and reverse transport
  currents).
- `mixer.py`: one network; ports for TR3's base-emitter junction (Gummel-Poon transport
  current with the Early and high-injection terms), its base-collector junction (a
  clamp edge saturates TR3) and switch D's lower diode.
- `scream.py`: the RC node, the noise coupling and the mirror are first-order and
  exact between switchings. The comparator integrates the current excess beyond its
  threshold and switches at a charge (`Q_FALL`, `Q_RISE`, from SPICE), which also
  averages the noise as the circuit does. After a switching the output follows its
  edge measured in SPICE (`characterize_scream.py`, `data/scream_edges.json`).

## Results

`results/check.md`: 54 of 56 features within tolerance (one noise seed, as the stepped
model's check). Outside:
- the footsteps' pin 5 level: left +0.501 dB against ±0.50 dB (right +0.478 dB). Each
  filter's ring is within 0.15 dB; the rest comes from the clamped filter, which on +5 V
  (IC3, trace U1) rests at the top of its swing in region 'h': 3.805 V against SPICE's
  3.789 V. That is the LM3900 stand-in; it is not tuned to pass;
- the shot's pin 5 level at 90 ms: +0.88 dB, unchanged, against ±0.83 dB. That is the
  spread of the reference's three noise seeds this time; it was ±1.15 dB before IC3
  moved, though IC3 is not on the shot's path. How noise-driven features are compared
  is open. `results/blocks.json`, from `check_blocks.py`:

| Bench | SPICE | Model |
|---|---|---|
| Filter fsl_a, error per phase (rms) | | 1.3–4.0 mV |
| Filter fsr_b | | 1.3–30 mV |
| Filter pon | | 1.3–4.7 mV |
| Filter rock | | 1.3–80 mV |
| Scream period | 286.7 µs | 286.5 µs |
| Scream duty | 0.487 | 0.479 |
| Switch B output (rms) | 2.901 V | 2.910 V |

Known gap: when a filter is clamped while ringing, its amplifier can leave region 'h'
a little early. SPICE's gain node leaves the supply gradually (the stand-in's load is a
tanh), the model's at once. On rock this gives up to 0.95 V for a few samples
(80 mV rms over the phase). It does not show at pin 5 (rock passes all its features).

## Next

The fixed-point twin with a generator for the Verilog constants, then the Verilog,
bit for bit with the twin.
