# The MiSTer core

The core runs the main board's section modules (`rtl/`) on MiSTer-devel's own framework,
[Template_MiSTer](https://github.com/MiSTer-devel/Template_MiSTer), the same way as the
Fonz core (`mister/` there). No JTFRAME.

## Layout

| Path | What it is |
|---|---|
| `rtl/westerngun_board.v` | The game top: the main board (WNR00002, WNR00003, WNR00004) as one module, the six section modules joined as the traces connect them, exactly as `tests/tb_wnr00004_system.v` joins its module chain |
| `rtl/mister/westerngun_core.v` | Everything between the framework and the board: clock enable, P-ROMs, inputs, options, video out, sound. Not original circuitry |
| `rtl/mister/westerngun_sound.v` | The main board's sound lines to the sound board's pins; the sound board's engine in its own clock, running ahead into a FIFO, and the 192 kHz output |
| `mister/WesternGun.sv` | The `emu` module: hps_io (OSD, controls, the optional ROM download), the PLL, arcade_video |
| `mister/sys/` | Template_MiSTer's `sys/` at the commit in `TEMPLATE_REVISION` (e901a9f, 3 November 2026), byte for byte, as in the Fonz core. Never edit it |
| `mister/TEMPLATE_SYS.txt` | `git ls-tree -r` of that commit's `sys/`, which `scripts/template_project.py --check` compares against |
| `mister/rtl/pll*` | The template's PLL with its output set to 57.25 MHz (the only change) |
| `mister/files.qip` | The source list, written by `scripts/template_project.py`; paths point into `rtl/` |
| `mister/WesternGun.qsf`, `.qpf`, `.srf`, `.sdc` | The template's project files, renamed |
| `mra/Western Gun.mra` | Written by `scripts/make_roms.py` |
| `scripts/make_roms.py` | Writes the P-ROM image for the build (`mister/westerngun_proms.hex`, not committed) and the MRA from `prom_draft/`; `--zip` also a ROM zip and its MRA |
| `scripts/build_mister_template.sh` | The Quartus 17.0 build with the slack check |
| `tests/tb_westerngun_core.v`, `tests/render_core.py` | The core's simulation and its renders |
| `tests/tb_westerngun_emu.v`, `tests/mister_stub/` | The emu top with the framework's own video path (`arcade_video`), measured at its outputs; stand-ins for hps_io, the PLL and Hq2x |

## The game top

`westerngun_board` holds the timing chain, playfield, gunman positions, gunman generation,
bullets and hits, and the control and mixer section. Every net between them is the trace's,
named as in `tests/tb_wnr00004_system.v`. Outside the board, and so ports:

- the joysticks, triggers and gun switches (ideal switches);
- connector ⑤, `/G-ON PULSE` (the start input);
- the four P-ROMs C3, D4, C7 and N6 (address out, data in);
- the playing-time pot (`PLAY_SECONDS`, below);
- the video: counters, blanks, syncs, the mixer's drive lines and node level;
- the connectors that leave the board: ④ `HIT5`, ⑥ `/ROCK HIT`, ⑦ ⑧ footsteps, ⑨ cactus
  sound, ㊲ shot, ㊵.

The open readings stay parameters with their defaults. The game top passes through the
uncertain board readings: `WALK_CAP_NF` (4.7 µF), `LIMIT_RIGHT_CELL` (H0),
`START_R_16V_INVERTED` (/16V), `BOUNCE_STROBE_V1_N` (the I8 "7V" label read /1V),
`CACTUS_SOUND_A_INVERTED` (the A7 CACTUS polarity, /CACTUS). D9 pin 6 (taken as high) and
the playfield 555's pin 4 are not parameters in the section modules; they stay as the
modules have them.

One change to a section module: `wnr00003_playfield` takes a `PLAY_SECONDS` input for the
playing-time setting. `0` keeps its `TIME_*` parameters (the factory 180 s), so the
testbenches tie it to 0 and are unchanged.

## Clock

`clk_sys` is 50 MHz × 229 / 8 / 25 = 57.25 MHz, four times a 14.3125 MHz crystal: the
closest an integer PLL comes to 4 × 14.314 MHz (105 ppm low, within a crystal's own
tolerance). A fractional PLL could come closer; the integer one is the template's kind and
the Fonz core's. The core makes `ce_osc` every fourth clock from a free-running counter, as
the modules expect. The raster: 455 pixels a line at 15.728 kHz, 262 lines at 60.03 Hz.

The board has no reset line and the modules have no reset port: the FPGA starts them in
their initial state, the game off, and they run from then on. So there is no OSD reset.

## P-ROMs

The four P-ROMs have never been dumped. Their images are the drafts in `prom_draft/`
(`docs/PROM_RECOVERY.md`), and they are built into the RBF, so the core needs no ROM file: copy the
RBF to `_Arcade/cores/` and `mra/Western Gun.mra` to `_Arcade/`. The MRA names no ROM.

The core holds the 128 bytes in registers and reads them without a clock, as the board
reads its P-ROMs:

| Offset | File | P-ROM | Holds |
|---|---|---|---|
| 0x00 | `rocks_c3.bin` | C3 | rock layout map, first half |
| 0x20 | `rocks_d4.bin` | D4 | rock layout map, second half |
| 0x40 | `cactus_c7.bin` | C7 | cactus and rock shapes |
| 0x60 | `gunman_n6.bin` | N6 | gunman body, standing and dead |

```
python scripts/make_roms.py
```

writes those 128 bytes as `mister/westerngun_proms.hex` and writes the MRA. The hex file
is the registers' power-up contents (`PROM_INIT` of `westerngun_core`, set in
`mister/WesternGun.sv`). It is build output, ignored by git like every ROM image: the
build script writes it before each compile. Before a compile from the Quartus GUI, run
`make_roms.py` once.

