# WNR00001 sound board – stepped model

Step 2 of the analogue method: a floating-point model that advances the
board at a fixed rate with difference equations, checked against the SPICE reference
(`tests/spice`) feature by feature.

It is built from the same trace (`docs/trace/WNR00001_TRACE.md`) and the same part
stand-ins (`tests/spice/models.lib`) as the reference, so the check finds modelling and
implementation errors, not reading errors.

## Running

```
python -m model.sound.check                  # all scenarios, ~10 min serial
python -m model.sound.check pon rock         # some scenarios
python -m model.sound.check --report         # rebuild results/check.md from saved results
python -m model.sound.calibrate_noise        # re-derive parts.NOISE_DENSITY, NOISE_HP_HZ (needs SPICE raw data)
```

The check imports the SPICE scenarios (`tests/spice/reference.py`) and runs their
analysis code on the model's output, so both sides are measured identically. Small-signal
features come from impulse responses of the model at rest. Results:
`results/<scenario>.json` and `results/check.md`.

In code:

```python
from model.sound.board import Board, Params
board = Board(Params())
out = board.step({6: False, 7: True, 8: True, 9: True, 10: False, 11: False, 12: False, 13: False})
out["p5"]        # SOUND OUT, volts
```

## Files

| File | What |
|---|---|
| `circuit.py` | Fixed-step solver: netlist in, one step out. Trapezoidal rule per capacitor (backward Euler where a diode clamps a capacitor), Newton with SPICE-style junction limiting only where there are junctions. Also the LM3900 element. |
| `parts.py` | Part constants, mirrored from `models.lib`, and what is derived from them (LM3900 operating constants, 74121 widths, noise density). |
| `blocks.py` | The board's analogue sections as small circuits, with the trace's net names. |
| `logic.py` | 7414 inputs, 74107 toggles, 74121 one-shots. |
| `board.py` | Everything wired together; `Board.step()` and `run()`. |
| `check.py` | The comparison with the SPICE features. |
| `noise.py` | The noise at TR2's collector, drawn like the reference's transient noise. |
| `calibrate_noise.py` | Derives the noise density and corner from the SPICE waveforms. |

## How the board is split

```
pins 7,8 ─ logic ─ clamp diodes ─▶ 4 footstep filters + their bus (one circuit) ─┤
pins 11,13 ─ logic ─ clamp diodes ─▶ pon, rock filters (LM3900 + bridged-T) ─────┤
noise (at TR2's collector) ─▶ shot amplifier (IC4 amp 1) ────────────────────────┤
                                 └─▶ scream oscillator (IC4 amp 2, 2× oversampled)┤
pins 10,12,6 ─ logic ─ IC5 switches ─────────────────────────────────────────────┤
pin 9 (cactus) ──────────────────────────────────────────────────────────────────┴▶ output network ─▶ pin 5
```

Blocks meet at LM3900 outputs, so the receiving block sees an ideal voltage source.
That holds while the output stage can deliver what the load asks: it sources freely,
but sinks only 1.3 mA through its pull-down before the output PNP takes over and the
output stops following the gain stage. The footstep filters' couplings (3.3 k + 0.1 µF
into the bus) ask more than that when a step releases a filter, so the four filters
and their bus are one circuit; the bus meets the mixer base through 220 k, taking the
base voltage from the output network's previous step. Pon and rock (0.1 µF + 47 k)
never load their outputs past 0.3 mA. Everything after the amplifiers loads itself
(couplings, shot VCA, IC5, TR3, output, mute) and is one circuit.

## Model shortcuts and their justification

The rule: every shortcut must be justified by a measured difference against
SPICE. "Measured" below means the check's features with the shortcut in place.

