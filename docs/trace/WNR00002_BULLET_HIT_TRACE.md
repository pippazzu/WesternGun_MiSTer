# WNR00002 – Main PCB, bullets and hits: trace

| | |
|---|---|
| **Board** | Main PCB, Taito G-92 *Western Gun*, drawing WNR00002 (配線図-A, issue stamp 53.7.26) |
| **Section** | Left half: "BULLET GENERATOR (R)" and "BULLET GENERATOR (L)"; top right: "HIT" |
| **Sources** | sheet WNR00002, sheet WNN0001A (chip grid) |
| **Status** | Draft. Independent review pass 2 (2026-11-29) checked every row against the scan: see the [review log](#independent-review-log). Open: U1, U2 (pin 6 only), U8, U11. The trigger, bullet direction, round reset and mixer are in [`WNR00004_TRACE.md`](WNR00004_TRACE.md). |

Each bullet is drawn like a gunman, with a free-running counter pair that reloads a
preset ([gunman position trace](WNR00002_POSITION_TRACE.md), on its own branch). The
differences:

- **Start:** the counters are held cleared until the shot starts. They start at the
  first gun-tip pixel of the shooting gunman, so the bullet leaves the gun.
- **Size:** the bullet is drawn where both counters are at 0, which makes it 2 pixels × 1 line.
- **Horizontal:** it moves a few pixels per frame (nominally about 4, see the step pulse and U11), in the direction the gunman faced when it fired.
- **Vertical:** 3 lines per frame up or down, or level, as set by WNR00004's `K` and `J`.
- **Bounce:** a toggle flips the vertical direction when the bullet meets a rock.

The hit section is four 74121 one-shots:

- **First phase:** bullet × gunman starts a 0.75 s phase. The gunman flashes and the hit is scored.
- **Second phase:** follows for 1.07 s and inverts the hit gunman's output.
- **Round end:** a short `HIT3` pulse at the end steps the hit counter and resets the round.

## How to review this trace

1. Open each crop next to its section. Every crop is in
   [`crops/WNR00002_BULLET_HIT/`](crops/WNR00002_BULLET_HIT/); boxes are in pixels of
   the full-resolution scan (19848 × 14031).
2. Confidence: **✔** clear · **~** probable (inference written next to it) · **?**
   uncertain (see [Unresolved](#unresolved)).
3. Tick the [review checklist](#review-checklist).

Names in `CAPS_WITH_UNDERSCORES` are given by this trace; a leading `/` means the
sheet draws an overbar.

![Bullet generators](crops/WNR00002_BULLET_HIT/b00_overview.png)

*b00 – box 600,4300–8600,13700.*

## Parts check

*Crops l01 (WNN0001A box 1300,3700–8600,7500) and l02 (box 1300,900–8600,3700).*

![Grid rows C–I](crops/WNR00002_BULLET_HIT/l01_grid_rows_c_i.png)

Every designator matches its grid type, and every gate is used once across this
sheet and WNR00004.

| Sheet (R / L) | Grid type | Use | Conf. |
|---|---|---|---|
| G9 / H8 | 7474 | bounce sample (FF2) and toggle (FF1) | ✔ |
| I8 | 7400 | bounce strobe (shared), K·J (R gate 3, L gate 2), /2HC (shared) | ✔ |
| G8 | 7486 | V preset XORs (R gates 2, 1; L gates 3, 4) | ✔ |
| G7, G6 / F7, F6 | 74161 | bullet V counter (low, high nibble) | ✔ |
| F5 | 7400 | V reload (R gate 1, L gate 4); V window (R gate 2, L gate 3) | ✔ |
| H6 | 7425 | V window, high nibble = 0 | ✔ |
| H7 | 7427 | V window, QB–QD of the low nibble = 0 | ✔ |
| D6, D5 / E7, D7 | 74161 | bullet H counter | ✔ |
| C6 | 74107 | H counter bit 8 (R FF1, L FF2) | ✔ |
| C5 | 7410 | H reload (R gate 2, L gate 3) | ✔ |
| E5 / E6 | 7425 | H window decode (R uses both E5 gates, L both E6 gates; the two players use the gates the other way round, see section 3) | ✔ |
| E4 | 7400 | H window (R gate 1, L gate 4); /BULLET (R gate 3, L gate 2) | ✔ |
| F4 | 7425 | BULLET (R gate 1, L gate 2) | ✔ |
| E8 | 7402 | H preset B (R gate 4, L gate 3) | ✔ |
| F8 | 7474 | facing at launch (R FF1, L FF2). The L flip-flop's designator is written like `E8`/`L8` (r08), but E8 is a 7402 by the grid and the pins (D 12, CLK 11, /PR 10, /CLR 13, Q 9) are those of a 7474's second flip-flop, so it is F8 FF2 | ✔ |
| F9 | 74107 | frame step (R FF1, L FF2) | ✔ |
| I5 | 7420 | gun-tip column (gate 2, shared) | ✔ |
| I6 | 7427 | gun tip in window (R gate 2, L gate 3) | ✔ |
| I7 | 7474 | bullet run (R FF1, L FF2) | ✔ |
| H2, H1, I2, I1 | 74121 | hit one-shots | ✔ |
| I4 | 74107 | flash toggle (FF2). FF1 is the timing chain's 256V stage (Q 3 = 256V, /Q 2 = /256V) | ✔ |
| H3 | 7402 | FLASH(L), FLASH(R), HIT4, HIT3 | ✔ |
| G1 | 7400 | hit sequencing | ✔ |

The gun-tip decode is shared by both players. The left player's sheet has an erased
copy of I5 next to its I6, and its I6 input comes from the right player's I5 line.

## 1. Bullet start

*Crops b05 (R), box 600,6800–3000,9300; b10 (L), box 500,10400–2800,12200.*

![Start R](crops/WNR00002_BULLET_HIT/b05_start_r.png)

![Start L](crops/WNR00002_BULLET_HIT/b10_start_l.png)

| Net | Connections | Conf. |
|---|---|---|
| /2HC | I8 pin 3 = NOT(1 + 2 2HC) | ✔ |
| /GUN_TIP_COL | I5 pin 8 = NAND(13 16HC, 12 8HC, 10 4HC, 9 /2HC): low on gunman columns 28 and 29 (facing-corrected) | ✔ |
| TIP_R | I6 pin 6 = NOR(4 /GUN, 5 /GUN_TIP_COL, 3 /COMP WINDOW(R)); 0.1 µF to GND | ✔ |
| TIP_L | I6 pin 8 = NOR(11 /GUN, 10 /GUN_TIP_COL, 9 /COMP WINDOW(L)); 0.1 µF to GND | ✔ |
| **RUN_R** | I7 FF1: D 2 = /CLR 1 = H(R), CLK 3 = TIP_R, /PR 4 = P; Q 5 = RUN_R, /Q 6 = /RUN_R | ✔ |
| **RUN_L** | I7 FF2: D 12 = /CLR 13 = H(L), CLK 11 = TIP_L, /PR 10 = P; Q 9, /Q 8 | ✔ |

- **Arming:** `H` (WNR00004: a direction is latched) releases I7.
- **Start:** RUN sets on the first rising edge of TIP, i.e. a gun pixel in the gun-tip columns of that player's gunman.
- **While RUN is low:** both bullet counters are held cleared.
- **End:** `M` resets the direction latches, `H` falls, and RUN clears.
- **Delay:** the 0.1 µF on I6's output slows the edge (U8).

## 2. Vertical counter, preset and bounce

*Crops b01, box 700,4400–5800,7200; b02, box 2400,4500–7200,7000; b03, box
2700,6650–6200,7550; b04, box 3700,6200–5700,7000; d01–d03; b08 (L).*

![Bounce R](crops/WNR00002_BULLET_HIT/b01_bounce_r.png)

![V counter R](crops/WNR00002_BULLET_HIT/b02_v_counter_r.png)

![V window R](crops/WNR00002_BULLET_HIT/b03_v_window_r.png)

![V load gate R](crops/WNR00002_BULLET_HIT/b04_v_load_gate_r.png)

![Bounce label](crops/WNR00002_BULLET_HIT/d01_label_bounce.png) ![K J labels](crops/WNR00002_BULLET_HIT/d02_label_kj.png) ![G7 enables](crops/WNR00002_BULLET_HIT/d03_g7_enables.png)

| Net (R; L in brackets) | Connections | Conf. |
|---|---|---|
| ROCK_SAMPLE | I8 pin 11 = NAND(12 `?V`, 13 ROCKS), shared by both players | ✔ / ? U1 label |
| BNC_SAMP_R | G9 FF2: D 12 = ROCK_SAMPLE, CLK 11 = BULLET(R), /PR 10 = /CLR 13 = P; /Q 8 (H8 FF2, CLK 11 = BULLET(L)) | ✔ |
| **BOUNCE_R** | G9 FF1: CLK 3 = G9 /Q 8, D 2 = /Q 6 (toggle), /CLR 1 = M(R), /PR 4 = P; Q 5 (H8 FF1, /CLR 1 = M(L)) | ✔ |
| KJ_R | I8 pin 8 = NAND(9 K(R), 10 J(R)) (I8 pin 6 = NAND(5 K(L), 4 J(L))) | ✔ |
| preset A | G7 pin 3 = /K(R) (F7 pin 3 = /K(L)) | ✔ |
| preset B | G7 pin 4 = G8 pin 6 = XOR(5 KJ_R, 4 BOUNCE_R) (F7 pin 4 = G8 pin 8) | ✔ |
| preset C | G7 pin 5 = G8 pin 3 = XOR(1 /J(R), 2 BOUNCE_R) (F7 pin 5 = G8 pin 11) | ✔ |
| G7 | D 6 = P, ENT 10 = /V-BL, ENP 7 = P; CLK 2 = H-BL; /CLR 1 = RUN_R; /LD 9 = V_LOAD (F7 the same) | ✔ ENT 10 = /V-BL; ~ D 6 = P (U2) |
| G6 | A–D 3–6 = P, ENT 10 = P, ENP 7 = G7 RCO; CLK 2 = H-BL; /CLR 1 = RUN_R; /LD 9 = V_LOAD | ✔ |
| V_LOW_ZERO | H7 pin 8 = NOR(9, 10, 11 = G7 QD, QC, QB) (H7 pin 6 = NOR(5, 4, 3)) | ✔ |
| V_HIGH_ZERO | H6 pin 6 = NOR(5, 4, 2, 1 = G6 QD, QC, QB, QA) (H6 pin 8) | ✔ |
| **V_LOAD** | F5 pin 3 = NAND(2 G6 RCO, 1 V_LOW_ZERO) → G7, G6 pin 9 (F5 pin 11 = NAND(12, 13)) | ✔ |
| V_WIN_N | F5 pin 6 = NAND(4 V_HIGH_ZERO, 5 V_LOW_ZERO) (F5 pin 8 = NAND(9, 10)) | ✔ |

### Reload and period

The counter reloads at count 240 (high nibble 15, low nibble 0). It loads high
nibble 15 and low nibble `1 C B A` = p (8–15), then counts on through 255 and 0.
That gives a period of 257 − p lines, counting only unblanked lines (ENT = /V-BL):

| Shot (K, J) | BOUNCE | A B C | p | Period | Vertical motion |
|---|---|---|---|---|---|
| level (0, 1) | 0 | 1 1 0 | 11 | **246** = one frame | none |
| up (1, 0) | 0 | 0 1 1 | 14 | 243 | 3 lines up per frame |
| down (1, 1) | 0 | 0 0 0 | 8 | 249 | 3 lines down per frame |
| up (1, 0) | 1 | 0 0 0 | 8 | 249 | down: bounced |
| down (1, 1) | 1 | 0 1 1 | 14 | 243 | up: bounced |

Only ENT = /V-BL gives the level shot a period of exactly one frame, which supports U2.

### Bounce

- **Trigger:** BOUNCE toggles when a bullet pixel samples ROCK_SAMPLE low, i.e. the bullet sits on a rock pixel while `?V` is high.
- **Clear:** `M` clears it when the bullet ends.
- **Level shots:** BOUNCE also flips B and C for them (p = 13, rising 2 lines per frame), but on WNR00004 a level shot that touches a rock already becomes an up shot.

## 3. Horizontal counter, preset and frame step

*Crops b06 (R), box 2000,7600–7400,10200; b09 (L), box 1500,11000–7200,13600.*

![H counter R](crops/WNR00002_BULLET_HIT/b06_h_counter_r.png)

![Bullet L bottom](crops/WNR00002_BULLET_HIT/b09_bullet_l_bottom.png)

| Net (R; L in brackets) | Connections | Conf. |
|---|---|---|
| D6 (E7) | A 3 = BSTEP_R, B 4 = BDIR_R, C 5 = GND, D 6 = P; ENP 7 = ENT 10 = P; CLK 2 = CLK; /CLR 1 = RUN_R; /LD 9 = H_LOAD | ✔ |
| D5 (D7) | A 3 = B 4 = P, C 5 = D 6 = GND; ENP 7 = D6 RCO, ENT 10 = P; CLK, /CLR, /LD as D6 | ✔ |
| C6 FF1 (FF2) | J 1 = K 4 = P; CLK 12 = D5 RCO; /CLR 13 = RUN_R; Q 3, /Q 2 (J 8, K 11, CLK 9, /CLR 10, Q 5, /Q 6) | ✔ |
| **H_LOAD** | C5 pin 6 = NAND(5 D6 RCO, 4 C6 /Q, 3 D5 RCO) → D6, D5 pin 9 (L: C5 pin 8 = NAND(11 E7 RCO, 9 D7 RCO, 10 C6 /Q 6)) | ✔ |
| H_ZERO_A | E5 pin 6 = NOR(2 D5 QA, 5 D6 QB, 4 D6 QC, 1 D6 QD); strobe 3 = P (L: E6 pin 8 = NOR(13 D7 QA, 12, 10, 9 = E7 QB, QC, QD); strobe 11 = P) | ✔ |
| H_ZERO_B | E5 pin 8 = NOR(13 C6 Q, 12 D5 QB, 10 D5 QC, 9 D5 QD); strobe 11 = P (L: E6 pin 6 = NOR(2 C6 Q 5, 1 D7 QB, 4 D7 QC, 5 D7 QD); strobe 3 = P) | ✔ |
| H_WIN_N | E4 pin 3 = NAND(1 H_ZERO_B, 2 H_ZERO_A) (L: E4 pin 11 = NAND(13 E6-6, 12 E6-8)) | ✔ |
| **BSTEP_R** | F9 FF1: J 1 = P, K 4 = GND, CLK 12 = /4V (4V rising), /CLR 13 = /V-RESET; Q 3 (F9 FF2: J 8, K 11, CLK 9, /CLR 10, Q 5) | ✔ |
| **FACE_AT_FIRE_R** | F8 FF1: D 2 = /E(R), CLK 3 = RUN_R (rising at launch), /PR 4 = /CLR 1 = P; Q 5 (F8 FF2: D 12 = /E(L), Q 9) | ✔ |
| **BDIR_R** | E8 pin 13 = NOR(12 BSTEP_R, 11 FACE_AT_FIRE_R) (E8 pin 10 = NOR(9, 8)) | ✔ |

### Reload and period

The counter reloads at count 255 (C6 = 0). The gunman's H counter reloads at 511
instead; reloading at 255 is what lets the bullet's count pass through 0 every line.
At the reload C6 toggles to 1, so the next count is 256 + 56 + x with
x = 2·BDIR + BSTEP. The counter then runs to 511, wraps to 0 and counts up to 255
again, so the period is 456 − x:

| State | BSTEP | BDIR | Period | Motion |
|---|---|---|---|---|
| between steps | 1 | 0 | **455** = one line | none |
| step, fired facing left (E = 1) | 0 | 1 | 454 | 1 pixel left per line |
| step, fired facing right (E = 0) | 0 | 0 | 456 | 1 pixel right per line |

- **Step pulse:** `/V-RESET` clears F9 and the first rising 4V edge sets it. The reset clears the V counter to 0, so the first 4V rise comes at line 4: BSTEP is low for nominally **4 lines** per frame, not 5 (the reset does not add a whole line, as the independent review found for the gunman's M10). How many H reloads fall inside that pulse, for each direction, still has to be counted at the pulse edges (U11). For comparison, the gunman's one-line pulse moves it 1 pixel per frame.
- **Window:** the H window is counts 0 and 1, 2 pixels wide.

## 4. Bullet output

*Crop b07, box 4000,6800–8400,8200.*

![Output R](crops/WNR00002_BULLET_HIT/b07_output_r.png)

| Net | Connections | Conf. |
|---|---|---|
| **BULLET(R)** | F4 pin 6 = NOR(5 V_WIN_N, 4 /RUN_R, 2 H_WIN_N, 1 G7 QA); strobe 3 = P | ✔ |
| **/BULLET(R)** | E4 pin 8 = NOT(9 + 10 BULLET(R)) | ✔ |
| **BULLET(L)**, **/BULLET(L)** | F4 pin 8 = NOR(13, 12, 10, 9); strobe 11 = P; E4 pin 6 = NOT(4 + 5) | ✔ |

The bullet is one line (V count 0, including G7 QA) by two pixels, drawn only while
RUN is set.

## 5. Hit detection, flash and round end

*Crops h01, box 10600,800–14600,4700; h02, box 13800,1600–19000,4400; h03, box
9800,900–11800,4400.*

![Hit one-shots](crops/WNR00002_BULLET_HIT/h01_hit_one_shots.png)

![Hit outputs](crops/WNR00002_BULLET_HIT/h02_hit_outputs.png)

![Flash clock](crops/WNR00002_BULLET_HIT/h03_flash_clock.png)

| Net | Connections | Conf. |
|---|---|---|
| H2 (L hit) | 74121: A1 3 = A2 4 = /BULLET(R), B 5 = G-MAN(L); 33 kΩ + 33 µF 25 V; Q 6 = **HITL1**, /Q 1 → H1 B 5, H3 pin 5 | ✔ |
| H1 | 74121: A1 3 = A2 4 = GND, B 5 = H2 /Q (fires at the end of H2); 33 kΩ + 47 µF 25 V; Q 6 = **HITL7**, /Q 1 → G1 pin 1 | ✔ |
| I2 (R hit) | A = /BULLET(L), B = G-MAN(R); 33 kΩ + 33 µF; Q 6 = **HITR1**, /Q 1 → I1 B 5, H3 pin 8 | ✔ |
| I1 | B = I2 /Q; 33 kΩ + 47 µF; Q 6 = **HITR7**, /Q 1 → G1 pin 2 | ✔ |
| FLASH_T | I4 FF2: J 8 = K 11 = /CLR 10 = P, CLK 9 = **/256V** (I4 FF1 /Q 2, labelled with an overbar; its falling edge is 256V rising, once per frame); Q 5 | ✔ |
| **FLASH(L)** | H3 pin 4 = NOR(6 FLASH_T, 5 H2 /Q) | ✔ |
| **FLASH(R)** | H3 pin 10 = NOR(8 I2 /Q, 9 FLASH_T) | ✔ |
| **HIT4** | H3 pin 1 = NOR(2 HITL1, 3 HITR1): low during a first phase | ✔ |
| PHASE2 | G1 pin 3 = NAND(1 H1 /Q, 2 I1 /Q): high during a second phase | ✔ |
| **HIT6** | G1 pin 11 = NOT(12 + 13 PHASE2); low during a second phase. No overbar on this sheet or at WNR00004's D8 (r11) | ✔ |
| **HIT3** | H3 pin 13 = NOR(11 = HIT6 through 270 Ω, 0.1 µF to GND; 12 PHASE2) | ✔ |
| **HIT5** | G1 pin 8 = NAND(10 HIT6, 9 HIT4): high during either phase; → connector ④ | ✔ |
| **/HIT5** | G1 pin 6 = NOT(4 + 5 HIT5) | ✔ |

### Durations (74121 t = 0.693 · R · C)

| One-shot | R, C | Duration |
|---|---|---|
| H2, I2 (first phase) | 33 kΩ, 33 µF | **0.75 s** (≈ 45 frames) |
| H1, I1 (second phase) | 33 kΩ, 47 µF | **1.07 s** (≈ 65 frames) |
| HIT3 pulse | 270 Ω, 0.1 µF: PHASE2 falls before the delayed HIT6 rises | of the order of RC = 27 µs (U8) |

### The kill sequence

1. **Hit:** a bullet pixel on the other gunman's pixel starts the first phase.
   - HITL1 (or HITR1) adds 2 to the shooter's score (playfield trace).
   - FLASH blanks the hit gunman on alternate frames.
   - HIT5 freezes both gunmen and ends bullets.
2. **Second phase:** HITx7 inverts the hit gunman's `G-MAN OUT` (gunman part 1, L2).
3. **Round end:** HIT3 pulses once. It clocks the hit counter C4 (rock layout, cactus set) and makes WNR00004 reset the round.

## Interfaces

**In:**

| Signal | Source |
|---|---|
| CLK, H-BL, /V-BL, /V-RESET, /4V, /256V | timing chain |
| ROCKS | playfield trace |
| 2HC, 4HC, 8HC, 16HC, /GUN, G-MAN(L/R), /COMP WINDOW(L/R) | gunman part 1 |
| /E(L), /E(R) | [gunman position trace](WNR00002_POSITION_TRACE.md) |
| H(L/R), K(L/R), /K(L/R), J(L/R), /J(L/R), M(L/R) | [WNR00004](WNR00004_TRACE.md) |

**Out:** BULLET(L/R), /BULLET(L/R) (hits, WNR00004 end and mixer, playfield cactus
hits); HITL1, HITR1 (score), HITL7, HITR7, FLASH(L/R) (gunman part 1); HIT3 (hit
counter, round reset); HIT4, HIT5, /HIT5, HIT6; connector ④.

## Independent review log

### Pass 2, 2026-11-29

A second, independent reading of the scan: every net-table row, pin, label and
confidence mark of this file, read from the scan before comparing with the rows. No
HDL or simulation was used. New crops are native scan pixels (`r` ids, in
[`crops/WNR00002_BULLET_HIT/`](crops/WNR00002_BULLET_HIT/)).

**Corrections**

| Item | Read before | The scan shows | Crop | Behaviour |
|---|---|---|---|---|
| FLASH_T clock (I4 FF2 pin 9) | 256V | **/256V**: the clock wire leaves the 256V stage's pin 2, labelled `256(V)` with an overbar clearly separate from the wire, and a dotted branch is labelled /256V as well | r09, r10 | **changes**: the flash flip-flop toggles when 256V rises instead of when it falls. Still once per frame, so the flash rate is unchanged; its phase moves by half a frame |
| Durations in the intro | 0.76 s, 1.08 s | 0.693 × 33 kΩ × 33 µF = 0.75 s, × 47 µF = 1.07 s, as in the durations table | – | none (text) |
| L H-window gates (E6) | "(E6)", same pins as E5 | L uses the E6 gates the other way round: E6 pin 6 = NOR(2 C6 Q, 1, 4, 5 = D7 QB–QD), E6 pin 8 = NOR(13 D7 QA, 12, 10, 9 = E7 QB–QD) | r07 | none (same function) |
| L flip-flop F8 FF2 | F8 | written like `E8`/`L8`; F8 by grid type and pins | r08 | none |
| I4 | flash toggle | FF2 only; FF1 is the timing chain's 256V stage | r09 | none (allocation) |

**Settled**

| Item | Before | Now | Crop |
|---|---|---|---|
| U9: C6 outputs | ~ C6 /Q to C5, Q to E5 | ✔ C6 Q 3 runs over the top of C6 to E5 pin 13; /Q 2 to C5 pin 4. C5 pin 5 = D6 RCO and pin 3 = D5 RCO (followed up to both RCO dots). L: C6 Q 5 to E6 pin 2, /Q 6 to C5 pin 10 | r06, r07 |
| H counter presets | ✔ | confirmed: D6 A = F9 Q (BSTEP), B = E8 pin 13 (BDIR), C = GND, D = P; D5 A = B = P, C = D = GND (the D dot sits on the C-to-ground line). L the same on E7 / D7 | r04, r05 |
| U10: HIT6 polarity | ~ | ✔ no overbar: the wire runs *under* the label on this sheet, and the D8 input on WNR00004 is also plain HIT6 | r11 |
| U2, pin 10 | ~ | ✔ ENT 10 = /V-BL on both players; only pin 6 stays open (narrowed U2) | r02, r03 |
| F8 D inputs | /E(R), /E(L) | ✔ both labels have an overbar separate from the wire | r12 |
| Bullet step pulse | 4 lines | consistent in every place in this file: F9 clocked by /4V (4V rising), J = P, K = GND, cleared by /V-RESET, output Q; nominally 4 lines (U11 keeps the reload count open) | b06 |

Everything else in sections 1–5 matched the scan as written: the I5/I6/I7 start
(including the shared I5 line and the erased copy), the G9/H8 bounce flip-flops, the
I8/G8 preset logic and its K / J / /J label assignment, the H6/H7/F5 V decode (H7
takes QB–QD, F4 takes QA), F4/E4 outputs, the hit one-shots, H3 and G1.

## Unresolved

| # | What | Crop | Alternatives | Effect |
|---|---|---|---|---|
| U1 | I8 pin 12's label, written like `7V` with a bar over the V (pass 2: the first glyph has a flat top stroke and a diagonal stem, the shape of this hand's 7) | d01, r01 | a V-counter strobe such as /1V or 8V; no `7V` exists | which lines a rock can bounce a bullet |
| U2 | G7 / F7 pin 6 only. Pass 2: pin 10 (ENT) is /V-BL in every reading (the line to pin 10 starts at a corner on the /V-BL wire); pin 7 is P. Pin 6 sits at the bottom of the /V-BL wire, but the P wire (with a dot at P) ends on that same wire, so one drawn segment must be a crossing. Same drawing on both players | r02, r03 | D 6 = P (the P wire has nowhere else to go; as read) or D 6 = /V-BL | only a reload that falls inside V blank: with D = /V-BL it loads low nibble `0 C B A` there. Normal play is unaffected |
| U8 | RC delays on gate outputs: I6 0.1 µF (bullet start), WNR00004 F11 0.01 µF, H12 Q 0.1 µF, HIT3 270 Ω / 0.1 µF | b05, h02 | depend on the TTL output stage; modelled as line or pixel counts with parameters | start point, pulse widths |
| U11 | Bullet H speed: the number of H reloads inside the nominally 4-line BSTEP pulse, for each direction and starting phase | b06; review crop [`REVIEW/bullet_h.png`](crops/REVIEW/bullet_h.png) | count the reloads at the pulse edges against the timing chain; don't assume exactly 4 pixels per frame | bullet H speed |

## Review checklist

- [x] Parts check (pass 2)
- [x] Bullet start (section 1) (pass 2)
- [ ] V counter, preset, bounce (section 2): every row verified in pass 2 except U1 (label) and U2 (pin 6)
- [x] H counter, preset, step (section 3) (pass 2; the H speed itself is U11)
- [x] Bullet output (section 4) (pass 2)
- [x] Hit one-shots, flash, HIT3–HIT6 and the durations (section 5) (pass 2)
- [ ] U1, U2, U8, U11 (U9, U10 settled in pass 2)
