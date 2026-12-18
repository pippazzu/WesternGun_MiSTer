# Western Gun (Taito, 1975) for MiSTer

MiSTer FPGA core for Taito's Western Gun (1975), based on the TTL schematics, traced pin by pin, and checked against recordings of a real cabinet.

The game has no CPU: the whole board is TTL logic, plus an analog sound board.

The board's only data is four small 32×8 P-ROMs: the rock layouts, the cactus and the gunman's body. They have never been dumped, so they were recreated from recordings of real cabinets: each one was redrawn from the frames, then rendered back over the same frames to check it. How they were made is in [docs/PROM_RECOVERY.md](docs/PROM_RECOVERY.md).

## Sound

The sound board is analog: ringing filters for footsteps, pon and rock, a shot, a scream and noise. It is not sampled. Each block is modelled from the schematic, checked against a SPICE simulation of the board, and runs live on the FPGA in fixed-point arithmetic, bit for bit the same as its Python model. Values come from the schematic and the parts list, not from recordings. The sound follows the picture by about one frame.

## Settings

- **Picture:** the original cabinet had a colour plate in front of the monitor. Green (default) reproduces the tint seen in photos of real cabinets. Grey is the board's own black and white.
- **Levels and Brightness:** the monitor's brightness and contrast are not in the schematics. Lifted (default) keeps the dim greys visible; Linear passes the board's voltages as they are. Brightness lowers the whole picture for CRTs.
- **H sync:** the board's own sync leaves a very short back porch, which darkens the picture or breaks the timing on some TVs. Standard (default) moves sync to safer timing without changing the picture or the frame. Board passes the original sync through.
- **Playing time:** the operator's pot on the real board, 130 to 230 seconds. Default is 180 seconds, the factory setting from the manual.

## Controls

Two players, one joystick each to walk. Fire is A, gun up is X, gun down is B; with neither or both held, the gun stays level.

Start and Coin both start a game: the credit board is not traced yet, so they stand in for it.

## Documentation

- [docs/HARDWARE.md](docs/HARDWARE.md): what the board does, and what the core needed to find out.
- [docs/MISTER_CORE.md](docs/MISTER_CORE.md): the core, its options, build and checks.
- `docs/trace/`: the pin-level traces of every schematic sheet, with the crops they were read from. The schematics themselves are not included.
- `model/sound/`: the sound board's models, from SPICE to fixed point.

## Building

Template_MiSTer, Quartus 17.0: `bash scripts/build_mister_template.sh`. It writes the P-ROM images and the sound engine's programs, then compiles and checks timing.

Uses Template_MiSTer by Sorgelig. This core is licensed under GPLv3.

Vibecoded.
