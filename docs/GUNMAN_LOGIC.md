# Gunman: logic

How the two gunman modules implement the gunman circuits, and how they were checked.

- `rtl/wnr00002_position.v`: WNR00002, right half, both players. Trace: [`trace/WNR00002_POSITION_TRACE.md`](trace/WNR00002_POSITION_TRACE.md).
- `rtl/wnr00003_gunman.v`: WNR00003, lower left, the drawing of both gunmen. Trace: [`trace/WNR00003_GUNMAN_TRACE.md`](trace/WNR00003_GUNMAN_TRACE.md).

## What each module covers

**Position.** For each player:

- the joystick latches;
- the facing latch E and the flags F and G;
- the four edge latches and the frame pulse;
- the H counter (9 bits, reloading a preset after 511) and the V counter (8 bits, after 255), with their presets, windows and start flip-flops.

The two players are one submodule, `wnr00002_position_player`, instantiated twice with their differences as parameters:

- the start cell and the V-start polarity;
- whether `/RST` sets or clears E: the right player starts facing left, the left player facing right.

**Gunman generation.** The circuit that draws both gunmen:

- the 74157s that switch between the players' counters at the left window;
- the facing XOR;
- the row decoder O5 and the body PROM N6 with its bit select N7;
- the main diode matrix and the gun matrix, with their column gates and the column select M1;
- the walking clock J4 and the walking counters J5 and J6;
- the output gates.

N6 is outside the module (address out, data in).

Inputs from sections not yet built:

| Input | Source | Issue |
|---|---|---|
| `RST_n`, `RST1_n`, `HIT5_n`, `HITL7`, `HITR7`, `FLASH_L`, `FLASH_R` | hit logic (WNR00002) and game control (WNR00004) | bullets |
| `GUN_A` … `GUN_D` | WNR00004 H10: the drawn gunman's gun state | bullets |
| joystick levers | connectors ⑨–㉔ | – |

## From asynchronous logic to one clock

As in the playfield module, every latch, every flip-flop clocked by a signal other than
`CLK`, and every asynchronous clear is a register updated on every system clock (4 × the
crystal), so it settles inside one crystal tick.

| Board | Module |
|---|---|
| H counter M7/L7/L9: 74161s clocked by `CLK` | steps on the timing module's `clk_rise`; reloads `56 + 2B + A` after 511 |
| V counter O8/N8: 74161s clocked by `H-BL`, enabled by `/V-BL` | steps when `H-BL` rises, using `/V-BL` from one system clock earlier: the value the 74161 sees just before its clock edge |
| M10 frame pulse, M11 and M9 start flip-flops | registers with an edge detector on 1V, the H start cell and O7 |
| S-R latches (74279, cross-coupled NANDs) | `q <= set ? 1 : reset ? 0 : q` |
| diode matrices with 15 kΩ pull-ups | a column is the AND of the rows with a diode on it |
| J4 555 | a counter of `ce_osc` ticks, reset by `G-ON`; its three times are derived from 4.7 kΩ, 15 kΩ and the capacitor `WALK_CAP_NF` |
| walking counters J5/J6 (count to 3, clear themselves) | count 0 → 1 → 2 → 0; the moment at 3 lasts only nanoseconds on the board |

The 74161's enable timing matters for the V counter. On line 0 `/V-BL` falls just after
`H-BL` rises, so the edge still counts. On line 16 it rises just after, so that edge does
not count. That gives 246 counted lines per frame, the still period the trace derives.

## Choices the traces leave open

