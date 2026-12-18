# Bullets, hits, control and mixer: logic

How the two modules implement the bullets, hits, bullet direction, round reset
and video composite, and how they were checked.

- `rtl/wnr00002_bullets.v`: WNR00002, left half and top right: both bullet generators and the hit section. Trace: [`trace/WNR00002_BULLET_HIT_TRACE.md`](trace/WNR00002_BULLET_HIT_TRACE.md).
- `rtl/wnr00004_control.v`: WNR00004: triggers, gun switches, direction latches, gun state, rock deflection, bullet end, round reset, mixer. Trace: [`trace/WNR00004_TRACE.md`](trace/WNR00004_TRACE.md).

With these two modules every section of the three main-board sheets traced so far is a
module: timing, playfield, gunman position, gunman generation, bullets and hits, control
and mixer. Nothing in the system test is a stand-in any more. Outside the board: the
joysticks, triggers and gun switches (ideal switches), the start input (connector ⑤), and
the four P-ROMs (supplied by the core; drafts in `prom_draft/`).

## What each module covers

**Bullets and hits (WNR00002).** For each player, one `wnr00002_bullet_generator`:

- the start flip-flop I7, clocked by the gun tip (I5, I6), armed by `H`;
- the V counter (two 74161s) with its preset (`K`, `J`, the bounce toggle) and window;
- the bounce flip-flops G9 / H8, which sample the rock under the bullet;
- the H counter (two 74161s and a 74107) with its preset (step and direction) and window;
- the facing-at-launch flip-flop F8 and the direction gate E8;
- the output gate F4.

Shared by both: the step flip-flop F9, the rock-sample gate, the gun-tip column decode.
The hit section: the four 74121s H2, H1, I2, I1, the flash toggle I4 (clocked by `/256V`,
so it toggles once every two frames), and the gates H3 and G1 that make `FLASH`,
`HIT3`–`HIT6`.

**Control and mixer (WNR00004).** The trigger latches and one-shots F10 / G10, the fire
gates F11, per player a `wnr00004_player_latches` (the UP / CENTER / DOWN direction
latches, SHOT, the gun pose, the rock-deflection latch, `K` and `J`), the gun-state mux
H10, the bullet end E9 / E10, the round reset F12 / F13, connector ㊵, the shot output
to connector ㊲ (E10 gate 3 and J1 gate 1: a short pulse at each accepted shot, outside
a hit, as long as the fire gate stays open before the bullet's `H` closes it), and the mixer logic K1, K2, J1, J2, J3, I5.

The gunman generation module gained one output for these: `GUN_n`, its gun-matrix column
A1, which the bullet start needs (the trace's `/GUN`).

## From asynchronous logic to one clock

As in the other modules, every latch, every flip-flop clocked by a signal other than
`CLK`, and every asynchronous clear is a register updated on every system clock (4 × the
crystal), so it settles inside one crystal tick.

| Board | Module |
|---|---|
| bullet V counter, 74161s clocked by `H-BL`, enabled by `/V-BL` | steps when `H-BL` rises, with `/V-BL` from one system clock earlier, as the gunman V counter |
| bullet H counter, 74161s clocked by `CLK` | steps on the timing module's `clk_rise`; C6 toggles when the high nibble leaves 15 |
| I7, F8, G9 / H8, F9, I4 (flip-flops on other clocks; I4 on `/256V`) | registers with edge detectors on their clock signals |
| S-R latches (74279, NAND pairs) | registers; a set input wins, as on the 74279 |
| 74121s | counters of `ce_osc` ticks (`wnr00002_one_shot`), lengths as parameters |
| `HIT6` through 270 Ω / 0.1 µF | a counter: the delayed `HIT6` rises `HIT3_TICKS` after `HIT6` |
| mixer resistor network | a 256-entry table of node levels, built when the design is built |
| E10, the bullet-end gates | see a bullet pixel from one system clock after it starts (see below) |

The module's longest register chain from a control input to an output is four system
clocks (trigger latch, edge, one-shot, direction latch), one crystal tick.

**Bullet pixels and P-ROM pixels.** The playfield's cactus pixels come through a P-ROM
read, so their edges come up to one system clock after the counters' (one clock when the
P-ROM address changes, none when only the shape mux does). The bullet comes straight off
its counters. Where a bullet pixel starts exactly where a cactus pixel ends, the two
overlapped for that one clock, and the bullet-end gates E9 / E10 ended the bullet on a
pixel the beam never shows them sharing. In the module E10 sees a bullet pixel from one
clock after it starts; the pixel's end is not delayed. A real end lasts the pixel (eight
clocks) and still resets the direction latches within the tick. (Delaying the whole
bullet output instead made the hit chain one clock too slow.)