**Other images without a rebuild.** The core still takes a ROM download, ioctl index 0,
the four files in the table's order, over its built-in images.
`python scripts/make_roms.py --zip` writes `build/westerngun.zip` and a second MRA,
`build/Western Gun (P-ROM zip).mra`, that sends it: the zip goes to `games/mame/`, that
MRA to `_Arcade/`. Neither MRA has CRCs, because the images are drafts; add them when
real dumps exist.

An MRA from before 12 December 2026 names `westerngun.zip`. With it, MiSTer downloads
the zip's images over the built-in ones, so an old zip brings the old drafts back:
replace the MRA with the new one.

## Controls

hps_io's `joystick_0` is the left player, `joystick_1` the right player:

| Bit | Button | Board input |
|---|---|---|
| 0–3 | right, left, down, up | the joystick: walking (position latches) |
| 4 | Fire | the trigger |
| 5 | Gun up | the gun switch: up while held |
| 6 | Gun down | the gun switch: down while held (level with neither or both held) |
| 7 | Start | connector ⑤ (stand-in, below) |
| 8 | Coin | connector ⑤ (stand-in, below) |

The MRA's default mapping is A = Fire, X = Gun up, B = Gun down, Start, Select = Coin.

**Start and Coin are a stand-in.** The credit board (SPN00006A) is not traced. Either button
of either player pulls connector ⑤ low for 1.1 ms, which starts a game, or restarts one, as
the connector does on the board.

## OSD

| Entry | Status bits | Values |
|---|---|---|
| Aspect ratio | 122:121 | Original (4:3), Full Screen, [ARC1], [ARC2] |
| Playing time | 10:8 | 180 s (factory), 130 s, 150 s, 200 s, 230 s |
| Picture | 15 | Green, Grey (below, Video) |
| Levels | 11 | Lifted, Linear (below, Video) |
| Brightness | 14:13 | 100 %, 90 %, 75 %, 60 % (below, Video) |
| H sync | 12 | Standard, Board (below, Video) |

There are no scandoubler effects: `arcade_video`'s `fx` is 0.
`forced_scandoubler` (MiSTer.ini, for VGA monitors) still doubles the line rate.

**Playing time** is the pot on the board, manual page 6: "adjustable from 130 to 230
seconds … preset to 180 seconds at the factory". The core passes the seconds to the
playfield, which scales the 555's three times (first high, high, low) from its 180 s
parameters. The drawn resistors give 101–164 s instead (playfield trace U3); the manual's
range is the one offered.

## Video

The screenshots show a landscape monitor, upright cacti and digits: a 4:3 picture, no
rotation.

