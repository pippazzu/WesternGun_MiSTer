# WNR00003 – Main PCB, gunman generation: trace (part 1)

| | |
|---|---|
| **Board** | Main PCB, Taito G-92 *Western Gun*, drawing WNR00003 (配線図-B, issue stamp 53.7.26) |
| **Section** | Lower left, "Gunman Generation": row select, body PROM, diode matrix, gun matrix, walking counters, facing, output gates |
| **Sources** | sheet WNR00003, sheet WNN0001A (chip grid, diode count) |
| **Status** | Independently reviewed: a focused pass on 2026-11-28 and a complete pin-by-pin pass on 2026-11-29 (see the review logs). **Part 2**, the gunman position on WNR00002, has been traced: [the position trace](WNR00002_POSITION_TRACE.md). |

One circuit draws both gunmen. While the beam is inside the left gunman's window
(`/COMP WINDOW(L)` low) every 74157 here selects the left gunman's counters, else the
right one's. Each gunman is 16 lines × 32 pixels. The 16 lines select a row of the
diode matrix (O5) and an address of the body PROM N6; the 32 pixels select a column
of the matrix (M1, 16 columns of 2 pixels) and a bit of N6 (N7, 8 bits of 4 pixels),
mirrored when the gunman faces the other way.

## How to review this trace

1. Open each crop next to its section. Every crop is in
   [`crops/WNR00003_GUNMAN/`](crops/WNR00003_GUNMAN/); boxes are in pixels of the
   full-resolution scan (19840 × 14053).