| Shortcut | Why it is acceptable |
|---|---|
| **Sample rate 192 kHz**; scream oscillator at 384 kHz. | At 96 kHz the rock filter (3.57 kHz, clipping on its first half-cycle) missed its ring peak by 1.4 dB, and the oscillator's switching instants (quantised to a step) shifted its frequency by about 3.6 %. At 192/384 kHz both effects are within tolerance; running the filters at 384 kHz changed the rock peak by only 0.2 dB more. The oscillator without noise: 3511 Hz at 384 kHz, 3497 Hz at 768 kHz, 3493 Hz at 1.5 MHz (SPICE 3486 Hz). With noise, 384 and 768 kHz gave the same frequency. |
| **LM3900 reduced**: the gain stage as in the stand-in (Gummel-Poon gain transistor, soft 200 µA load, 3 pF compensation + 0.18 pF junction on the gain node); the + input's current mirror as a fixed current (filters, shot) or one VCCS per input resistor (scream); the Darlington follower as a fixed drop (1.19 V) that only sources; the output PNP and the soft pull-down as sinks. No transistor capacitances other than the compensation. | Filter f0 within 0.1 %, Q within 1.0 % (rock, near its oscillation threshold; the others within 0.4 %), decay within 1.5 %, ring peaks within 0.3 dB. Scream oscillator without noise: 3493 Hz at a fine step against SPICE's 3486 Hz; duty, low and high levels within 0.002, 1 mV and 5 mV. In SPICE, the transistor capacitances change rock's Q by 0.03 %, the Darlington's finite β and Early effect by 0.3 %. |
| **Two output modes** chosen per step: follower on (output = gain node − drop), or off (output sinks through the PNP and pull-down, PNP base current into the gain node). | The follower can only source, so it turns off when the circuit asks it to sink more than the pull-down takes, and on again when the gain node rises a drop above the output. This is what holds a released footstep output near 0.7 V (as in SPICE) and limits how fast the scream oscillator's output falls. |
| **Footstep filters and their bus as one circuit**, the bus's 220 k to the mixer base one step behind. | See "How the board is split". Ring peaks went from +1.1 dB to within 0.3 dB. The 220 k carries microamps between two nodes of about 1 kΩ and a few kΩ. |
| **Clamp as the real diode** to a TTL output (0.2/3.4 V behind 50 Ω). | A constant clamp current let the filter ring during the clamp, unlike SPICE; the diode reproduces SPICE's clamp waveform. |
| **TTL inputs exact at the sample instants**; the 220 Ω / 0.01 µF input filters and 7414 thresholds (about 2 µs) are ignored. | Shorter than one step (5.2 µs). An edge takes effect from the next step. |
| **74121 pulse = ln2 · (R + 2 k) · C**, the datasheet equation. | 1.5 % longer than the SPICE stand-in's behavioural one-shot (78.2 vs 76.9 ms; 114.0 vs 112.4 ms), inside the 5 % tolerance. |
| **Noise injected at TR2's collector**: Gaussian values every 5 µs, linearly interpolated (as ngspice's transient noise in the reference), through a first-order high-pass (789 Hz); density and corner calibrated to the SPICE stand-in. | The SPICE noise level is itself arbitrary (the real avalanche noise is unknown). Its high-pass shape is physical: the impedance at TR2's collector falls below ~1 kHz (SPICE AC: 1.1 kΩ at 290 Hz, 3.2 kΩ flat). Its fall above ~50 kHz is the reference's: with white noise up to the model's Nyquist frequency the scream's spectral centroid was 1.3 % high (1.05 % even at 768 kHz); with the reference's shape, 0.8 %. Shot envelope and spectrum within tolerance. |
| **2SC458 as Gummel-Poon** (IS, BF, BR, VAF, IKF, RB) **without capacitances**, except TR3's collector-base junction at its operating point. | TR3 bias within 2 mV. Without that junction the output's upper corner was 1.1 % high, with it 0.2 %. TR3's base-emitter capacitance changed no feature. RC (1 Ω) is left out. |
| **Integration**: trapezoidal everywhere except the scream coupling capacitor (backward Euler). | The switch's protection diodes clamp that capacitor about 100 times faster than one step; the trapezoidal rule and BDF2 both overshoot there, which put a 250–450 Hz modulation on the scream at pin 5. With backward Euler the scream's level and spectrum at pin 5 match SPICE's within 0.4 dB and 5 %. |

## Result

`results/check.md` has the full table: **55 of 56 features are within tolerance**.
The one outside is the shot's pin 5 level at 90 ms: +0.84 dB, unchanged, against the
±0.83 dB that the reference's three noise seeds gave this time (±1.15 dB before IC3
moved to +5 V, though IC3 is not on the shot's path). How noise-driven features are
compared is open.

Closest to their limits among the others:

| Feature | Difference | Tolerance |
|---|---|---|
| Cactus, pin 5 spectral centroid | −0.7 % | ±1.0 % |
| Scream, pin 5 spectral centroid | +0.5 % | ±1.0 % |
| Rock filter Q | +1.0 % | ±2.0 % |
| Rock decay tau | +1.9 % | ±5.0 % |

The noise-driven features compare one model noise realisation with SPICE seed 1, so
part of each difference is the noise itself.

### What closed the earlier differences (2026-11-24)

The first version of the model passed 49 of 56. Three things in the LM3900 reduction
were wrong, all found by comparing internal nodes with SPICE:

- **Compensation capacitor on the output instead of the gain node.** On the output the
  stiff follower drives it; on the gain node (as in the chip and the stand-in) it also
  loads the stage's output conductance, a pole near 130 kHz. Moving it in SPICE to the
  output raised rock's Q by 0.9 % and the scream frequency by 2.3 %. Together with the
  Early effect in SPICE's exact form (on V_CE − V_BE, not V_CE), rock's Q went from
  +2.9 % to +1.0 %.
- **The output could sink without limit.** The follower only sources. When a step
  releases a footstep filter, its coupling returns about 1.4 mA into the output, more
  than the 1.3 mA pull-down, so in SPICE the output PNP takes over and holds the
  output near 0.7 V for about 70 µs. The model's output fell to 0 V, and the footstep
  ring peaks came out 1 dB high. In the scream oscillator the same PNP limits how fast
  the output falls. Fixed by the output modes and by putting the footstep filters and
  their bus in one circuit.
- **The gain transistor held at a fixed saturation voltage.** In SPICE it leaves
  saturation gradually. With the gain transistor as a Gummel-Poon device the
  oscillator converges (in step size) to 3493 Hz against SPICE's 3486 Hz, where it
  had been 3.8 % short.

The last difference was the noise above the audio band (see the noise shortcut).