| Item | Module |
|---|---|
| Position U1: the H limit cells | parameters `LIMIT_LEFT_CELL` = 2, `LIMIT_RIGHT_CELL` = 0 (as drawn, both players) |
| Position U2: left start cell | parameter `START_CELL_L` = 3 |
| Position U3: right V start on `/16V` | parameter `START_R_16V_INVERTED` = 1 |
| Position U4: frame pulse length | settled by the test: one line, one H reload, 1 pixel per frame |
| Position U5: left `/G` inverter | L12 gate 4 (same function either way) |
| Gunman U1: M1 E15 not drawn | open, reads high: column 15 never drawn |
| Gunman U2: footsteps R gate | settled by the second review: an AND (L1, 7408, no output bubble). The parameter `FOOTSTEP_R_NAND` is gone |
| Gunman U4: footsteps L designator | settled by the pin audit: I3 gate 2, not J3 (both 7400s) |
| Gunman U3: facing | parameter `FACE_FROM_E` = 1: O1 pins 2 and 13 take E(L), E(R), not /E as read. As read (0), standing gunmen face backwards after `/RST` and after every push (seen in the renders). The dead page of the N6 draft is bit-reversed to match: dead gunmen already faced the right way, and a dead gunman is drawn from N6 alone through the same facing. The testbench runs both values. |
| Gunman U5: walking capacitor | parameter `WALK_CAP_NF` = 4 700 (4.7 µF, the assembly drawing): 0.113 s per walking frame. The schematic's 47 µF (47 000, 1.13 s) stays the tested alternative. The real cabinet's steps are about 0.13 s apart (TV Game Museum vol. 1); the rest is electrolytic tolerance, not tuned |
| Joystick switches | ideal changeover switches: the 100 Ω / 1 kΩ / 0.1 µF debounce networks are not modelled |
| Capacitors on the edge, V-start and output lines | not modelled; they slow edges |

## How it was checked

`tests/tb_wnr00003_gunman.v` runs two complete chains side by side:

- **module chain:** timing → playfield → position ↔ gunman, all modules;
- **reference chain:** the same, all pin-wired references.

The references take the place of the modules IC by IC, built from the traces' net tables.

The reference timing starts from arbitrary counter states and locks; the module chain is
released at the reference's next frame start. From then on every output of the four
sections is compared once per crystal tick.

The joysticks and the stand-in inputs then drive:

1. a start;
2. standing still;
3. each gun state;
4. walking (each walking frame);
5. vertical and horizontal movement;
6. both picture edges and the top edge;
7. release from an edge;
8. `/HIT5`;
9. dead gunmen;
10. `FLASH`.

Frames are dumped for the renders.

This run shortens the walking clock to about 2 frames per step, so each walking frame can
be dumped whole. `tests/tb_wnr00003_walk.v` checks the real timing instead: the module and
the reference, with their own 555 times, for both capacitors (47 µF and 4.7 µF). It
compares every gunman output once per crystal tick for 3.3 s of game time. It also
measures FOOTSTEPS R against 0.693 × (4.7 k + 2 × 15 k) × C: the first rise after `G-ON`,
the period, the high time and the walking frames 0 → 1 → 2.

**The drawn capacitors, in the reference.** The reference's gates glitch, and two of the
drawn 0.001 µF capacitors turned out to matter:

- **On L3's outputs:** when a window opens, `G-MAN` pulses for a few nanoseconds, because the window and pixel paths have different gate depths. An edge latch catches the pulse if the beam is in a limit cell at that moment.
- **On the right player's `/H2` and `/H0` inputs.**

The reference models both as a 5 ns filter (shorter pulses vanish). The four edge latches
also ignore set pulses shorter than 10 ns (`LATCH_MIN_PULSE_NS`, the 74279's minimum pulse):
a pixel lit in the tick before a limit cell overlaps the cell by about 2 ns in the reference,
because the pixel path is deeper than the H decode. On the board the overlap depends on gate
delays the schematics do not give, so an edge stop may come one pixel earlier there. The left player's
`/H` inputs have no capacitor on the sheet, and none is added (parameter `LEFT_CAPS` in
the reference). The module has no glitches, so it needs no filter.

**What this shows:** the two modules do what the traces describe, at every settled
crystal tick, joined to the timing and playfield modules. The timing module also
equals the reference timing chain after lock.

**What it does not show:**

- **The traces' reading of the scan.** The modules and the references come from the same traces.
- **The N6 contents.** They are a draft from screenshots (the standing page holds the whole still figure, not only its black parts). The facing (U3) was settled from the renders, not from the scan: a misread O1 input is the only single wiring reading that turns the standing gunman, whose gun is circuit.
- **Which gunman parts the mixer darkens.** That is WNR00004. The renders use its trace's gates as a stand-in.
