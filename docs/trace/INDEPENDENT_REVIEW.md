# Independent schematic review, 2026-11-28

Reviewed against the repository's original embedded scan images and existing
crop images. No HDL comparison result was used to establish a circuit reading.
No HDL, reference logic or PROM data was changed.

This is a focused review of the disputed readings, not a certification
of every net in all six traces. Unticked trace checklists remain unticked.

## Corrections supported by the scan

| Finding | Evidence | Consequence |
|---|---|---|
| O1 pins 2 and 13 read **E(L), E(R)**, without overbars | [Native facing crop](crops/REVIEW/facing.png), WNR00003 box 4900,12800–6900,13700. The adjacent COMP WINDOW overbar is visible. Position crops p02/p06 distinguish E pin 6 from /E pin 12. | Corrected the trace from /E to E. Independently supports the existing `FACE_FROM_E=1` choice. |
| M6 2Y, 3Y, 4Y are pins **7, 9, 12** | [g13](crops/WNR00003_GUNMAN/g13_h_select_facing.png) | Corrected three output pin numbers. The old table mistakenly used the following M2 input pin numbers, 9, 12, 1. No Boolean change. |
| Left output AND: L_HITX goes to L1 **12**, sync to **13** | [g14](crops/WNR00003_GUNMAN/g14_outputs.png) | Corrected the swapped pin assignment and the timing trace's cross-reference. No Boolean change. |
| Right L3 gate: window at **12**, FLASH at **9** | g14 | Resolved the existing pin-order uncertainty. No Boolean change. |
| M1 pin 10 is labelled **G-MAN FOOT** | g14 | WNR00004 U6 is stale: this output exists. Its interface and DIM_FOOT row should cite M1 pin 10. |

## Facing and PROM contents are separate questions

The wiring correction above is now scan-backed. It does **not** independently
validate the dead-page bit reversal of the N6 draft.
[g01](crops/WNR00003_GUNMAN/g01_row_select_body.png) confirms N6 B0–B7 feed N7
D7–D0. The same mux and facing XOR apply to both PROM pages. The scan does not
provide the image contents of either page.

The observation that the dead gunmen already faced correctly is evidence
about the displayed result. Reversing that page while changing FACE preserves
that result, but should remain documented as a PROM draft-content decision.
Gunman U3 now distinguishes that question from the settled O1 labels.

## Dark rows

[Native mixer crop](crops/REVIEW/mixer_rows.png), WNR00004 box
11500,2100–14500,4000, shows:

- K2 pin 12 = NAND(N8, N9, N10).
- K2 pin 6 = NAND(K2-12, G-MAN(R), G-MAN(R)).
- K1 pin 6 = NAND(N2, N3, K2-6, N11).

Together with the labelled O5 outputs in
[g00](crops/WNR00003_GUNMAN/g00_overview.png), these select body rows 1, 2 and 10
for either player, plus rows 7–9 for the right player (rows numbered from zero).
They support dark hat/belt/vest pixels where the PROM emits body pixels.
They do not prove that shifting the entire standing PROM page one line is the
unique correct reconstruction. The belt seen on screen validates that
visible result, not all PROM rows or mixer wiring.

## Timing derivations requiring care

**Gunman frame pulse:** M10 has J high, K low, clock /1V, clear /V-RESET,
and uses /Q (position p02/p06). V reset clears the line counter to zero.
The first 1V rise then ends the pulse after nominally one line. The previous
explanation counted the reset as a whole extra line. Corrected the position
trace's two-line claim; U4 retains exact H-reload endpoint ordering as a check.

**Bullet frame pulse:** [native bullet crop](crops/REVIEW/bullet_h.png), WNR00002
box 2000,7600–7400,10200, shows the analogous F9 circuit clocked by /4V and
cleared by /V-RESET, using Q. Its nominal low interval runs from reset to the
first 4V rise, about four lines. The bullet trace's earlier claims of five lines and five
pixels/frame therefore need correction or an explicit reload-edge derivation.
Do not replace them with a guaranteed four-pixel speed without counting actual
reloads for the position phases and both directions.

