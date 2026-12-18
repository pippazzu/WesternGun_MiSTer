# WNR00004 – Main PCB, bullet direction and video composite: trace

| | |
|---|---|
| **Board** | Main PCB, Taito G-92 *Western Gun*, drawing WNR00004 (配線図-C, issue stamp 53.7.26) |
| **Section** | "BULLET DIRECTION" (left half, both players), the round reset, "VIDEO COMPOSITE" (right half). The power-supply corner is not traced. |
| **Sources** | sheet WNR00004, sheet WNN0001A (chip grid) |
| **Status** | Draft. Independent review pass 2 (2026-11-29) checked every row against the scan and found one untraced circuit (the shot output ㊲): see the [review log](#independent-review-log). Open: U7, U12 (U5 settled by the board-wide pin audit). The bullet counters and hit logic on WNR00002 are in [`WNR00002_BULLET_HIT_TRACE.md`](WNR00002_BULLET_HIT_TRACE.md). |

This sheet turns each player's trigger and three-position gun switch into:

- **Gun pose** for the gunman drawing: the gun states `A`–`D`, multiplexed by the window.
- **Bullet direction** for the bullet counters: `K` and `J`, with a rock deflection for level shots.
- **Bullet flags:** `H` (in flight) and `M` (end).

It also makes the round resets `/RST` and `/RST①`, a shot signal for connector ㊲, and
sums every picture signal into the composite video output.

## How to review this trace

1. Open each crop next to its section. Every crop is in
   [`crops/WNR00004/`](crops/WNR00004/); boxes are in pixels of the full-resolution
   scan (19840 × 14015).
2. Confidence: **✔** clear · **~** probable (inference written next to it) · **?**
   uncertain (see [Unresolved](#unresolved)).
3. Tick the [review checklist](#review-checklist).

Names in `CAPS_WITH_UNDERSCORES` are given by this trace; a leading `/` means the
sheet draws an overbar. `_L` and `_R` are the players; connector pins are written ㉗
as on the sheet.

![WNR00004](crops/WNR00004/q00_overview.png)

*q00 – box 300,600–16500,12800.*

## Parts check

Types from the WNN0001A grid (crops `l01`, `l02` in
[`crops/WNR00002_BULLET_HIT/`](crops/WNR00002_BULLET_HIT/)). Every designator matches
its type. The J3 clash with the gunman trace (former U5) is settled: the footsteps gate on WNR00003 is I3.

| Sheet | Grid type | Use (L / R) | Conf. |
|---|---|---|---|
| H12 | 74279 | trigger debounce (latch 4 L, latch 2 R); L UP and CENTER direction latches (latches 3, 1) | ✔ |
| H11 | 74279 | SHOT latches (latch 4 L, latch 2 R); R UP and CENTER direction latches (3, 1) | ✔ |
| I12 / I11 | 7410 | DOWN direction latch (gates 1 + 3); in-flight gate H (gate 2) | ✔ |
| F10 / G10 | 74121 | trigger one-shot | ✔ |
| F11 | 7400 | fire gate (L gate 1, R gate 4); lockout inverter (L gate 2, R gate 3) | ✔ |
| G12, G13 / G11, G13 | 7432 | gun-switch gates | ✔ |
| I13 / I10 | 7400 | rock-deflection latch | ✔ |
| I9 | 7486 | K, /J | ✔ |
| H9 | 7404 | /SHOT, /K, J (three gates per player: L 9→8, 13→12, 3→4; R 11→10, 5→6, 1→2) | ✔ |
| H10 | 74157 | gun state mux A–D | ✔ |
| E9 | 7420 | bullet end condition (shared) | ✔ |
| E10 | 7400 | bullet end (L gate 4, R gate 1); shot output (gate 3, pins 8–10) | ✔ |
| F12 | 7408 | M(L), M(R), /RST①, /RST | ✔ |
| F13 | 7427 | round reset NOR (gate 1, pins 1, 2, 13 → 12) | ✔ |
| D8 | 7408 | gunmen overlap (gate 3); connector ㊵ (gate 4). Gates 1, 2 are not on this sheet | ✔ |
| C5 | 7410 | gate 1: inverter for ㊵ (gates 2, 3 are on WNR00002) | ✔ |
| K1 | 7420 | mixer: body parts | ✔ |
| K2 | 7410 | mixer: rows, foot | ✔ |
| J2 | 7430 | mixer: lower parts | ✔ |
| J3 | 7400 | mixer: 4HC, 8HC gates (all four gates) | ✔ |
| J1 | 7408 | shot output ㊲ (gate 1); mixer sync gating (gates 2, 3). Gate 4 is not on this sheet | ✔ |
| I5 | 7420 | gate 1: bullets to the mixer (gate 2 is on WNR00002) | ✔ |

## 1. Trigger

*Crops q01 (L), box 300,600–5200,2400; q06 (R), box 300,6900–7500,9000; d04, box
2500,700–3300,1500; d05, box 2500,7200–3100,7700.*

![Trigger L](crops/WNR00004/q01_trigger_l.png)

![Trigger R](crops/WNR00004/q06_trigger_r.png)

| Net | Connections | Conf. |
|---|---|---|
| TRIG_L | H12 latch 4: R̄ 14 = ㉝, S̄ 15 = ㉟, Q 13; 0.1 µF to GND. Each pin: 100 Ω series, 1 kΩ pull-up, 0.1 µF to GND | ✔ |
| TRIG_R | H12 latch 2: R̄ 5 = ㉞, S̄ 6 = ㊱, Q 7; 0.1 µF to GND | ✔ |
| rest contact | the switch symbols are drawn resting on ㉝ / ㉞ (R̄), so TRIG is low at rest and rises when the trigger is pulled | ✔ as drawn |
| F10 (L) | 74121: B 5 = TRIG_L, A1 3 = A2 4 = **/G-ON**, Rext/Cext 11 = 33 kΩ to Vcc, Cext 10–11 = 0.1 µF; Q 6, /Q 1 | ✔ |
| G10 (R) | the same, B 5 = TRIG_R, **33 kΩ** + 0.1 µF | ✔ |
| FIRE_L | F11 pin 3 = NAND(1 F10 Q, 2 LOCK_L) | ✔ |
| FIRE_R | F11 pin 11 = NAND(13 G10 Q, 12 LOCK_R) | ✔ |
| LOCK_L | F11 pin 6 = NOT(4 + 5 H(L)), 0.01 µF to GND | ✔ |
| LOCK_R | F11 pin 8 = NOT(9 + 10 H(R)), 0.01 µF to GND | ✔ |

- **Shot window:** each pull gives one 74121 pulse of 0.693 × 33 kΩ × 0.1 µF ≈ **2.3 ms** (about 36 lines). FIRE goes low at its start and closes itself: FIRE low sets the player's direction latches, so `H` rises and LOCK falls (corrected 2026-12-17). FIRE is low only for that loop's delay, which the 0.01 µF on LOCK sets: about a microsecond on the board, one clock (17 ns) in the model, which leaves the capacitor out (WNR00002 trace U8).
- **Lockout:** a new shot needs no bullet in flight (`H` low).
- **Game only:** the one-shot's A inputs must be low for B to trigger, so they take `/G-ON`, which is low during a game (playfield trace, G-ON latch).

### Shot output ㊲

*Crops r04, box 1100,2300–3000,3300; r05, r06, r07 (the route of E10 pins 9 and 10).*

![Shot output](crops/WNR00004/r04_shot_out_37.png)

| Net | Connections | Conf. |
|---|---|---|
| SHOT_ANY | E10 pin 8 = NAND(9 FIRE_L, 10 FIRE_R): high while either player's fire gate is open | ✔ |
| **㊲** | J1 pin 3 = AND(1 SHOT_ANY, 2 /HIT5) → connector ㊲ | ✔ |

- **What it does:** ㊲ pulses high once for each accepted shot, except during a hit sequence. The pulse is as short as FIRE's low (above): not the 2.3 ms shot window, as this note said until 2026-12-17. The sound board's IC6 takes only its rising edge (WNR00001 trace, pin 10).
- **Where it goes:** off this board; most likely the gunshot sound on WNR00001, not checked here.
- **The wires:** E10 pin 9 runs up and right to the FIRE_L line (F11 pin 3) above the UP switch (r05); pin 10 runs down the left edge of the sheet and right to the FIRE_R line, F11 pin 11 (r06, r07).

## 2. Gun switch, direction latches, SHOT

*Crops q02 (L), box 2000,1900–6200,5600; q03, box 3500,700–8500,3200; d01, box
4500,4600–5800,5500; q07 (R), box 2000,8000–6200,12800.*

![Gun switch L](crops/WNR00004/q02_gun_switch_l.png)

![Latches L](crops/WNR00004/q03_latches_l.png)

![DOWN latch L](crops/WNR00004/d01_down_latch_l.png)

![Gun switch R](crops/WNR00004/q07_gun_switch_r.png)

The gun switch grounds one of three pins: ㉗ UP, ㉙ CENTER, ㉛ DOWN for L, and ㉘, ㉚, ㉜
for R. Each pin has 100 Ω in series, a 1 kΩ pull-up and 0.1 µF to GND. A pin reads
low when its position is selected: `/UP_L` etc.

| Net (L; R in brackets) | Connections | Conf. |
|---|---|---|
| **SHOT_L** (SHOT_R) | H11 latch 4: S̄ 15 = F10 /Q, R̄ 14 = RND_RST, Q 13 (H11 latch 2: S̄ 6 = G10 /Q, R̄ 5 = RND_RST, Q 7) | ✔ |
| /SHOT_L (/SHOT_R) | H9 pin 8 = NOT(9) (H9 pin 10 = NOT(11)) | ✔ |
| set UP | G12 pin 8 = OR(10 FIRE_L, 9 /UP_L) (G11 pin 8 = OR(10 FIRE_R, 9 /UP_R)) | ✔ |
| set CENTER | G12 pin 11 = OR(12 FIRE_L, 13 /CENTER_L) (G11 pin 11 = OR(12, 13)) | ✔ |
| set DOWN | G13 pin 11 = OR(13 FIRE_L, 12 /DOWN_L) (G13 pin 8 = OR(9 FIRE_R, 10 /DOWN_R)) | ✔ |
| **UP_Q** | H12 latch 3: R̄ 10 = set UP, S̄1 11 = RND_RST, S̄2 12 = M(L); Q 9 (H11 latch 3, same pins) | ✔ |
| **CENTER_Q** | H12 latch 1: R̄ 1 = set CENTER, S̄1 2 = RND_RST, S̄2 3 = M(L); Q 4 (H11 latch 1) | ✔ |
| **DOWN_Q** | I12 pin 12 = NAND(1 + 2 set DOWN, 13 DOWN_Q); DOWN_Q = I12 pin 8 = NAND(11 I12-12, 9 RND_RST, 10 M(L)) (I11, same pins, M(R)) | ✔ |
| **H(L)** (H(R)) | I12 pin 6 = NAND(5 UP_Q, 4 CENTER_Q, 3 DOWN_Q) (I11 pin 6) | ✔ |
| GUN_UP_L | G12 pin 6 = OR(5 /UP_L, 4 /SHOT_L) (G11 pin 6) | ✔ |
| GUN_CTR_L | G12 pin 3 = OR(1 /CENTER_L, 2 /SHOT_L) (G11 pin 3) | ✔ |
| GUN_DN_L | G13 pin 3 = OR(2 /DOWN_L, 1 /SHOT_L) (G13 pin 6 = OR(5, 4)) | ✔ |

### Firing and the bullet in flight

1. **Ready:** each direction latch's Q rests high: set by the round reset (`RND_RST`, F13 pin 12, section 5) or by `M` (bullet end).
2. **Fire:** a shot pulls the latch of the switch position low.
3. **In flight:** `H` goes high, the start signal for the bullet on WNR00002. It stays high until `M` ends the bullet.

### The gun pose

- **Drawing the gun:** the first shot sets SHOT. Only the round reset (`RND_RST`) clears it: the end of each hit sequence, a gunmen overlap, or the end of the game ([section 5](#5-bullet-end-and-round-reset)). So after the first shot the gun stays drawn for the rest of the round.
- **Following the switch:** while SHOT is set, GUN_UP / GUN_CTR / GUN_DN follow the switch live (low = that pose).

## 3. Gun state mux

*Crop d06, box 8900,2200–10400,4800; q04.*

![H10](crops/WNR00004/d06_h10.png)

| Net | Connections | Conf. |
|---|---|---|
| H10 select | pin 1 (S) = /COMP WINDOW(L) (label with overbar); pin 15 (G) = GND | ✔ |
| H10 A inputs (L) | 1A 2 = GUN_UP_L, 2A 5 = GUN_CTR_L, 3A 11 = GUN_DN_L, 4A 14 = SHOT_L | ✔ |
| H10 B inputs (R) | 1B 3 = GUN_UP_R, 2B 6 = GUN_CTR_R, 3B 10 = GUN_DN_R, 4B 13 = SHOT_R | ✔ (each wire followed in pass 2, r10) |
| **A**, **B**, **C**, **D** | 1Y 4, 2Y 7, 3Y 9, 4Y 12 → WNR00003 gun matrix (gunman part 1) | ✔ |

The mux sends the drawn gunman's gun state: A = up, B = level, C = down (each active
low), and D = SHOT (high once the gun is out). This matches part 1, where state A
gates the rising gun rows, B the level ones and C the falling ones.

## 4. Bullet direction K, J and the rock deflection

*Crops q04 (L), box 5000,2800–10600,5600; q08 (R), box 5000,8800–10600,10800.*

![Rock and mux L](crops/WNR00004/q04_rock_mux_l.png)

![Rock R](crops/WNR00004/q08_rock_r.png)

| Net (L; R in brackets) | Connections | Conf. |
|---|---|---|
| ROCK_HIT | I13 pin 6 = NAND(4 ROCKS, 5 BULLET(L)) (I10 pin 6 = NAND(4 ROCKS, 5 BULLET(R))) | ✔ |
| ROCK_EN | I13 pin 3 = NOT(1 + 2 CENTER_Q) (I10 pin 3) | ✔ |
| DEFL | I13 pin 8 = NAND(9 ROCK_HIT, 10 DEFL_N); DEFL_N = I13 pin 11 = NAND(13 DEFL, 12 ROCK_EN) (I10 pins 8, 11) | ✔ |
| **K(L)** | I9 pin 3 = XOR(2 CENTER_Q, 1 DEFL); /K(L) = H9 pin 12 = NOT(13). The H9 pin 12 label shows no overbar of its own (its wire runs just above it, r13); the gate makes it /K(L), like the R side's labelled /K(R) | ✔ |
| **/J(L)** | I9 pin 11 = XOR(13 UP_Q, 12 DEFL_N); J(L) = H9 pin 4 = NOT(3) | ✔ |
| **K(R)**, /K(R) | I9 pin 6 = XOR(4 CENTER_Q, 5 DEFL); H9 pin 6 = NOT(5) | ✔ |
| **/J(R)**, J(R) | I9 pin 8 = XOR(10 UP_Q, 9 DEFL_N); H9 pin 2 = NOT(1) | ✔ |

With no rock contact (DEFL = 0, DEFL_N = 1):

| Shot | UP_Q | CENTER_Q | K | J | Bullet (WNR00002) |
|---|---|---|---|---|---|
| UP | 0 | 1 | 1 | 0 | rises 3 lines per frame |
| CENTER | 1 | 0 | 0 | 1 | level |
| DOWN | 1 | 1 | 1 | 1 | falls 3 lines per frame |

- **Level shots:** only these (CENTER_Q low) let the deflection latch hold. The first contact with a rock pixel sets DEFL, which turns (K, J) into (1, 0), so the bullet rises from then on.
- **Diagonal shots:** DEFL just follows ROCK_HIT for the moment of contact. Their bounce off rocks is on WNR00002 (the G9 / H8 toggle).

## 5. Bullet end and round reset

*Crops q05, box 1500,5200–6800,7200; d02, box 3300,5800–4700,6400; d03, box
1900,5350–3200,6000.*

![Reset](crops/WNR00004/q05_reset.png)

![F13](crops/WNR00004/d02_f13.png) ![E9](crops/WNR00004/d03_e9.png)

| Net | Connections | Conf. |
|---|---|---|
| END_COND | E9 pin 6 = NAND(1 /H-BL, 5 /CACTUS, 4 /HIT5, 2 /256V): high in H blank, on a cactus pixel, during a hit sequence, or on lines 256–261 | ✔ |
| END_L | E10 pin 11 = NAND(13 END_COND, 12 BULLET(L)) | ✔ |
| END_R | E10 pin 3 = NAND(2 END_COND, 1 BULLET(R)) | ✔ |
| **M(L)** | F12 pin 11 = AND(13 END_L, 12 /G-ON PULSE) → H12 pins 12, 3; I12 pin 10; WNR00002 (bullet bounce clear) | ✔ |
| **M(R)** | F12 pin 3 = AND(1 END_R, 2 /G-ON PULSE) → H11 pins 12, 3; I11 pin 10; WNR00002 | ✔ |
| GM_OVERLAP | D8 pin 8 = AND(9 G-MAN(L), 10 G-MAN(R)) | ✔ |
| RND_RST | F13 pin 12 = NOR(1 /G-ON, 13 GM_OVERLAP, 2 HIT3) | ✔ |
| RND_RST | F13 pin 12 also runs straight to the direction and SHOT latches of both players on this sheet (H12, H11 reset pins, I12 / I11 pin 9), not through F12 (r08) | ✔ |
| **/RST①** | F12 pin 8 = AND(9 + 10 RND_RST): leaves the sheet only (WNR00002's movement latches) | ✔ |
| **/RST** | F12 pin 6 = AND(5 /G-ON PULSE, 4 RND_RST): WNR00002 positions and facing, WNR00003 cactus latches | ✔ |
| ㊵ | D8 pin 11 = AND(12 C5 pin 12, 13 HIT6); C5 pin 12 = NAND(1, 2, 13 = GM_OVERLAP) | ✔ |

- **Bullet end:** a bullet ends when its pixel meets the left or right blank, a cactus, or the bottom lines, or when a hit sequence starts.
- **Round reset:** `RND_RST`, `/RST①` and `/RST` pulse low for:
  - the HIT3 pulse at the end of every hit sequence (WNR00002);
  - **the two gunmen touching**;
  - the whole time no game is on.

  `/RST` also pulses on the game-start pulse. A round therefore restarts from the start positions after each kill or collision.

## 6. Video composite

*Crops v01, box 11500,2100–14500,4000; v02, box 13900,2100–16200,5600; d07, box
12300,3250–13300,3850.*

![Mixer logic](crops/WNR00004/v01_mix_logic.png)

![Mixer network](crops/WNR00004/v02_mix_network.png)

`N(p)` is gunman part 1's O5 output on pin p, low on one gunman line: pins 2, 3, 8–11
are lines 1, 2, 7–10, and pins 16, 17 are lines 14, 15. `G1`–`G3` are the gun-tip rows,
and `4HC`, `8HC` the drawn gunman's (facing-corrected) H bits.

| Net | Connections | Conf. |
|---|---|---|
| ROWS_7_9 | K2 pin 12 = NAND(13 N8, 2 N9, 1 N10) | ✔ |
| R_ROWS | K2 pin 6 = NAND(3 ROWS_7_9, 4 + 5 G-MAN(R)) | ✔ |
| BODY_ROWS | K1 pin 6 = NAND(4 N2, 5 N3, 1 R_ROWS, 2 N11) | ✔ |
| **DIM_BODY** | K1 pin 8 = NAND(12 G-MAN(C), 13 G-MAN BODY, 9 + 10 BODY_ROWS); 330 pF to GND | ✔ |
| J3 gates | J3 pin 11 = NOT(12 + 13 N11); J3 pin 8 = NAND(9 4HC, 10 J3-11); J3 pin 3 = NOT(1 + 2 G3); J3 pin 6 = NAND(5 8HC, 4 J3-3) | ✔ |
| LOW_PARTS | J2 pin 8 = NAND(3 N16, 2 N17, 11 + 12 J3-8, 4 G1, 1 G2, 6 + 5 J3-6) | ✔ |
| **DIM_FOOT** | K2 pin 8 = NAND(11 G-MAN(C), 9 LOW_PARTS, 10 G-MAN FOOT); 330 pF to GND; G-MAN FOOT = WNR00003 M1 pin 10 | ✔ |
| MIX_1 | J1 pin 6 = AND(4 DIM_BODY, 5 /COMP SYNC (R)) → 270 Ω | ✔ |
| MIX_2 | J1 pin 8 = AND(9 DIM_FOOT, 10 /COMP SYNC (R)) → 270 Ω | ✔ |
| BULLETS | I5 pin 6 = NAND(1 + 2 /BULLET(R), 4 + 5 /BULLET(L)) → 470 Ω | ✔ |
| mix node | MIX_1 270 Ω, MIX_2 270 Ω, G-MAN(L) OUT 1 kΩ, G-MAN(R) OUT 1 kΩ, ROCKS OUT 1.8 kΩ, /SCORE & CACTUS OUT 1 kΩ, BULLETS 470 Ω, /COMP SYNC 330 Ω → + of 4.7 µF → ㊳ | ✔ |

No load resistor is drawn at the mix node or at ㊳; the monitor's input sets the DC
level after the capacitor.

### Levels from the drawing

The node is a conductance-weighted average of the TTL outputs. With an unloaded node,
V_OH = 3.4 V and V_OL = 0.2 V (both parameters, U7):

| Picture | Outputs high | Node voltage |
|---|---|---|
| sync tip | none (all are gated by /COMP SYNC except ROCKS OUT and BULLETS, which are low in blank) | 0.20 V |
| background | MIX_1, MIX_2, /SCORE & CACTUS OUT, /COMP SYNC | 2.47 V |
| score digit or cactus | background − /SCORE & CACTUS OUT | 2.27 V |
| rock | background + ROCKS OUT | 2.58 V |
| bullet | background + BULLETS | 2.89 V |
| gunman pixel | background + G-MAN OUT | 2.67 V |
| gunman pixel in a dimmed part | as above − one MIX | 1.93 V |
| gunman pixel, both MIX low | as above − both | 1.20 V |

So the background sits well above sync, score and cacti a step below it, and gunman
parts selected by DIM_BODY / DIM_FOOT far below. During a hit, part 1's L2 XOR with
HITx7 inverts the hit gunman's `G-MAN OUT`. The screenshots show a grey background
with black and white figures. Matching the drawn levels to them is the "tune against
screenshots" step of the bullet work; every level the scan does not settle becomes a
parameter.

## Interfaces

**In:**

| Signal | Source |
|---|---|
| /G-ON, /G-ON PULSE | playfield trace (G-ON latch) |
| /H-BL, /256V | timing chain |
| ROCKS, /CACTUS | playfield trace |
| /COMP WINDOW(L), G-MAN(L), G-MAN(R), G-MAN(C), G-MAN BODY, N(p), G1–G3, 4HC, 8HC, G-MAN(L/R) OUT | gunman part 1 (WNR00003) |
| G-MAN FOOT | gunman part 1 (WNR00003): M1 pin 10, labelled on the sheet (g14) |
| ROCKS OUT, /SCORE & CACTUS OUT | playfield trace |
| BULLET(L/R), /BULLET(L/R), HIT3, /HIT5, HIT6 | [WNR00002 bullets and hits](WNR00002_BULLET_HIT_TRACE.md) (/HIT5 also at J1 pin 2) |
| /COMP SYNC, /COMP SYNC (R) | timing chain |
| ㉗–㊱ | gun switches and triggers |

**Out:**

| Signal | Destination |
|---|---|
| A, B, C, D | gunman part 1 (gun matrix) |
| H(L), H(R), K(L/R), /K(L/R), J(L/R), /J(L/R), M(L), M(R) | WNR00002 bullets |
| /RST, /RST① | WNR00002 position, WNR00003 cactus latches |
| ㊳ | composite video to the monitor (second digit uncertain, U12) |
| ㊲ | shot signal, off-board (destination not checked) |
| ㊵ | off-board (not followed here) |

## Independent review log

### Pass 2, 2026-11-29

A second, independent reading of the scan: every net-table row, pin, label and
confidence mark of this file, read from the scan before comparing with the rows. No
HDL or simulation was used. New crops are native scan pixels (`r` ids, in
[`crops/WNR00004/`](crops/WNR00004/); r07 is scaled to show a long route).

**Corrections**

| Item | Read before | The scan shows | Crop | Behaviour |
|---|---|---|---|---|
| Shot output ㊲ (new) | not traced | E10 pin 8 = NAND(9 FIRE_L, 10 FIRE_R); J1 pin 3 = AND(1 E10-8, 2 /HIT5) → connector ㊲, in the top left corner of the sheet | r04–r07 | **adds** an output and uses E10 gate 3 and J1 gate 1. Existing logic unchanged |
| Latch resets | /RST① (F12 pin 8) | the reset pins of H12, H11, I12, I11 hang on F13 pin 12 directly: the F13 output wire runs up to them and down to the R latches; F12 pins 9/10 and 4 are branches off it | r08 | none: F12 pin 8 = AND(x, x) = x, one gate delay apart. Named RND_RST in the rows |
| /RST① destination | latches here + WNR00002 | off-sheet only | r08 | none |
| H10 B inputs | ~ | ✔ GUN_UP_R → 1B 3, GUN_CTR_R → 2B 6 (it runs around the K/J box), GUN_DN_R → 3B 10, SHOT_R → 4B 13 | r10 | none |

**Settled**

| Item | Before | Now | Crop |
|---|---|---|---|
| U3: G-ON at the 74121s | ~ /G-ON | ✔ /G-ON on both players: the overbar is a second line above the letters, longer than the label and separate from the arrowed wire | r01, r02 |
| U4: G10 resistor | 33 or 39 kΩ | ✔ 33 kΩ: both digits have the two bumps of this hand's 3 (compare F10's label) | r03 |
| U6 | resolved | G-MAN FOOT = WNR00003 M1 pin 10 (first review), kept | – |
| Trigger rest contact | ~ | ✔ as drawn: both switch levers rest on ㉝ / ㉞ (R̄) | q01, q06 |
| E9 labels | ✔ | confirmed all four overbars: /H-BL, /CACTUS (the bar is the line between H-BL and CACTUS), /HIT5, /256V | r09 |
| HIT6 at D8 pin 13 | ✔ | no overbar (as on WNR00002) | r11 |

Everything else matched the scan as written: the 74279 pin roles (the S̄ input is
on the gate whose output is Q, on every latch), the G12 / G11 / G13 gun-switch gates,
the I12 / I11 DOWN latches, the I13 / I10 deflection latches, I9 and H9, the
connector numbers ㉗–㊱, the mixer gates K1, K2, J2, J3, J1, I5 and every resistor and
capacitor value of the mix network.

**Board-wide pin audit (2026-11-29): U5 settled.** The four J3 gates drawn here are
J3's. The footsteps gate on WNR00003 is written "I3" (flat bars top and bottom, as this
draftsman's I; his J has a hooked foot), and I3 gate 2 (pins 4, 5, 6) is free on all three
sheets: WNR00002 uses I3 gates 3 and 4 only. Both are 7400s on the grid, so no logic
changes. The gunman trace now reads I3. Full audit: `docs/trace/INDEPENDENT_REVIEW.md`,
second section (branch `review/trace-pass-2`).

## Unresolved

| # | What | Crop | Alternatives | Effect |
|---|---|---|---|---|
| U6 | Resolved: `G-MAN FOOT` is WNR00003 M1 pin 10, labelled on the sheet (gunman trace, g14; independent review 2026-11-28) | v01, g14 | – | – |
| U7 | Mixer levels: TTL output levels under load, the monitor's input impedance and clamp | v02 | parameters, tuned against the screenshots | picture levels |
| U12 | The video output connector: `3` then a looped glyph, read ㊳ | r12 | ㊳ or ㊴ (㊲ is the shot output, ㊵ the D8 output) | connector pin only |

(U1, U2 and U8–U10 are in the WNR00002 trace.)

## Review checklist

- [x] Parts check: verified in pass 2; the J3 clash (U5) settled by the board-wide audit
- [x] Trigger and one-shot (section 1), including the shot output ㊲ (pass 2)
- [x] Gun switch, direction latches, SHOT (section 2) (pass 2)
- [x] Gun state mux (section 3) (pass 2)
- [x] K, J and rock deflection (section 4) (pass 2)
- [x] Bullet end and round reset (section 5) (pass 2)
- [ ] Video composite (section 6): wiring and values verified in pass 2; U7 (levels) and U12 (connector digit) open
- [x] U5 (settled by the board-wide audit)
- [ ] U7, U12 (U3, U4 settled in pass 2; U6 resolved earlier)
