# WNR00001 – Sound PCB: trace

| | |
|---|---|
| **Board** | Sound PCB, Taito G-92 *Western Gun*, drawing WNR00001 (dated 50.7.25, issue stamp 53.7.26) |
| **Sources** | sheet WNR00001 (the sheet), sheet WNN00002-A (assembly drawing and parts list), service manual page 7 "Adjustment for sound board" |
| **Status** | Draft, waiting for review against the scan |

The board has no clock and no counters. It turns seven logic inputs from the main
board into six analogue sounds, sums them in one transistor stage and sends the result
to the monitor's audio input. The seventh sound (cactus hit) is made on the main board
and only passes through.

## How to review this trace

1. Open each crop next to its section. Every crop is in
   [`crops/WNR00001/`](crops/WNR00001/) and its pixel box in the full-resolution scan
   is given in the section heading (format `x0,y0–x1,y1`, sound sheet scan is
   9920 × 7090).
2. Check each row of each net table against the crop. The confidence column says how
   sure the reading is:
   - **✔** clear on the scan
   - **~** probable: needs a small inference, which is written next to it
   - **?** uncertain: alternatives are listed in [Unresolved](#unresolved)
3. The [parts-list check](#parts-list-check) counts every value on the sheet against the
   factory parts list. It is the strongest cross-check in this trace: every count
   matches.
4. Tick the [review checklist](#review-checklist) at the end.

Net names in `CAPS` are names given by this trace. The sheet names only the
connector pins, `Vcc`, `+15V`, `P` and `GND`.

![Whole sheet](crops/WNR00001/s00_overview.png)

## Block diagram

```mermaid
flowchart LR
    P7["pin 7<br/>footsteps L"] --> FSL["7414 + 74107 toggle<br/>2 ringing filters<br/>IC3 amp 2, amp 1"]
    P8["pin 8<br/>footsteps R"] --> FSR["7414 + 74107 toggle<br/>2 ringing filters<br/>IC3 amp 3, amp 4"]
    FSL -- "3.3k + 0.1µ each" --> FSBUS((FS_BUS))
    FSR -- "3.3k + 0.1µ each" --> FSBUS
    FSBUS -- 220k --> MIXB((MIX_B))

    NOISE["TR1 zener noise<br/>TR2 amplifier"] --> GAMP["IC4 amp 1<br/>gain set by VR8"]
    P10["pin 10<br/>gun"] --> OS6["IC6 74121<br/>~78 ms"]
    OS6 --> SWA["IC5 switch A<br/>charges ENV"]
    SWA --> VCA["TR4 stage<br/>powered from ENV"]
    GAMP --> VCA
    VCA -- 47k --> MIXBUS((MIX_BUS))

    NOISE --> SCR["IC4 amp 2<br/>noisy square oscillator"]
    P12["pin 12<br/>scream"] --> OS7["IC7 74121<br/>~114 ms"]
    OS7 --> SWB["IC5 switch B"]
    SCR --> SWB
    SWB -- 220k --> MIXBUS

    P11["pin 11<br/>pon"] --> PON["7414 + ringing filter<br/>IC4 amp 3"]
    P13["pin 13<br/>rock"] --> ROCK["7414 + ringing filter<br/>IC4 amp 4"]
    PON -- 47k --> MIXBUS
    ROCK -- 47k --> MIXBUS
    MIXBUS --> MIXB

    MIXB --> TR3["TR3 common emitter"]
    TR3 -- "10µ + 22k" --> OUT((SND_OUT))
    P9["pin 9<br/>cactus (from main board)"] -- "10µ + 15k" --> OUT
    OUT --> P5["pin 5<br/>SOUND OUT"]
    P6["pin 6<br/>mute"] --> SWD["IC5 switch D<br/>2.2k to GND"]
    SWD --- OUT
```

## Sounds

| Sound | Input pin (sheet label) | Circuit | Trim (manual p. 7) |
|---|---|---|---|
| Footsteps, left cowboy | 7 足音Ⓛ ("footsteps L") | toggle flip-flop releases one of two ringing filters per step | VR3, VR4 = fixed 10 k ("preset") |
| Footsteps, right cowboy | 8 足音Ⓡ | same | VR1, VR2 |
| Shot | 10 GAN | noise × decaying envelope | VR8 "shooting sound" |
| Cowboy hit (1) | 11 ポン ("pon") | ringing filter | VR5 "hit sound of the cowboys" |
| Cowboy hit (2) | 12 ギャー ("gyaa", a scream) | noise-modulated oscillator, gated by one-shot | VR7 "hit sound of the cowboys" |
| Rock hit | 13 岩 ("rock") | ringing filter | VR6 "hit sound of the rocks" |
| Cactus hit | 9 シャボテン ("cactus") | made on the main board, mixed in here | – ("produced by the main board") |

The manual also says the right-footstep, cowboy-hit and rock filters "will be
oscillated when the reverberation time is long" and must be trimmed below
oscillation. That confirms they are high-Q ringing filters, not oscillators.

![Manual page 7](crops/WNR00001/x01_manual_sound_adjust.png)

## Connector

The sheet draws the connector as circled numbers. Pin 1–13 are all used.

| Pin | Sheet label | Direction | Goes to | Conf. |
|---|---|---|---|---|
| 1, 2 | GND | power | GND | ✔ |
| 3 | +5V | power | +5V rail; 1 k pull-up to `P` | ✔ |
| 4 | +15V | power | +15V rail | ✔ |
| 5 | SOUND OUT | out | `SND_OUT` | ✔ |
| 6 | (none) | in | IC5 pin 12 (switch D control, mute) | ✔ |
| 7 | 足音Ⓛ | in | 220 Ω → IC2 pin 9 | ✔ |
| 8 | 足音Ⓡ | in | 220 Ω → IC2 pin 11 | ✔ |
| 9 | シャボテン | in (analogue) | 10 µ → 15 k → `SND_OUT` | ✔ |
| 10 | GAN | in | IC6 pin 5 (74121 B) | ✔ |
| 11 | ポン | in | 220 Ω → IC2 (pins not drawn) | ✔ |
| 12 | ギャー | in | 220 Ω → IC7 pin 5 (74121 B) | ✔ |
| 13 | 岩 | in | 220 Ω → IC2 (pins not drawn) | ✔ |

## Parts and pinouts

Designators are the ones on the sheet. The parts list on the assembly drawing uses
its own item codes (its "IC1" is the MM5616, its "IC2" the LM3900, …), so they do
not match the sheet; only the types and counts are compared.

| Sheet | Type | Used sections | Pinout used for the check |
|---|---|---|---|
| IC1 | 74107 dual JK flip-flop | FF1 (right), FF2 (left) | FF1: J 1, /Q 2, Q 3, K 4, CLK 12, /CLR 13 · FF2: Q 5, /Q 6, J 8, CLK 9, /CLR 10, K 11 |
| IC2 | 7414 hex Schmitt inverter (drawn as a triangle marked "14") | 4 of 6 | 9→8 (left), 11→10 (right); the pon and rock gates have no pin numbers on the sheet |
| IC3 | LM3900 quad Norton amplifier | all 4 (footsteps) | amp 1: +1 −6 out 5 · amp 2: +2 −3 out 4 · amp 3: +13 −8 out 9 · amp 4: +12 −11 out 10 |
| IC4 | LM3900 | all 4 (shot, scream, pon, rock) | as IC3 |
| IC5 | MM5616AN quad CMOS analogue switch (4016-type pinout) | A, B, D | A: in 1, out 2, ctl 13 · B: in 4, out 3, ctl 5 · D: in 11, out 10, ctl 12 · (C: 8, 9, 6 not drawn) |
| IC6, IC7 | 74121 one-shot | – | /Q 1, A1 3, A2 4, B 5, Q 6, Rint 9, Cext 10, Rext/Cext 11, Vcc 14 |
| TR1–TR4 | 2SC458 NPN ("2SC458 ×4" on the sheet) | – | – |
| D1–D6 | 1S2075 silicon diode ("1S2075 ×6") | – | – |

Every pin number drawn on the sheet agrees with these standard pinouts. Supply pins
(LM3900 pin 14, MM5616 pin 14, 74xx pin 14/7) are not drawn; see
[Unresolved](#unresolved) U1.

The sheet's `Vcc` is taken to be +5 V: it feeds pin 14 of both 74121s, which are TTL.
`+15V` is always written out where it is used (TR2 and TR3).

---

## 1. Footsteps, left (pin 7)

Crop [`s01_footsteps_left.png`](crops/WNR00001/s01_footsteps_left.png), box `496,661–3086,3527`.

![Footsteps left](crops/WNR00001/s01_footsteps_left.png)

**Input and toggle**

| Net | Connects | Conf. |
|---|---|---|
| `FSL_IN` | pin 7 — R 220 Ω — `FSL_RC` | ✔ |
| `FSL_RC` | C 0.01 µ to GND · IC2 pin 9 | ✔ |
| `FSL_CLK` | IC2 pin 8 — IC1 pin 9 (FF2 CLK, falling edge) | ✔ |
| `P` | IC1 pin 8 (J2), pin 11 (K2), pin 10 (/CLR2) | ✔ |
| `FSL_Q` | IC1 pin 5 (Q2) — D cathode; D anode — `FSL_A_SUM` | ✔ |
| `FSL_QN` | IC1 pin 6 (/Q2) — D cathode; D anode — `FSL_B_SUM` | ✔ |

J = K = 1 and /CLR held high, so FF2 toggles on every falling edge of IC2 pin 8, i.e.
on every rising edge of pin 7. Each step therefore swaps which filter is clamped.

**Ringing filter L-A** (IC3 amp 2, three 2200 p)

| Net | Connects | Conf. |
|---|---|---|
| `FSL_A_SUM` | IC3 pin 3 (−) · D anode · R 100 k to `FSL_A_RM` · C 2200 p to `FSL_A_CM` | ✔ |
| `FSL_A_RM` | R 100 k to `FSL_A_OUT` · C 2200 p to `FSL_A_CM` | ✔ |
| `FSL_A_CM` | C 2200 p to `FSL_A_OUT` · VR4 10 k to GND | ✔ |
| IC3 pin 2 (+) | R 560 k to `Vcc` | ✔ |
| `FSL_A_OUT` | IC3 pin 4 — R 3.3 k — C 0.1 µ — `FS_BUS` | ✔ |

**Ringing filter L-B** (IC3 amp 1, 2200 p centre, two 1000 p)

| Net | Connects | Conf. |
|---|---|---|
| `FSL_B_SUM` | IC3 pin 6 (−) · D anode · R 100 k to `FSL_B_RM` · C 1000 p to `FSL_B_CM` | ✔ |
| `FSL_B_RM` | R 100 k to `FSL_B_OUT` · C 2200 p to `FSL_B_CM` | ✔ |
| `FSL_B_CM` | C 1000 p to `FSL_B_OUT` · VR3 10 k to GND | ✔ |
| IC3 pin 1 (+) | R 560 k to `Vcc` | ✔ |
| `FSL_B_OUT` | IC3 pin 5 — R 3.3 k — C 0.1 µ — `FS_BUS` | ✔ |

Notes

- The network is a bridged-T, not a textbook twin-T: the centre capacitor joins the
  midpoint of the two resistors to the midpoint of the two capacitors, and only the
  10 k goes to ground. The junction dots at both midpoints are clear.
- VR3 and VR4 are drawn as plain resistors (no arrow), unlike VR1/2/5/6. This agrees
  with the manual ("VR3, VR4 – fixed resistance") and with the parts list, which has
  two fixed 10 k (R7) and four 10 k trimmers. The assembly drawing shows two "R7"
  mounted at trimmer positions.
- Diode direction: the cathode bar faces the flip-flop. A low output pulls current out
  of the amplifier's inverting input; a high output leaves the diode reverse-biased.

## 2. Footsteps, right (pin 8)

Crop [`s02_footsteps_right.png`](crops/WNR00001/s02_footsteps_right.png), box `496,3527–3086,6668`.
Close-up of the clear pin: [`d05_ic1_ff1_clr.png`](crops/WNR00001/d05_ic1_ff1_clr.png), box `1000,5200–1450,5550`.

![Footsteps right](crops/WNR00001/s02_footsteps_right.png)

Same circuit as the left side, on the other halves of the same chips.

| Net | Connects | Conf. |
|---|---|---|
| `FSR_IN` | pin 8 — R 220 Ω — `FSR_RC` | ✔ |
| `FSR_RC` | C 0.01 µ to GND · IC2 pin 11 | ✔ |
| `FSR_CLK` | IC2 pin 10 — IC1 pin 12 (FF1 CLK) | ✔ |
| `P` | IC1 pin 1 (J1), pin 4 (K1), pin 13 (/CLR1) | ~ pin 13 is scrawled; the standard pinout and the wiring (tied to J/K) agree |
| `FSR_Q` | IC1 pin 3 (Q1) — D — `FSR_A_SUM` | ✔ |
| `FSR_QN` | IC1 pin 2 (/Q1) — D — `FSR_B_SUM` | ✔ |

| Filter | Amp | − / + / out | Outer caps | Centre cap | To ground | Conf. |
|---|---|---|---|---|---|---|
| R-A | IC3 amp 3 | 8 / 13 / 9 | 2200 p, 2200 p | 2200 p | VR2 10 k trimmer | ✔ |
| R-B | IC3 amp 4 | 11 / 12 / 10 | 1000 p, 1000 p | 2200 p | VR1 10 k trimmer | ✔ |

Both: two 100 k in series between − input and output, + input via 560 k to `Vcc`,
output — 3.3 k — 0.1 µ — `FS_BUS`. Same topology as section 1.

- The trimmer under R-B is written "TR1" on the sheet. It is VR1: the manual and the
  parts list both name VR1/VR2 as the right-footstep trimmers, and there is no fifth
  transistor.

`FS_BUS` is the vertical line on the right of both crops that joins all four 0.1 µ
capacitors. It continues to the mixer (section 7).

## 3. Noise source

Crop [`s03_noise_gun_scream.png`](crops/WNR00001/s03_noise_gun_scream.png), box `3141,937–6229,3417`.
Close-up of the collector resistor: [`d07_tr2_collector_4k7.png`](crops/WNR00001/d07_tr2_collector_4k7.png), box `3650,1150–4250,1550`.

![Noise, shot amplifier and scream](crops/WNR00001/s03_noise_gun_scream.png)

| Net | Connects | Conf. |
|---|---|---|
| `NOISE_C` | TR2 collector · R 4.7 k to +15V · R 15 k to `NOISE_E` · two C 0.1 µ (to sections 4 and 5) | ✔ |
| `NOISE_E` | TR1 emitter · C 1 µ (+ at this net) to GND | ✔ |
| `NOISE_B` | TR1 base and TR1 collector (tied) · TR2 base | ✔ |
| TR2 emitter | GND | ✔ |

TR1 is used as a reverse-biased base-emitter junction (zener breakdown) between
`NOISE_E` and TR2's base: the classic transistor noise source. The 15 k / 1 µ path
sets the DC operating point and keeps the noise out of the feedback.

## 4. Shot (pin 10)

Same crop as section 3, plus [`s04_oneshots_envelope.png`](crops/WNR00001/s04_oneshots_envelope.png), box `5180,551–7605,2590`.
Close-ups: [`d03_tr4_envelope_node.png`](crops/WNR00001/d03_tr4_envelope_node.png) `5600,1450–6300,2200`,
[`d04_ic6_timing.png`](crops/WNR00001/d04_ic6_timing.png) `6300,600–6950,1000`,
[`d08_tr4_collector_4k7.png`](crops/WNR00001/d08_tr4_collector_4k7.png) `5650,1150–6100,1600`,
[`d02_ic7q_crossing.png`](crops/WNR00001/d02_ic7q_crossing.png) `5950,2150–6350,2550`.

![One-shots and envelope](crops/WNR00001/s04_oneshots_envelope.png)

**Noise amplifier** (IC4 amp 1)

| Net | Connects | Conf. |
|---|---|---|
| `GUN_SUM` | `NOISE_C` — C 0.1 µ — VR8 200 k (variable, in series) — IC4 pin 6 (−) · R 1 M to `GUN_AMP` | ✔ |
| IC4 pin 1 (+) | R 2.2 M to `Vcc` | ✔ |
| `GUN_AMP` | IC4 pin 5 — C 0.1 µ — R 47 k — `TR4_B` | ✔ |

**Trigger and envelope**

| Net | Connects | Conf. |
|---|---|---|
| pin 10 | IC6 pin 5 (B), no RC filter | ✔ |
| IC6 pins 3, 4 (A1, A2) | GND | ✔ |
| IC6 pin 14 | `Vcc` | ✔ |
| IC6 timing | R 22 k from `Vcc` to pin 9 (Rint) · C 4.7 µ between pin 10 (+) and pin 11 (−) | ✔ |
| `GUN_GATE` | IC6 pin 6 (Q) — IC5 pin 13 (switch A control) | ✔ |
| IC5 pin 1 (switch A in) | R 2.2 k to `Vcc` | ✔ |
| `ENV` | IC5 pin 2 (switch A out) · C 4.7 µ (+ at `ENV`) to GND · R 47 k to GND · R 220 k to `TR4_B` · R 4.7 k to `TR4_C` | ~ see the two notes below |

**Shaped amplifier** (TR4)

| Net | Connects | Conf. |
|---|---|---|
| `TR4_B` | TR4 base · R 47 k from `GUN_AMP` · R 220 k to `ENV` · R 82 k to GND · C 0.0022 µ to GND | ✔ |
| `TR4_C` | TR4 collector · R 4.7 k to `ENV` · C 1 µ (+ at collector) — R 47 k — `MIX_BUS` | ✔ |
| TR4 emitter | GND directly | ✔ |

Notes

- **The resistor from `ENV` to GND has no value next to it.** The label "47K" stands to
  the right of the neighbouring vertical wire (the TR4 output line), at the height of
  this resistor. Elsewhere on the sheet labels sit to the right of their part, and the
  same offset happens at TR3 (section 7). The parts list settles it: it has five
  47 k, and with this one counted there are exactly five; the two 4.7 k are TR2's and
  TR4's collector resistors (both read "4.7K" with a clear dot, close-ups d07, d08).
  Reading: **47 k, probable**.
- **The `ENV` capacitor** is labelled "4.7µ" to the left of the TR4 emitter wire. It is
  the only capacitor there. The parts list has three 4.7 µ electrolytics: IC6, IC7 and
  this one. Reading: **4.7 µ, probable**.
- **`ENV` wire crossing TR4's collector wire.** The `ENV` drop from IC5 pin 2 crosses
  the wire from the TR4 collector to the 1 µ with no dot (d03); the collector's own
  junction dot is just to the left, where the 4.7 k comes down. Reading: plain crossing.
- **IC7 Q crossing.** The IC7 Q line (to IC5 pin 5) crosses the TR4 output wire with no
  junction dot (d02). If it were joined, TR4's audio would be driving a TTL output.
  Reading: plain crossing.
- **74121 timing resistor on pin 9.** The 22 k goes to pin 9 (Rint), not pin 11 as in
  the usual application. As drawn it is in series with the internal resistor.
  *(Interpretation for later steps, not part of the reading: t ≈ 0.69 × (22 k + 2 k) ×
  4.7 µ ≈ 78 ms.)*

*(Interpretation:)* IC6 closes switch A for the pulse, charging `ENV` from `Vcc`
through 2.2 k. When the pulse ends, `ENV` decays through the 47 k and TR4's own load.
TR4 takes both its collector supply and its bias from `ENV`, so it acts as a
voltage-controlled amplifier: amplified noise × decaying envelope = shot.

## 5. Scream (pin 12)

Same crops as sections 3 and 4.

**Noisy oscillator** (IC4 amp 2)

| Net | Connects | Conf. |
|---|---|---|
| `SCR_P` | IC4 pin 2 (+) · `NOISE_C` — C 0.1 µ — VR7 200 k (variable, in series) · R 2.2 M to `Vcc` · R 1 M to `SCR_OUT` | ✔ |
| `SCR_RC` | R 100 k to `SCR_OUT` · C 1000 p to GND · R 560 k to IC4 pin 3 (−) | ✔ |
| `SCR_OUT` | IC4 pin 4 — C 0.1 µ — IC5 pin 4 (switch B in) | ✔ |
| IC5 pin 3 (switch B out) | R 220 k — `MIX_BUS` | ✔ |

**Trigger**

| Net | Connects | Conf. |
|---|---|---|
| pin 12 | R 220 Ω — `SCR_TRIG` | ✔ |
| `SCR_TRIG` | C 0.01 µ to GND · IC7 pin 5 (B) | ✔ |
| IC7 pins 3, 4 | GND | ✔ |
| IC7 timing | R 33 k from `Vcc` to pin 9 · C 4.7 µ between pin 10 (+) and 11 (−) | ✔ |
| `SCR_GATE` | IC7 pin 6 (Q) — IC5 pin 5 (switch B control) | ✔ |

*(Interpretation:)* positive feedback through 1 M to the + input and delayed negative
feedback through the 100 k / 1000 p / 560 k path make a relaxation oscillator; the
noise injected at the + input (level set by VR7) roughens it. IC7 lets it through
switch B for about 0.69 × 35 k × 4.7 µ ≈ 114 ms.

## 6. Pon (pin 11) and rock (pin 13)

Crops [`s05_pon.png`](crops/WNR00001/s05_pon.png) `6503,606–9699,1984` and
[`s06_rock.png`](crops/WNR00001/s06_rock.png) `6503,2039–9699,3417`.

![Pon](crops/WNR00001/s05_pon.png)
![Rock](crops/WNR00001/s06_rock.png)

Both are the same circuit as one footstep filter, driven by a single inverter instead
of the flip-flop.

| Net | Pon | Rock | Conf. |
|---|---|---|---|
| Input | pin 11 — 220 Ω — node with 0.01 µ to GND — IC2 in | pin 13 — same | ✔ (IC2 pins not drawn) |
| Clamp | IC2 out — D cathode; D anode — IC4 pin 8 (−) | IC2 out — D — IC4 pin 11 (−) | ✔ |
| + input | IC4 pin 13 — 560 k — `Vcc` | IC4 pin 12 — 560 k — `Vcc` | ✔ |
| Series R | 100 k + 100 k | 100 k + 100 k | ✔ |
| Centre cap | 2200 p | 0.01 µ (written ".01µ") | ✔ |
| Outer caps | 0.033 µ, 0.033 µ | 470 p, 470 p | ✔ |
| To ground | VR5 10 k trimmer | VR6 10 k trimmer | ✔ |
| Output | IC4 pin 9 — 0.1 µ — 47 k — `MIX_BUS` | IC4 pin 10 — 0.1 µ — 47 k — `MIX_BUS` | ✔ |

The pon output wire runs down the right edge and joins the rock output at a dot; from
there one wire goes down to `MIX_BUS`.

Polarity: input high → inverter low → diode conducts → filter clamped. The sound is
excited when the clamp changes state. Which edge gives the audible ring is for the
SPICE step to show, not this trace.

## 7. Mixer, output and mute

Crop [`s07_mixer_output.png`](crops/WNR00001/s07_mixer_output.png), box `2975,3416–5291,6062`.
Close-ups: [`d01_tr3_0u022_crossings.png`](crops/WNR00001/d01_tr3_0u022_crossings.png) `3250,4150–3750,4650`,
[`d06_tr3_emitter.png`](crops/WNR00001/d06_tr3_emitter.png) `3950,4400–4600,5100`.

![Mixer and output](crops/WNR00001/s07_mixer_output.png)

| Net | Connects | Conf. |
|---|---|---|
| `FS_BUS` | four footstep 0.1 µ · R 220 k to `MIX_B` | ✔ |
| `MIX_BUS` | shot 47 k · scream 220 k · pon 47 k · rock 47 k · straight down to `MIX_B` | ✔ |
| `MIX_B` | TR3 base · R 390 k to +15V · R 150 k to GND | ✔ |
| `MIX_C` | TR3 collector · R 5.6 k to +15V · C 0.022 µ to GND · C 10 µ (+ at collector) — R 22 k — `SND_OUT` | ~ C 0.022 µ, see note |
| `MIX_E` | TR3 emitter · C 22 µ (+ at emitter) to GND · R 2.2 k to GND | ~ R value, see note |
| `SND_OUT` | pin 5 · pin 9 — C 10 µ (+ at pin 9) — R 15 k · R 2.2 k — IC5 pin 11 (switch D in) | ✔ |
| IC5 pin 10 (switch D out) | GND | ✔ |
| IC5 pin 12 (switch D control) | pin 6 | ✔ |

Notes

- **The 0.022 µ goes from the collector to GND.** Its top wire rises past the base line
  (no dot, d01) and turns right into the collector wire. On the way it crosses the
  `MIX_BUS` drop, where there is only a faint mark. That mark cannot be a junction:
  `MIX_BUS` has a clear dot on the base line just below, so a second junction would
  short TR3's collector to its base. Reading: collector to GND, **probable**.
  Alternative: base to GND (if the drawn routing is a slip).
- **The TR3 emitter resistor has no value next to it**; "2.2K" stands to the right of
  the output wire beside it, with no resistor symbol on that wire (d06). Same pattern
  as `ENV` in section 4. The parts list has three 2.2 k: IC5 switch A, IC5 switch D and
  this one. Reading: **emitter resistor 2.2 k, no resistor in the output wire,
  probable**. (DC check: base divider 390 k / 150 k from 15 V with 2.2 k in the
  emitter gives roughly 1 mA and a collector near 9 V — a sensible bias.)
- `SND_OUT` has no other load on this sheet; the monitor's audio input sits on pin 5.
- *(Interpretation:)* switch D puts 2.2 k from `SND_OUT` to ground behind the 22 k
  output resistor, about 20 dB down: a mute, closed while pin 6 is high.

## 8. Power

Crop [`s08_power.png`](crops/WNR00001/s08_power.png), box `5952,3857–8267,5291`.

![Power](crops/WNR00001/s08_power.png)

| Net | Connects | Conf. |
|---|---|---|
| +15V | pin 4 · C 100 µ 25 V ("ブロック型", block type) to GND | ✔ |
| +5V | pin 3 · C 0.1 · C 0.1 · C 100 µ 25 V to GND · R 1 k to `P` | ✔ |
| GND | pins 1, 2 | ✔ |

The +15V capacitor wire hops over the +5V line (drawn as an arc): no connection.

---

## Parts-list check

Every value on the sheet, counted, against the parts list on WNN00002-A
([`a01_bom_resistors.png`](crops/WNR00001/a01_bom_resistors.png) `10610,2770–13890,5800`,
[`a02_bom_caps_ics.png`](crops/WNR00001/a02_bom_caps_ics.png) `10610,5750–13890,8740`).

| Value | List | Where on the sheet | Count |
|---|---|---|---|
| 220 Ω | 5 | inputs 7, 8, 11, 12, 13 | 5 ✔ |
| 1 k | 1 | `P` pull-up | 1 ✔ |
| 2.2 k | 3 | IC5 switch A in, IC5 switch D in, TR3 emitter (offset label) | 3 ✔ |
| 3.3 k | 4 | footstep outputs | 4 ✔ |
| 4.7 k | 2 | TR2 collector, TR4 collector | 2 ✔ |
| 5.6 k | 1 | TR3 collector | 1 ✔ |
| 10 k fixed | 2 | VR3, VR4 | 2 ✔ |
| 15 k | 2 | TR1 feedback, cactus input | 2 ✔ |
| 22 k | 2 | IC6 timing, output | 2 ✔ |
| 33 k | 1 | IC7 timing | 1 ✔ |
| 47 k | 5 | TR4 base, TR4 output, pon output, rock output, `ENV` to GND (offset label) | 5 ✔ |
| 82 k | 1 | TR4 base | 1 ✔ |
| 100 k | 13 | footstep filters 8, pon 2, rock 2, scream 1 | 13 ✔ |
| 150 k | 1 | TR3 base | 1 ✔ |
| 220 k | 3 | TR4 bias, scream output, footstep bus | 3 ✔ |
| 390 k | 1 | TR3 base | 1 ✔ |
| 560 k | 7 | 4 footstep + inputs, pon, rock, scream − input | 7 ✔ |
| 1 M | 2 | shot amp, scream | 2 ✔ |
| 2.2 M | 2 | shot amp, scream | 2 ✔ |
| 10 k trimmer (B-10 kΩ) | 4 | VR1, VR2, VR5, VR6 | 4 ✔ |
| 200 k trimmer (B-200 kΩ) | 2 | VR7, VR8 | 2 ✔ |
| 500 k trimmer (B-500 kΩ) | 1 | **not on the sheet** | 0 — see U4 |
| 470 p ceramic | 2 | rock | 2 ✔ |
| 1000 p (102) | 5 | footstep B filters 4, scream 1 | 5 ✔ |
| 2200 p (222) | 10 | footstep filters 8, pon 1, TR4 base 1 | 10 ✔ |
| 0.01 µ (103) | 6 | input RCs 5, rock centre 1 | 6 ✔ |
| 0.022 µ (223) | 1 | TR3 collector | 1 ✔ |
| 0.033 µ (333) | 2 | pon | 2 ✔ |
| 0.1 µ (104) | 12 | footstep 4, noise 2, shot amp 1, scream 1, pon 1, rock 1, +5V 2 | 12 ✔ |
| 1 µ elec. | 2 | TR1 emitter, TR4 output | 2 ✔ |
| 4.7 µ elec. | 3 | IC6, IC7, `ENV` | 3 ✔ |
| 10 µ elec. | 2 | TR3 output, cactus input | 2 ✔ |
| 22 µ elec. | 1 | TR3 emitter | 1 ✔ |
| 100 µ elec. | 2 | +15V, +5V | 2 ✔ |
| 1S2075 | 6 | footsteps 4, pon, rock | 6 ✔ |
| 2SC458 | 4 | TR1–TR4 | 4 ✔ |
| MM5616 / LM3900 / 74107 / 74121 / 7414 | 1 / 2 / 1 / 2 / 1 | IC5 / IC3, IC4 / IC1 / IC6, IC7 / IC2 | ✔ |

The part list writes "MM5616AM", the sheet "MM5616AN" (package suffix only).

## Main-board side of the inputs

Every input is to be traced back to the main board. **The wiring
harness between the two boards is not in this repository**, so this part is a list of
leads, not a trace. The main-board sheets use their own circled connector numbers and
they do not line up with the sound board's (main-board ④ is HIT5, but sound pin 4 is
+15V), so a matching number is not evidence on its own.

| Sound pin | Candidate on the main board | Evidence | Conf. |
|---|---|---|---|
| 7 footsteps L | WNR00003 J3 pin 6 → circle ⑦: NAND of the 555 walking clock (J4 via L4) and the left walking enable | Function and number match ([`m01`](crops/WNR00001/m01_wnr3_footsteps_7_8.png), WNR00003 box `900,10200–4800,14000`) | ? |
| 8 footsteps R | WNR00003 L1 pin 6 → circle ⑧, same for the right side | same crop | ? |
| 9 cactus | WNR00003 A8 pin 6 → circle (⑨, faint): NOR of 32V and the /Q of A7 (74121, 22 k / 1 µF: the main-board writer's "2" looks like ス, see the playfield trace), triggered by a bullet on a cactus | Matches the manual ("cactus produced by the main board") and the analogue coupling on the sound side ([`m02`](crops/WNR00001/m02_wnr3_cactus_9.png), box `13600,6300–16700,7900`) | ? |
| 13 rock | WNR00003 B6 pin 12 → circle ⑥, from the B7 latch (D = ROCKS) | Function only ([`m03`](crops/WNR00001/m03_wnr3_rock_latch_6.png), box `15500,5600–18200,7700`) | ? |
| 11 pon | WNR00004 D8 pin 11 = HIT6 gated → circle ㊵ ([`m05`](crops/WNR00001/m05_wnr4_hit6_10.png), box `2800,5600–5200,7300`) | Real-cabinet footage (below) | ~ |
| 12 scream | WNR00002 G1 pin 8 = HIT5 → circle ④ ([`m04`](crops/WNR00001/m04_wnr2_hit5_4.png), box `14800,2900–17200,4700`) | Real-cabinet footage (below) | ~ |
| 10 shot | the GUN trigger nets in the bullet-generation blocks of WNR00002 | No circled output found yet | ? |
| 6 mute | G-ON (game on) is the obvious candidate | None on the sheets | ? |

These belong to the main-board traces; they are recorded here so
those traces can confirm or reject them.

**Pins 11 and 12 from the real cabinet's sound.** In the TV Game Museum vol. 1
footage, each of the 11 gunman hits sounds the same way:
- as the bullet hits, a burst of about 150 ms near 3.2 kHz. It is the scream: IC7
  fires on a rising edge of pin 12, and `HIT5` rises at the hit;
- 0.94–0.96 s later, as the dead gunman appears, a low thump. It is the pon: the
  filter rings when its clamp lets go, and ㊵ falls when the second hit phase starts;
- 1.30 s after that, as the round restarts, only a click: ㊵ rises and clamps the pon
  again.

With both pins on ㊵ the scream would come 2 s late, at the round's restart, where the
footage has only the click. With pin 11 on `HIT5` the pon's filter would be free at
rest and ring as the round restarts, not as the gunman falls.

## Unresolved

| # | Item | Why it matters | Alternatives / how to settle |
|---|---|---|---|
| U1 | Supply of IC3, IC4 (LM3900) and IC5 (MM5616): pin 14 is not drawn | Sets output swing of every filter and the switch's analogue range | +5 V (`Vcc`) or +15 V, chosen per chip. The SPICE reference (`tests/spice/`) finds that the scream oscillator only runs with IC4 on +15 V, and that TTL can only close the MM5616 switches if it is on +5 V (assuming a VDD/2 control threshold). IC3 (the footstep filters) on +5 V: on the real cabinet (TV Game Museum vol. 1) each step sounds one filter, alternating about 1.2 kHz and 1.9 kHz; with IC3 on +15 V the filter being clamped rings as loudly as the one released, and filter A's pitch sounds on every step (in SPICE as in the model). A board photo or continuity check would confirm all three. |
| U2 | `ENV` resistor value (section 4) | Sets the shot's decay | 47 k from the offset label and the parts-list count. Alternative would need the parts list to be wrong |
| U3 | TR3 emitter resistor / output-line "2.2K" (section 7) | Mixer gain and bias | 2.2 k in the emitter (preferred) vs. 2.2 k in series with the output and an unknown emitter resistor (parts-list count rules this out unless the list is wrong) |
| U4 | B-500 kΩ trimmer in the parts list, absent from the sheet | Could be a volume or a later change | Assembly drawing layout does not show it clearly. Leave out of the model unless found |
| U5 | 0.022 µ: collector to GND (preferred) or base to GND (section 7) | Output tone (≈1.3 kHz low-pass with 5.6 k if on the collector) | Board photo or continuity |
| U6 | IC2 pin numbers for the pon and rock inverters | None functionally (all six gates are identical) | Board photo |
| U7 | Main-board sources of pins 6, 10, 13 (and confirmation of 7, 8, 9); 11 and 12 from the real cabinet's sound (main-board side, above) | Which game event triggers which sound | Harness drawing, or the main-board traces |
| U8 | Which edge of the pon/rock/footstep clamp produces the audible ring | Timing of each sound relative to the game event | SPICE step (not a reading question) |

## Review checklist

- [ ] Connector table matches the circled pins and labels
- [ ] Every pin number in sections 1–8 matches the scan
- [ ] Every component value in sections 1–8 matches the scan
- [ ] Junction dots vs. crossings: d01 (TR3 0.022 µ), d02 (IC7 Q), d03 (TR4 collector wire), +15V hop in section 8
- [ ] Diode directions (cathode toward the flip-flop / inverter) in sections 1, 2, 6
- [ ] Electrolytic polarities in sections 3, 4, 7, 8
- [ ] Offset labels accepted or rejected: `ENV` 47 k (U2), TR3 emitter 2.2 k (U3)
- [ ] Parts-list counts re-checked against crops a01/a02
- [ ] Unresolved list complete
