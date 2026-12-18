# Timing chain: logic

How `rtl/wnr00002_timing.v` implements the WNR00002 timing chain, and how it was
checked. Trace: [`trace/WNR00002_TIMING_TRACE.md`](trace/WNR00002_TIMING_TRACE.md).
Signal list and frame figures: [`TIMING.md`](TIMING.md).
## From ripple counters to one clock

On the board the counters ripple, the resets clear asynchronously, and the H reset
flip-flop works on the opposite clock edge from the counters. The module keeps all of
that, stepped once per crystal half-pixel:

| Board | Module |
|---|---|
| E2 pin 8 (OSC_CLK) falling edge, 14.314 MHz | `ce_osc`, a clock enable on the system clock `clk` |
| E3 FF2 toggles: `CLK` | `CLK` register, toggled on every `ce_osc` |
| `CLK` falling: G2, G3, E3 FF1 count | `clk_fall`: `hcount + 1`, unless `H-RESET` holds it |
| `CLK` rising: H4 FF2 registers F2 | `clk_rise`: `h4_ff2_q <= F2` |
| `H-RESET` rising clears the H counter at once (7493 R0, 74107 /CLR) | on that tick `hcount <= 0` |
| `H-RESET` falling: G5, G4, I4 FF1 count | `vcount + 1` on that tick, unless `V-RESET` holds it |
| `H-RESET` rising: H4 FF1 registers H5 gate 1 and `V-RESET` clears the V counter | on that tick `h4_ff1_q <= H5`, and `vcount <= 0` if it sets |
| cross-coupled NANDs F3 (`H-BL`), NORs I6/H7 (`V-BL`) | written as their settled value, with a register holding the latch state between ticks |

So a half-clock event on the board, such as count 454 lasting from a `CLK` fall to the
next `CLK` rise, is one tick in the module. Each output is the value the board settles
to between two OSC_CLK edges. Ripple glitches inside a counter are not modelled. The
only gate that reads the counter at an unclocked moment is F3 gate 1 (`H-BL` clear).
Its transient states never include 16H·64H inside counts 0–79, so the glitches cannot
reach `H-BL`.

The settled latch equations:

- `H-BL = /H-RESET low OR (NAND(16H, 64H) AND previous H-BL)`: set at count 0,
  cleared at count 80.
- `V-BL = NOT 16V AND (V-RESET OR previous V-BL)`: set on line 0, cleared on line 16.
  `/V-BL = NOR(V-BL, V-RESET)`.

## Start state

The board has no power-on reset; from any state the chain reaches its first
`V-RESET` within a frame and runs normally from then on. The module starts on the
first tick of a frame: `CLK` has just risen, both `H-RESET` and `V-RESET` are set,
both counters are 0, and both blanks are set.

## Parameters

None. Nothing in this section is uncertain in a way that changes the logic. The two
open items in the trace do not change the logic either:

- **U1**: the `/8H` label is smudged, but the wiring fixes it.
- **U2**: the second `/COMP SYNC` inverter has no designator. `COMP_SYNC_R_n` is a
  labelled stand-in for it.

## How it was checked

`tests/tb_wnr00002_timing.v` runs the module next to `tests/ref/wnr00002_timing_ref.v`.
The reference is the same section wired IC by IC and pin by pin from the trace's net
tables, using event-driven 74xx models (`tests/ref/ttl.v`) with real asynchronous
clears, ripple and a 1 ns delay per part. The testbench drives a 14.314 MHz crystal
node into both. The reference starts from arbitrary counter states and locks; the
module is released when the reference reaches the start of a frame. From then on,
all 38 output bits are compared half a crystal period after every edge that steps
the circuit, for three frames.

The same run measures the frame on the module's outputs and checks it against the
figures in [`TIMING.md`](TIMING.md), on every line and every frame.

**What this shows:** the module does what the trace describes, at every settled
half-pixel. Three deliberately broken copies of the module were each caught:

- `/V-SYNC` fed from `8V` instead of `/8V`;
- F2 decoding 1H instead of 2H;
- F3 gate 1 decoding 32H instead of 16H.

**What it does not show:** that the trace reads the scan correctly. The module and the
reference were both written from the same trace, so a misread pin would be in both.
Settling that needs the trace review, and later a comparison of the whole picture
against the screenshots.