**Filters:** [g14](crops/WNR00003_GUNMAN/g14_outputs.png) confirms 0.001 µF on
both G-MAN outputs. Capacitance alone does not specify an inertial delay.
The reference's `LATCH_MIN_PULSE_NS=10.0` is also not a value read from the
schematic. A test becoming green after adding a filter cannot establish that
the filter models hardware. Keep the delay and minimum-pulse assumptions
explicit until output-stage/loading and latch evidence support them.

## Readings that remain open

| Item | Independent observation | Disposition |
|---|---|---|
| Right edge H0 versus H14 | [d11](crops/WNR00002_POSITION/d11_label_h0.png) reads H0; no visible 14. | Retain H0 as the drawing reading. H14 is a behavior-motivated alternative, not a confirmed transcription. |
| Left start | [d13](crops/WNR00002_POSITION/d13_label_h3.png) supports H3. | No change; existing alternative can remain for comparison. |
| Right V start | [d14](crops/WNR00002_POSITION/d14_label_16v_r.png) shows a bar over 16V joining a vertical line. | /16V remains supported; retain the recorded ambiguity. |
| Footsteps designator clash | [Native footsteps crop](crops/REVIEW/footsteps_left.png) resembles I3; [mixer crop](crops/REVIEW/mixer_j3.png) clearly reads J3. Timing uses I3 gates 3 and 4, leaving gate 2 a candidate. | I3 is a plausible resolution, not confirmed. Check the complete I3 allocation and handwriting before changing the parts table. |
| A7 CACTUS polarity | [Native label crop](crops/REVIEW/a7_label.png) shows CACTUS; a scan crease runs above it across the region. | Do not treat that crease as a definite overbar. U1 remains unresolved. |
| D9 pin 6 | [Expanded crop](crops/REVIEW/d9_source.png) shows a downward stub/arrow without a source label. | U2 remains unresolved. The existing s06 citation does not include D9; use this crop. Font behavior does not prove a high tie. |
| Second sync inverter | Timing [d06](crops/WNR00002_TIMING/d06_comp_sync.png) has no designator or pin numbers. | U2 remains open. |

## Other checks and coverage limits

- Timing d03 agrees with the V-blank NOR latch and H5 NAND inputs in the trace;
  d06 agrees with the two sync inversion paths. The complete counter chain was
  not re-certified in this pass.
- Gunman g01, g05, g13 and g14 were compared for PROM wiring, column gates,
  facing and outputs. The 39-diode matrix has not been independently recounted.
- Position p02/p06 were compared for facing and frame pulse, and the specific
  H0/H3/16V label crops reread. Joystick rest-contact semantics and the full
  V-preset diode network remain to audit.
- Playfield A7 and D9 uncertainties were inspected directly. The complete
  rock map, cactus positions, score muxes and timer were not re-certified.
- The bullet trace's hit sequence was compared with the [native scan](crops/REVIEW/hit_sequence.png):
  H2/I2 use 33 kΩ and 33 µF; H1/I1 use 33 kΩ and 47 µF; first-stage /Q feeds
  second-stage B, whose A inputs are grounded. This confirms the drawn cascade,
  not exact physical pulse durations.
- The bullet trace's mixer row decode and bullet H-step source were reviewed. Bullet
  crossing dots, every preset/window bit, triggers and direction latches still
  require a complete independent pass.

## Validation and next implementation checks

The crop generator reads the original PDF image with pypdf and Pillow and saves
native-resolution, unfiltered PNGs.
Every crop used above was visually inspected. No simulation was rerun because circuit implementation was
not edited; passing the old shared-trace comparison would not validate this review.

Before treating the full trace review as complete: finish the unchecked coverage
above, apply the corrections to the bullet trace, and audit pin usage across
all sheets. Later HDL work should preserve E-based facing, test standing and dead
PROM pages independently, count actual gunman/bullet H reloads at pulse boundaries,
and test sensitivity to the unmeasured delay assumptions.

---

# Second pass: complete review of the main-board traces, 2026-11-29

