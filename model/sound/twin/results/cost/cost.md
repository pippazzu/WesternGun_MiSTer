# WNR00001 twin: hardware cost

From `python -m model.sound.twin.cost`. Latencies (cycles): add 8, mul 6, div 30, sqrt 30, cmp 1, fix 4, cvt 3; transcendental chains: exp 112, log 136, log1p 84, tanh 158, sqrt 30.

## Per scenario (per 192 kHz sample)

| Scenario | Samples | Newton iterations mean / max | add mean / max | mul mean / max | div mean / max | fixed MAC (dense) mean | critical path mean / max (cycles) |
|---|---|---|---|---|---|---|---|
| footsteps_left | 82560 | 17.0 / 56 | 9473 / 33184 | 9120 / 32250 | 1198 / 3793 | 2796 | 11985 / 58462 |
| footsteps_right | 82560 | 16.1 / 55 | 8256 / 35938 | 7920 / 34994 | 1050 / 4057 | 2796 | 11985 / 58462 |
| pon | 28800 | 16.4 / 55 | 7362 / 27081 | 7019 / 24992 | 958 / 3503 | 2795 | 12501 / 58462 |
| rock | 28800 | 16.0 / 55 | 7154 / 27067 | 6819 / 24978 | 925 / 3503 | 2795 | 12025 / 58462 |
| shot | 96000 | 17.6 / 50 | 7634 / 22109 | 7278 / 20465 | 1008 / 2953 | 2795 | 13101 / 48074 |
| scream | 38400 | 17.7 / 50 | 7686 / 23378 | 7328 / 21809 | 1015 / 3174 | 2795 | 13189 / 50691 |
| cactus | 19200 | 15.0 / 51 | 6995 / 24325 | 6679 / 22503 | 895 / 3199 | 2795 | 11890 / 53345 |
| mute | 28800 | 16.3 / 56 | 7296 / 27583 | 6956 / 25474 | 948 / 3583 | 2795 | 12348 / 59536 |

## Critical path by block (cycles per sample, all scenarios)

| Block | mean | 99.9 % | max |
|---|---|---|---|
| footsteps | 3092 | 5688 | 36298 |
| pon | 747 | 1247 | 12688 |
| rock | 715 | 1247 | 11683 |
| noise_amp | 839 | 1620 | 1620 |
| scream | 9584 | 32152 | 56074 |
| out | 2839 | 12092 | 14512 |

## Modes (structure)

| Block | m | inputs+states (ne) | read back (ny) | F nonzero | cycles per Newton iteration | ops per iteration (add+cmp / mul / div) |
|---|---|---|---|---|---|---|
| footsteps | 12 | 30 | 41 | 135 of 144 | 1712 | 1120 / 1110 / 154 |
| footsteps | 14 | 30 | 41 | 190 of 196 | 2099 | 1624 / 1598 / 184 |
| noise_amp | 2 | 5 | 6 | 4 of 4 | 391 | 46 / 35 / 20 |
| out | 8 | 22 | 24 | 64 of 64 | 1074 | 424 / 404 / 80 |
| pon | 3 | 7 | 9 | 9 of 9 | 451 | 73 / 57 / 25 |
| pon | 5 | 7 | 9 | 25 of 25 | 672 | 169 / 137 / 37 |
| rock | 3 | 7 | 9 | 9 of 9 | 451 | 73 / 57 / 25 |
| rock | 5 | 7 | 9 | 25 of 25 | 672 | 169 / 137 / 37 |
| scream | 6 | 8 | 11 | 36 of 36 | 769 | 222 / 197 / 46 |
| scream | 8 | 8 | 11 | 64 of 64 | 1046 | 414 / 373 / 64 |

## Engine sizing

Throughput bound: cycles per sample with one fully pipelined unit of each kind (the busiest unit sets it). Latency bound: the critical path. With the FIFO, a clock works if the backlog stays bounded; the depth is the worst backlog.

| Clock | cycles per sample | throughput bound, mean (1 unit each) | critical path mean | backlog (samples), latency-bound | FIFO delay |
|---|---|---|---|---|---|
| 100 MHz | 521 | 8033 | 12424 | unbounded | – |
| 150 MHz | 781 | 8033 | 12424 | unbounded | – |
| 200 MHz | 1042 | 8033 | 12424 | unbounded | – |
| 300 MHz | 1562 | 8033 | 12424 | unbounded | – |
| 400 MHz | 2083 | 8033 | 12424 | unbounded | – |
| 600 MHz | 3125 | 8033 | 12424 | unbounded | – |

The critical path alone needs at least **2385 MHz** on average (mean 12424 cycles per sample at 192 kHz). Operations per sample, mean: add 8033, mul 7687, div 1037, sqrt 5, fixed MAC 2795 dense (1205 nonzero).