The core samples the board once per pixel clock, in the second half of each pixel (`CLK`
high), the moment the system test's frame dumps use: 455 samples a line, 374 outside `H-BL`
(counts 80–453), 246 lines outside `V-BL`. The grey is looked up and scaled on the next
clock, and everything for `arcade_video` (grey, blanks, syncs, `ce_pix`) leaves that stage
together. `ce_pix` is one clock in eight, steady (7.156 MHz). The picture, its blanking and
the V sync are the board's; blanking is black.

### H sync (display choice, NOT ORIGINAL CIRCUITRY)

The line and frame are the board's whatever the setting: 455 pixels (63.58 µs, 15.728 kHz),
262 lines (60.03 Hz), progressive. Measured at the emu's outputs (`tb_westerngun_emu`):

| | Standard (default) | Board |
|---|---|---|
| H front porch | 17 px, 2.38 µs | 33 px, 4.61 µs |
| H sync | 32 px, 4.47 µs | 32 px, 4.47 µs |
| H back porch | 32 px, 4.47 µs | 16 px, 2.24 µs |
| V front porch, sync, back porch | 4, 4, 8 lines | 4, 4, 8 lines |
| Active | 374 × 246 | 374 × 246 |

The timing chain's `/H-SYNC` (counts 32–63, docs/TIMING.md) sits late in the 81-pixel
blank: 33 pixels before it and only 16 (2.2 µs) after, half a broadcast line's back porch.
A TV or monitor that takes its black level a few µs after sync then samples picture instead
of black, which darkens the picture and can upset the line. This is what the first build
sent (on a CRT the timing was unstable and the
image too dark). **Standard** makes the framework's H sync in the core: 32 pixels starting
17 pixels into the board's H blank, counted from `H-BL`, so 4.5 µs of back porch. It is the
change the Speed Race core made for the same timing chain. The
picture sits 16 pixels later against sync, about 2 µs to the right on the tube. The game
logic, the picture, the blanking, the totals and the V sync do not change. **Board** passes
the timing chain's own `/H-SYNC` through, for a monitor set up for the cabinet.

Both are positive pulses into `arcade_video`. The framework fixes the polarity (`sync_fix`)
and makes composite sync (`csync` in `sys_top.v`) when the MiSTer is set for it. So the
same core output serves the analog IO board (RGB with separate or composite sync), VGA at
15 kHz (`vga_scaler=0`, no forced scandoubler) and direct video over HDMI. With
`forced_scandoubler` the framework doubles it to 31.46 kHz, 524 lines at the same
60.03 Hz. The scaler (HDMI, or `vga_scaler=1`) takes the same frame.

### Greys (display choices, NOT ORIGINAL CIRCUITRY)

The mixer's node level (`VIDEO_LEVEL`, wnr00004_control's table, trace U7 with `VOH_MV` =
3400, `VOL_MV` = 200) becomes the grey. The monitor's brightness and contrast are not on the
schematics, so the core sets them. The darkest level the board draws (cactus and score,
2.27 V) is black and the brightest (bullet, 2.89 V) is white. Blanking on the board sits at
the background level, so a cabinet monitor's brightness had to be turned up to show the
background at all; the cactus, below it, is then black. Between black and white, x being a
level's place from 0 to 1:

- **Levels**, as in the Speed Race core:
  - **Lifted** (default): 255·√x, so the dim levels near the tube's cut-off do not fade.
    The square root undoes most of a CRT's gamma; Speed Race uses x^0.45.
  - **Linear**: 255·x, the voltage as it is, which a CRT darkens with its own gamma.
- **Brightness** then scales every grey by k/16, round(grey·k/16): 100 % (default), 90 %,
  75 %, 60 % (k = 16, 14, 12, 10). This is for driving a CRT more gently, as in Speed
  Race, whose default is 75 %.

| Pixel | Node | Lifted | Linear | Lifted, 75 % |
|---|---|---|---|---|
| score, cactus | 2.27 V | 0 | 0 | 0 |
| background | 2.47 V | 146 | 83 | 110 |
| rock | 2.58 V | 180 | 128 | 135 |
| bullet | 2.89 V | 255 | 255 | 191 |
| gunman, light parts | (rock grey) | 180 | 128 | 135 |
| gunman, dark parts or dead | (cactus grey) | 0 | 0 | 0 |

