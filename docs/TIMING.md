# Timing signals

Every horizontal and vertical timing signal on the main board comes from the timing
chain at the top left of WNR00002
([trace](trace/WNR00002_TIMING_TRACE.md), [logic](TIMING_LOGIC.md),
module `rtl/wnr00002_timing.v`). This page lists what the chain sends and which
traced sections use it, so a later trace can check a label against it: a label that
is not in the first table does not come from the timing chain.

## The frame

| | Value |
|---|---|
| Crystal | 14.314 MHz (WNN0001A parts list item 2) |
| Pixel clock `CLK` | 7.157 MHz, crystal ÷ 2 (E3 FF2) |
| Line | 455 clocks, 63.57 µs, 15.730 kHz |
| Frame | 262 lines, 60.04 Hz |
| H count | 0–454 on `1H`…`256H`. Count 454 lasts half a clock and count 0 one and a half. |
| V count | 0–261 on `1V`…`256V`, stepping when `H-RESET` falls. Line 0 is one clock longer and line 261 one clock shorter than the rest. |
| H-blank | counts 0–79 (`H-BL` high for 80.5 clocks: from the middle of count 454) |
| H-sync | counts 32–63, 32 clocks, 4.47 µs (`/H-SYNC` low) |
| V-blank | lines 0–15 (`V-BL` high) |
| V-sync | lines 4–7 (`/V-SYNC` low) |
| Composite sync | `/H-SYNC` XOR `/V-SYNC`, serrated during V-sync |

The visible picture is counts 80–454 by lines 16–261: 375 × 246.

## What the chain sends

| Signal | Source | Module port |
|---|---|---|
| CLK | E3 pin 5 | `CLK` (and the `clk_fall` / `clk_rise` enables) |
| 1H … 128H | G2 pins 12, 9, 8, 11; G3 pins 12, 9, 8, 11 | `H[0]` … `H[7]` |
| 256H | E3 pin 3 | `H[8]` |
| /8H | E2 pin 10 | `H8_n` |
| /256H | E3 pin 2 | `H256_n` |
| 1V … 128V | G5 pins 12, 9, 8, 11; G4 pins 12, 9, 8, 11 | `V[0]` … `V[7]` |
| 256V | I4 pin 3 | `V[8]` |
| /1V, /4V | E2 pins 12, 2 | `V1_n`, `V4_n` |
| /8V | H5 pin 6 | `V8_n` |
| /16V | J7 pin 4 | `V16_n` |
| /256V | I4 pin 2 | `V256_n` |
| H-RESET, /H-RESET | H4 pins 8, 9 | `H_RESET`, `H_RESET_n` |
| V-RESET, /V-RESET | H4 pins 6, 5 | `V_RESET`, `V_RESET_n` |
| H-BL, /H-BL | F3 pin 8, I3 pin 8 | `H_BL`, `H_BL_n` |
| V-BL, /V-BL | H7 pin 12, I6 pin 12 | `V_BL`, `V_BL_n` |
| /COMP SYNC | I3 pin 11 | `COMP_SYNC_n` |
| /COMP SYNC (R) | undesignated inverter (timing trace U2) | `COMP_SYNC_R_n` |

`/H-SYNC`, `/V-SYNC` and `COMP SYNC` stay inside the section; they are module ports
for testing.

## Where each signal is used

From the traces on their own branches (11–14). "Playfield", "gunman",
"position", "bullet/hit" and "WNR00004" are
[`WNR00003_PLAYFIELD_TRACE.md`](trace/WNR00003_PLAYFIELD_TRACE.md),
[`WNR00003_GUNMAN_TRACE.md`](trace/WNR00003_GUNMAN_TRACE.md),
[`WNR00002_POSITION_TRACE.md`](trace/WNR00002_POSITION_TRACE.md),
[`WNR00002_BULLET_HIT_TRACE.md`](trace/WNR00002_BULLET_HIT_TRACE.md) and
[`WNR00004_TRACE.md`](trace/WNR00004_TRACE.md).

| Signal | Used by |
|---|---|
| CLK | position (H counters), bullet/hit (H counters) |
| 2H, 4H, /8H | playfield (score digit segments C9, B9) |
| 4H, 8H | playfield (cactus mirroring A9, with 256H) |
| 8H | playfield (score bar D10) |
| 16H | playfield (leading-zero blanking D12) |
| 32H … 256H | playfield (rock PROM A3, cactus row PROM D3) |
| 2V, 4V | playfield (cactus PROM C7; score segments C9, D10) |
| 8V, /8V | playfield (cactus PROM C7; score digit halves; A9) |
| 16V | playfield (cactus PROM C7, A9); position (V start) |
| /16V | position (right player's V start, position trace U3) |
| 32V | playfield (rock PROM B3, cactus PROMs C3/D4, cactus sound A8, which reaches the sound board as connector ⑨) |
| 64V, 128V | playfield (B3, C3, D4); position (V start decode) |
| 1V as /1V | position (frame step flip-flop M10) |
| /4V | bullet/hit (bullet step flip-flop F9) |
| 256V | position, bullet/hit |
| /256V | WNR00004 (bullet end, E9) |
| H-BL | position (V counter clock), bullet/hit (V counter clock) |
| /H-BL | WNR00004 (bullet end, E9) |
| V-BL | position (top edge, O13) |
| /V-BL | position (V counter enable), bullet/hit (V counter enable, bullet trace U2) |
| /V-RESET | position (M10 clear), bullet/hit (F9 clear) |
| /COMP SYNC | WNR00004 (video mixer, 330 Ω) |
| /COMP SYNC (R) | playfield (D8), gunman (L1 gates), WNR00004 (J1 mixer gates) |

Not used by any traced section outside the chain: 1H, `H-RESET`, `/H-RESET`, `/256H`,
`V-RESET`. The gunman trace's `2H`…`16H` and
`1V`…`8V` are the gunman position counters' outputs (`2H(L)`, `1V(R)`, …), not these;
the bullet trace's `2HC`…`16HC` are local too.

Open labels that may name a timing signal:

- **Bullet trace U1**: a label written like `7V` with a bar; probably `/1V` or `8V`. Both exist here.
- **Position trace U4**: how long the frame step pulse is. It depends on `V-RESET`'s timing against the H counter. The timing module sets that timing exactly, so it settles U4 when the position module is built.
