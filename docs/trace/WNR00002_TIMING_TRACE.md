# WNR00002 – Main PCB, timing chain: trace

| | |
|---|---|
| **Board** | Main PCB, Taito G-92 *Western Gun*, drawing WNR00002 "Hit & Gunman Positions" (issue stamp 53.7.26) |
| **Section** | Top left of the sheet, headed "H-SYC" and "V-SYC": crystal oscillator, H counter, V counter, blank and sync |
| **Sources** | sheet WNR00002 (the sheet), sheet WNN0001A (assembly drawing: chip grid and parts list) |
| **Status** | Checked net by net against the scan in an independent second reading (2026-11-29, see [Independent review log](#independent-review-log)). No net changed. One item stays open (U2). |

Everything on the main board is driven by this chain. A 14.314 MHz crystal is halved
to the pixel clock `CLK`. Two 7493s and a 74107 count it to 455 per line; the same
again, clocked once per line, counts 262 lines. Each counter is cleared by a 7474
that registers its own terminal-count decoder. Two latches make the blanks; gates
make the syncs and the composite sync.

## How to review this trace

1. Open each crop next to its section. Every crop is in
   [`crops/WNR00002_TIMING/`](crops/WNR00002_TIMING/), and its pixel box in the
   full-resolution scan is given in the section heading (format `x0,y0–x1,y1`;
   the WNR00002 scan is 19848 × 14031, the WNN0001A drawing 14120 × 9909).
2. Check each row of each net table against the crop. The confidence column says how
   sure the reading is:
   - **✔** clear on the scan
   - **~** probable: needs a small inference, which is written next to it
   - **?** uncertain: alternatives are listed in [Unresolved](#unresolved)
3. The [parts check](#parts-check) compares every chip type against the assembly
   drawing's chip grid. Every one matches.
4. Tick the [review checklist](#review-checklist) at the end.

Signal names are the sheet's where it gives one (`CLK`, `1(H)`…, `H-BL`, `V-RESET`,
…); names in `CAPS_WITH_UNDERSCORES` are given by this trace. A leading `/` means the
sheet draws an overbar. `P` is the sheet's pulled-up logic high.

![Timing chain](crops/WNR00002_TIMING/t00_overview.png)

*t00 – overview, box 1000,700–11000,5300.*

## Block diagram

```mermaid
flowchart LR
    XTAL["X-TAL 14.314 MHz<br/>E2 inverters"] --> E3b["E3 FF2 (74107)<br/>toggle"]
    E3b -- CLK --> G2["G2 7493<br/>1H–8H"]
    G2 -- 8H --> G3["G3 7493<br/>16H–128H"]
    G3 -- 128H --> E3a["E3 FF1 (74107)<br/>256H"]
    G2 & G3 & E3a --> F2["F2 7430<br/>count 454"]
    F2 --> H4a["H4 FF2 (7474)<br/>clocked by CLK ↑"]
    H4a -- "H-RESET (/Q)" --> G2 & G3
    H4a -- "/H-RESET (Q)" --> E3a
    G3 & H4a --> HBL["F3 latch<br/>H-BL"]
    HBL --> HS["F3: /H-SYNC"]
    H4a -- "H-RESET" --> G5["G5 7493<br/>1V–8V"]
    G5 -- 8V --> G4["G4 7493<br/>16V–128V"]
    G4 -- 128V --> I4["I4 FF1 (74107)<br/>256V"]
    G5 & I4 --> H5["H5 7410<br/>count 261"]
    H5 --> H4b["H4 FF1 (7474)<br/>clocked by H-RESET ↑"]
    H4b -- "V-RESET (/Q)" --> G5 & G4
    H4b -- "/V-RESET (Q)" --> I4
    H4b & G4 --> VBL["I6/H7 latch<br/>V-BL"]
    VBL --> VS["H5: /V-SYNC"]
    HS & VS --> L2["L2 7486<br/>COMP SYNC"]
```

## Parts check

The sheet's designators are grid positions (row letter, column number), the same
grid the assembly drawing uses, so each chip can be checked against the drawing's
chip grid (crops l02, l03). Every type matches.

| Sheet | Type on the sheet | Assembly grid | Sections used here | Conf. |
|---|---|---|---|---|
| E2 | inverters (no type written) | E2 = IC3 **7404** | all 6: 5→6, 3→4 (oscillator), 9→8 (oscillator buffer), 11→10 (/8H), 1→2 (/4V), 13→12 (/1V) | ✔ |
| E3 | 74107 ("(107)") | E3 = IC14 **74107** | FF1 (256H), FF2 (clock divider) | ✔ |
| G2, G3 | 7493 | G2, G3 = IC13 **7493** | whole package | ✔ |
| F2 | "(30)" | F2 = IC8 **7430** | the one 8-input NAND | ✔ |
| F3 | NAND symbols | F3 = IC1 **7400** | all 4 | ✔ |
| H4 | "(74)" | H4 = IC10 **7474** | FF1 (V reset), FF2 (H reset) | ✔ |
| I3 | NAND symbols | I3 = IC1 **7400** | gates 3 (/H-BL) and 4 (/COMP SYNC) here; gate 2 is the left footsteps gate on WNR00003 (pin audit); gate 1 free | ✔ |
| G5, G4 | 7493 | G5, G4 = IC13 **7493** | whole package | ✔ |
| I4 | "(107)" | I4 = IC14 **74107** | FF1 (256V); FF2 not in this section | ✔ |
| H5 | NAND symbols | H5 = IC4 **7410** | all 3 | ✔ |
| I6, H7 | NOR symbols | I6 = IC7 **7427**, H7 = IC7 **7427** | gate 1 of each | ✔ |
| J7 | inverter | J7 = IC3 **7404** | 3→4 (/16V); others elsewhere | ✔ |
| L2 | XOR symbol | L2 = IC11 **7486** | gate 1 | ✔ |
| – | X-TAL | parts list item 2: AA069508 水晶発振器 (crystal) **14.314 MHz** | – | ✔ |

Pinouts used for the checks (standard TI pinouts):

| Type | Pins |
|---|---|
| 7493 | CKB 1, R0(1) 2, R0(2) 3, Vcc 5, QC 8, QB 9, GND 10, QD 11, QA 12, CKA 14 |
| 74107 | FF1: J 1, /Q 2, Q 3, K 4, CLK 12, /CLR 13 · FF2: Q 5, /Q 6, J 8, CLK 9, /CLR 10, K 11 |
| 7474 | FF1: /CLR 1, D 2, CLK 3, /PRE 4, Q 5, /Q 6 · FF2: /Q 8, Q 9, /PRE 10, CLK 11, D 12, /CLR 13 |
| 7430 | inputs 1, 2, 3, 4, 5, 6, 11, 12; output 8 |
| 7410 | 1: 1, 2, 13 → 12 · 2: 3, 4, 5 → 6 · 3: 9, 10, 11 → 8 |
| 7427 | 1: 1, 2, 13 → 12 |
| 7400 | 1: 1, 2 → 3 · 2: 4, 5 → 6 · 3: 9, 10 → 8 · 4: 12, 13 → 11 |
| 7486 | 1: 1, 2 → 3 |
| 7404 | 1→2, 3→4, 5→6, 9→8, 11→10, 13→12 |

Every pin number drawn in this section agrees with these pinouts. The writer draws
"9" so that it looks like "P" (G2 pin 9, H4 pin 9, F3 pin 9, H5 pin 9); the pin
position settles each one.

## 1. Oscillator and clock divider

*Crop t01, box 1250,950–3500,3200.*

![Oscillator](crops/WNR00002_TIMING/t01_oscillator.png)

A two-inverter crystal oscillator: each inverter has a 330 Ω feedback resistor, they
are coupled by 0.1 µF, and the crystal in series with 100 pF closes the loop from the
second inverter's output back to the first one's input.

| Net | Connections | Conf. |
|---|---|---|
| OSC_A | E2 pin 5 (in), 330 Ω to OSC_B, X-TAL + 100 pF chain to OSC_D | ✔ |
| OSC_B | E2 pin 6 (out), 330 Ω to OSC_A, 0.1 µF to OSC_C, E2 pin 9 (buffer in) | ✔ |
| OSC_C | E2 pin 3 (in), 330 Ω to OSC_D | ✔ |
| OSC_D | E2 pin 4 (out), 330 Ω to OSC_C, X-TAL + 100 pF chain to OSC_A | ✔ |
| OSC_CLK | E2 pin 8 (out) → E3 pin 9 (FF2 CLK) | ✔ |
| P | E3 pin 8 (J), pin 11 (K), pin 10 (/CLR) | ✔ |
| **CLK** | E3 pin 5 (FF2 Q) → G2 pin 14 (CKA); H4 pin 11 (FF2 CLK); runs down the sheet labelled `CLK` | ✔ |
| (unused) | E3 pin 6 (FF2 /Q): nothing drawn | ✔ |

E3 FF2 toggles on every falling edge of OSC_CLK, so `CLK` = 14.314 MHz ÷ 2 =
**7.157 MHz**, a square wave.

## 2. H counter

*Crops t02, box 3200,1400–5800,3400; d02, box 3400,900–7000,2100.*

![H counter](crops/WNR00002_TIMING/t02_h_counter.png)

| Net | Connections | Conf. |
|---|---|---|
| CLK | G2 pin 14 (CKA) | ✔ |
| 1(H) | G2 pin 12 (QA), G2 pin 1 (CKB) | ✔ |
| 2(H) | G2 pin 9 (QB); F2 pin 5 | ✔ |
| 4(H) | G2 pin 8 (QC); F2 pin 6 | ✔ |
| 8(H) | G2 pin 11 (QD), G3 pin 14 (CKA), E2 pin 11 | ✔ |
| /8H | E2 pin 10, labelled `8H` with overbar; drawn as a short labelled stub | ✔ (r01: the "8" is gone over heavily, which makes it look like "Φ" or "P") |
| 16(H) | G3 pin 12 (QA), G3 pin 1 (CKB); F3 pin 1 | ✔ |
| 32(H) | G3 pin 9 (QB); F3 pin 4 | ✔ |
| 64(H) | G3 pin 8 (QC); F2 pin 4; F3 pin 2 | ✔ |
| 128(H) | G3 pin 11 (QD), E3 pin 12 (FF1 CLK); F2 pin 2 | ✔ |
| 256(H) | E3 pin 3 (FF1 Q); F2 pin 1 | ✔ |
| /256H | E3 pin 2 (FF1 /Q), labelled `256(H)` with overbar, leaves to the right | ✔ |
| P | E3 pin 1 (J), pin 4 (K) | ✔ |
| H-RESET | G2 pins 2, 3 (R0); G3 pins 2, 3 (R0): the four pins join a line along the top of the section (d02) that comes down the right side to H4 pin 8 | ✔ |
| /H-RESET | E3 pin 13 (FF1 /CLR) | ✔ |
| Vcc / GND | G2, G3 pin 5 / pin 10 | ✔ |

All nine bits ripple: G2 on `CLK`'s falling edge, G3 on 8H falling, E3 FF1 on 128H
falling.

## 3. H reset, H blank, H sync

*Crops t03, box 3000,2700–6900,4800; t04, box 5300,1500–7000,3700; d01, box
4900,2350–5800,3600; d05, box 4300,4300–5600,5100.*

![H decode](crops/WNR00002_TIMING/t03_h_decode.png)

![H reset](crops/WNR00002_TIMING/t04_h_reset.png)

| Net | Connections | Conf. |
|---|---|---|
| F2 inputs | pin 1 = 256(H), pin 2 = 128(H), pin 4 = 64(H), pin 5 = 2(H), pin 6 = 4(H); pins 3, 11, 12 = P | ✔ (d01) |
| H_TC (F2 out) | F2 pin 8 → H4 pin 12 (FF2 D) | ✔ |
| CLK | H4 pin 11 (FF2 CLK) | ✔ |
| P | H4 pin 10 (/PRE), pin 13 (/CLR) | ✔ |
| **/H-RESET** | H4 pin 9 (Q), labelled `H-RESET` with overbar; E3 pin 13; F3 pin 9 | ✔ |
| **H-RESET** | H4 pin 8 (/Q), labelled `H-RESET`; the G2/G3 R0 line; G5 pin 14 (V counter clock); H4 pin 3 (FF1 CLK) | ✔ |
| H_80 (F3 gate 1) | F3 pins 1 = 16(H), 2 = 64(H) → pin 3 → F3 pin 12 | ✔ |
| F3 latch | F3 pin 11 = NAND(pin 12, pin 13); pin 13 = H-BL; pin 11 → pin 10 | ✔ |
| **H-BL** | F3 pin 8 = NAND(pin 9 = /H-RESET, pin 10); → F3 pin 13, F3 pin 5, I3 pins 9 + 10, and on down the sheet | ✔ |
| **/H-BL** | I3 pin 8 | ✔ (d05) |
| **/H-SYNC** | F3 pin 6 = NAND(pin 4 = 32(H), pin 5 = H-BL); labelled `H-SYC` with overbar; → L2 pin 2 | ✔ |

F2 sees 256H·128H·64H·4H·2H, which first happens at count 454 (1H is not decoded).
In d05 (native: r02) the line from H4 pin 9 to F3 pin 9 runs along the top of the
cap that joins I3 pins 9 and 10, so it touches the dot. The dot belongs to the cap
and the H-BL wire coming down from F3 pin 8. Joining the horizontal line too would
short two outputs (F3 pin 8 and H4 pin 9), so it is a crossing.

## 4. V counter and V reset

*Crops t05, box 6600,950–10700,3300; d04, box 7500,1900–9400,3200.*

![V counter](crops/WNR00002_TIMING/t05_v_counter.png)

| Net | Connections | Conf. |
|---|---|---|
| H-RESET | G5 pin 14 (CKA); H4 pin 3 (FF1 CLK) | ✔ |
| 1(V) | G5 pin 12 (QA), G5 pin 1 (CKB); H5 pin 1; E2 pin 13 | ✔ |
| 2(V) | G5 pin 9 (QB) | ✔ |
| 4(V) | G5 pin 8 (QC); H5 pin 13; H5 pin 9; E2 pin 1 | ✔ (d04: one horizontal line, two dots) |
| 8(V) | G5 pin 11 (QD), G4 pin 14 (CKA); H5 pins 3, 4, 5 | ✔ |
| 16(V) | G4 pin 12 (QA), G4 pin 1 (CKB); H7 pins 1, 2; J7 pin 3 | ✔ |
| 32(V), 64(V) | G4 pin 9 (QB), pin 8 (QC): labelled, leave downwards | ✔ |
| 128(V) | G4 pin 11 (QD), I4 pin 12 (FF1 CLK) | ✔ |
| 256(V) | I4 pin 3 (FF1 Q); H5 pin 2; also leaves to the right | ✔ |
| /256V | I4 pin 2 (FF1 /Q), labelled `256(V)` with overbar, leaves to the right | ✔ |
| P | I4 pin 1 (J), pin 4 (K); H4 pin 4 (FF1 /PRE), pin 1 (FF1 /CLR) | ✔ |
| V_TC (H5 gate 1) | H5 pin 12 = NAND(pin 1 = 1V, pin 2 = 256V, pin 13 = 4V) → H4 pin 2 (FF1 D) | ✔ |
| **/V-RESET** | H4 pin 5 (Q), labelled `V-RESET` with overbar; I4 pin 13 (FF1 /CLR) | ✔ |
| **V-RESET** | H4 pin 6 (/Q), labelled `V-RESET`; G5 pins 2, 3 and G4 pins 2, 3 (R0) by the line along the top; I6 pin 13 | ✔ |

H5 gate 1 decodes 256 + 4 + 1 = **261**.

## 5. V blank, V sync, composite sync

*Crops t06, box 6600,2600–10700,4700; d03, box 7500,3100–9700,4300; d06, box
6400,3950–8700,4950.*

![V decode](crops/WNR00002_TIMING/t06_v_decode.png)

![V blank and sync](crops/WNR00002_TIMING/d03_v_blank_sync.png)

| Net | Connections | Conf. |
|---|---|---|
| /4V | E2 pin 2, labelled, leaves downwards | ✔ |
| /1V | E2 pin 12, labelled, leaves downwards | ✔ |
| /16V | J7 pin 4, labelled, leaves downwards | ✔ |
| /8V | H5 pin 6 (gate 2, all inputs = 8V), labelled; H5 pin 10; also leaves | ✔ |
| **/V-BL** | I6 pin 12 = NOR(pins 1, 2 = H7 out; pin 13 = V-RESET); labelled `V-BL` with overbar | ✔ |
| **V-BL** | H7 pin 12 = NOR(pins 1, 2 = 16V; pin 13 = /V-BL); labelled; H5 pin 11 | ✔ |
| **/V-SYNC** | H5 pin 8 = NAND(pin 9 = 4V, pin 10 = /8V, pin 11 = V-BL); labelled `V-SYC` with overbar; → L2 pin 1 | ✔ |
| **COMP SYNC** | L2 pin 3 = XOR(pin 1 = /V-SYNC, pin 2 = /H-SYNC) → I3 pins 12, 13 and an undesignated inverter | ✔ |
| **/COMP SYNC** | I3 pin 11, labelled `COMP SYC` with overbar, leaves to the right | ✔ (r04: designator `I3` written above the symbol; inputs 12 and 13 joined by a cap) |
| **/COMP SYNC (R)** | output of an inverter with no designator or pins (d06, r05), labelled `COMP SYC` with overbar and a circled R, leaves to the left | ✔ for the logic; the chip is open, see U2 |

The latch inputs are labelled "1.2" on both NORs: pins 1 and 2 tied, the third input
pin 13. With pin 12 as the output this is gate 1 of a 7427, which the assembly grid
confirms.

## Derived timing

This follows from the reading alone. A half-clock simulation of the nets above
(scratch, not committed; the comparison testbench of step 5 will repeat it) gives
the same numbers.

- **Clock edges.** The 7493s count on `CLK`'s falling edge. H4 FF2 registers F2 on
  `CLK`'s rising edge, half a clock later, and clears the H counter asynchronously.
  So count 454 lasts half a clock, and count 0 lasts one and a half (half while
  `H-RESET` is high and the counter is held, then one more because the counter's
  next falling edge comes while `H-RESET` is still high). **455 clocks per line**,
  63.57 µs, 15.730 kHz.
- **V clock.** The V counter counts on `H-RESET`'s falling edge, one clock after its
  rising edge; H4 FF1 registers H5 on the rising edge. Line 261 lasts one line minus
  one clock, line 0 one line plus one clock. **262 lines per frame**, 60.04 Hz.
- **H-BL** is set by `/H-RESET` (count 0) and cleared at the first count with 64H
  and 16H, count 80: **H-blank = counts 0–79**, 80 clocks.
- **/H-SYNC** is low when 32H and H-BL: **counts 32–63**, 32 clocks, 4.47 µs.
- **V-BL** is set by `V-RESET` (line 0) and cleared at the first line with 16V:
  **V-blank = lines 0–15**.
- **/V-SYNC** is low when 4V, not 8V and V-BL: **lines 4–7**, 4 lines.
- **COMP SYNC** = /H-SYNC XOR /V-SYNC: H-sync pulses outside V-sync, inverted
  (serrated) during it. It is active high; I3 and the undesignated inverter give the
  active-low `/COMP SYNC` that leaves the section.

## Differences from the earlier notes

| Item | Earlier notes | This trace | Evidence |
|---|---|---|---|
| Crystal | 14.318 MHz, pixel clock 7.159 MHz | **14.314 MHz**, pixel clock 7.157 MHz | parts list item 2 (l01); the sheet only says "X-TAL" |
| V-sync | lines 0–7 | **lines 4–7** | H5 pins 9, 10, 11 (d03, d04) |
| H total, H-blank, H-sync, V total, V-blank | 455; 0–79; 32H in blank; 262; 0–15 | the same | sections 3–5 |

The documentation follows this trace.

## Signals this section sends to the rest of the board

These leave the section as labelled lines or run on down the sheet. Which sheets
use which is collected in `docs/TIMING.md` (a later step), so that later
traces can check their labels against it.

| Signal | Source |
|---|---|
| CLK | E3 pin 5 |
| 1H, 2H, 4H, 8H, 16H, 32H, 64H, 128H, 256H | G2, G3, E3 FF1 |
| /8H, /256H | E2 pin 10, E3 pin 2 |
| 1V, 2V, 4V, 8V, 16V, 32V, 64V, 128V, 256V | G5, G4, I4 FF1 |
| /1V, /4V, /8V, /16V, /256V | E2 pin 12, E2 pin 2, H5 pin 6, J7 pin 4, I4 pin 2 |
| H-RESET, /H-RESET, V-RESET, /V-RESET | H4 pins 8, 9, 6, 5 |
| H-BL, /H-BL, V-BL, /V-BL | F3 pin 8, I3 pin 8, H7 pin 12, I6 pin 12 |
| /COMP SYNC, /COMP SYNC (R) | I3 pin 11, undesignated inverter |

## Unresolved

| # | What | Crop | Alternatives | Effect |
|---|---|---|---|---|
| U2 | The second `/COMP SYNC` inverter has no designator and no pin numbers; its output is marked with a circled R | d06, r05 (native: a plain one-input inverter symbol; nothing is written inside or beside it) | A spare inverting section somewhere on the board; the scan cannot settle which. The board-wide pin audit (2026-11-29) leaves these free sections: 7404 **J7** 1→2 or 13→12 (this sheet), 7404 **E13** 5→6, 11→10 or 13→12 (WNR00003, where the signal is used), 7400 **I3** gate 1 (this sheet, beside the /COMP SYNC gate), 7400 O1 gate 3, 7402 E8 gates 1–2, K4 gate 2, B8 gate 4, and the 7400 at N14, which no sheet draws. Its output, `/COMP SYNC (R)`, is used on WNR00003 to gate the video outputs (D8 pin 2, L1 pins 10, 12; [playfield trace](WNR00003_PLAYFIELD_TRACE.md), [gunman trace](WNR00003_GUNMAN_TRACE.md)) | none on the logic; its chip is not on this sheet |

## Review checklist

Ticked items were checked against the scan in the independent second reading
(2026-11-29).

- [x] Oscillator and E3 FF2 divider (section 1)
- [x] H counter bits and reset wiring (section 2)
- [x] F2 inputs, H4 FF2, the F3 latch and /H-SYNC (section 3)
- [x] V counter bits, H5 gate 1 and H4 FF1 (section 4)
- [x] V-BL latch, /V-SYNC = 4V · /8V · V-BL, composite sync (section 5)
- [x] Parts check against the assembly grid, and the 14.314 MHz crystal
- [x] The two differences from the earlier notes
- [x] U1 (settled, see the review log)
- [ ] U2 (open: the scan does not give the chip)

## Independent review log

### Pass 2, 2026-11-29

A second, independent reading of the whole section. The scan was read first, block by
block, at full resolution; the trace was compared with it afterwards. No HDL, test or
simulation result was used. New native-resolution crops (no scaling) are `r01`–`r07`
in [`crops/WNR00002_TIMING/`](crops/WNR00002_TIMING/), made by the same script.

**Result: every net-table row, chip, pin number, label and overbar in sections 1–5
agrees with the scan. No net, polarity or chip type changes.**

| Block | What was checked | Crops | Outcome |
|---|---|---|---|
| Oscillator, E3 FF2 | E2 5→6 and 3→4 with 330 Ω feedback each, 0.1 µF between them, X-TAL + 100 pF from E2 pin 4 back to pin 5, E2 9→8 buffer fed from E2 pin 6; E3 pins 8, 10, 11 to P, pin 9 clock with bubble, pin 5 Q to G2 pin 14, pin 6 unused | t01 | agrees |
| H counter | G2 and G3: pin 14 clock, pin 1 from QA (pin 12), outputs 12/9/8/11 labelled 1H–8H and 16H–128H, pins 2 and 3 joined and taken to the reset line along the top, Vcc 5, ground 10. E3 FF1: J 1 and K 4 joined to P, clock 12 from 128H, Q 3 = 256H, /Q 2 = /256H, /CLR 13 to H4 pin 9 | t02, d02, r03 | agrees |
| F2 | pin 1 = 256H (the Q line crosses the /256H line without a dot, r03), 2 = 128H, 4 = 64H, 5 = 2H, 6 = 4H; 3, 11, 12 = P; output 8 to H4 pin 12 | d01, r03 | agrees |
| H4 FF2 | D 12, clock 11 from CLK, /PRE 10 and /CLR 13 to P, Q 9 labelled `H-RESET` with overbar, /Q 8 labelled `H-RESET`. The /Q line goes up to the G2/G3 reset line and branches to G5 pin 14 and H4 pin 3; the Q line goes up to E3 pin 13 and down to F3 pin 9 | t04, r06 | agrees |
| F3 latch, /H-SYNC, /H-BL | gate 1: 16H, 64H → 3 → pin 12; pin 11 → pin 10; pin 8 = H-BL → pin 13, pin 5, I3 pins 9 + 10; pin 9 = /H-RESET; pin 6 = NAND(32H, H-BL) labelled `H-SYC` with overbar, to L2 pin 2; I3 pin 8 labelled `H-BL` with overbar | t03, d05, r02 | agrees; the near-dot under H-BL is a crossing (section 3) |
| V counter | G5 and G4 wired as G2 and G3; G5 clock 14 from H-RESET; G4 clock 14 from 8V; I4 FF1 as E3 FF1, with clock 12 from 128V and /CLR 13 to H4 pin 5. The G5/G4 reset line is separate from the H reset line (the two stop short of each other along the top) and runs to H4 pin 6 | t05, d04 | agrees |
| H5 gate 1, H4 FF1 | H5: 1 = 1V, 2 = 256V, 13 = 4V → 12 → H4 pin 2; H4 clock 3 from H-RESET, /PRE 4 and /CLR 1 to P, Q 5 = /V-RESET, /Q 6 = V-RESET (also to I6 pin 13) | t05, t06, r06 | agrees |
| V-BL latch, /V-SYNC | I6 and H7: inputs marked "13" and "1.2", outputs 12, cross-coupled as in the table; H7 "1.2" from 16V, which also feeds J7 pin 3 (J7 pin 4 = /16V). H5 gate 2: pins 3, 4, 5 joined to 8V, output 6 = /8V. H5 gate 3: 9 = 4V, 10 = /8V, 11 = V-BL, output 8 labelled `V-SYC` with overbar, to L2 pin 1. E2 1→2 = /4V, 13→12 = /1V | t06, d03, d04, r06, r07 | agrees |
| Composite sync | L2 pin 3 = XOR(1, 2) → I3 pins 12 + 13 (designator `I3` legible above the symbol) → pin 11 `/COMP SYNC`; and → the undesignated inverter → `/COMP SYNC (R)` | d06, r04, r05 | agrees; the inverter's chip is still open (U2) |
| Parts | E2, J7 7404; E3, I4 74107; F2 7430; F3, I3 7400; G2–G5 7493; H4 7474; H5 7410; H7, I6 7427; L2 7486; X-TAL 14.314 MHz | l01, l02, l03 | agrees |
| Derived timing | decodes 454 (256+128+64+4+2) and 261 (256+4+1); H-blank 0–79, /H-SYNC 32–63, V-blank 0–15, /V-SYNC lines 4–7, all from the gates above | – | agrees with the Boolean reading; the edge-by-edge 455/262 count was not re-derived here |

Settled:

- **U1 (`/8H` written "ΦH").** At full resolution (r01) the label is `8H` with an
  overbar; the "8" has been gone over several times, which closes its loops into a
  "Φ"-like shape. The same writer's `8(H)` beside G2 pin 11 has the same form. With the
  wiring (output of the E2 inverter fed by 8H) the reading is `/8H`. Confidence raised
  from ~ to ✔. No effect on the logic.

Wording only:

- The parts row for I3 said gates 1 and 2 are "elsewhere on the sheet"; that was not
  checked in this section, so it now says only that they are not in this section.
  Their use belongs to the board-wide pin-allocation audit.
- The section 3 note on the near-dot at I3 pins 9 and 10 was reworded to match the
  native crop r02 (the /H-RESET line runs along the top of the cap and touches the
  dot; it is still a crossing).

Board-wide pin audit (2026-11-29): I3 gate 2 (pins 4, 5, 6) is the left footsteps gate
on WNR00003, so I3 is fully allocated except gate 1. U2's candidate list now names the
free inverting sections. The L1 consumer pins in U2 now read 10 and 12, following the
gunman trace's pass 2 (L_HITX on L1 pin 13, sync on 12).

Still open: **U2** (the undesignated `/COMP SYNC (R)` inverter). The native crop r05
shows a plain one-input inverter with no designator, no pin numbers and no type. The
logic is not in doubt; only the chip is.