Gunmen use two colours: the light parts in the rock grey, the
dark parts in the cactus grey, now black, not the mixer's own gunman levels.

**The dead gunman's phase.** While a gunman lies dead (`HITx7`, the second hit
phase, 1.08 s) the board drives his G-MAN OUT line inverted (`HITx7 ^ G_MAN_x`, WNR00003
L2): high everywhere outside sync. That lifts the whole mixer node by one 1 kΩ branch,
about 0.2 V, and the first builds showed the screen brightening (background 146 to 206).
The cabinet's monitor, a Hitachi T-51T(A) (its schematic),
couples the video through capacitors with no clamp: 47 µF into the first video transistor
TR251 and 0.1 µF (C254) from the video output TR252 to the tube's cathode. The tube sees
the picture less its average, so a lift of the whole picture for a second shows only in
its first frames. The real cabinet's footage (TV Game Museum vol. 1) agrees: the
background goes from 65 to 67 of 255. The core drives a direct-coupled display, so it
takes the mixer level with the two G-MAN OUT lines as they would be without the inversion
(`westerngun_core`, a second `wnr00004_mixer`). The background, rocks, cacti and bullets
keep their greys, and the dead gunman, a gunman pixel, stays black. The board's
`VIDEO_LEVEL` keeps the traced lift.

**Picture** (status bit 15), after Levels and Brightness:

- **Green** (default): the grey is the green, red is 192/256 of it and blue 185/256,
  rounded, so white is (191, 255, 184) and black stays black. That is the screen's tint
  in photos of real cabinets. The manual
  lists a colour plate (WNO 90006) but not its colour. The fractions are the core's
  parameters `TINT_R256` and `TINT_B256`.
- **Grey**: red, green and blue all the grey, the picture of the earlier builds.

The first build stretched 2.0–2.9 V to 0–255: background 132, cactus 76, rock 162,
bullet 249. Nothing was black, and nothing quite white. MiSTer's own gamma correction (the
gamma table in `arcade_video`, set from the MiSTer menu) applies on top of these settings.

## Sound

The sound board (WNR00001) runs on its fixed-point engine: `rtl/sound/fx_board.v`, nine
small cores (one per ringing filter, the shot, the scream, the mixer) with the board's
logic and noise source. It is bit for bit the fixed-point twin `model/sound/fixed`
(`tests/sound/fx/run.py` compares them sample by sample), which passes the SPICE
reference's 56 features; `model/sound/fixed/README.md` has the details. Its programs,
tables and power-on state are generated for each build from the per-block model
(`python -m model.sound.fixed.gen build/fx_gen`, build output) and built into the RBF.

