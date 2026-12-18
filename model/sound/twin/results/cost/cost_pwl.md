# WNR00001 switched-linear twin: hardware cost

From `python -m model.sound.twin.cost_pwl` (engine and latencies: its docstring). Arithmetic: pwl_hw.py, 40-bit significands, M rebuilt every 64 solves and on mode changes.

## Linear solves per 192 kHz sample (mean / max over the scenarios)

| Scenario | footsteps | pon | rock | noise_amp | scream | out |
|---|---|---|---|---|---|---|
| footsteps_left | 1.01 / 62 | 1.00 / 1 | 1.00 / 1 | 1.00 / 1 | 5.65 / 48 | 1.01 / 4 |
| footsteps_right | 1.01 / 63 | 1.00 / 1 | 1.00 / 1 | 1.00 / 1 | 5.65 / 48 | 1.01 / 4 |
| pon | 1.00 / 1 | 1.00 / 38 | 1.00 / 1 | 1.00 / 1 | 5.64 / 48 | 1.07 / 10 |
| rock | 1.00 / 1 | 1.00 / 1 | 1.01 / 47 | 1.00 / 1 | 5.64 / 48 | 1.02 / 29 |
| shot | 1.00 / 1 | 1.00 / 1 | 1.00 / 1 | 1.00 / 1 | 5.79 / 48 | 1.98 / 45 |
| scream | 1.00 / 1 | 1.00 / 1 | 1.00 / 1 | 1.00 / 1 | 5.79 / 48 | 2.20 / 24 |
| cactus | 1.00 / 1 | 1.00 / 1 | 1.00 / 1 | 1.00 / 1 | 5.62 / 48 | 1.01 / 13 |
| mute | 1.00 / 1 | 1.00 / 38 | 1.00 / 1 | 1.00 / 1 | 5.64 / 48 | 1.05 / 11 |

## short pipelines (add 3, mul 3, div 12, cmp 1, fix 3, cvt 2)

| Block | critical path mean | 99.9 % | max (cycles per sample) |
|---|---|---|---|
| footsteps | 129 | 226 | 7863 |
| pon | 99 | 99 | 3665 |
| rock | 99 | 99 | 4147 |
| noise_amp | 95 | 95 | 95 |
| scream | 593 | 4678 | 4678 |
| out | 154 | 2299 | 4691 |
| **chain: everything but the scream (filters, shot amplifier, then out)** | **282** | 2427 | 7978 |
| **chain: the scream oscillator alone** | **593** | 4678 | 4678 |

| Clock | cycles per sample | rest: mean / available, FIFO | scream: mean / available, FIFO | MAC lanes needed (mean) |
|---|---|---|---|---|
| 100 MHz | 521 | 0.54, 6985 samples | 1.14, unbounded | 10.0 |
| 150 MHz | 781 | 0.36, 126 samples | 0.76, 6 samples | 6.7 |
| 200 MHz | 1042 | 0.27, 16 samples | 0.57, 4 samples | 5.0 |

Multiply-accumulates per sample, mean: 5227.

## medium pipelines (add 4, mul 4, div 15, cmp 1, fix 3, cvt 2)

| Block | critical path mean | 99.9 % | max (cycles per sample) |
|---|---|---|---|
| footsteps | 154 | 270 | 9335 |
| pon | 124 | 124 | 4562 |
| rock | 124 | 124 | 5230 |
| noise_amp | 120 | 120 | 120 |
| scream | 729 | 5786 | 5786 |
| out | 187 | 2807 | 5728 |
| **chain: everything but the scream (filters, shot amplifier, then out)** | **341** | 2960 | 9475 |
| **chain: the scream oscillator alone** | **729** | 5786 | 5786 |

| Clock | cycles per sample | rest: mean / available, FIFO | scream: mean / available, FIFO | MAC lanes needed (mean) |
|---|---|---|---|---|
| 100 MHz | 521 | 0.65, 11757 samples | 1.40, unbounded | 10.0 |
| 150 MHz | 781 | 0.44, 2962 samples | 0.93, 21 samples | 6.7 |
| 200 MHz | 1042 | 0.33, 24 samples | 0.70, 5 samples | 5.0 |

Multiply-accumulates per sample, mean: 5227.

## long pipelines (add 5, mul 5, div 18, cmp 1, fix 4, cvt 3)

| Block | critical path mean | 99.9 % | max (cycles per sample) |
|---|---|---|---|
| footsteps | 181 | 315 | 10810 |
| pon | 151 | 151 | 5462 |
| rock | 151 | 151 | 6315 |
| noise_amp | 147 | 147 | 147 |
| scream | 869 | 6898 | 6898 |
| out | 223 | 3317 | 6767 |
| **chain: everything but the scream (filters, shot amplifier, then out)** | **404** | 3497 | 10977 |
| **chain: the scream oscillator alone** | **869** | 6898 | 6898 |

| Clock | cycles per sample | rest: mean / available, FIFO | scream: mean / available, FIFO | MAC lanes needed (mean) |
|---|---|---|---|---|
| 100 MHz | 521 | 0.78, 16806 samples | 1.67, unbounded | 10.0 |
| 150 MHz | 781 | 0.52, 6077 samples | 1.11, unbounded | 6.7 |
| 200 MHz | 1042 | 0.39, 1120 samples | 0.83, 9 samples | 5.0 |

Multiply-accumulates per sample, mean: 5227.
