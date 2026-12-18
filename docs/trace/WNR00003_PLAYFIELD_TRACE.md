# WNR00003 – Main PCB, playfield: trace

| | |
|---|---|
| **Board** | Main PCB, Taito G-92 *Western Gun*, drawing WNR00003 "Score Displays" (配線図-B, issue stamp 53.7.26) |
| **Sections** | Right half: "Cactus & Rocks Position" and "Cactus & Rocks Generation"; top middle: H-address and V-address decoders; top left: "Score Storage & Display" and "Time Storage" |
| **Sources** | sheet WNR00003 (the sheet), sheet WNN0001A (chip grid), service manual page 6 ("Adjustment for playing time"), photos of real cabinets (cactus and digit positions only) |
| **Status** | Independently reviewed against the scan, every row (pass 2, 2026-11-29; see the [review log](#independent-review-log)). No behaviour-changing correction. Open: U1, U2, U3, U5 |

Every playfield circuit is on this sheet. The gunman generation in its
lower left belongs to the gunman trace. The timing signals (`2H`…`256H`, `1V`…`128V`,
`/COMP SYNC (R)`) come from WNR00002 ([timing trace](WNR00002_TIMING_TRACE.md));
the hit, bullet and reset signals (`HIT3`, `HIT5`, `HITL1`, `HITR1`, `/BULLET(L)`,
`/BULLET(R)`, `/RST`, `/G-MAN(C)`) come from the gunman and bullet traces and are inputs here.

## How to review this trace

1. Open each crop next to its section. Every crop is in
   [`crops/WNR00003_PLAYFIELD/`](crops/WNR00003_PLAYFIELD/), and its pixel box in the
   full-resolution scan is given in the section heading (format `x0,y0–x1,y1`;
   the WNR00003 scan is 19840 × 14053).
2. Check each row of each net table against the crop. Confidence marks:
   - **✔** clear on the scan
   - **~** probable: needs a small inference, which is written next to it
   - **?** uncertain: alternatives are listed in [Unresolved](#unresolved)
3. The [parts check](#parts-check) compares every chip type with the assembly
   drawing's chip grid. Every one matches.
4. Tick the [review checklist](#review-checklist) at the end.

Signal names are the sheet's where it gives one. A leading `/` means the sheet draws
an overbar. Names in `CAPS_WITH_UNDERSCORES` are given by this trace. `P` is the
pulled-up logic high.

**Handwriting.** The writer's "9" looks like "P" and "2" looks like "ス": "1µF ス5V"
is 25 V and "3スV" is 32V, so the A7 resistor "ススK" is **22 k**. The subscripts of
the H-address labels are tiny; where one could be read two ways, the screenshots
settle it and the row says so. The writer sometimes uses the same "P" shape for an 8:
the mirror input at A9 pin 4 reads "PH" where only `8H` fits
([r08](crops/WNR00003_PLAYFIELD/r08_8h_glyph.png)), while elsewhere 8 is a two-loop
figure ("8V" at A9 pin 10, [r09](crops/WNR00003_PLAYFIELD/r09_score_gate.png)). So a
"P" subscript can be 8 or 9; A10's `H8` and B5's `H9` are each settled by the screenshots.

![Sheet](crops/WNR00003_PLAYFIELD/p00_overview.png)

*p00 – the sheet without the title block, box 700,400–19700,12200.*

## Block diagram

```mermaid
flowchart LR
    HIT3["HIT3"] --> C4["C4 7493<br/>hit counter"]
    C4 -- "QA, QB" --> ROM["C3, D4 PROMs<br/>rock map"]
    V["32V 64V 128V"] --> ROM
    ROM --> D3["D3 74150<br/>H cell 32H–256H"]
    D3 -- "/ROCKS WINDOW" --> B8
    C4 -- QC --> A4["A4 74157<br/>cactus H cells"]
    HD["A3 74154<br/>H0–H15"] --> A4
    VD["B3 7442<br/>V0–V7"] --> B4["B4 7427<br/>cactus windows"]
    A4 --> B4
    A6["A6 74279<br/>shot latches"] --> B4
    B4 --> B5["B5 7425<br/>/CACTUS WINDOW"]
    B5 --> C7["C7 PROM<br/>cactus / rock shape"]
    C7 --> C8["C8 74151<br/>mirrored on 256H"]
    C8 -- "/CACTUS & ROCKS" --> B8["B8 7402"]
    B5 --> B8
    B8 -- CACTUS --> A5["A5 7410<br/>bullet × cactus"]
    A5 --> A6
    B8 -- ROCKS --> B7["B7 7474<br/>rock hit"]
    SC["score counters<br/>B10 B13 C10 C13 7490"] --> MUX["B11 C11 B12 C12<br/>74151 digit mux"]
    TIME["E12 555 → A12 A11 74192<br/>time 90 → 00"] --> MUX
    MUX --> D12["D12 7448"]
    D12 --> SEG["D13 D11 D10 7410<br/>segment font"]
    SEG --> D9["D9 7430 → A10 → SCORE"]
    TIME --> GON["G-ON latch<br/>2SB77 + 2SC458"]
```

## Parts check

The sheet's designators are grid positions on the board; the assembly drawing's chip
grid (crop l01 for rows A–D; rows E–M in the
[timing trace](WNR00002_TIMING_TRACE.md#parts-check) crops) gives each position's type.

| Sheet | Assembly grid | Sections used here | Conf. |
|---|---|---|---|
| A3 | IC22 **74154** | whole package (H-address) | ✔ |
| A4 | IC20 **74157** | sections 1–3 | ✔ |
| A5 | IC4 **7410** | all 3 | ✔ |
| A6 | IC24 **74279** | all 4 latches | ✔ |
| A7 | IC17 **74121** | whole package | ✔ |
| A8 | IC7 **7427** | gates 1, 2 | ✔ |
| A9 | IC11 **7486** | gate 3 (16V ⊕ 8V); gates 1, 2, 4 are C8's mirroring (section 3) | ✔ |
| A10 | IC5 **7420** | both | ✔ |
| A11, A12 | IC23 **74192** | whole package | ✔ |
| A13 | IC6 **7425** | both | ✔ |
| B3 | IC25 **7442** | whole package (V-address) | ✔ |
| B4 | IC7 **7427** | all 3 | ✔ |
| B5 | IC6 **7425** | both | ✔ |
| B6 | IC4 **7410** | all 3 | ✔ |
| B7 | IC10 **7474** | FF2 | ✔ |
| B8 | IC2 **7402** | gates 1–3 | ✔ |
| B9 | IC1 **7400** | all 4 | ✔ |
| B10, B13, C10, C13 | IC12 **7490** | whole package | ✔ |
| B11, B12, C11, C12, C8 | IC21 **74151** | whole package | ✔ |
| C3, D4, C7 | IC27, IC28, IC29 **P-ROM** (labelled 黄 yellow, 緑 green, 白 white) | 32 × 8 | ✔ |
| C4 | IC13 **7493** | whole package | ✔ |
| C9 | IC7 **7427** | all 3 | ✔ |
| D3 | IC26 **74150** | whole package | ✔ |
| D8 | IC19 **7408** | gates 1, 2 | ✔ |
| D9 | IC8 **7430** | the one gate | ✔ |
| D10, D11, D13 | IC4 **7410** | D10 all 3; D11 all 3; D13 all 3 | ✔ |
| D12 | IC9 **7448** | whole package | ✔ |
| E10 | IC1 **7400** | gate 2 (as an inverter) | ✔ |
| E12 | IC16 **555** | whole package | ✔ |
| E13 | IC3 **7404** | 1→2, 3→4, 9→8 | ✔ |

Pinouts used for the checks (standard TI pinouts, PROM as 82S123):

| Type | Pins |
|---|---|
| 32 × 8 PROM | O1–O7 1–7 (sheet B0–B6), GND 8, O8 9 (sheet B7), A0–A4 10–14, /CE 15 |
| 74150 | E7…E0 1…8, /G 9, W 10, D 11, C 13, B 14, A 15, E15…E8 16…23 |
| 74151 | D3 1, D2 2, D1 3, D0 4, Y 5, W 6, /G 7, C 9, B 10, A 11, D7 12, D6 13, D5 14, D4 15 |
| 74154 | outputs 0–10 on 1–11, 11–15 on 13–17; /G1 18, /G2 19; D 20, C 21, B 22, A 23 |
| 7442 | outputs 0–6 on 1–7, 7 on 9; D 12, C 13, B 14, A 15 |
| 74157 | S 1, 1A 2, 1B 3, 1Y 4, 2A 5, 2B 6, 2Y 7, 3Y 9, 3B 10, 3A 11, /G 15 |
| 74279 | 1: /R 1, /S1 2, /S2 3, Q 4 · 2: /R 5, /S 6, Q 7 · 3: Q 9, /R 10, /S1 11, /S2 12 · 4: Q 13, /R 14, /S 15 |
| 7425 | 1: 1, 2, 4, 5 → 6, strobe 3 · 2: 9, 10, 12, 13 → 8, strobe 11 |
| 7427 | 1: 1, 2, 13 → 12 · 2: 3, 4, 5 → 6 · 3: 9, 10, 11 → 8 |
| 7410 | 1: 1, 2, 13 → 12 · 2: 3, 4, 5 → 6 · 3: 9, 10, 11 → 8 |
| 7420 | 1: 1, 2, 4, 5 → 6 · 2: 9, 10, 12, 13 → 8 |
| 7490 | CKB 1, R0 2, 3, R9 6, 7, QC 8, QB 9, QD 11, QA 12, CKA 14 |
| 74192 | B 1, QB 2, QA 3, DOWN 4, UP 5, QC 6, QD 7, D 9, C 10, /LOAD 11, /CO 12, /BO 13, CLR 14, A 15 |
| 7448 | B 1, C 2, /LT 3, /BI·/RBO 4, /RBI 5, D 6, A 7, e 9, d 10, c 11, b 12, a 13, g 14, f 15 |
| 74121 | /Q 1, A1 3, A2 4, B 5, Q 6, Rint 9, Cext 10, Rext/Cext 11 |
| 7474, 7493, 7486, 7402, 7400, 7408, 7430, 7404, 555 | standard |

Every pin number drawn on these sections agrees with these pinouts. A6 is drawn as
four pairs of cross-coupled NAND gates labelled "A6"; the pin numbers are those of a
74279's four S̄R̄ latches, which the grid confirms.

## 1. H-address and V-address decoders

*Crop p03, box 10300,700–13300,4000.*

![Decoders](crops/WNR00003_PLAYFIELD/p03_address_decoders.png)

| Net | Connections | Conf. |
|---|---|---|
| 32H, 64H, 128H, 256H | A3 pins 23 (A), 22 (B), 21 (C), 20 (D) | ✔ |
| GND | A3 pins 18, 19 (/G1, /G2) | ✔ |
| H0 … H15 | A3 outputs 0 … 15 (pins 1–11, 13–17), labelled H0 … H15 with arrows up | ✔ |
| 32V, 64V, 128V | B3 pins 15 (A), 14 (B), 13 (C) | ✔ |
| GND | B3 pin 12 (D) | ✔ |
| V0 … V7 | B3 outputs 0 … 7 (pins 1–7, 9) | ✔ |

`Hn` is low while the H count is in 32-pixel cell n (H = 32n … 32n + 31); `Vn` is low
in 32-line cell n. The sheet draws no overbars on these labels, but both chips have
active-low outputs, and every use below takes them as active low.

## 2. Rocks

*Crops p01, box 13300,1100–16800,3800; p02, box 14600,3000–16800,4300.*

![Rock map](crops/WNR00003_PLAYFIELD/p01_rock_map.png)

| Net | Connections | Conf. |
|---|---|---|
| HIT3 | C4 pin 14 (CKA), arrow from the left | ✔ |
| HIT_CNT_A | C4 pin 12 (QA), C4 pin 1 (CKB); C3 pin 13 (A3), D4 pin 13 (A3) | ✔ |
| HIT_CNT_B | C4 pin 9 (QB); C3 pin 14 (A4), D4 pin 14 (A4) | ✔ |
| HIT_CNT_C | C4 pin 8 (QC); runs down to A4 pin 1 (S) | ✔ |
| GND | C4 pins 2, 3 (R0): the hit counter is never cleared | ✔ |
| 32V, 64V, 128V | C3 and D4 pins 10, 11, 12 (A0, A1, A2) | ✔ |
| GND | C3, D4 pin 15 (/CE) | ✔ |
| C3 → D3 | C3 B7 (pin 9) → D3 E0 (pin 8); B6 (7) → E1 (7); … B0 (1) → E7 (1) | ✔ |
| D4 → D3 | D4 B7 (pin 9) → D3 E8 (pin 23); … B0 (1) → E15 (pin 16) | ✔ |
| 32H, 64H, 128H, 256H | D3 pins 15 (A), 14 (B), 13 (C), 11 (D) | ✔ |
| GND | D3 pin 9 (/G) | ✔ |
| **/ROCKS WINDOW** | D3 pin 10 (W) | ✔ |

So the rock map has 16 H cells (cell n = bit 7 − n of C3 for n < 8, bit 15 − n of D4
for n ≥ 8), 8 V cells, and 4 pages selected by the hit counter's QA and QB. This is
the wiring `prom_draft/make_rocks.py` assumes.

## 3. Cactus and rock generation

*Crops p08, box 14700,8700–17400,12100; p09, box 17200,8700–19700,12100.*

![Generation](crops/WNR00003_PLAYFIELD/p08_generation.png)

![Outputs](crops/WNR00003_PLAYFIELD/p09_playfield_outputs.png)

| Net | Connections | Conf. |
|---|---|---|
| 2V, 4V, 8V, 16V | C7 pins 10, 11, 12, 13 (A0–A3) | ✔ |
| /CACTUS WINDOW | C7 pin 14 (A4); B8 pin 5 | ✔ |
| GND | C7 pin 15 (/CE) | ✔ |
| C7 → C8 | B0 (1) → D0 (4); B1 (2) → D1 (3); B2 (3) → D2 (2); B3 (4) → D3 (1); B4 (5) → D4 (15); B5 (6) → D5 (14); B6 (7) → D6 (13); B7 (9) → D7 (12) | ✔ |
| GND | C8 pin 7 (/G) | ✔ |
| MIR_4 | A9 pin 3 = 4H (pin 1) ⊕ 256H (pin 2) → C8 pin 11 (A) | ✔ |
| MIR_8 | A9 pin 6 = 8H (pin 4) ⊕ 256H (pin 5) → C8 pin 10 (B) | ✔ |
| MIR_16 | A9 pin 11 = 16H (pin 12) ⊕ 256H (pin 13) → C8 pin 9 (C) | ✔ |
| **/CACTUS & ROCKS** | C8 pin 6 (W); B8 pins 6, 9 | ✔ |
| **CACTUS** | B8 pin 4 = NOR(pin 5 /CACTUS WINDOW, pin 6 /CACTUS & ROCKS); B8 pin 3; E10 pins 4, 5; leaves as `CACTUS` | ✔ |
| **/CACTUS** | E10 pin 6, labelled `CACTUS` with overbar | ✔ |
| **ROCKS** | B8 pin 10 = NOR(pin 8 /ROCKS WINDOW, pin 9 /CACTUS & ROCKS); 0.001 µF to GND; D8 pin 4; leaves as `ROCKS` (to B7 pin 12) | ✔ |
| SCORE | B8 pin 2 (from section 6) | ✔ |
| **/SCORE & CACTUS** | B8 pin 1 = NOR(pin 2 SCORE, pin 3 CACTUS); 0.001 µF to GND; D8 pin 1; also leaves upwards | ✔ |
| /COMP SYNC (R) | D8 pin 2, labelled `COMP SYC(R)` with overbar (from WNR00002's undesignated inverter) | ✔ |
| **/SCORE & CACTUS OUT** | D8 pin 3 | ✔ |
| /G-MAN(C) | D8 pin 5 (from the gunman section) | ✔ |
| **ROCKS OUT** | D8 pin 6 = ROCKS · /G-MAN(C) | ✔ |

C7's lower half (A4 = 0, inside a cactus window) holds the cactus and its upper half
the rock, each 16 rows of 2 lines over a 32-line V cell and 8 bits of 4 pixels over a
32-pixel H cell. On the right half of the screen (256H = 1) the bit order is
reversed, so shapes there are mirrored. This is the wiring
`prom_draft/make_cactus.py` assumes. ROCKS OUT is gated off where the gunman is
(`/G-MAN(C)`), so a gunman passes in front of the rocks.

## 4. Cactus positions and removal latches

*Crops p04, box 13300,3300–19400,7500; d01, box 13880,4050–14450,5000; d02, box
14900,3820–15400,5000; p05, box 15600,3800–18700,6300; p06, box 15100,5600–17500,6600.*

![Cactus position](crops/WNR00003_PLAYFIELD/p04_cactus_position.png)

| Net | Connections | Conf. |
|---|---|---|
| HIT_CNT_C | A4 pin 1 (S) | ✔ |
| GND | A4 pin 15 (/G) | ✔ |
| A4 inputs | 1A (2) = H8, 1B (3) = H10, 2A (5) = H5, 2B (6) = H8, 3A (11) = H7, 3B (10) = H10 | ✔ / ~ 2A and 2B: see below |
| CAC1_H | A4 pin 4 (1Y) → B4 pin 13 | ✔ |
| CAC2_H | A4 pin 7 (2Y) → B4 pin 5 | ✔ |
| CAC3_H | A4 pin 9 (3Y) → B4 pin 9 | ✔ |
| **CAC1_WIN** | B4 pin 12 = NOR(pin 13 CAC1_H, pin 1 V1, pin 2 CAC1_SHOT); 0.001 µF to GND; B5 pin 10; A5 pin 3 | ✔ |
| **CAC2_WIN** | B4 pin 6 = NOR(pin 5 CAC2_H, pin 3 V3, pin 4 CAC2_SHOT); 0.001 µF to GND; B5 pin 12; A5 pin 9 | ✔ |
| **CAC3_WIN** | B4 pin 8 = NOR(pin 9 CAC3_H, pin 11 V6, pin 10 CAC3_SHOT); 0.001 µF to GND; B5 pin 13; A5 pin 1 | ✔ |
| **CAC4_WIN** | B5 pin 6 = NOR(pin 1 V4, pin 2 H9, pins 4 + 5 CAC4_SHOT); 0.001 µF to GND; B5 pin 9; B6 pin 3 | ✔ |
| **/CACTUS WINDOW** | B5 pin 8 = NOR(pins 9, 10, 12, 13 = the four windows); → C7 pin 14, B8 pin 5 | ✔ |
| (strobes) | B5 pins 3 and 11 are not drawn ([r06](crops/WNR00003_PLAYFIELD/r06_b5_gate1.png), [r07](crops/WNR00003_PLAYFIELD/r07_b5_gate2.png): no stub on either gate) | ✔ not drawn; open TTL inputs read high, which enables both gates (A13's strobes, by contrast, are drawn to P). Former U4 |
| BULLET_ANY | B6 pin 8 = NAND(pin 9 /BULLET(R), pins 10 + 11 /BULLET(L)); A5 pins 5, 11, 13; B6 pin 5; A7 pin 5; B7 pin 11 | ✔ |
| CACTUS | A5 pins 4, 10, 2; B6 pin 4 | ✔ |
| CAC1_HIT, CAC2_HIT, CAC3_HIT | A5 pin 6 = NAND(3, 4, 5); pin 8 = NAND(9, 10, 11); pin 12 = NAND(1, 13, 2) | ✔ |
| CAC4_HIT | B6 pin 6 = NAND(pin 3 CAC4_WIN, pin 4 CACTUS, pin 5 BULLET_ANY) | ✔ |
| CAC1_SHOT | A6 latch 1: /S1 (2) + /S2 (3) = CAC1_HIT, /R (1) = /RST, Q (4) → B4 pin 2 | ✔ |
| CAC2_SHOT | A6 latch 4: /S (15) = CAC2_HIT, /R (14) = /RST, Q (13) → B4 pin 4 | ✔ |
| CAC3_SHOT | A6 latch 3: /S1 (11) + /S2 (12) = CAC3_HIT, /R (10) = /RST, Q (9) → B4 pin 10 | ✔ |
| CAC4_SHOT | A6 latch 2: /S (6) = CAC4_HIT, /R (5) = /RST, Q (7) → B5 pins 4, 5 | ✔ |
| /RST | A6 pins 1, 14, 10, 5 (from WNR00004) | ✔ |
| (100 pF) | 100 pF to GND on the CACTUS line beside B6 | ✔ the CACTUS vertical runs on past the B6 pin 4 dot into the capacitor, whose other side is GND; the BULLET_ANY vertical beside it passes without a dot ([r01](crops/WNR00003_PLAYFIELD/r01_100p_on_cactus.png)) |

The four cacti, as (V cell, H cell):

| Cactus | C4 QC = 0 | C4 QC = 1 | Screen check |
|---|---|---|---|
| 1 | (V1, H8) | (V1, H10) | 3.jpg: row 0, column 5; 5.jpg and 6.jpg: row 0, column 7 |
| 2 | (V3, H5) | (V3, H8) | 3.jpg: row 2, column 2; 6.jpg: row 2, column 5 |
| 3 | (V6, H7) | (V6, H10) | 3.jpg: row 5, column 4; 5.jpg: row 5, column 7 |
| 4 (fixed) | (V4, H9) | (V4, H9) | all three: row 3, column 6 |

Screen row r is V cell r + 1 and column c is H cell c + 3 (docs/PROM_RECOVERY.md), measured on
the 642 × 482 frames at 55.6 px per H cell and 64 px per V cell. The subscripts of
A4's 2A and 2B could be read as 5 or 6, and 8 or 3; the frames settle them as H5 and
H8. In 5.jpg cactus 2 and in 6.jpg cacti 3 and 4 are missing: they had been shot.

A cactus is removed by its latch: a bullet pixel on a cactus pixel inside cactus k's
window sets latch k, whose Q then holds window k off until `/RST`.

## 5. Rock hit and cactus hit outputs

*Crops p07, box 13300,6200–17800,7600; d03, box 14500,6400–15500,7500; d04, box
16300,6700–17800,7600.*

![Hit outputs](crops/WNR00003_PLAYFIELD/p07_hit_outputs.png)

| Net | Connections | Conf. |
|---|---|---|
| ROCKS | B7 pin 12 (D) | ✔ |
| BULLET_ANY | B7 pin 11 (CLK) | ✔ |
| P | B7 pin 10 (/PRE) | ✔ |
| B7_CLR | A8 pin 12 = NOR(pins 13 + 2 HIT5, pin 1 /G-ON) → B7 pin 13 (/CLR) | ~ pins 13 and 2 are drawn as one boxed input |
| ROCK_HIT | B7 pin 9 (Q) → B6 pins 1, 2, 13 | ✔ |
| **/ROCK HIT** | B6 pin 12 → circled connector ⑥ | ✔ |
| (unused) | B7 pin 8 (/Q) | ✔ |
| CACTUS? | A7 pins 3 + 4 (A1, A2), labelled `CACTUS` | ? U1 ([r03](crops/WNR00003_PLAYFIELD/r03_a7_cactus_label.png)) |
| BULLET_ANY | A7 pin 5 (B) | ✔ |
| A7 timing | 22 kΩ from Vcc to pin 11; 1 µF 25 V between pins 11 and 10 | ✔ (value read as 22 k, see Handwriting) |
| CAC_SND_GATE | A7 /Q (pin 1; no pin number drawn) → A8 pins 3, 4 | ✔ a short bar is drawn directly over the Q at the output corner ([r02](crops/WNR00003_PLAYFIELD/r02_a7_q_bar.png)) |
| 32V | A8 pin 5 | ✔ |
| **CACTUS SOUND** | A8 pin 6 = NOR(/Q, 32V) → circled connector (number faint) | ~ the sound trace reads it as ⑨ |

B7 latches a rock hit: a bullet edge while the rock pixel is on. HIT5 or game-off
clears it. A7 (22 kΩ × 1 µF, t ≈ 0.69 RC ≈ 15 ms) gates 32V, a 246 Hz square wave,
for the cactus-hit sound.

## 6. Score storage and display

*Crops s00, box 700,400–12600,6700; s01, box 700,2300–3400,6600; s02, box
2300,2800–5600,4500; s03–s05 (one per mux); s06, box 1900,650–4100,2500; s07, box
2900,2000–4700,3100; d05, d06; s08, box 5000,500–9900,3600.*

![Score](crops/WNR00003_PLAYFIELD/s00_score_overview.png)

### Score counters

| Net | Connections | Conf. |
|---|---|---|
| HITR1 | B10 pin 1 (CKB) | ✔ |
| HITL1 | B13 pin 1 (CKB) | ✔ |
| G-ON PULSE | R0 (pins 2, 3) of B10, B13, C10, C13 | ✔ |
| GND | R9 (pins 6, 7) of all four | ✔ |
| (open) | B10, B13 pin 14 (CKA) and pin 12 (QA): not drawn | ✔ |
| SCL_U1, SCL_U2, SCL_U3 | B10 QB (9), QC (8), QD (11); QD also → C10 pin 14 (CKA) | ✔ |
| SCR_U1, SCR_U2, SCR_U3 | B13 QB (9), QC (8), QD (11); QD also → C13 pin 14 | ✔ |
| SCL_T0…T3 | C10 QA (12), QB (9), QC (8), QD (11); QA also → C10 pin 1 (CKB) | ✔ |
| SCR_T0…T3 | C13 QA (12), QB (9), QC (8), QD (11); QA also → C13 pin 1 | ✔ |

B10 and B13 use only their ÷5 half, so QB–QD count 0–4 and the units digit is
(QD QC QB 0) = 0, 2, 4, 6, 8: **two points per hit**. C10 and C13 are BCD tens
counters, clocked when the units digit wraps from 8 to 0.

### Digit multiplexers

| Mux | → D12 | D0 | D1 | D2 | D3 | D4, D5 | D6 | D7 | Conf. |
|---|---|---|---|---|---|---|---|---|---|
| B11 | A (pin 7) | A11 QA | A12 QA | C10 QA | GND | open | C13 QA | GND | ✔ |
| C11 | B (pin 1) | A11 QB | A12 QB | C10 QB | B10 QB | open | C13 QB | B13 QB | ✔ |
| B12 | C (pin 2) | A11 QC | A12 QC | C10 QC | B10 QC | open | C13 QC | B13 QC | ✔ |
| C12 | D (pin 6) | A11 QD | A12 QD | C10 QD | B10 QD | open | C13 QD | B13 QD | ✔ |

Each mux: A (11) = 16H, B (10) = 32H, C (9) = 64H, /G (7) = GND, output Y (5). Every
D input was followed to its counter pin (s03–s05, s09–s10). D4 and D5 are not drawn;
open TTL inputs read high, so those slots give code 15, which the 7448 blanks.

### Seven-segment font

| Net | Connections | Conf. |
|---|---|---|
| P | D12 pin 3 (/LT) | ✔ |
| 16H | D12 pin 5 (/RBI): tens digits (16H = 0) blank a leading zero | ✔ |
| (open) | D12 pin 4 (/BI·/RBO) | ✔ |
| COL_L | C9 pin 6 = NOR(2H, 4H, /8H) on pins 3, 4, 5 = 8H·/4H·/2H | ~ the three input lines are clear (2H and 4H run to the labelled arrows, /8H drops to the /8H dot, d05); the pin numbers beside them are smudged, and for a NOR it does not matter which is which |
| B9_6 | B9 pin 6 = NAND(pin 4 2H, pin 5 4H) | ✔ |
| COL_R | C9 pin 8 = NOR(pins 10 + 11 /8H, pin 9 B9_6) = 8H·4H·2H | ✔ |
| ROW_TOP | C9 pin 12 = NOR(pin 2 /8H, pin 1 2V, pin 13 4V) = 8H·/4V·/2V | ✔ (d05: the vertical from above ends at the /8H dot) |
| ROW_BAR | D11 pin 12 = NOT(D10 pin 12); D10 pin 12 = NAND(pin 2 4V, pin 13 2V, pin 1 8H) | ✔ (d06: labels 8V, 4V, 2V, 8H) |
| UPPER | 8V (label at the bottom of d06) | ✔ |
| LOWER | /8V (label `8(V)` with overbar) | ✔ |
| segment gates | D13 pin 12 = NAND(13 e, 1 COL_L, 2 LOWER) · D13 pin 6 = NAND(3 d, 4 LOWER, 5 ROW_BAR) · D13 pin 8 = NAND(10 c, 11 LOWER, 9 COL_R) · D11 pin 8 = NAND(9 b, 10 COL_R, 11 UPPER) · D11 pin 6 = NAND(5 a, 4 UPPER, 3 ROW_TOP) · D10 pin 8 = NAND(11 g, 9 ROW_BAR, 10 UPPER) · D10 pin 6 = NAND(3 f, 4 COL_L, 5 UPPER) | ✔ |
| DIGIT_PIX | D9 pin 8 = NAND of the seven segment gates (pins 11, 3, 12, 1, 2, 4, 5); pin 6 drawn as a stub ending in a downward arrow, with no label | ✔ seven inputs ([r04](crops/WNR00003_PLAYFIELD/r04_d9_inputs.png)); ? pin 6, see U2 |

The digit occupies the right 8 pixels of a 16-pixel slot (8H = 1) and lines 8–23 of
its 32-line cell; strokes are 2 pixels or 2 lines thick:

```
pixels 8 9 . . . . 14 15      lines
       a a a a a a a a        8, 9       (a: ROW_TOP · UPPER)
       f           b          10–15      (f: COL_L, b: COL_R; UPPER)
       g g g g g g g g        14, 15     (g: ROW_BAR · UPPER)
       e           c          16–23      (e: COL_L, c: COL_R; LOWER)
       d d d d d d d d        22, 23     (d: ROW_BAR · LOWER)
```

### Score gate

| Net | Connections | Conf. |
|---|---|---|
| DIGIT_ROWS | A9 pin 8 = 16V (pin 9) ⊕ 8V (pin 10) | ✔ |
| DIGIT_CELLS | A10 pin 6 = NAND(pin 1 H5, pin 2 H8, pins 4 + 5 H11) | ~ the pin 2 subscript looks like the writer's 9; the time digits are in H cell 8 on every screenshot |
| V7_ON | B9 pin 8 = NAND(pins 9 + 10 V7) | ✔ |
| SCORE_N | A10 pin 8 = NAND(12 DIGIT_PIX, 13 DIGIT_ROWS, 9 DIGIT_CELLS, 10 V7_ON) | ✔ |
| **SCORE** | B9 pin 11 = NAND(pins 12 + 13 SCORE_N) → B8 pin 2 | ✔ |

Slot n of the mux is (H ÷ 16) mod 8, so H cell 5 shows slots 2, 3 (left score), H cell
8 slots 0, 1 (time) and H cell 11 slots 6, 7 (right score). On 3.jpg the left score,
time and right score sit at screen columns 2, 5 and 8 of the bottom row. The left
score counts HITR1 and the right score HITL1; which player each hit signal belongs
to is settled in the bullet trace.

## 7. Time storage and game on

*Crops s09, box 6700,4000–9900,5300; s10, box 7800,5300–11800,6600; s11, box
7200,1900–10300,4000; x01 (manual).*

![Time counters](crops/WNR00003_PLAYFIELD/s09_time_counters.png)

![Game on](crops/WNR00003_PLAYFIELD/s11_game_on.png)

| Net | Connections | Conf. |
|---|---|---|
| E12 timing | 680 kΩ Vcc → pin 7; 500 kΩ pot + 470 kΩ pin 7 → pins 6 + 2; 1 µF tantalum (タン) 25 V pins 6 + 2 → GND; 0.1 µF pin 5 → GND; pin 8 Vcc, pin 1 GND | ✔ |
| G-ON | E12 pin 4 (reset) through 100 Ω | ? the pin number 4 is drawn twice: here, and on top of the chip tied to Vcc with pin 8 ([r05](crops/WNR00003_PLAYFIELD/r05_e12_pin4.png)). See U5 |
| TICK_N | E12 pin 3, 4.7 kΩ pull-up → E13 pin 1 | ✔ |
| TICK | E13 pin 2 → A12 pin 4 (DOWN) | ✔ |
| P | A12, A11 pin 5 (UP) | ✔ |
| GND | A12, A11 pin 14 (CLR) | ✔ |
| A12 preset | A (15), B (1), C (10), D (9) = GND: units load 0 | ✔ |
| A11 preset | A (15) = P, B (1) = GND, C (10) = GND, D (9) = P: tens load 9 | ✔ |
| /G-ON PULSE | A12, A11 pin 11 (/LOAD) | ✔ |
| A12_BO | A12 pin 13 (/BO) → A11 pin 4 (DOWN) | ✔ |
| (open) | A12, A11 pin 12 (/CO); A11 pin 13 (/BO) | ✔ |
| A11_ZERO | A13 pin 8 = NOR(A11 QA, QB, QC, QD on pins 12, 13, 9, 10); strobe 11 = P | ✔ |
| A12_ZERO | A13 pin 6 = NOR(A12 QA, QB, QC, QD on pins 2, 1, 5, 4); strobe 3 = P | ✔ |
| **/TIME UP** | B9 pin 3 = NAND(pin 1 A11_ZERO, pin 2 A12_ZERO) → the cathode of a 1S2075 in the G-ON circuit | ✔ |
| **/G-ON PULSE** | circled connector ⑤; 1 kΩ to Vcc; 0.1 µF to Vcc; cathode of a 1S2075 whose anode is /G-ON; E13 pin 9 | ✔ |
| **G-ON PULSE** | E13 pin 8 | ✔ |
| **/G-ON** | collector of TR 2SC458; 330 Ω to the base of TR 2SB77H; E13 pin 3 | ✔ |
| G-ON latch | 2SB77H: emitter Vcc, base 100 Ω to Vcc, collector 100 Ω → node GON_M; GON_M 220 Ω → 2SC458 base, 100 Ω base → GND; 2SC458 emitter GND; GON_M → anode of the second 1S2075 (cathode to /TIME UP) | ✔ |
| **G-ON** | E13 pin 4 | ✔ |

**How it works.** Connector ⑤ pulled low (the start input; which switch drives it is
not on this sheet) loads 90 into the time counters through `/G-ON PULSE`, clears the
scores through `G-ON PULSE`, and pulls `/G-ON` low through the diode. The two
transistors then hold each other on: `G-ON` is high and the 555 runs. Each 555 period
counts the time down by one. At 00, `/TIME UP` pulls the latch's base node low
through the second diode, the latch releases, `G-ON` falls and the 555 stops with the
time at 00. While the time is 00 the latch cannot be set except by a new `/G-ON
PULSE`, which also reloads 90.

**Playing time.** With the drawn values the 555 period is 0.693 × (680 k + 2 × (470 k
to 970 k)) × 1 µF = 1.12–1.82 s, so 90 counts last 101–164 s. The manual (x01) says
130–230 s, factory set to 180 s (2.0 s per count). The two disagree by about 30 %;
the capacitor's tolerance or a different fitted value would explain it. See U3.

## Not on this sheet

- The sources of `HIT3`, `HIT5`, `HITL1`, `HITR1`, `/BULLET(L)`, `/BULLET(R)`, `/RST`
  (WNR00002 hit logic, WNR00004) and `/G-MAN(C)` (gunman section): the gunman and bullet traces.
- What drives connector ⑤ (start) and where connectors ⑥ and the cactus-sound output
  go: the wiring harness is not in the repository.

## Unresolved

| # | What | Crop | Alternatives | Effect |
|---|---|---|---|---|
| U1 | A7's A inputs are labelled `CACTUS` with no visible overbar | p07, d03, [r03](crops/WNR00003_PLAYFIELD/r03_a7_cactus_label.png) | (a) `/CACTUS` (E10 pin 6): A7 fires when a bullet edge meets a cactus pixel, which is what a cactus-hit sound needs; (b) `CACTUS` as drawn: A7 would fire on a bullet edge *outside* any cactus. Module parameter, default (a) | cactus-hit sound only |
| U2 | Source of D9 pin 6 (downward unlabelled stub/arrow) | [r04](crops/WNR00003_PLAYFIELD/r04_d9_inputs.png); s06 does not show D9 | P, repeated segment term, or another source; high is an implementation assumption, not a scan reading | digit pixels if the input is not high |
| U3 | Playing time: drawn values give 101–164 s, the manual 130–230 s (180 s factory) | s09, x01 | Model the 555 as a tick counter whose period is a parameter, default 2.0 s (the manual's factory setting) | game length |
| U5 | E12 (555) pin 4 is labelled twice: on top of the chip, tied with pin 8 to Vcc, and on the right side, through 100 Ω to G-ON (E13 pin 4). The right-hand "4" and its resistor are drawn in a darker stroke, perhaps a later addition | [r05](crops/WNR00003_PLAYFIELD/r05_e12_pin4.png), s09 | (a) reset = G-ON through 100 Ω, as traced (default): the timer runs only during a game and stops at 00; (b) reset tied to Vcc and the 100 Ω line a leftover: the 555 never stops, so after 00 the counters would keep counting down (00 → 99 …) while `G-ON` is low, which contradicts the time stopping at 00 | when the time stops; none with (a) |

## Independent review log

### Pass 1 (2026-11-28, focused)

- A7's native label crop ([r03](crops/WNR00003_PLAYFIELD/r03_a7_cactus_label.png)) shows CACTUS beneath a crease that extends across the scan. The crease is not sufficient evidence of an overbar; U1 stays open.
- Expanded the D9 evidence beyond the original s06 crop. Pin 6 ends in an unlabelled downward stub/arrow, so U2 stays open. Updated its crop citation and separated the model's high-input assumption from the drawn connection.

### Pass 2 (2026-11-29, every row)

Every net-table row, pin number, label and overbar of sections 1–7, and the parts
check, was reread on the scan before comparing with the rows above. The scan agrees
with the trace everywhere except the points below. **None of them changes the logic.**

| Item | Before | The scan shows | Crop |
|---|---|---|---|
| 100 pF on CACTUS | ~ (which vertical the capacitor hangs from) | The CACTUS vertical continues past the B6 pin 4 dot into the capacitor: ✔ | [r01](crops/WNR00003_PLAYFIELD/r01_100p_on_cactus.png) |
| A7 output | ~ /Q inferred from the corner | A bar is drawn over the Q: ✔ /Q (pin 1, no number drawn) | [r02](crops/WNR00003_PLAYFIELD/r02_a7_q_bar.png) |
| A7 input label (U1) | open | The line above `CACTUS` is wavy, broken, and runs on well past the label to the right under A7: a fold crease, not a drafted overbar. There is still no scan evidence either way, so U1 stays open | [r03](crops/WNR00003_PLAYFIELD/r03_a7_cactus_label.png) |
| D9 pin 6 (U2) | open | Pin 6's stub turns down and ends in an arrowhead that tapers away from the gate, with no label anywhere below it. U2 stays open | [r04](crops/WNR00003_PLAYFIELD/r04_d9_inputs.png) |
| B5 strobes (former U4) | open | Neither B5 gate has a stub at pin 3 or 11. Not drawn; both possibilities enable the gate, so nothing is left to decide. Moved here | [r06](crops/WNR00003_PLAYFIELD/r06_b5_gate1.png), [r07](crops/WNR00003_PLAYFIELD/r07_b5_gate2.png) |
| E12 pin 4 (new U5) | ✔ G-ON through 100 Ω | Pin 4 is also written on top of the chip, inside a loop tied to Vcc with pin 8. The drawing contradicts itself; the trace keeps G-ON (see U5) | [r05](crops/WNR00003_PLAYFIELD/r05_e12_pin4.png) |
| "P" = 8 or 9 | Handwriting note covered 9 only | The same glyph stands for 8 at A9 pin 4 ("PH" = 8H). Added to the Handwriting note | [r08](crops/WNR00003_PLAYFIELD/r08_8h_glyph.png), [r09](crops/WNR00003_PLAYFIELD/r09_score_gate.png) |

Checked and agreeing, in brief:

- A3 and B3: pins and labels.
- C4: HIT3 on pin 14, QA → CKB, QA and QB to the PROMs' A3 and A4, QC down to A4 S, R0 grounded.
- C3 and D4: data pins in the order traced (C3 B7, pin 9 → D3 pin 8 = E0; D4 B7 → D3 pin 23 = E8). D3: select labels and grounded strobe.
- C7: address labels and the `/CACTUS WINDOW` overbar. C8: data pins 4, 3, 2, 1, 15, 14, 13, 12. The A9 mirroring gates and their labels.
- B8, E10, D8: pins, and every overbar in section 3 (`/CACTUS`, `/CACTUS & ROCKS`, `/SCORE & CACTUS`, `/SCORE & CACTUS OUT`, `/COMP SYC(R)`, `/G-MAN(C)`).
- A4 inputs (2A and 2B as H5 and H8, see the row); B4 inputs and outputs; B5 inputs 10, 12, 13, 9 from cacti 1, 2, 3, 4; A5 inputs (CACTUS on 4, 10, 2; BULLET_ANY on 5, 11, 13); each A6 latch's set, reset and Q route.
- B6, B7, A8: pins, and the `/BULLET(R)`, `/BULLET(L)`, `/G-ON` overbars.
- The seven segment lines from D12 pins 9–15 to their gates; the six control lines (COL_L, LOWER, ROW_BAR, COL_R, UPPER, ROW_TOP) and their sources in C9, B9, D10, D11.
- Every mux input, by following each line to its counter: D0 = A11 (tens of the time), D1 = A12 (units), D2 = C10, D3 = B10, D6 = C13, D7 = B13.
- 7490 and 74192 pins and presets; A13 inputs; B9.
- The G-ON latch: parts, diodes, labels, and the 1 kΩ to Vcc at connector ⑤.
- Assembly-grid types of rows A–E (l01, and the timing trace's grid crops for row E).

A10's pin numbers 1 and 2 are written close together and could be swapped between
H5 and H8; for a NAND this changes nothing.

## Review checklist

Ticked items were fully verified on the scan in pass 2.

- [x] H/V address decoders (section 1)
- [x] Rock map: C4, C3, D4, D3 (section 2)
- [x] Generation: C7, C8, A9 mirroring, B8, D8 (section 3)
- [x] Cactus positions: A4 inputs and the screenshot check, B4, B5, A5, B6, A6 (section 4)
- [ ] Rock and cactus hit outputs: B7, A8, A7 (section 5): all verified except A7's input polarity (U1)
- [ ] Score counters, the four digit muxes, the font and the score gate (section 6): all verified except D9 pin 6 (U2)
- [ ] Time storage and the G-ON latch (section 7): all verified except E12 pin 4 (U5) and the playing time (U3)
- [x] Parts check against the assembly grid
- [ ] U1, U2, U3, U5 (U4 settled, see the log)