This pass covers what the first one left out: every row of every trace, read against the
native scan before the trace's conclusions, plus a board-wide pin-allocation audit.
No HDL, reference, test result or PROM draft was used as evidence. Each trace was
corrected in place, with an "Independent review log (pass 2)" section,
native-resolution `r` crops, and ticked checklist items.

| Trace | Behaviour changes |
|---|---|
| Timing | none |
| Playfield | none |
| Gunman generation | 4 (below) |
| Gunman position | none |
| Bullets, hits, WNR00004 | 2 (below) |

## Changes carried into the modules and references

| # | Trace | What changes | Before | Scan shows | Crop |
|---|---|---|---|---|---|
| 1 | Gunman | Gun matrix, O2 pin 3 (row 8, column A7) | gun state B | gun state **A**: the A rail runs down past N2 pins 10, 13, 2, 5 and ends at O2 pin 2 | `WNR00003_GUNMAN/r07` |
| 2 | Gunman | Gun matrix, O2 pin 8 (row 7, column A7) | gun state B, row uncertain | gun state **C**, row 7: the C rail runs up from N3 pin 5 to O2 pin 9; the B rail serves only O2 pins 12 and 4 | `WNR00003_GUNMAN/r07` |
| 3 | Gunman | Walking clock (555 at J4) timing resistor, pin 7 to pins 6/2 | 1 kΩ | **15 kΩ** (drawn "15K"; R7 = 15 kΩ beside the 555 on the assembly drawing); the Vcc resistor is 4.7 kΩ | `WNR00003_GUNMAN/r13`, `r20`, `r21` |
| 4 | Gunman | Right footsteps gate, L1 pin 6 | NAND symbol (~) | **AND**, no output bubble, as the 7408 grid says | `WNR00003_GUNMAN/r12` |
| 5 | Bullets | Hit-flash flip-flop clock, WNR00002 I4 pin 9 | 256V | **/256V**: the clock line leaves I4 pin 2 (/Q of the 256V stage) | `WNR00002_BULLET_HIT/r09`, `r10` |
| 6 | Bullets | New circuit, shot output ㊲ on WNR00004 | not traced | E10 pin 8 = NAND(9 FIRE_L, 10 FIRE_R); J1 pin 3 = AND(1 E10-8, 2 /HIT5) drives connector ㊲. Where it goes off-board is not checked; probably the gunshot sound | `WNR00004/r04` to `r07` |

Consequences in plain words:

- Items 1 and 2: gun shape A gains the pixel at row 8, column 10 and shape B loses it;
  shape C gains the pixel at row 7, column 10. The "up" (A) and "down" (C) gun shapes
  now mirror each other.
- Item 3: with the 47 µF the schematic draws, one walking frame lasts about 1.13 s;
  with the 4.7 µF the assembly drawing lists, about 0.113 s. The trace's old 0.22 s is
  wrong either way. The capacitor value is open (gunman U5).
- Item 4: only matters if a module or reference used a NAND for the right footsteps.
- Item 5: the flash still toggles once a frame, half a frame later than before.
- Item 6: one more board output. It uses E10 gate 3 and J1 gate 1, which nothing else
  uses (see the audit).

## Pin-level changes with no Boolean change

These matter only to the pin-wired references.

- **Gunman, L1 left output gate:** L_HITX on pin **13**, /COMP SYNC (R) on pin **12**.
  This reverses the first pass's swap. The lower input, the one on the sync line, is
  clearly labelled 12; the upper label is a cursive 13 (`WNR00003_GUNMAN/r16`; reread
  independently at 3× on box 10900,11800–11100,12050). The pin-wired reference follows this.
- **Position, J8 E(R) gate:** pin 5 = /LEFT_R, pin 4 = /RST (were swapped)
  (`WNR00002_POSITION/r03`).
- **Position, K9 /E(L) gate:** pin 2 = /RST, pin 13 = /RIGHT_L (the order was unknown) (`r04`).
- **Position, O13 right bottom-edge gate:** pin 5 = 256V, pin 4 = G-MAN(R) (were swapped) (`r05`).
- **Position, M11 /PR pins:** the right one is an unconnected stub and the left one is
  not drawn; both float high, as before (`r06`).