2. Confidence: **✔** clear · **~** probable (inference written next to it) · **?**
   uncertain (see [Unresolved](#unresolved)).
3. The [diode count](#diode-count) compares the matrix with the assembly drawing.
4. Tick the [review checklist](#review-checklist).

Names in `CAPS_WITH_UNDERSCORES` are given by this trace; a leading `/` means the sheet
draws an overbar. The playfield signals (`/SCORE & CACTUS`, `/COMP SYNC (R)`) are in
the [playfield trace](WNR00003_PLAYFIELD_TRACE.md).

![Gunman generation](crops/WNR00003_GUNMAN/g00_overview.png)

*g00 – box 700,6300–13400,13800.*

## Parts check

| Sheet | Assembly grid | Use | Conf. |
|---|---|---|---|
| O6, K6, M6 | IC20 **74157** | row select, frame select, H select | ✔ |
| O5 | IC22 **74154** | matrix row decoder | ✔ |
| N6 | IC30 **P-ROM** (青 blue) | body | ✔ |
| N7, — | IC21 **74151** | body bit select | ✔ |
| M1 | IC26 **74150** | matrix column select | ✔ |
| M2, L2 | IC11 **7486** | facing XOR; hit XOR | ✔ |
| M3, M4, M5, N2, N3, O2 | IC18 **7432** | column gates; gun rows | ✔ |
| N1, K5, L6, L1 | IC19 **7408** | column gates; frame decode; outputs | ✔ |
| L5, I3, K3, O1 | IC1 **7400** | frame decode; footsteps (I3 gate 2 only); windows; facing | ✔ (I3 settled by the board-wide audit, see the review log) |
| K4 | IC2 **7402** | pixel merge | ✔ |
| L3 | IC6 **7425** | gunman gate | ✔ |
| L4 | IC3 **7404** | inverters | ✔ |
| J5, J6 | IC14 **74107** | walking counters | ✔ |
| J4 | IC16 **555** | walking clock | ✔ |
| O3, O4, N4, N5 + three beside O2 | diode arrays D × 11, 9, 7, 9, 3 | the matrices | ✔ |

K4 is drawn as a NOR (OR shape with an output bubble, crop r15), the grid says 7402, and
pins 11, 12 → 13 and 2, 3 → 1 are a 7402's gates 4 and 1.

## Diode count

The assembly drawing has 11 + 9 + 7 + 9 + 3 = **39** diodes in the matrix positions
(O3 D×11, O4 D×9, N4 D×7, N5 D×9, D×3 beside O2; crop l01).
This trace reads 21 in the main matrix (16 on O5 rows, 5 on gated rows) and 18 in the
gun matrix: **39**. Pass 2 recounted every diode on the native scan (crops r03, r04,
r06, r08, r09): on O5 rows COL1 4, COL2 2, COL3 1, COL5 1, COL6 4, COL8 4 = 16; on gated
rows COL4 2, COL5 1, COL7 1, COL9 1 = 5; gun matrix 5 + 8 + 5 = 18. No diode was found
anywhere else in the matrix area.

## 1. Row select and body

*Crop g01, box 700,6700–4700,9700.*

![Row select and body](crops/WNR00003_GUNMAN/g01_row_select_body.png)

| Net | Connections | Conf. |
|---|---|---|
| 1V(L), 2V(L), 4V(L), 8V(L) | O6 pins 2, 5, 11, 14 (1A–4A) | ✔ |
| 1V(R), 2V(R), 4V(R), 8V(R) | O6 pins 3, 6, 10, 13 (1B–4B) | ✔ |
| /COMP WINDOW(L) | O6 pin 1 (S); K6 pin 1; M6 pin 1 | ✔ |
| GND | O6 pin 15 (/G) | ✔ |
| GV1, GV2, GV4, GV8 | O6 1Y (4), 2Y (7), 3Y (9), 4Y (12) → O5 A, B, C, D and N6 A0, A1, A2, A3 (pins 10–13) | ✔ |
| GM_HIT | K6 4Y (12) → O5 pins 18, 19 (/G1, /G2) and N6 pin 14 (A4) | ✔ |
| GND | N6 pin 15 (/CE) | ✔ |
| N6 → N7 | B0 (1) → D7 (12), B1 (2) → D6 (13), B2 (3) → D5 (14), B3 (4) → D4 (15), B4 (5) → D3 (1), B5 (6) → D2 (2), B6 (7) → D1 (3), B7 (9) → D0 (4) | ✔ |
| 4HC, 8HC, 16HC | N7 pins 11 (A), 10 (B), 9 (C) | ✔ |
| GND | N7 pin 7 (/G) | ✔ |
| **G-MAN BODY** | N7 pin 5 (Y) | ✔ |
| ROW_k | O5 output k (pins 1–11 for k = 0–10, 13–17 for k = 11–15), low on gunman line k. Pin 1 (ROW_0) is a bare stub; pins 2 and 3 (ROW_1, ROW_2) only leave as N(2), N(3) | ✔ r02 |
| N(2), N(3), N(8)…N(11), N(16), N(17) | O5 pins 2, 3, 8–11, 16, 17 also leave labelled with their pin number (to WNR00004's video section) | ✔ |

A hit gunman (`GM_HIT` high) disables O5, so no matrix row is ever active, and reads
N6's upper page. This is the wiring `prom_draft/make_gunman.py` assumes.

## 2. Main diode matrix

*Crops g02, box 3300,6700–12100,11700; g03, box 7000,6700–9600,9200; g04, box
6900,7200–9800,9300.*

![Matrix](crops/WNR00003_GUNMAN/g02_matrix.png)

The legend beside R-block B says ⊙ = a diode between the row and the column. Each
column is pulled up by a 15 kΩ resistor of R-block A or B; a diode pulls its column
low while its row is low. Columns are named here by position, with the R-block pin
label drawn above them (letter and number as written):

| Column | R-block label | Goes to (section 3) |
|---|---|---|
| COL1 | B 4 | M4 pin 2 → E0 |
| COL2 | B 5 | M5 pin 2 → E1 |
| COL3 | A 4 | M3 pin 4 → E2 |
| COL4 | B 3 | L1 pin 2 → E2; M1 E3 |
| COL5 | B 7 | M1 E4, E5 |
| COLB1, COLB2 | R-block B, first and second pins from the left (two labels, "A8" and "B8", sit over its three left pins; r19) | M1 E6, E7 |
| COL6 | ? 6 (first character faint) | M4 pin 10 → E8, E9 |
| COL7 | B 6 | N1 pin 5 → E10, E11 |
| COL8 | A 2 | M5 pin 13 → E10, E11 |
| COL9 | R-block B, third pin from the left (probably "B8"; r19) | N1 pin 12 → E12 |

| Row | Diodes on | Conf. |
|---|---|---|
| ROW_0 … ROW_6 | none (ROW_4–ROW_11 also feed the gun rows, section 4; ROW_3's line ends in a stub) | ✔ |
| ROW_7 (pin 8) | COL1, COL2 | ✔ |
| ROW_8 (pin 9) | COL1 | ✔ |
| ROW_9 (pin 10) | COL1, COL2 | ✔ |
| ROW_10 (pin 11) | COL1, COL3 | ✔ |
| ROW_11 (pin 13) | COL8 | ✔ |
| ROW_12 (pin 14) | COL6, COL8 | ✔ |
| ROW_13 (pin 15) | COL6, COL8 | ✔ |
| ROW_14 (pin 16) | COL5, COL6, COL8 | ✔ |
| ROW_15 (pin 17) | COL6 | ✔ |
| HOLSTER_ROW = M3 pin 8 = OR(9 ROW_7, 10 D) | COL4 | ✔ |
| FOOT_A = M4 pin 6 = OR(5 ROW_14, 4 /FRAME1) | COL4 | ✔ |
| FOOT_B = M5 pin 8 = OR(10 ROW_15, 9 FRAME1) | COL5 | ✔ |
| FOOT_C = M4 pin 11 = OR(13 /FRAME0, 12 ROW_15) | COL7 | ✔ |
| FOOT_D = M5 pin 6 = OR(5 ROW_14, 4 /FRAME2) | COL9 | ✔ |
| COLB1, COLB2 | no diodes anywhere | ✔ |

`FRAMEn` are the walking frames of section 5; `D` is the fourth gun-state line from
WNR00004 (section 4). An OR row is low, and so draws, only when both its inputs are
low: the foot rows draw on lines 14–15 in one walking frame each, and the holster
row on line 7 when `D` is low.

## 3. Column gates and M1

*Crop g05, box 6800,9000–9900,11600.*

![Column gates](crops/WNR00003_GUNMAN/g05_column_gates.png)

| M1 input | Pin | Source | Conf. |
|---|---|---|---|
| E0 | 8 | M4 pin 3 = OR(1 D, 2 COL1) | ✔ |
| E1 | 7 | M5 pin 3 = OR(1 D, 2 COL2) | ✔ r05, r10; the label reads "M5", and M5's other three gates are used here (pins 6, 8, 11) |
| E2 | 6 | L1 pin 3 = AND(1 M3 pin 6, 2 COL4); M3 pin 6 = OR(5 D, 4 COL3) | ✔ |
| E3 | 5 | COL4 | ✔ |
| E4, E5 | 4, 3 | COL5 | ✔ |
| E6, E7 | 2, 1 | COLB1, COLB2 (always high) | ✔ |
| E8, E9 | 23, 22 | M4 pin 8 = OR(10 COL6, 9 FRAME2) | ✔ |
| E10 | 21 | N1 pin 8 = AND(9 N1_6, 10 GUN_A7) | ✔ |
| E11 | 20 | N1 pin 3 = AND(2 N1_6, 1 GUN_B2) | ✔ |
| E12 | 19 | N1 pin 11 = AND(12 COL9, 13 GUN_A4) | ✔ |
| E13 | 18 | GUN_A3 | ✔ |
| E14 | 17 | GUN_A1 | ✔ |
| E15 | 16 | not drawn | ? U1 |
| N1_6 | | N1 pin 6 = AND(5 COL7, 4 M5 pin 11); M5 pin 11 = OR(13 COL8, 12 /FRAME2) | ✔ |
| 2HC, 4HC, 8HC, 16HC | 15, 14, 13, 11 (A–D) | section 6 | ✔ |
| GND | 9 (/G) | | ✔ |
| **G-MAN FOOT** | 10 (W) | labelled; also K4 pin 12 | ✔ |

M1's W is high when the selected input is low, so a pixel is drawn where a diode
pulled its column low. An AND merges two column sources (either draws); an OR gates a
column (it draws only while the other input is low too).

## 4. Gun matrix

*Crops g06, box 9500,7000–12200,9200; g07, box 9300,9000–12200,11500; g08, box
9000,7200–10400,10900.*

![Gun matrix](crops/WNR00003_GUNMAN/g06_gun_matrix.png)

Twelve OR gates each combine a matrix row with one gun-state line, `A`, `B` or `C`
(from WNR00004): five on `A`, two on `B`, five on `C`. The three state rails are separate
vertical lines left of the gates (crop r07): `A` runs from N2 pin 10 down to O2 pin 2, `B`
serves only O2 pins 12 and 4, and `C` runs from O2 pin 9 down to N3 pin 5.
Five columns from R-block B (labelled A7, B2, A4, A3, A1) go to M1 E10–E14, which are
gunman columns 10–14.

| Gate | Row input | State | Diodes on | Conf. |
|---|---|---|---|---|
| N2 pin 8 (9, 10) | ROW_4 | A | A1 | ✔ |
| N2 pin 11 (12, 13) | ROW_5 | A | A3 | ✔ |
| N2 pin 3 (1, 2) | ROW_6 | A | A4 | ✔ |
| N2 pin 6 (4, 5) | ROW_7 | A | A7, B2 | ✔ |
| O2 pin 3 (1, 2) | ROW_8 | **A** | A7 | ✔ r07 (pass 2: was B) |
| O2 pin 11 (13, 12) | ROW_6 | B | A3, A1 | ✔ |
| O2 pin 6 (5, 4) | ROW_7 | B | A7, B2, A4, A3 | ✔ |
| O2 pin 8 (10, 9) | ROW_7 | **C** | A7 | ✔ r07 (pass 2: was B, and the row was ~) |
| N3 pin 8 (9, 10) | ROW_8 | C | A7, B2 | ✔ |
| N3 pin 11 (12, 13) | ROW_9 | C | A4 | ✔ |
| N3 pin 3 (1, 2) | ROW_10 | C | A3 | ✔ |
| N3 pin 6 (4, 5) | ROW_11 | C | A1 | ✔ |
| **G(1)**, **G(2)**, **G(3)** | | | continuations of the N2 pin 8, O2 pin 11 and N3 pin 6 rows: the gun-tip rows | ✔ |
| **/GUN** | | | column A1, also leaves to the right; the label has an overbar (r17), matching the column's low-active sense | ✔ |

The three gun shapes, gunman columns 10–14 (`#` = drawn):

```
        A (up)        B (level)       C (down)
row 4   ....#
row 5   ...#.
row 6   ..#..         ...##
row 7   ##...         ####.           #....
row 8   #....                         ##...
row 9                                 ..#..
row 10                                ...#.
row 11                                ....#
```

`A` and `C` are mirror images of each other about the line between rows 7 and 8, which
supports the pass-2 rail reading. Before pass 2 the row-8 pixel of column 10 was in `B`
instead of `A`, and `C` had no pixel on row 7:

```
before  A (up)        B (level)       C (down)
row 4   ....#
row 5   ...#.
row 6   ..#..         ...##
row 7   ##...         ####.
row 8                 #....           ##...
row 9                                 ..#..
row 10                                ...#.
row 11                                ....#
```

## 5. Walking clock and frames

*Crops g09, box 700,9600–7200,13700; g10, box 2100,10600–4200,12100; g11, box
2100,12100–4300,13600; g12, box 4300,8800–7400,10300.*

![Walking](crops/WNR00003_GUNMAN/g09_walking.png)

| Net | Connections | Conf. |
|---|---|---|
| J4 timing | 4.7 kΩ (drawn "47K") Vcc → pin 7; **15 kΩ** (drawn "15K") pin 7 → pins 6 + 2; 47 µF 25 V (drawn) pins 6 + 2 → GND; 0.1 µF pin 5; pin 8 Vcc, pin 1 GND | ✔ resistors (r13; R6 = 4.7 kΩ and R7 = 15 kΩ sit beside IC16 on the assembly drawing, r20, r21); ? capacitor, U5 |
| G-ON | J4 pin 4 through 100 Ω | ✔ |
| **WALK_CLK** | L4 pin 6 = NOT(J4 pin 3) → J5 pin 12, J6 pin 12, I3 pin 4, L1 pin 5 | ✔ |
| J5 (left) | FF1: J (1), K (4) = P, CLK (12) = WALK_CLK, /CLR (13) = CLR_L; FF2: J (8), K (11) = P, CLK (9) = FF1 Q (3), /CLR (10) = CLR_L | ✔ |
| left frames | K5 pin 6 = AND(4 /Q1, 5 /Q2) (frame 0) → K6 pin 2; K5 pin 3 = AND(1 Q1, 2 /Q2) (frame 1) → K6 pin 5; K5 pin 11 = AND(12 /Q1, 13 Q2) (frame 2) → K6 pin 11 (Q1 = pin 3, /Q1 = pin 2, Q2 = pin 5, /Q2 = pin 6) | ✔ |
| CLR_L | K5 pin 8 = AND(10 L5 pin 3 = NAND(1 Q1, 2 Q2), 9 L5 pin 11 = NAND(12 F(L), 13 G(L))) | ✔ |
| **footsteps L** | I3 pin 6 = NAND(5 CLR_L, 4 WALK_CLK) → connector ⑦ (r11) | ✔ (designator settled by the audit; was J3) |
| J6 (right) | as J5, /CLR = CLR_R | ✔ |
| right frames | L6 pin 3 = AND(1 /Q1, 2 /Q2) (frame 0) → K6 pin 3; L6 pin 6 = AND(4 Q1, 5 /Q2) (frame 1) → K6 pin 6; L6 pin 8 = AND(10 /Q1, 9 Q2) (frame 2) → K6 pin 10 | ✔ r14 |
| CLR_R | L6 pin 11 = AND(12 L5 pin 6 = NAND(5 Q1, 4 Q2), 13 L5 pin 8 = NAND(9 F(R), 10 G(R))) | ✔ r14 |
| **footsteps R** | L1 pin 6 = AND(5 WALK_CLK, 4 CLR_R) → connector ⑧ | ✔ r12: drawn without an output bubble, an AND, as the 7408 grid says (U2 settled) |
| HITL7, HITR7 | K6 pins 14 (4A), 13 (4B) | ✔ |
| GND | K6 pin 15 | ✔ |
| **FRAME0** | K6 pin 4 (1Y); L4 pin 12 = /FRAME0 | ✔ |
| **FRAME1** | K6 pin 7 (2Y); L4 pin 10 = /FRAME1 | ✔ |
| **FRAME2** | K6 pin 9 (3Y); L4 pin 8 = /FRAME2 | ✔ |
| **GM_HIT** | K6 pin 12 (4Y) | ✔ |

Each walking counter counts 0 → 1 → 2 and clears itself on reaching 3. It is held at
0 while F·G (from WNR00002, part 2) is high, which stops the walking. The clock period
is 0.693 × (4.7 k + 2 × 15 k) × C: **1.13 s** per frame with the drawn 47 µF, or
**0.113 s** with the 4.7 µF that the assembly drawing's parts list gives for C2, the
capacitor placed beside IC16 (U5). The earlier figure, 0.22 s, used a misread 1 kΩ.
The left footsteps gate is a NAND and the right one an AND, so the two footstep outputs
idle at opposite levels.

## 6. H select and facing

*Crop g13, box 5300,11200–7600,13600.*

![H select](crops/WNR00003_GUNMAN/g13_h_select_facing.png)

| Net | Connections | Conf. |
|---|---|---|
| 2H(L), 4H(L), 8H(L), 16H(L) | M6 pins 2, 5, 11, 14 | ✔ |
| 2H(R), 4H(R), 8H(R), 16H(R) | M6 pins 3, 6, 10, 13 | ✔ |
| GND | M6 pin 15 | ✔ |
| FACE | O1 pin 6 = NAND(5 O1 pin 3, 4 O1 pin 11); O1 pin 3 = NAND(1 COMP WINDOW(L), 2 E(L)); O1 pin 11 = NAND(12 /COMP WINDOW(L), 13 E(R)) = the drawn gunman's E | ✔ r18 (native resolution); neither E label has an overbar: the bar under "E(L)" is the overbar of the COMP WINDOW label below it |
| **2HC** | M2 pin 6 = M6 1Y (4) ⊕ FACE (5) → M1 pin 15 | ✔ |
| **4HC** | M6 2Y pin 7 → M2 pin 9; FACE → M2 pin 10; XOR output M2 pin 8 → M1 pin 14, N7 pin 11 | ✔ |
| **8HC** | M6 3Y pin 9 → M2 pin 12; FACE → M2 pin 13; XOR output M2 pin 11 → M1 pin 13, N7 pin 10 | ✔ |
| **16HC** | M6 4Y pin 12 → M2 pin 1; FACE → M2 pin 2; XOR output M2 pin 3 → M1 pin 11, N7 pin 9 | ✔ |

## 7. Output gates

*Crop g14, box 7300,11400–12600,13800.*

![Outputs](crops/WNR00003_GUNMAN/g14_outputs.png)

| Net | Connections | Conf. |
|---|---|---|
| **/COMP WINDOW(L)** | K3 pin 6 = NAND(4 H-WINDOW(L), 5 V-WINDOW(L)) | ✔ |
| **COMP WINDOW(L)** | K3 pin 8 = NOT(pins 9 + 10) | ✔ |
| **/COMP WINDOW(R)** | K3 pin 11 = NAND(12 H-WINDOW(R), 13 V-WINDOW(R)) | ✔ |
| SCORE_CACTUS | K3 pin 3 = NOT(pins 1 + 2 /SCORE & CACTUS) | ✔ |
| /GMAN_PIX | K4 pin 13 = NOR(12 G-MAN FOOT, 11 G-MAN BODY) | ✔ r15 |
| **G-MAN(L)** | L3 pin 6 = NOR(4 /GMAN_PIX, 5 /COMP WINDOW(L), 2 SCORE_CACTUS, 1 FLASH(L)); 0.001 µF to GND. Strobe pin 3 is not drawn (an open 7425 strobe reads high, which enables the gate) | ✔ r15 |
| **G-MAN(R)** | L3 pin 8 = NOR(10 /GMAN_PIX, 12 /COMP WINDOW(R), 9 FLASH(R), 13 SCORE_CACTUS); 0.001 µF to GND; strobe pin 11 not drawn | ✔ r15 |
| **/G-MAN(C)** | K4 pin 1 = NOR(3 G-MAN(L), 2 G-MAN(R)) | ✔ |
| **G-MAN(C)** | L4 pin 2 | ✔ |
| L_HITX | L2 pin 8 = HITL7 (10) ⊕ G-MAN(L) (9) | ✔ |
| R_HITX | L2 pin 11 = G-MAN(R) (12) ⊕ HITR7 (13) | ✔ |
| **G-MAN(L) OUT** | L1 pin 11 = AND(13 L_HITX, 12 /COMP SYNC (R)) | ✔ r16 (pass 2 restores the original pins; see the review log) |
| **G-MAN(R) OUT** | L1 pin 8 = AND(9 R_HITX, 10 /COMP SYNC (R)) | ✔ |

The gunman is drawn only inside its window, never on a score digit or cactus, and
not while its FLASH is active. A hit inverts the gunman's output (L2); how that combines with the
video mixer to show the dead gunman in black is for the mixer trace.

## Not in this part

- **WNR00002 (part 2):** the gunman position counters that make `1V(L)`…`8V(L)`,
  `2H(L)`…`16H(L)`, `H-WINDOW`, `V-WINDOW` for each side; `E(L)`, `E(R)` (facing),
  `F`, `G` (walking), `HITL7`, `HITR7`, `FLASH(L)`, `FLASH(R)`.
- **WNR00004:** the gun-state lines `A`, `B`, `C`, `D` (bullet-direction section) and the video mixer that uses `N(n)`, `G-MAN(L) OUT`, `G-MAN(R) OUT`.

## Unresolved

| # | What | Crop | Alternatives | Effect |
|---|---|---|---|---|
| U1 | M1 E15 (pin 16) not drawn | g05 | open (reads high: column 15 never drawn) or tied off the crop | column 15 of the gunman |
| U3 | N6 stored-image orientation, especially the dead page | g01, r18 | O1's E inputs are now confirmed from the scan. N6 B0–B7 feed N7 D7–D0, but the scan does not give PROM contents. The dead-page bit reversal is a draft-content choice, not a wiring conclusion | mirror of the body; verify both pages separately |
| U5 | Walking clock capacitor: the schematic draws 47 µF 25 V; the assembly drawing places C2 beside IC16 (J4), and its parts list gives C2 = 25 V 4.7 µF (two pieces). The parts list's two 47 µF parts (C4) match the two 47 µF hit one-shots on WNR00002 | r13, r20, r22 | 47 µF (schematic): 1.13 s per walking frame; 4.7 µF (assembly): 0.113 s | walking speed and footstep rate; real-cabinet footage confirms 4.7 µF |

## Independent review log (2026-11-28)

- **Facing corrected:** native source box 4900,12800–6900,13700 shows E(L) and E(R), without overbars, at O1 pins 2 and 13. The overbar on the adjacent COMP WINDOW label is visible for comparison. This independently supports `FACE_FROM_E=1`; rendered appearance was not used to read these labels.
- **M6 pin transcription corrected:** g13 shows 2Y=7, 3Y=9, 4Y=12. The old table put downstream M2 input numbers in parentheses as though they were M6 output pins. The selected signals are unchanged.
- **Output pins corrected (reverted in pass 2, see below):** g14 shows L_HITX at L1 pin 12 and sync at pin 13. Also resolved L3 pin 12 as the right window and pin 9 as right FLASH. These are pin-level corrections with no Boolean change.
- **Capacitors confirmed, delays unproven:** g14 draws 0.001 µF at both L3 outputs. It does not specify an inertial delay or a 74279 minimum-pulse filter. Those numerical reference-model assumptions require separate evidence.
- **Body mapping confirmed:** g01 shows N6 B0–B7 to N7 D7–D0. A PROM page can still contain a reversed image despite correct wiring.
- **Footsteps designator still open:** the native footsteps crop (now r11) resembles I3 more than the mixer sheet's J3. I3 is a candidate, not a confirmed correction; check its board-wide pin allocation before resolving the clash.

![O1 facing labels, native resolution](crops/WNR00003_GUNMAN/r18_facing.png)

*r18 – box 4900,12800–6900,13700, native resolution.* The first pass's evidence is in the r crops.

## Independent review log, pass 2 (2026-11-29)

A complete pass over every row of this trace against the native scan, read before the
trace's conclusions. No HDL, simulation or PROM draft was used as evidence. The r crops
are native resolution.

**Changes that alter behaviour**

| Item | Before | Scan shows | Crop |
|---|---|---|---|
| Gun matrix, O2 pin 3 (ROW_8, column A7) | state B | state **A**: the A rail continues past N2 pin 5 and ends at O2 pin 2; the B rail starts at O2 pin 12 | r07 |
| Gun matrix, O2 pin 8 (column A7) | state B; row ROW_7 or ROW_8 (~) | state **C**: the C rail runs up from N3 pin 5 to O2 pin 9, apart from the B rail, which turns off to its arrow. Row **ROW_7**: that line continues down past O2 pin 5 to pin 10 | r07 |
| Walking clock, J4 pin 7 → pins 6/2 resistor | 1 kΩ | **15 kΩ** (drawn "15K"; R7 = 15 kΩ beside IC16 on the assembly drawing). The Vcc resistor is 4.7 kΩ (drawn "47K", R6 = 4.7 kΩ) | r13, r20, r21 |
| Walking clock capacitor | 47 µF, ✔ | 47 µF drawn, but the assembly drawing's C2 at IC16 is 4.7 µF: open, U5 | r13, r20, r22 |
| Footsteps R, L1 pin 6 | ~ NAND symbol against a 7408 | **AND**: no output bubble, matching the grid (U2 settled) | r12 |

Consequences: gun shape A gains a pixel at row 8, column 10; shape B loses that pixel;
shape C gains a pixel at row 7, column 10, so A and C now mirror each other. The walking
frame period is 1.13 s or 0.113 s depending on U5, not 0.22 s.

**Corrections without a Boolean change**

- L1 left output gate: the lower input, from the /COMP SYNC (R) line, is labelled **12**,
  so L_HITX is on pin **13** (r16). This restores the original trace and reverses the
  first pass's swap; the reference pin choice made after the first pass should be
  rechecked.
- K4 is drawn as a NOR (OR shape with a bubble), not an AND shape (r15).
- Column A1's output label is **/GUN** (overbar, r17).
- R-block B: three left pins under two labels, "A8" and "B8"; COL9 is the third pin,
  COLB1 and COLB2 the first two (r19). COL6's label is "? 6".
- E1's gate (M5 pin 3) is confirmed: M5's other gates are used here.
- L3's strobe pins 3 and 11 are not drawn.

**Checked and confirmed as traced** (crop): N6/N7 pins and the B0 → D7 bit order (r01);
the O6/O5 selects, GV1–GV4 to O5 A–D and N6 A0–A3, and GM_HIT to O5 /G1, /G2 and N6 A4,
crossing /COMP WINDOW(L) without a dot (r02); every main-matrix diode and its row (r03,
r04, r06); the gated rows M3 pin 8, M4 pins 6 and 11, M5 pins 6 and 8 and their inputs
(r05, r06); M1 inputs E0–E14, its select pins and W (r10); the gun-matrix rows and diodes
apart from the two rail corrections (r07–r09); J5, J6, K5, L5, L6, K6 and the L4 frame
inverters (r14); M6, M2 and O1 (r18); K3, L3, K4, L2, L1 and L4 outputs and both
0.001 µF capacitors (r15, r16); the diode count against the assembly drawing (l01); every
chip type against the grid.

**Board-wide pin audit (2026-11-29): U4 settled.** The footsteps gate is **I3**
gate 2 (pins 4, 5, 6), not J3. Three things agree:

- the label has a flat bar at the top *and* at the bottom, as this writer's I3 on
  WNR00002 (the /H-BL and /COMP SYNC gates), while his J (J4, J5 beside it) has a top bar
  and a hook curving up at the bottom (r11);
- WNR00004 uses all four J3 gates in the mixer, with the designator written clearly, so
  J3 pin 6 is taken;
- WNR00002 uses I3 gates 3 and 4 only (timing trace); gate 2 is used nowhere else on the
  three sheets.

Both chips are 7400s on the grid, so the logic does not change; only the designator in
the net tables does. Full audit: `docs/trace/INDEPENDENT_REVIEW.md`, second section.

## Review checklist

- [x] Row select and body (section 1)
- [x] Main diode matrix: every row and column (section 2) and the diode count
- [x] Column gates and M1 inputs (section 3)
- [x] Gun matrix rows, states and diodes (section 4)
- [x] Walking clock, counters and frame select (section 5); capacitor value open (U5)
- [x] H select and facing (section 6)
- [x] Output gates (section 7)
- [x] U2 (settled: AND)
- [x] U4 (settled by the board-wide audit: I3)
- [ ] U1, U3, U5 (open)
