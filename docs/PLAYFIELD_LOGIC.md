# Playfield: logic

How `rtl/wnr00003_playfield.v` implements the WNR00003 playfield, and how it was
checked. Trace: [`trace/WNR00003_PLAYFIELD_TRACE.md`](trace/WNR00003_PLAYFIELD_TRACE.md).
Timing signals: [`TIMING.md`](TIMING.md).
## What the module covers

Everything in the trace (sections 1–7):

- the H and V cell decoders;
- the rock map;
- the cactus windows, their removal latches and the cactus and rock shapes;
- the rock hit latch and the cactus-hit sound;
- the score counters, the score and time display, the time counters, the 555 time base and the G-ON latch.

Inputs from sections not yet built are module ports:

| Input | Source | Issue |
|---|---|---|
| `HIT3`, `HIT5`, `HITL1`, `HITR1` | hit logic, WNR00002 | bullets |
| `BULLET_L_n`, `BULLET_R_n` | bullet pixels, WNR00002 | bullets |
| `RST_n` | round reset, WNR00004 | bullets |
| `G_MAN_C_n` | gunman pixels, WNR00003 | gunman |
| `G_ON_PULSE_n` | connector ⑤, the start input (not on any sheet) | – |

The three P-ROMs (C3, D4, C7) are outside the module. It drives `ROCK_ROM_A` and
`C7_A` and reads `C3_D`, `D4_D` and `C7_D`, so the core supplies the contents. The tests
use the drafts in `prom_draft/`.

## From asynchronous logic to one clock

The board's playfield is mostly gates on the H and V counts. Its stored state is:

- **latches:** A6 (four S-R latches) and the transistor G-ON latch;
- **flip-flops and counters clocked by signals other than `CLK`:**
  - B7, clocked by the bullet;
  - C4, clocked by `HIT3`;
  - the 7490 score counters, clocked by `HITL1` and `HITR1`;
  - the 74192 time counters, clocked by the 555;
- **asynchronous loads and clears:** `/G-ON PULSE`, `G-ON PULSE`, `/RST`, `HIT5`;
- **two RC timers:** A7 (74121) and E12 (555).

The module turns all of these into registers updated on every system clock:

| Board | Module |
|---|---|
| S-R latch, set while /S is low | `q <= set \| (q & ~reset)`, written out per latch |
| Counter clocked by a falling input | previous input kept in a register; count when it was 1 and is 0 |
| Asynchronous load or clear | the register's first branch, ahead of counting |
| 74121, 555 | counters of `ce_osc` ticks, with lengths as parameters |

A change therefore settles within a few system clocks instead of a few gate
delays. With `clk` at four times the crystal (57.256 MHz) that is inside one crystal
tick. A bullet that hits a cactus removes the cactus within the same pixel, as on the
board.

The pixel path (cells, PROM addresses, multiplexers, segment gates, the score gate) stays
combinational on `H` and `V`, so the video outputs change on the same clock as the
timing chain.

Registers everywhere also mean the playfield contains no combinational loops. On the
board, cactus → bullet end → bullet → cactus is one, through WNR00004. When the
modules are joined, every such loop will pass through a register.

## Choices the trace leaves open

| Item | Module |
|---|---|
| Trace U1: A7's A inputs `CACTUS` or `/CACTUS` | parameter `CACTUS_SOUND_A_INVERTED`, default 1 (`/CACTUS`, so a bullet *on* a cactus makes the sound). Both values are tested. |
| Trace U2: D9 pin 6 | taken as high |
| Trace U3: playing time | parameters `TIME_HIGH_TICKS`, `TIME_LOW_TICKS`, `TIME_FIRST_HIGH_TICKS`. The default is 2.0 s per count (180 s per game, the manual's factory setting), split high/low as the drawn resistors split it with the pot at its maximum. The first high time after `G-ON` rises is ln 3 / ln 2 longer, because the capacitor starts discharged. |
| Trace U4: B5 strobes | high (open inputs) |
| A7 pulse | parameter `A7_TICKS`, ln 2 × 22 kΩ × 1 µF = 15.2 ms |
| A6 set and reset together | On the board, a cactus hit while `/RST` is low makes that latch oscillate: the latch sets, the window closes, the hit ends, the reset clears the latch, the window opens. In the module `/RST` wins. `/RST` comes in the vertical blank, where there are no bullets, so this should not happen in play. |
| B7 at a rock edge | B7 samples `ROCKS` when the bullet's first pixel starts. The module uses the rock value *at that pixel*. On the board the result at a rock's edge depends on whether the bullet or the rock path is faster. |
| Power-on state | Game off, time 00, scores 0, hit counter 0, no cactus shot, no rock hit. The board powers up random; the first start clears everything except the hit counter. |
| 0.001 µF and 100 pF capacitors on the window and video lines | not modelled; they slow edges and filter glitches |

## How it was checked

`tests/tb_wnr00003_playfield.v` runs the module next to
`tests/ref/wnr00003_playfield_ref.v`. The reference is the same circuit wired IC by IC
and pin by pin from the trace's net tables. It uses event-driven 74xx models
(`tests/ref/ttl.v`) and three labelled behavioural stand-ins: the 74121, the 555 and the
transistor latch. Both are fed by the timing module.

Two copies of each run side by side, one per value of the U1 parameter. All 41 outputs
are compared once per crystal tick, over 13 frames. The testbench drives the inputs
the way the other sections will:

- **frame 1:** a start pulse, then 27 and 51 score pulses (the right score wraps past 100);
- **frame 2:** dotted bullet lines across the four cactus trunks and several rocks;
- **frame 3:** the next frame, in which the shot cacti are gone;
- **frame 4:** `/RST` and `HIT5` in the blank;
- **frames 4–11:** one frame per hit-counter value 0–7, dumped for rendering;
- **frame 12:** bullets again, with the game over;
- **all frames except the dumped ones:** a gunman-sized `/G-MAN(C)` hole.

The RC timers are shortened so a whole game fits into the run.

**Two test artefacts, and how the testbench avoids them.** The reference's gates have
unequal delays, so its `CACTUS` line glitches for a few nanoseconds at every 4-pixel
shape boundary. A glitch is harmless unless a bullet is high at that moment. Then it
can fire A7 (an A input falling while B is high) or set a cactus latch. So each test
bullet is 2 pixels inside one 4-pixel bit: it rises 20 ns after its first pixel starts
and falls when its last pixel ends. The module has no glitches.

The board's gates glitch too. Whether a real bullet crossing a bit boundary can fire A7
on a glitch depends on delays that the schematics do not give.

**What this shows:**

- The module does what the trace describes at every settled crystal tick, for both
  readings of U1.
- Scores count by 2 and wrap at 100.
- The time loads 90, counts down, and ends the game at 00.
- Shot cacti vanish until `/RST`.
- Rock hits latch only while the game is on.
- Rocks are hidden under the gunman.

Three deliberately broken copies of the module were each caught (see the report).

**What it does not show:**

- **The trace's reading of the scan.** The module and the reference come from the same trace.
- **The PROM contents.** They are drafts reconstructed from screenshots, so the shapes are only as good as those drafts.
- **The exact picture position.** The renders in the report are laid over the screenshots, but where the picture sits in a capture depends on the monitor.
