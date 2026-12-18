# WNR00001 sound board – SPICE reference

Step 1 of the analogue method: a pin-wired SPICE model of the drawn circuit,
run on fixed input scenarios and reduced to features (levels, frequencies, envelopes,
RMS; never phase). The stepped model, the fixed-point twin and the Verilog are checked
against these features later.

The netlist comes from `docs/trace/WNR00001_TRACE.md`. That trace has not been reviewed
yet, so a reading error there carries straight into this reference.

## Files

| File | What |
|---|---|
| `wnr00001.cir` | The board as one subcircuit; ports are connector pins 1–13. Every IC is instantiated pin by pin with the trace's net names; section numbers match the trace. |
| `models.lib` | Part models (LM3900, MM5616, 7414, 74107, 74121, 2SC458, 1S2075). Subcircuit ports are package pins in pin order. |
| `ngspice.py` | ctypes driver for the ngspice shared library (no ngspice.exe needed; KiCad ships `ngspice.dll`). |
| `sim.py` | Test bench: ideal +5/+15 V, 10 k load on pin 5, TTL-like drivers (0.2/3.4 V, 50 Ω) on the inputs. Rejects parameter names the board doesn't declare (ngspice ignores them silently). |
| `features.py` | Feature extraction. |
| `sweep_vr.py` | Finds each trimmed filter's oscillation threshold; writes the trimmer defaults. |
| `reference.py` | All scenarios → `results/features/<scenario>.json`. |
| `results/` | Committed: feature data, thresholds, logs. Not committed: `results/raw/` (waveforms). |

## Running

Needs Python with numpy and scipy, and an ngspice shared library: found automatically
in a KiCad 8–10 install, or set `NGSPICE_LIB`.

```
cd tests/spice
python sweep_vr.py --thresholds        # ~20 min; writes results/trimmer_defaults.json
python reference.py --alt --solver     # ~1 h serial; scenario names can be given to run a subset
```

Scenarios are independent, so several `reference.py <names>` processes can run in
parallel (each writes its own file).

The per-feature table with tolerances is `results/summary.md` (`python summarize.py`).

## Scenarios

| Scenario | Stimulus | Main features |
|---|---|---|
| `ac` | AC test current into each filter's − input; into the mixer base | filter f0 and Q; mixer transfer and −3 dB corners |
| `idle` | nothing | DC operating points; scream oscillator free-running |
| `footsteps_left/right` | pin 7/8 idles high, two 5.5 ms low pulses (the 74107 toggles on each rising edge) | each filter's ring: frequency, decay τ, peak; pin 5 RMS envelope |
| `pon`, `rock` | pin 11/13: 5 ms high pulse | ring after release; pin 5 RMS envelope |
| `shot` | pin 10 rising edge | IC6 width; ENV rise, plateau, decay; pin 5 RMS at fixed times; spectrum (3 noise seeds) |
| `scream` | pin 12 rising edge | IC7 width; oscillator frequency/duty; pin 5 RMS; spectrum (3 seeds) |
| `cactus` | pin 9: 246 Hz TTL square (32V) for 23 ms | pin 5 level and spectrum |
| `mute` | `pon` with pin 6 high | pin 5 level |

The reference has IC3 (the footstep filters) on +5 V and IC4 on +15 V (trace U1). Each
scenario also runs the alternative readings (both LM3900s on +5 V, IC3 on +15 V like
IC4, MM5616 on +15 V, 0.022 µF on the base) and, when it has no noise source, once more
at `reltol=1e-3`.

## Model stand-ins and shortcuts

None of these parts has a vendor SPICE model. Each stand-in, and why it is good enough
for this reference:

| Part | Stand-in | Known differences |
|---|---|---|
| LM3900 | Transistor-level, after the datasheet schematic: input mirror, common-emitter gain stage with a 200 µA load and 3 pF compensation, Darlington follower, 1.3 mA pull-down, PNP sink. Open-loop gain ≈ 2900 (datasheet 2800). | Positive slew rate ~60 V/µs, against the datasheet's 0.5 V/µs; affects only the edges of the scream square. Input bias current is about 10× the datasheet's. |
| MM5616 | Voltage-controlled switch, Ron 500 Ω, threshold VDD/2, protection diodes to both rails. | Ron and threshold are typical CD4016 figures, not MM5616 data. Ron sets the shot's attack (2.2 k + Ron into 4.7 µF). |
| 74121 | Behavioural: edge trigger, Cext discharge, then charging through Rint (2 k) + the drawn resistor until VCC/2, so tw = ln2·R·C as in the datasheet. External R and C are real circuit elements. | Internal comparator, retrigger lock-out and recovery are simplified. |
| 74107 | XSPICE `d_jkff` behind TTL bridges, 50 Ω outputs. | Power-on state is a parameter (the real one is random). |
| 7414 | Behavioural Schmitt inverter (VT+ 1.7 V, VT− 0.9 V), 4 k input pull-up, 0.2/3.4 V outputs behind 50 Ω. | Output stage asymmetry ignored. |
| 2SC458 | Generic small-signal NPN, hFE 180 (rank C: 120–240). | |
| TR1 noise | Zener (BVEB 7 V) across TR1's base-emitter plus a white transient-noise current (`noise_na` 0.1 µA rms, 5 µs steps). | **The real avalanche noise level and spectrum are unknown.** Only the shot's envelope and spectral shape are meaningful; its absolute level also depends on VR8. |
| 1S2075 | 1N4148-class diode model. | |
| Monitor input | 10 kΩ to ground on pin 5. | Unknown. Pin 5 levels scale with it; TR3's collector (`mix_c`) features do not depend on it. |
| Trimmers | Fixed values: VR1/2/5/6 from `sweep_vr.py`, VR7/VR8 mid-travel (100 k). | How real boards were set is unknown (see the report). |