The reference has the same race at the nanosecond scale: on the board, the overlap is a
few gate delays where the cactus pixel ends and the bullet pixel starts. The direction
latches and the bounce flip-flops' clears (G9 / H8) take `/M` through a 10 ns minimum
pulse (`LATCH_MIN_PULSE_NS`, as the position reference's edge latches), which swallows
both the 8 ns overlap and a 1 ns glitch of the cactus decode at H = 288. A real bullet
end lasts a pixel, 140 ns. Whether a board's 74279 catches the overlap depends on gate
delays the schematics do not give: if it does, a bullet that reaches a cactus ends one
pixel (one frame of flight) earlier.

The cactus-removal latches A6 (WNR00003) have the same race: the hit gates A5 /
B6 take `CACTUS` and `BULLET_ANY`. In the first runs a bullet starting where a cactus pixel
ended (frame 59) removed cactus 2 in both chains, and the reference's 1 ns decode glitch
at H = 288, line 33 (frame 100) removed cactus 1 there only. So the same rule applies:
in `rtl/wnr00003_playfield.v` the hit gate sees a bullet from one clock after it starts,
and in `tests/ref/wnr00003_playfield_ref.v` A6's set inputs have the 10 ns minimum pulse.
If a board's 74279 catches the overlap, a bullet that grazes a cactus edge removes it.

## One-shot durations

74121: t = ln 2 × R × C. In ticks of the 14.314 MHz crystal (the modules' `ce_osc`):

| One-shot | Sheet | R, C | Duration | Ticks (parameter) |
|---|---|---|---|---|
| H2, I2: first hit phase | WNR00002 | 33 kΩ, 33 µF | 0.755 s (45 frames) | 10,804,741 (`HIT1_TICKS`) |
| H1, I1: second hit phase | WNR00002 | 33 kΩ, 47 µF | 1.075 s (64 frames) | 15,388,570 (`HIT7_TICKS`) |
| F10: left trigger | WNR00004 | 33 kΩ, 0.1 µF | 2.29 ms (36 lines) | 32,742 (`TRIG_L_TICKS`) |
| G10: right trigger | WNR00004 | 33 kΩ (U4: or 39 kΩ), 0.1 µF | 2.29 ms (or 2.70 ms) | 32,742 (or 38,695) (`TRIG_R_TICKS`) |
| `HIT3` pulse | WNR00002 | 270 Ω, 0.1 µF | about RC = 27 µs (U8) | 386 (`HIT3_TICKS`) |

A frame is 455 × 262 pixels of 2 crystal ticks = 238,420 ticks (16.66 ms).

## Choices the traces leave open

| Item | Module |
|---|---|
| Bullet U1: the rock-sample strobe at I8 pin 12 ("7V" on the scan) | parameter `BOUNCE_STROBE_V1_N` = 1 (/1V); 0 = 8V. Open |
| Bullet U2: which of G7 / F7 pins 6 and 10 take `/V-BL` | parameter `V_ENT_IS_VBL` = 1 (ENT, as read: the level shot's period is exactly one frame) |
| Bullet U8: RC delays | not modelled except `HIT3` (parameter). See below for I6. |
| Bullet U9: which C6 output feeds C5 and E5 | parameter `C6_LOAD_FROM_QN` = 1 (as read; settled by the trace review) |
| Bullet U10: the `HIT6` label's overbar | no logic change: the net is G1 pin 11 either way (settled) |
| Bullet U11: H speed | measured, see the report: 4 pixels per frame |
| WNR00004 U3: trigger one-shot A inputs | parameter `TRIGGER_A_IS_G_ON_N` = 1 (/G-ON; settled by the trace review) |
| WNR00004 U4: G10's resistor | parameter `TRIG_R_TICKS` (33 kΩ, settled by the trace review; 39 kΩ = 38,695 still runs as an alternative) |
| WNR00004 U5: J3 designator | settled: the footsteps gate is I3 gate 2, J3 is wholly the mixer's |
| WNR00004 U7: mixer levels | parameters `VOH_MV` = 3400, `VOL_MV` = 200 |
| Trigger and gun-switch RC networks, 0.01 µF on F11, 330 pF on K1 / K2 | not modelled |

**Facing and the bullet.** F8 stores `/E` when the bullet starts; with `BDIR` a bullet
fired with E = 1 (last push LEFT) goes left. The gunman drawing takes E (
`FACE_FROM_E` = 1, scan-backed), so a gunman with E = 1 faces left. The two agree: a
bullet leaves the way its gunman faces. (With the facing as first read, they would not
have: a further sign the O1 reading was wrong.)

**The gun tip and I6's 0.1 µF.** The gun tip is one line by two pixels (about 140 ns per
pixel). A 0.1 µF capacitor on a TTL gate's output, as the trace reads at I6 pins 6 and 8,
would need tens of µs to charge and would swallow that pulse, so no bullet could start.
Either the value is misread (0.001 µF would fit a glitch filter) or it sits elsewhere: a
open question. The module has no capacitor: its registers never see a glitch. The
reference models the capacitor as a 5 ns inertial filter on I6's output
(`CAP_FILTER_NS`): without it, the gate-delay glitch where the gun-tip column decode
changes at the window edge clocks I7, and the reference's bullet starts at H = 152, a
start the board's capacitor exists to prevent.

**Where a round restarts.** A kill ends with `HIT3`, which pulls `/RST` and `/RST(1)` low
for about 27 µs (F13, F12). `/RST` clears the start latches M9 (WNR00002 position, issue
3); each sets again on the next rise of O7 = NOR(V_SLOT, 16V) for the left gunman, /16V
for the right, with V_SLOT = XNOR(128V, 64V). O7 rises four times a frame: lines 64, 96,
128 and 160 for the left gunman, 80, 112, 144 and 176 for the right. If `HIT3` ends in V
blank or above line 64, the gunmen restart at lines 58 and 74, the start of a game. If it
ends lower, a gunman restarts 32, 64 or 96 lines lower. Nothing the traces show lines
`HIT3` up with the frame: it ends about 1.8 s after the hit (`HIT1` then `HIT7`), at a
line set by RC values. Both chains do this. The first full run showed it: the left
gunman came back at line 90. The duel now predicts each restart line from the line
`/RST` ends on. An open question: does the game restart the gunmen at varying
heights, or does something hold them to the first band?

## How it was checked

`tests/tb_wnr00004_system.v` runs two complete chains side by side:

- **modules:** timing, playfield, position, gunman, bullets, control;
- **references:** the six pin-wired references, IC by IC from the traces' net tables.

The reference timing starts from arbitrary counter states and locks; the module chain is
released at the reference's next frame start. The flash toggle I4 has no reset, so the
module's is started from the reference's value. From then on every output of every
section is compared once per crystal tick, and the module's mixer level is compared with
the level of the reference's drive lines.

The testbench changes the controls 1 ns after a crystal edge, so that neither chain's
one-shots count that edge. The reference reacts in nanoseconds, the module within four
system clocks; both have settled by the comparison at the end of the tick.

A scripted duel drives the controls; see the report for what it checks.

**What this shows:** the modules do what the traces describe, at every settled crystal
tick, joined to each other.

**What it does not show:**

- **The traces' reading of the scan.** The modules and the references come from the same traces.
- **Analogue timing:** the RC delays the schematics draw but do not specify (U8), the mixer levels under the monitor's load (U7), and the reference filters: from the gunman work, 5 ns on `G-MAN` and a 10 ns minimum pulse on the edge latches; here, 5 ns on I6's output and a 10 ns minimum pulse on `/M` into the direction latches and the bounce flip-flops, and on the cactus-removal latches A6's set inputs.
- **The P-ROM contents:** drafts from screenshots.