- **Bullets, WNR00004:** the direction and SHOT latches take their reset straight from
  F13 pin 12, not from /RST① (F12 pin 8); /RST① only leaves the sheet. Same level,
  different net name.
- **Footsteps L:** I3 pin 6, not J3 pin 6 (audit, below). Both are 7400s.
- **Gunman:** K4 is drawn as a NOR; column A1's output is labelled /GUN.

## Readings settled in this pass

| Item | Settled as | Crop |
|---|---|---|
| Timing U1, "ΦH" | `/8H`, the 8 written over several times | `WNR00002_TIMING/r01` to `r07` |
| Position: joystick rest contact | each switch is a changeover with its common on ground, drawn resting on the S̄ contact (the left player's sheet draws all four; the right player's circuit is identical). Latch outputs are high at rest and low while pushed, as the trace assumed | `WNR00002_POSITION/r01`, `r02` |
| Position: V-preset diodes | 5 per player, rows as traced; matches D×5 at N11 and N12 on the grid | position r crops |
| Position: edge-latch capacitors | 0.001 µF on both of the right player's H edge-limit inputs, none on the left player's: the asymmetry is drawn | position r crops |
| Position U5, `/G` gate written "L11" | L12 gate 4 by pin use; the audit confirms all four L11 gates are taken by the right player's edge detectors | `WNR00002_POSITION/r08`, `r10` |
| Playfield: 100 pF on CACTUS, A7 /Q, B5 strobes (old U4) | as traced; B5 strobe pins 3 and 11 are not drawn, and either reading enables the gate | `WNR00003_PLAYFIELD/r01`, `r02`, `r06`, `r07` |
| Gunman diode count | 39: 21 in the main matrix, 18 in the gun matrix; equals the grid's D×11 + 9 + 7 + 9 + 3; every diode's row and column as traced | gunman r03 to r09, grid |
| Gunman U2, L1 type | AND (7408), item 4 above | `WNR00003_GUNMAN/r12` |
| Bullets U3, U4, U9, U10 | /G-ON at the 74121s; 33 kΩ at G10; C6 Q to E5, /Q to C5; HIT6 without overbar. Also G7/F7 pin 10 = /V-BL and the H10 B inputs | issue-4 r crops |
| Bullets bullet step pulse | about 4 lines, consistent in both files | — |
| Footsteps designator (gunman U4, WNR00004 U5) | **I3** gate 2, by the audit below | `WNR00003_GUNMAN/r11` |

## Still open

| Trace | Item | Status |
|---|---|---|
| Timing | U2: the undesignated `/COMP SYNC (R)` inverter | the scan gives no chip; the audit narrows it to the free sections listed below |
| Playfield | U1: A7 `CACTUS` polarity | the line above the label is a fold crease, not a drawn bar; no evidence either way |
| Playfield | U2: D9 pin 6 source | no source drawn |
| Playfield | U3: playing time, drawn RC against the manual | unchanged |
| Playfield | U5 (new): 555 E12 pin 4 drawn twice, tied to Vcc on top and through 100 Ω to G-ON on the side | the trace keeps G-ON (the time stops at 00); open |
| Gunman | U1: M1 E15 not drawn; U3: PROM image orientation | unchanged |
| Gunman | U5 (new): walking capacitor 47 µF (schematic) or 4.7 µF (assembly drawing) | open |
| Position | U1: edge labels. The upper subscript is 2 or a crossed 7; the lower reads 0, and nothing like 14 is written | open |
| Position | U2: left start H3 (favoured) or H5; U3: right V start /16V (probable) or 16V | U3 open with U1 |
| Position | U4: frame-pulse edges against an H reload | a timing check, not a reading |
| Bullets | U1: I8 pin 12 "7V" | open |
| Bullets | U2 (now only G7/F7 pin 6), U7 mixer levels, U8 RC delays, U11, U12 (new: video connector ㊳ or ㊴) | open |

