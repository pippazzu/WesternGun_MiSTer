# WNR00002 – Main PCB, gunman position: trace (gunman part 2)

| | |
|---|---|
| **Board** | Main PCB, Taito G-92 *Western Gun*, drawing WNR00002 (配線図-A, issue stamp 53.7.26) |
| **Section** | Right half: joystick inputs, facing and walking flags, movement limits, "H-GUNMAN POSITION" and "V-GUNMAN POSITION" for both players |
| **Sources** | sheet WNR00002, sheet WNN0001A (chip grid, diode count) |
| **Status** | Checked row by row against the scan in the second independent review (2026-11-29, [log](#independent-review-log-pass-2-2026-11-29)). Three labels stay open (U1–U3), one timing check stays open (U4), and one designator is read by pin use (U5). Part 1 (gunman generation on WNR00003) is [`WNR00003_GUNMAN_TRACE.md`](WNR00003_GUNMAN_TRACE.md) on its own branch. |

Each gunman has a free-running position counter pair: a 9-bit H counter clocked by
`CLK` and an 8-bit V counter clocked once per line. Its window is drawn when the H
counter is at 480–511 and the V counter at 240–255. Nothing resets the counters
once a game runs. When a counter reaches its last count it reloads a preset, and
the preset sets the period:

- **Still:** one line (455 clocks) or one frame's unblanked lines (246), so the window stays where it is.
- **Moving:** the joystick shortens or lengthens the period by one, so the window slips by one pixel or line per reload.

The H preset changes only during a short pulse once per frame, which makes the
gunman walk nominally 1 pixel per frame (see the frame-pulse derivation below). The V preset changes for the whole frame,
which makes it walk 1 line per frame. Set-reset latches stop the gunman when its
drawn pixels reach a screen edge, and release it when the player pushes the other
way.

Both players are drawn with the same circuit and different chips. The right
player's is on the upper half of the section, the left player's on the lower half.

## How to review this trace

1. Open each crop next to its section. Every crop is in
   [`crops/WNR00002_POSITION/`](crops/WNR00002_POSITION/); boxes are in pixels of the
   full-resolution scan (19848 × 14031).
2. Confidence: **✔** clear · **~** probable (inference written next to it) · **?**
   uncertain (see [Unresolved](#unresolved)).
3. The [parts check](#parts-check) compares every designator with the assembly grid.
4. Tick the [review checklist](#review-checklist).

Names in `CAPS_WITH_UNDERSCORES` are given by this trace; a leading `/` means the sheet
draws an overbar. `_R` and `_L` are the right and left player. Connector pins are
written ⑩ as on the sheet.

![Gunman position](crops/WNR00002_POSITION/p00_overview.png)

*p00 – box 8000,4100–19800,13500.*

```mermaid
flowchart LR
    JOY["joystick ⑨–㉔"] --> DEB["J12 / K12 74279<br/>debounce"]
    DEB --> FLG["E, F, G flags"]
    DEB --> LIM["J11 K11 L13 M12 74279<br/>edge latches"]
    GM["G-MAN (WNR00003)"] --> LIM
    HC["H0, H2 cells"] --> LIM
    LIM --> STEP["frame pulse (M10)"]
    STEP --> HP["H preset A, B"]
    LIM --> FLG
    FLG -- "G" --> VP["V preset diodes"]
    HP --> HCNT["M7 L7 L9 / M8 L8 L9<br/>H counter"]
    VP --> VCNT["O8 N8 / O9 N9<br/>V counter"]
    HCNT --> OUT1["2H…256H, H-WINDOW"]
    VCNT --> OUT2["1V…128V, V-WINDOW"]
```

## Parts check

The grid in crop l01 gives each position's type. Every designator read on the sheet
matches it, and every gate is used once (no pin is claimed by both players).

*Crop l01, WNN0001A box 1300,900–8600,3700.*

![Chip grid rows J–O](crops/WNR00002_POSITION/l01_grid_rows_j_o.png)

| Sheet | Assembly grid | Use (R / L) | Conf. |
|---|---|---|---|
| J12 / K12 | IC24 **74279** | joystick debounce | ✔ |
| J11 / K11 | IC24 **74279** | H edge latches | ✔ |
| L13 / M12 | IC24 **74279** | V edge latches | ✔ |
| J8 / K9 | IC4 **7410** | facing latch; H preset B | ✔ |
| J9 / K10 | IC1 **7400** | H move, frame step, H preset | ✔ |
| J10 | IC4 **7410** | frame step gate, gate 1 (R) and gate 3 (L) | ✔ |
| L11 / L10 | IC1 **7400** | H edge detect (all four gates each) | ✔ |
| L12 | IC1 **7400** | V move (R gate 2, L gate 3); /G (R gate 1, L gate 4) | ✔ / ~ see U5 |
| O13 | IC1 **7400** | V edge detect (R gates 1, 2; L gates 3, 4) | ✔ |
| M13 | IC5 **7420** | G (R gate 2, L gate 1) | ✔ |
| N13 | IC18 **7432** | V preset rows (R gates 3, 4; L gates 1, 2) | ✔ |
| N11, N12 | diode arrays D × 5, D × 5 | V preset diodes (1S2075 × 5 each side) | ✔ |
| O11, O12 | R7 × 3, R7 × 3 | V preset pull-ups (15 kΩ × 3 each side) | ✔ |
| M10 | IC14 **74107** | frame pulse (R FF2, L FF1) | ✔ |
| M7, L7 / M8, L8 | IC15 **74161** | H counter | ✔ |
| L9 | IC14 **74107** | H counter bit 8 (R FF2, L FF1) | ✔ |
| K7 / K8 | IC5 **7420** | H reload; H window | ✔ |
| M11 | IC10 **7474** | H start (R FF2, L FF1) | ✔ |
| O8, N8 / O9, N9 | IC15 **74161** | V counter | ✔ |
| O10 | IC1 **7400** | V reload; V window inverter | ✔ |
| N10 | IC5 **7420** | V window (R gate 1, L gate 2) | ✔ |
| M9 | IC10 **7474** | V start (R FF1, L FF2) | ✔ |
| O7 | IC7 **7427** | V start clock (R gate 2, L gate 3) | ✔ |
| L2 | IC11 **7486** | V start: 128V ⊕ 64V (gate 2) | ✔ |
| J7 | IC3 **7404** | V start inverter; H window inverters | ✔ |
| L4 | IC3 **7404** | F(R) inverter (pins 3 → 4; written `4L`) | ✔ |
| K4 | IC2 **7402** | F(L) inverter (pins 8, 9 → 10; written `4K`) | ✔ |

Three labels are read through the grid:

- **O13:** its gates are written like `D13`, but the grid makes D13 a 7410 and these are 2-input gates with a 7400's pin numbers. O13 is a 7400.
- **N13:** the right player's first preset-row gate is written like `N12`, but N12 is a diode array.
- **L4 and K4:** written `4L` and `4K`.
- **O13, right player:** its two gates are written `D13`; the left player's are written `O13` (r05, d04).
- **L12, left player's `/G` gate:** written `L11` (U5).

## 1. Joystick inputs

*Crops p01 (R), box 8200,4200–11400,8300; p05 (L), box 8000,8300–11400,12900.*

![Joystick R](crops/WNR00002_POSITION/p01_joystick_r.png)

![Joystick L](crops/WNR00002_POSITION/p05_joystick_l.png)

Each direction is a changeover switch on two connector pins:

- **Each pin:** 100 Ω in series, a 1 kΩ pull-up to Vcc and 0.1 µF to ground.
- **Debounce:** a 74279 latch. The first pin goes to S̄ and the second to R̄.

The left player's sheet draws all four switches, dashed (r01, r02). Each is a
changeover switch: its common goes to ground, and its lever is drawn touching the
contact wired to the **first** pin (⑨, ⑬, ⑰, ㉑), which goes to S̄. A switch is drawn
at rest, so at rest S̄ is held low and the latch output is high; pushing the lever
grounds the second pin (R̄) and the output goes low. So a latch output is **high at
rest and low while pushed**, and this trace names the outputs `/LEFT` etc. The right
player's sheet draws no switches; its circuit is the same, pin for pin. `/HIT5` is on
S̄2 of the LEFT and RIGHT latches, so while it is low both read "released".

Two connector numbers are written in this writer's hand: ⑨ looks like a `P` (the same
glyph as M10's clock pin 9, r01 and p02), and ㉔ looks like an `A` with a stroke. Both are
read from the sequence (⑨ ⑪ ⑬ … ㉓ and ⑩ ⑫ … ㉔). Neither matters to the logic.

| Net | Connections | Conf. |
|---|---|---|
| **/LEFT_R** | J12 pin 4 = latch 1 (S̄1 2 = ⑩, S̄2 3 = /HIT5, R̄ 1 = ⑫) | ✔ |
| **/RIGHT_R** | J12 pin 9 = latch 3 (S̄1 11 = ⑭, S̄2 12 = /HIT5, R̄ 10 = ⑯) | ✔ |
| **/DOWN_R** | J12 pin 7 = latch 2 (S̄ 6 = ⑱, R̄ 5 = ⑳) | ✔ |
| **/UP_R** | J12 pin 13 = latch 4 (S̄ 15 = ㉒, R̄ 14 = ㉔) | ✔ |
| **/LEFT_L** | K12 pin 4 (S̄1 2 = ⑨, S̄2 3 = /HIT5, R̄ 1 = ⑪) | ✔ |
| **/RIGHT_L** | K12 pin 9 (S̄1 11 = ⑬, S̄2 12 = /HIT5, R̄ 10 = ⑮) | ✔ |
| **/DOWN_L** | K12 pin 7 (S̄ 6 = ⑰, R̄ 5 = ⑲) | ✔ |
| **/UP_L** | K12 pin 13 (S̄ 15 = ㉑, R̄ 14 = ㉓) | ✔ |
| rest contact | left player: each lever is drawn on the S̄ contact (r01, r02); right player: no switches drawn, same circuit | ✔ left; ~ right (by the identical circuit) |
| /HIT5 | one line, labelled `HIT5` with overbar, to J12 pins 3, 12; K12 pins 3, 12; M13 pins 13, 5 | ✔ |

`/HIT5` is the same net for both players: while either gunman's hit sequence runs,
neither can move.

## 2. Facing and walking flags

*Crops p02 (R), box 10400,4200–13800,8300; d01, box 11500,4500–13700,6300; p06 (L),
box 10300,8300–13900,12500.*

![Motion R](crops/WNR00002_POSITION/p02_motion_r.png)

![H load gates R](crops/WNR00002_POSITION/d01_h_load_gates_r.png)

![Motion L](crops/WNR00002_POSITION/p06_motion_l.png)

| Net | Connections | Conf. |
|---|---|---|
| **E(R)** | J8 pin 6 = NAND(5 /LEFT_R, 4 /RST, 3 /E(R)) | ✔ pins 4 and 5 corrected in pass 2 (r03) |
| **/E(R)** | J8 pin 12 = NAND(1 E(R), 2 + 13 /RIGHT_R) | ✔ |
| **E(L)** | K9 pin 6 = NAND(5 /LEFT_L, 3 + 4 /E(L)) | ✔ |
| **/E(L)** | K9 pin 12 = NAND(1 E(L), 2 /RST, 13 /RIGHT_L) | ✔ (r04) |
| H_MOVE_R | J9 pin 11 = NAND(12 /LEFT_R, 13 /RIGHT_R): high while LEFT or RIGHT is pushed | ✔ |
| **F(R)** | L4 pin 4 = NOT(3 H_MOVE_R) | ✔ |
| H_MOVE_L | K10 pin 11 = NAND(12 /LEFT_L, 13 /RIGHT_L) | ✔ |
| **F(L)** | K4 pin 10 = NOR(8 + 9 H_MOVE_L) | ✔ |

- **E (facing):** set by LEFT and cleared by RIGHT, so E = 1 means the last push was LEFT. A game reset (/RST low) leaves E(R) = 1 and E(L) = 0, so the gunmen start facing each other: /RST is on the E gate of the right player's latch (J8 pin 4) but on the /E gate of the left player's (K9 pin 2).
- **F:** high while neither LEFT nor RIGHT is pushed. It does not look at the edge latches, so a gunman pushed against an edge keeps walking on the spot.
- **G:** high while the gunman is not moving vertically ([section 5](#5-vertical-control-and-g)). It includes the V edge latches.
- **Use:** part 1's walking counters stop while F·G is high.

## 3. Horizontal edges and the frame step

*Crops p01, p02 (R); p05, p06 (L); labels d10, box 8900,5850–9700,6300; d11, box
9600,6150–10200,6550.*

![Label H2](crops/WNR00002_POSITION/d10_label_h2.png) ![Label H0](crops/WNR00002_POSITION/d11_label_h0.png)

`H0` and `H2` are the playfield H-cell decodes from WNR00003's A3 74154: active low,
cell n = counts 32n…32n+31. This sheet writes them `H₂`, `H₀` (and `H₃`, `H₉` in
section 4) without an overbar, as A3's own output labels are; this trace writes `/H2`
etc. because a 74154 output is low in its cell. Each is inverted and ANDed with the
player's `G-MAN` pixels (part 1, L3), and the result resets an edge latch.

| Net | Connections | Conf. |
|---|---|---|
| H2 edge R | L11 pin 11 = NOT(12 + 13 /H2), 0.001 µF on the /H2 input to GND; L11 pin 8 = NAND(10 L11-11, 9 G-MAN(R)) → J11 pin 10 (r10) | ✔ label ~ see U1 |
| H0 edge R | L11 pin 3 = NOT(1 + 2 /H0), 0.001 µF on the /H0 input to GND; L11 pin 6 = NAND(4 L11-3, 5 G-MAN(R)) → J11 pin 1 (r10) | ✔ label ~ see U1 |
| H2 edge L | L10 pin 11 = NOT(12 + 13 /H2); L10 pin 6 = NAND(5 L10-11, 4 G-MAN(L)) → K11 pin 10 (no capacitor drawn, r11) | ✔ |
| H0 edge L | L10 pin 3 = NOT(1 + 2 /H0); L10 pin 8 = NAND(10 L10-3, 9 G-MAN(L)) → K11 pin 1 (no capacitor drawn, r11) | ✔ |
| R_OK_R | J11 pin 9 = latch 3 (S̄1 11 /RIGHT_R, S̄2 12 /RST①, R̄ 10 H2 edge) | ✔ |
| L_OK_R | J11 pin 4 = latch 1 (S̄1 2 /LEFT_R, S̄2 3 /RST①, R̄ 1 H0 edge) | ✔ |
| R_OK_L, L_OK_L | K11 pins 9, 4, same pins as J11 | ✔ |
| FRAME_R | M10 FF2: J 8 = P, K 11 = GND, CLK 9 = /1V (falling edge, i.e. 1V rising), /CLR 10 = /V-RESET, /Q 6; Q 5 unused | ✔ |
| FRAME_L | M10 FF1: J 1 = P, K 4 = GND, CLK 12 = /1V, /CLR 13 = /V-RESET, /Q 2; Q 3 unused | ✔ |
| STEP_R | J10 pin 6 = NAND(3 M10-6, 4 R_OK_R, 5 L_OK_R); J9 pin 6 = NOT(4 + 5) | ✔ |
| STEP_L | J10 pin 8 = NAND(11 M10-2, 10 R_OK_L, 9 L_OK_L); K10 pin 6 = NOT(4 + 5) | ✔ |
| H preset A, R | M7 pin 3 = J9 pin 8 = NAND(10 H_MOVE_R, 9 STEP_R) | ✔ |
| H preset B, R | M7 pin 4 = J9 pin 3 = NOT(1 + 2 J8 pin 8); J8 pin 8 = NAND(9 H_MOVE_R, 11 /RIGHT_R, 10 STEP_R) | ✔ |
| H preset A, L | M8 pin 3 = K10 pin 8 = NAND(10 H_MOVE_L, 9 STEP_L) | ✔ |
| H preset B, L | M8 pin 4 = K10 pin 3 = NOT(1 + 2 K9 pin 8); K9 pin 8 = NAND(9 H_MOVE_L, 11 /RIGHT_L, 10 STEP_L) | ✔ |

### The frame pulse

`/V-RESET` clears M10, and the first rising edge of 1V after it sets the flip-flop.
The reset clears the V counter to 0; it does not leave a whole extra line at
count 261. M10's `/Q` stays high until the next 0-to-1 transition of 1V,
nominally **one line**, not two. STEP is high during that pulse, and only while
both edge latches allow movement. The pulse lasts one line period and the gunman's H
counter loads once per line, so exactly one load falls inside it, unless that load
coincides with one of the pulse's two edges. Exact endpoint ordering must be checked
together with the timing chain (U4).

### The edge latches

A latch is set by its own direction and reset by the opposite edge:

| Edge reached | Latch reset | Stuck until |
|---|---|---|
| H0, right of the right border (counts 0–31) | L_OK | LEFT is pushed |
| H2, the left border (counts 64–95; the picture starts at 80) | R_OK | RIGHT is pushed |

- **At an edge:** STEP stays low, so the gunman cannot go further. Pushing the other way sets its latch again, because the 74279's S̄ wins over R̄. The gunman then leaves the edge.
- **Reset:** `/RST①` sets both latches.
- **Range:** with these labels each gunman's limits are the two picture edges, not the screen centre (U1).

## 4. Horizontal counter and window

*Crops p03 (R), box 12800,4900–19400,7300; p07 (L), box 12800,9200–19400,11600;
labels d12, box 12550,6700–12950,7000; d13, box 12500,10750–12950,11100.*

![H counter R](crops/WNR00002_POSITION/p03_h_counter_r.png)

![H counter L](crops/WNR00002_POSITION/p07_h_counter_l.png)

| Net | Connections (R; L has the same pins on M8, L8, L9 FF1, K8, M11 FF1) | Conf. |
|---|---|---|
| M7 | A 3 = preset A, B 4 = preset B, C 5 = GND, D 6 = P; ENP 7 = ENT 10 = P; CLK 2 = CLK; /CLR 1 = H_START; /LD 9 = /H_LOAD | ✔ |
| 2H(R), 4H(R), 8H(R) | M7 QB 13, QC 12, QD 11, arrows down (to WNR00003 M6); QA 14 unused | ✔ |
| L7 | A 3 = B 4 = P, C 5 = D 6 = GND; ENP 7 = M7 RCO 15; ENT 10 = P; CLK, /CLR, /LD as M7 | ✔ |
| 16H(R) … 128H(R) | L7 QA 14, QB 13, QC 12, QD 11, arrows down | ✔ |
| 256H(R) | L9 FF2 Q 5: J 8 = K 11 = P, CLK 9 = L7 RCO 15 (toggles when L7 leaves 15), /CLR 10 = H_START; labelled `256H(R)`; /Q 6 unused | ✔ |
| 256H(L) | L9 FF1 Q 3: J 1 = K 4 = P, CLK 12 = L8 RCO 15, /CLR 13 = H_START (L); /Q 2 unused | ✔ |
| /H_LOAD | K7 pin 8 = NAND(9 M7 RCO, 13 L7 RCO, 10 + 12 256H(R)) → M7 pin 9, L7 pin 9 | ✔ |
| **/H-WINDOW(R)** | K7 pin 6 = NAND(1 256H(R), 2, 4, 5 = 128H, 64H, 32H (R)) | ✔ / ~ order of 2, 4, 5; equivalent |
| **H-WINDOW(R)** | J7 pin 6 = NOT(5 /H-WINDOW(R)) | ✔ |
| H_START (R) | M11 FF2: D 12 = /RST, CLK 11 = **H9**, /CLR 13 = /RST, Q 9; /PR 10 is drawn as a short stub with no connection (r06), so it floats high; /Q 8 unused | ✔ |
| H_START (L) | M11 FF1: D 2 = /RST, CLK 3 = **H3**, /CLR 1 = /RST, Q 5; /PR 4 not drawn (floats high); /Q 6 unused | ✔ / ~ label U2 |
| H-WINDOW(L) | K8 pin 6 → J7 pin 8 = NOT(9) | ✔ |

![Label H9](crops/WNR00002_POSITION/d12_label_h9.png) ![Label H3](crops/WNR00002_POSITION/d13_label_h3.png)

### Reload and period

The counter reloads when it reaches 511 (M7 = 15, L7 = 15, 256H = 1). M7 loads
`1 0 B A`, L7 loads `0011`, and L9 toggles to 0 as L7 leaves 15. So the next count is
56 + 2B + A, and the period is 512 − (56 + 2B + A):

| State | A | B | Next count | Period | Window moves |
|---|---|---|---|---|---|
| not stepping | 1 | 0 | 57 | **455** = one line | stays |
| STEP, pushing LEFT (/RIGHT high) | 0 | 1 | 58 | 454 | 1 clock left |
| STEP, pushing RIGHT | 0 | 0 | 56 | 456 | 1 clock right |

There is one reload per line, so the one-line pulse moves the gunman **1 pixel per
frame** (U4). If both directions are pushed, `/RIGHT` is low and the gunman goes
right.

The window is H counter 480–511: 32 clocks, the gunman's width in part 1.

### Start position

While `/RST` is low, M11 clears the counters. After `/RST` rises, the counters start
from 0 at the end of cell 9 (count 320) for R and cell 3 (count 128) for L. The
first window comes 480 clocks later:

| Player | Window | Distance from its picture edge |
|---|---|---|
| R | counts 345–376 | 78 clocks from the right edge (454) |
| L | counts 153–184 | 73 clocks from the left edge (80) |

The near-symmetry supports reading the left label as H3 (U2).

## 5. Vertical control and G

*Crops d02 (R), box 10400,6600–15000,8400; d03 (L), box 10300,11700–14500,13100; d04
(L limits), box 9000,12300–11800,13700; lower part of p01.*

![V control R](crops/WNR00002_POSITION/d02_v_control_r.png)

![V control L](crops/WNR00002_POSITION/d03_v_control_l.png)

![V limits L](crops/WNR00002_POSITION/d04_v_limits_l.png)

| Net | Connections | Conf. |
|---|---|---|
| V_MOVE_R | L12 pin 6 = NAND(5 /DOWN_R, 4 /UP_R) | ✔ |
| top edge R | O13 pin 3 = NAND(2 V-BL, 1 G-MAN(R)) → L13 pin 1 | ✔ |
| bottom edge R | O13 pin 6 = NAND(5 256V, 4 G-MAN(R)) → L13 pin 10, 0.001 µF to GND | ✔ pins 4 and 5 corrected in pass 2 (r05) |
| D_OK_R | L13 pin 4 = latch 1 (S̄1 2 /DOWN_R, S̄2 3 /RST①, R̄ 1 top edge) | ✔ |
| U_OK_R | L13 pin 9 = latch 3 (S̄1 11 /UP_R, S̄2 12 /RST①, R̄ 10 bottom edge) | ✔ |
| **G(R)** | M13 pin 8 = NAND(12 V_MOVE_R, 10 D_OK_R, 9 U_OK_R, 13 /HIT5) | ✔ |
| V_MOVE_L | L12 pin 8 = NAND(9 /DOWN_L, 10 /UP_L) | ✔ |
| top edge L | O13 pin 11 = NAND(13 V-BL, 12 G-MAN(L)) → M12 pin 1 | ✔ |
| bottom edge L | O13 pin 8 = NAND(10 256V, 9 G-MAN(L)) → M12 pin 10, 0.001 µF to GND | ✔ |
| D_OK_L, U_OK_L | M12 pins 4, 9, same pins as L13 | ✔ |
| **G(L)** | M13 pin 6 = NAND(1 V_MOVE_L, 2 D_OK_L, 4 U_OK_L, 5 /HIT5) | ✔ |

The V edge latches work like the H ones:

| Edge reached | Latch reset | Stuck until |
|---|---|---|
| top: the gunman's pixels during V-BL (lines 0–15) | D_OK | DOWN is pushed |
| bottom: lines 256–261 | U_OK | UP is pushed |

G is low only while UP or DOWN is pushed, that direction is allowed, and no hit is
running. Unlike F, G includes the edge latches.

## 6. Vertical preset diodes

*Crops d05 (R), box 15500,6900–16250,8150; d06 (L), box 14300,10850–16100,12500; p04,
p08.*

![V diodes R](crops/WNR00002_POSITION/d05_v_diodes_r.png)

![V diodes L](crops/WNR00002_POSITION/d06_v_diodes_l.png)

Three preset columns go to the V counter's A, B, C inputs (pins 3, 4, 5), each pulled
up by 15 kΩ. Each diode's anode is on a column and its cathode on a row, so a low row
pulls its columns low.

| Row | R | L | Diodes on columns | Conf. |
|---|---|---|---|---|
| ROW_DN | N13 pin 8 = OR(10 /DOWN_R, 9 G(R)) | N13 pin 6 = OR(4 /DOWN_L, 5 G(L)) | B, C | ✔ |
| ROW_STILL | L12 pin 3 = NAND(1 + 2 G(R)) = /G(R) | L12 pin 11 = NAND(12 + 13 G(L)) | A, C | ✔ / ~ L gate label, U5 |
| ROW_UP | N13 pin 11 = OR(12 G(R), 13 /UP_R) | N13 pin 3 = OR(2 G(L), 1 /UP_L) | C | ✔ |

That is 5 diodes per player, as the parts list (1S2075 × 5) and the grid (N11, N12:
D × 5) give; pass 2 recounted them on native crops r07 (R) and r08 (L). Every diode is
drawn from a dot on its column to a dot on its row, triangle towards the row. Preset D
(pin 6) is tied to P:

| State | ROW_DN | ROW_STILL | ROW_UP | Preset D C B A | Period (lines) | Window moves |
|---|---|---|---|---|---|---|
| still (G = 1) | 1 | 0 | 1 | 1010 = 10 | **246** | stays |
| moving down | 0 | 1 | 1 | 1001 = 9 | 247 | 1 line down |
| moving up | 1 | 1 | 0 | 1011 = 11 | 245 | 1 line up |

**Why the rows are OR gates:** the counter counts only unblanked lines, 262 − 16 =
246 per frame. Only OR gates at N13 give a still period of 246 (as NORs, the still
preset would be 8 and the gunman would drift 2 lines per frame), and the grid makes
N13 a 7432. Column C is low in every state; the designers kept it in the matrix
anyway.

## 7. Vertical counter, window and start

*Crops p04 (R), box 14400,6700–19700,9300; p08 (L), box 13600,10800–19700,13300; d07,
box 13600,8300–16000,9500; d08, box 13600,12500–15200,13300; d09, box
13600,9100–15000,13300; d14, box 14250,9230–14700,9500.*

![V counter R](crops/WNR00002_POSITION/p04_v_counter_r.png)

![V counter L](crops/WNR00002_POSITION/p08_v_counter_l.png)

| Net | Connections (R; L has the same pins on O9, N9) | Conf. |
|---|---|---|
| O8 | A 3, B 4, C 5 = preset columns; D 6 = P; ENT 10 = /V-BL; ENP 7 = P; CLK 2 = H-BL (rises at count 0, once per line); /CLR 1 = V_START_Q; /LD 9 = O10 pin 8 | ✔ |
| 1V(R) … 8V(R) | O8 QA 14 … QD 11, arrows down (to WNR00003 O6) | ✔ |
| N8 | A–D 3–6 = GND; ENT 10 = P; ENP 7 = O8 RCO 15; CLK, /CLR, /LD as O8 | ✔ |
| 16V(R) … 128V(R) | N8 QA 14 … QD 11, arrows down | ✔ |
| /V_LOAD R | O10 pin 8 = NAND(9 O8 RCO, 10 N8 RCO) | ✔ |
| **/V-WINDOW(R)** | N10 pin 6 = NAND(1, 2, 4, 5 = N8 QA–QD) | ✔ |
| **V-WINDOW(R)** | O10 pin 6 = NAND(4 + 5 /V-WINDOW(R)) | ✔ |
| L | /V_LOAD = O10 pin 11 = NAND(12, 13); /V-WINDOW(L) = N10 pin 8 = NAND(9, 10, 12, 13); V-WINDOW(L) = O10 pin 3 = NAND(1 + 2) | ✔ |
| V_START_Q R | M9 FF1: D 2 = /RST, /CLR 1 = /RST, /PR 4 = P, CLK 3 = O7 pin 6, Q 5 → O8, N8 pin 1; /Q 6 unused | ✔ |
| V_START_Q L | M9 FF2: D 12 = /RST, /CLR 13 = /RST, /PR 10 = P, CLK 11 = O7 pin 8, Q 9 → O9, N9 pin 1; /Q 8 unused | ✔ |
| V_SLOT | J7 pin 10 = NOT(11 L2 pin 6); L2 pin 6 = XOR(5 128V, 4 64V); 0.1 µF to GND (d09); → O7 pins 4 + 5 and 9 + 10 | ✔ |
| V start clock R | O7 pin 6 = NOR(4 + 5 V_SLOT, 3 **/16V**) (r09) | ~ U3 |
| V start clock L | O7 pin 8 = NOR(9 + 10 V_SLOT, 11 16V) | ✔ |

![V start R](crops/WNR00002_POSITION/d07_v_start_r.png) ![Label 16V R](crops/WNR00002_POSITION/d14_label_16v_r.png)

![V start L](crops/WNR00002_POSITION/d08_v_start_l.png) ![Start line capacitor](crops/WNR00002_POSITION/d09_start_line_cap.png)

### Counting and window

ENT gates both the count and O8's carry, so the counter neither counts nor reloads
during V-BL. It reloads at 255. The window is counts 240–255, i.e. 16 lines, the
gunman's height in part 1.

### Start position

While `/RST` is low, M9 clears the counters. After `/RST` rises, they start from 0 at
the next rising edge of (128V ⊕ 64V) with 16V low for L, or high for R:

| Player | Possible start lines | When /RST rises in lines 0–63 or 192–261 | First window |
|---|---|---|---|
| L | 64, 96, 128, 160 | line 64 | lines 58–73 |
| R | 80, 112, 144, 176 | line 80 | lines 74–89 |

The first window comes 240 counted lines after the start, so 6 lines above the start
line in the next frame. The gunmen therefore start 16 lines apart if U3 reads as
drawn.

## Interfaces

**In** (from other sections):

| Signal | Source |
|---|---|
| CLK, H-BL, V-BL, /V-BL, /V-RESET, 1V (as /1V), 16V, /16V, 64V, 128V, 256V | timing chain ([`WNR00002_TIMING_TRACE.md`](WNR00002_TIMING_TRACE.md), other branch) |
| /H0, /H2, /H3, /H9 | WNR00003 A3 74154 H-cell decode (playfield trace); written without overbars on both sheets |
| G-MAN(L), G-MAN(R) | WNR00003 L3 (gunman part 1) |
| /RST, /RST① | game control: off-sheet arrows, traced with the hit logic and WNR00004 |
| /HIT5 | hit logic, top right of WNR00002 |
| connector ⑨–㉔ | joysticks |

**Out:**

| Signal | Destination |
|---|---|
| 2H(L/R) … 16H(L/R), 1V(L/R) … 8V(L/R) | WNR00003 M6 and O6 (gunman part 1) |
| 32H … 256H, 16V … 128V of each player | arrows down, off this section; destinations traced with the bullet and control sheets |
| H-WINDOW, /H-WINDOW, V-WINDOW, /V-WINDOW (L/R) | WNR00003 K3 (part 1); other uses traced with the bullet and control sheets |
| E(L), /E(L), E(R), /E(R) | WNR00003 O1 (facing, part 1); other uses traced with the bullet and control sheets |
| F(L), F(R), G(L), G(R) | WNR00003 L5 (walking, part 1); other uses traced with the bullet and control sheets |

## Unresolved

| # | What | Crop | Alternatives | Effect |
|---|---|---|---|---|
| U1 | The H edge labels read `H₂` and `H₀` for **both** players. The `₂` is a `ス`-shaped glyph: a short top stroke, a diagonal, and a second stroke from the middle of the diagonal. The playfield trace reads the same glyph as 2. This writer's pin-number 2s are ordinary 2s and the same hand's 7s (J7, L7, pin 7) have no cross stroke, so neither digit matches it exactly; a crossed 7 is the other possible reading. The `₀` is a small closed loop with no waist (d11, r11): not an 8, and nothing like 14 is written | d10, d11, r10, r11 | H2 / H0 as drawn: each gunman can cross the whole picture. H7 for `₂`: a gunman walking left stops at the centre (counts 224–255); that keeps the right gunman on its half, but the left gunman's centre limit would have to be its `H₀` input, which reads 0. H14 for `H₀`: behaviour-motivated only | movement range: a module parameter (the two limit cells per player) |
| U2 | The left player's H start label: subscript like 3 or 5 | d13 | H3 (start 73 clocks from the left edge, mirroring R's 78) or H5 (near the centre) | start position only |
| U3 | The right player's O7 pin 3 label: the wire comes down onto a horizontal bar over `16V` | d14, r09 | /16V (gunmen start 16 lines apart): the bar spans the whole label and extends on both sides of the wire, as an overbar does. 16V (same height): the bar is only the wire's end stroke. The left player's `16V` (d08) has no bar | start position only |
| U4 | Exact H reload count during the nominal one-line frame pulse | p02, p06; timing trace H4 reset | one reload: the pulse lasts one line period and the counter loads once per line; only a load that coincides with a pulse edge is in doubt. Assess edge ordering at reset and at the first 1V rise rather than adding a full reset line | H walking speed; simulation agreement alone is not independent hardware evidence |
| U5 | The left player's `/G` inverter is written `L11` (r08), but all four L11 gates are used by the right player's H edges (r10). L12 gate 4 (pins 12, 13 → 11, the pins drawn) is free | d06, r08 | L12 (pin use) | none (same function) |

## Independent review log (2026-11-28)

- p02 and p06 show unbarred E at J8/K9 pin 6 and barred E at pin 12. Together with the newly expanded O1 crop in the gunman trace, this supports E as the facing mux input.
- d11 reads H0, not H14. The observed off-screen limit is a behavioral concern, not evidence to rewrite that label as H14. Keep the alternative in U1 pending stronger evidence.
- d13 supports H3 for the left start; d14 shows a bar above the right 16V label, although that bar joins a nearby vertical line. The existing U2/U3 alternatives remain documented.
- Corrected the two-line frame-pulse explanation: V reset clears the line counter, and the next 1V rise ends M10's pulse. Exact reload endpoint behavior remains in U4.
- No drawn capacitor value establishes the 5 ns or 10 ns filters used in the reference. In particular, the added edge-latch minimum pulse is a model assumption requiring separate validation.

## Independent review log, pass 2 (2026-11-29)

Every net-table row, chip, pin number, label and overbar of sections 1–7 was read
again on the scan before comparing it with this trace, without the HDL. Native crops
r01–r11 were added for the readings below.

| Item | Before | Scan shows | Crop |
|---|---|---|---|
| Joystick rest contact | ~ "symbols are small" | All four left-player switches are changeovers with the common to ground and the lever drawn on the contact of the first pin (S̄). Outputs are high at rest and low while pushed. Right player: no switches drawn, same circuit | r01, r02 |
| ⑨ and ㉔ | read as ⑨, ㉔ | ⑨ is written like `P` (the writer's 9, as on M10 pin 9), ㉔ like `A`; both read from the sequence. No logic effect | r01, p01 |
| J8 E(R) gate | 5 /RST, 4 /LEFT_R | 5 /LEFT_R, 4 /RST: the /RST wire crosses the /LEFT_R input without a dot and enters below it; each pin number is written above its wire | r03 |
| K9 /E(L) gate | 2 and 13 not told apart | 2 /RST (the wire from the `/RST` arrow turns into the upper input), 13 /RIGHT_L | r04 |
| O13 right bottom edge | 5 G-MAN(R), 4 256V | 5 256V, 4 G-MAN(R): G-MAN(R) drops from its dot past the 256V wire without a dot and loops into pin 4 | r05 |
| M11 FF2 /PR 10 | = P | a short stub with no label or connection (floats high). M11 FF1 /PR 4 is not drawn | r06 |
| L9 FF1 (left 256H) | pins not listed | J 1 = K 4 = P, CLK 12, /CLR 13, Q 3 | p07 |
| V preset diodes | 5 per player | recounted: for each player B, C on ROW_DN; A, C on ROW_STILL; C on ROW_UP; anodes on the 15 kΩ columns | r07, r08 |
| N13 rows | OR | drawn as OR symbols (no bubble) for both players, matching the 7432 in the grid | r07, r08 |
| Facing labels | E at pin 6, /E at pin 12 | confirmed for both players; overbars on /E(R), /E(L) only | r03, r04 |
| Edge capacitors | R: both H inputs; L: none | confirmed: 0.001 µF on the right player's `H₂` and `H₀` inputs, none on the left player's. V: 0.001 µF on each bottom-edge input (L13 pin 10, M12 pin 10), none on the top edges | r10, r11, d02, d04 |
| H edge labels | H2, H0 | no overbars; `₂` is a `ス` glyph (2 or a crossed 7), `₀` a closed loop. Kept open in U1 | r10, r11 |
| /16V (right V start) | ~ overbar | the bar spans the label on both sides of the wire; kept ~ in U3 | r09 |
| H3 (left H start) | ~ | the subscript has two bumps open to the left and no top flag, a 3 more than a 5. U2 kept | d13 |
| `/G` (L) designator | written like L11 | written `L11`; L12 gate 4 by pin use. U5 kept | r08 |
| Stale speed text | "2-line pulse … about 2 pixels per frame" in section 4 | corrected to the one-line pulse, 1 pixel per frame | — |
| Grid | — | every designator's type re-read on l01: 74279 (J11, J12, K11, K12, L13, M12), 7410 (J8, K9, J10), 7400 (J9, K10, L10, L11, L12, O10, O13), 7420 (K7, K8, M13, N10), 7432 (N13), 74107 (L9, M10), 7474 (M9, M11), 74161 (L7, L8, M7, M8, N8, N9, O8, O9), 7427 (O7), 7486 (L2), 7404 (J7, L4), 7402 (K4) | l01 |

Everything else in sections 1–7 matched the scan as written. None of these changes
alters the logic: the three pin swaps are on NAND inputs, and the other rows only add
unused pins, labels or crops.

## Review checklist

- [x] Parts check against the grid (l01)
- [x] Joystick inputs and rest contact (section 1; right player by the identical circuit)
- [x] Facing latch, F (section 2)
- [x] H edges, frame pulse, H preset gates (section 3; edge labels open in U1)
- [x] H counter, reload, window, start (section 4; left start label open in U2)
- [x] V control and G (section 5)
- [x] V preset diodes and their count (section 6)
- [x] V counter, window, start (section 7; right start label open in U3)
- [ ] U1–U5 (U1–U3 are open labels, U4 waits for the timing check, U5 is a designator only)