The engine has its own clock, `clk_snd`: 119.27 MHz from the PLL's VCO (50 MHz × 229 /
8 / 12), 621 clocks per 192 kHz sample. A sample takes about 500 clocks on average
(the scream's core takes 492 every sample), and some of the shot's up to about 1300.
So `westerngun_sound` runs the engine ahead of the output into a FIFO, up to 4096
samples (21.3 ms) ahead. The shot alone puts it at most 512 samples behind a 192 kHz
clock; a shot while both gunmen walk (4.7 µF, a step each 0.11 s) about 1740, because
the mixer's core waits for the footstep filters before its own Newton solves; two shots
80 ms apart (the second just after the first's one-shot ends) about 3560
(`tests/sound/fx/budget.py`). Shots that close, again and again while both
gunmen walk, would still outrun it: the engine needs about 130 ms a shot then. A pacer
takes one sample out every 192 kHz period, from when the FIFO is half full, and passes
it to `clk_sys`. Each sample takes the pins as they are when the engine starts it, so
the sound follows the board by 10.7–21.3 ms (about a frame, as a scaler delays the
picture). Pin 10 (the shot) is
also caught between samples (`CATCH`): if it went away from the last sample's level and
came back (a pulse shorter than a sample, 5.2 µs), it goes in at the other level for one
sample. The shot needs this: ㊲ is high only while the fire gate stays open,
one clock (17 ns) in the core, a microsecond or so on the board. The sound board's IC6
takes only its rising edge, so the width does not change the shot. Pin 12 (`HIT5`) is not
caught: it drops for one clock where the first hit phase hands over to the second (a
gate-delay glitch on the board), which caught would start a second scream. Whether the
cabinet does that is open. Pin 5 (SOUND OUT, ±2 V
full scale) becomes 16-bit signed audio, the same on both channels.

`SOUND_ENGINE = 0` (the parameter's default, used by the core's own testbenches) is
silent.

The sound board's pins, as the wrapper drives them (bit i = pin 6 + i). The harness drawing
is not in the repository (sound trace U7). Pins 7, 8 and 9 carry the main board's own
connector numbers. Pins 11 and 12 follow the real cabinet's sound (TV Game Museum vol. 1): the scream starts as the bullet hits, when `HIT5` rises, and the pon as the dead
gunman appears, when ㊵ falls. The rest are candidates:

| Sound pin | Sound | Main board |
|---|---|---|
| 6 | mute | not driven (never muted) |
| 7 | footsteps L | ⑦ `FOOTSTEPS_L` (I3) |
| 8 | footsteps R | ⑧ `FOOTSTEPS_R` (L1) |
| 9 | cactus | ⑨ `CACTUS SOUND` (A8) |
| 10 | gun | ㊲ the shot signal (J1) |
| 11 | pon (cowboy hit) | ㊵ (D8): low while the gunman lies dead |
| 12 | scream (cowboy hit) | ④ `HIT5` (G1): high through both hit phases |
| 13 | rock | ⑥ `/ROCK HIT` (B6) |

## Build

```
bash scripts/build_mister_template.sh
```

In Git Bash; `SEED=n` for another fitter seed, `PYTHON=python` if `python3` is not on the
path. It checks `mister/files.qip` and `mister/sys/` (`scripts/template_project.py
--check`), writes the P-ROM image (`scripts/make_roms.py`), compiles `mister/WesternGun.qpf` with Quartus 17.0 (`C:/intelFPGA_lite/17.0` by
default, `QUARTUS_BIN` to change), fails on a failed compile, a P-ROM image Quartus did not read, or any negative slack, and
copies the RBF to `build/release/YYYYMMDD/WesternGun_YYYYMMDD.rbf`. It also writes the
sound engine's memories (`python -m model.sound.fixed.gen build/fx_gen`), which a compile
from the Quartus GUI needs too. The log is
`build/mister_template.log`, the reports `mister/output_files/`.

## Checks

| Command | What it checks |
|---|---|
| `python scripts/template_project.py --check` | `files.qip` is current; every file of `mister/sys/` has the pinned template's blob hash |
| `python scripts/make_roms.py --check` | the MRA is current; the drafts are 4 × 32 bytes |
| `python tests/run_sim.py westerngun_core_proms` | the built-in P-ROMs: a core with no download holds the drafts at power-on and gives the same picture, clock by clock, as a core that was sent them; a download replaces them |
| `python tests/run_sim.py westerngun_core` | the core from power-on: download, raster, every pixel's grey, controls, playing time, silence; the gunmen: the whole 190-pixel figure, facing when walking forwards and backwards, a shot through the face is a hit |
| `python tests/render_core.py` | renders the core's frames and the gunmen enlarged (`gunmen.png`); its start frame against the system test's |
| `python tests/sound/fx/run.py board shot 0.03` | the sound board's engine against the fixed-point twin, every core's outputs bit for bit (any scenario of `model/sound/check.py`; `ac` for the small-signal pulses) |
| `python tests/run_sim.py westerngun_emu` | `mister/WesternGun.sv` with the framework's `arcade_video`, measured at the emu's video outputs: CE_PIXEL, line and frame totals and rates, sync widths and porches line by line, for H sync = Standard and Board and with the forced scandoubler; the greys for both Levels and at 75 % |

`tb_westerngun_emu` uses the template's own video modules (`arcade_video`, `video_mixer`,
`scandoubler`, `gamma_corr`, `video_freezer`, and `sync_fix` copied out of `sys_top.v` at
build time) with stand-ins for hps_io, the PLL and Hq2x, which Icarus cannot elaborate
(scandoubled pixels come out black; their timing is measured). `video_mixer` goes in with
one declaration moved (`tests/run_sim.py`, `video_mixer_for_icarus`): Icarus scopes the
wires of an unnamed generate block differently from Quartus. The rest of `sys_top`
(scaler, OSD, analog and HDMI outputs) is only checked by the Quartus compile.