## Board-wide pin-allocation audit

Method: the WNN0001A chip grid was transcribed for every position (rows O–A, columns
1–14). Each reviewer listed every pin its trace uses after correction. The lists were
merged chip by chip, and every chip's type was checked against the grid.

**Types.** Every designator in all five traces has the type the grid gives it. Two
designator spellings on the sheets are resolved by type and pin use, as the position
trace records: the right player's bottom-edge gates are written like "D13" but are O13
(D13 is a 7410 fully used by the playfield's segment gates; these are 2-input gates with
7400 pins), and the left `/G` gate written "L11" is L12 gate 4.

**Gates.** After the corrections no gate or flip-flop is used twice. The chips shared
between traces split cleanly:

| Chip | Uses |
|---|---|
| I3 7400 | gate 2 footsteps L (WNR00003); gates 3, 4 /H-BL and /COMP SYNC (WNR00002); gate 1 free |
| I4 74107 | FF1 256V stage (timing); FF2 hit flash |
| I5 7420 | gate 2 gun tip (WNR00002); gate 1 mixer (WNR00004) |
| I6, H7 7427 | gate 1 V blank (timing); gates 2, 3 |
| J7 7404 | 3→4 /16V (timing); 5→6, 9→8, 11→10 (position); 1→2 and 13→12 free |
| L2 7486 | gate 1 composite sync (timing); gate 2 V slot (position); gates 3, 4 hit XOR (gunman) |
| L4 7404 | five sections gunman; 3→4 F(R) (position) |
| K4 7402 | gates 1, 4 gunman; gate 3 F(L) (position); gate 2 free |
| C5 7410 | gate 1 WNR00004; gates 2, 3 bullet H load (WNR00002) |
| D8 7408 | gates 1, 2 playfield outputs; gates 3, 4 WNR00004 |
| E10 7400 | gate 2 /CACTUS (playfield); gates 1, 3, 4 WNR00004 (gate 3 is the new ㊲ path) |

**Footsteps designator (J3 or I3).** Settled as **I3**, gate 2 (pins 4, 5, 6):

- On WNR00003 the label has a flat bar at the top and at the bottom, like this writer's
  I3 on WNR00002 (the /H-BL and /COMP SYNC gates). His J (J4 and J5, right beside it)
  has a top bar and a foot that hooks up to the left.
- WNR00004's mixer uses all four J3 gates, with the designator written clearly, so
  J3 pin 6 is taken.
- I3 gate 2 is used nowhere else on the three sheets.

Both chips are 7400s, so the logic is unchanged. The gunman and WNR00004 traces now say
so.

**Free sections** (candidates for timing U2, the undesignated `/COMP SYNC (R)`
inverter): 7404 J7 1→2, 13→12 (WNR00002); 7404 E13 5→6, 11→10, 13→12 (WNR00003, where
the signal is used); 7400 I3 gate 1 (WNR00002, next to the /COMP SYNC gate); 7400 O1
gate 3; 7402 E8 gates 1, 2, K4 gate 2, B8 gate 4. Other free gates, not inverters:
J10 gate 1, O7 gate 1, A8 gate 3, M3 gates 1 and 4, J1 gate 4, F13 gates 2 and 3,
E9 gate 2, B7 FF1, A4 section 4, latches 2 and 4 of J11, K11, L13 and M12.

**Chips on the grid that no sheet draws:** O14 74121, N14 7400, M14 74157 (top right,
with C11, C12, R5 and R14 beside them) and A2 7486. No trace uses them, and no region of
the three sheets is left untraced. They may belong to a circuit added later or drawn
elsewhere. They are recorded here, not invented.

## Validation

- The two highest-impact disputed points were reread directly at native resolution:
  the gun-matrix rails (both corrections hold) and the L1 pin labels (the bottom input
  is 12). The flash clock line was followed from I4 pin 2 to pin 9.
- Only documentation and crops changed in this pass; no simulation was rerun.
- Items 1–6 were then applied to the modules and references, and the simulations
  rerun. The walking speed depends on gunman U5.
