"""The stepped model's board with each analogue block computed in its hardware form
(dk.Block).

Logic, noise and wiring are model/sound/board.py's; only how each block steps changes.
OUTPUTS lists what the board reads from each block, which is all a block has to
deliver.
"""
from dataclasses import dataclass, field

from .. import parts as P
from ..blocks import FOOTSTEPS
from ..board import Board, Params
from .dk import Block
from .hw import HwBlock
from .pwl import Grid, PwlBlock
from .noise_hw import HwNoiseSource
from .pwl_hw import PwlHwBlock

BLOCKS = ("footsteps", "pon", "rock", "noise_amp", "scream", "out")

OUTPUTS = {
    "footsteps": ["fs_bus"] + [f"{n}.out" for n in FOOTSTEPS],
    "pon": ["pon.out"],
    "rock": ["rock.out"],
    "noise_amp": ["out"],
    "scream": ["out", "sw_b_in"],
    "out": ["p5", "mix_b", "mix_c", "mix_e", "env", "tr4_b", "tr4_c", "sw_b_out", "fs_bus"],
}


# Segments per block and per element, where the defaults (Grid) cost crossings; every
# choice was checked against the SPICE features (README). The scream oscillator sweeps
# every junction between off and on twice a period. At 1 n*VT it passes its features;
# at 2 n*VT throughout, its frequency was 33 % low. Its currents below 10 nA are one
# segment, and its LM3900 soft limits one per v_soft (i_low anywhere from 1e-11 to
# 1e-8 A gave the same features; 1e-7 to 1e-4 A moved the centroid by up to 1.8 %;
# soft limits at 2 v_soft, +1.2 %). Its transistors (the amplifier's input and output
# stages) take 2 n*VT (at 3 n*VT the walk cycled), and the protection diodes on IC5
# switch B, which clamp the coupling capacitor on every edge (up to 40 mA), 2 n*VT
# above 0.1 mA; these two left the features unchanged. The current mirror's diodes stay
# at 1 n*VT (at 2 n*VT the walk cycled).
# The output network (TR4 in and out of saturation during the shot): at 1 n*VT all
# pass, at 2 n*VT pon's -6 dB time was 5.1 % long (of 5 %). The filters cross a segment
# on a few percent of their steps, so a finer grid costs them nothing.
SCREAM = Grid(h_junction=1.0, i_low=1e-8, h_soft=1.0)
SCREAM_COARSE = Grid(h_junction=2.0, i_low=1e-8, h_soft=1.0)
SCREAM_CLAMP = Grid(h_junction=2.0, i_low=1e-4, h_soft=1.0)
PWL_GRIDS = {"scream": SCREAM, "out": Grid(h_junction=1.0)}
PWL_PART_GRIDS = {"scream": {"GainStage(m-gnd,m-amp.c)": SCREAM_COARSE,
                             "SinkOutput(out-amp.c,out-gnd)": SCREAM_COARSE,
                             "Diode(sw_b_in-vsw)": SCREAM_CLAMP,
                             "Diode(gnd-sw_b_in)": SCREAM_CLAMP}}


@dataclass
class TwinConfig:
    max_iters: int = 50          # Newton cap per solve (never reached in the scenarios)
    mode_passes: int = 6
    hw: bool = True              # the hardware's arithmetic (hw.py); False: floating point
    pwl: bool = False            # switched-linear devices (pwl.py), floating point ...
    pwl_hw: bool = False         # ... or in the hardware's arithmetic (pwl_hw.py)
    hw_noise: bool | None = None  # the noise source in integer arithmetic (noise_hw.py); None: with pwl_hw
    grids: dict = field(default_factory=lambda: dict(PWL_GRIDS))   # pwl: Grid per block (else PwlBlock.grid)
    part_grids: dict = field(default_factory=lambda: dict(PWL_PART_GRIDS))   # pwl: per block, element label -> Grid

    @property
    def block(self):
        if self.pwl_hw:
            return PwlHwBlock
        if self.pwl:
            return PwlBlock
        return HwBlock if self.hw else Block


class TwinBoard(Board):
    def __init__(self, p: Params, pins: dict | None = None, twin: TwinConfig | None = None):
        super().__init__(p, pins)     # builds the circuits and settles the DC state
        cfg = twin or TwinConfig()
        # The PWL tables' rest points: the power-on state with every input low (the mute
        # input, pin 6, changes the output network's), so that they are the same
        # constants whatever the board starts in.
        low = Board(p) if (cfg.pwl or cfg.pwl_hw) and pins and any(pins.values()) else self
        rest = {"footsteps": low.footsteps, **low.ringers, "noise_amp": low.noise_amp,
                "scream": low.scream, "out": low.out}

        def block(name, circuit):
            b = cfg.block(circuit, OUTPUTS[name], cfg.max_iters, cfg.mode_passes)
            if name in cfg.grids:
                b.grid = cfg.grids[name]
            if name in cfg.part_grids:
                b.part_grids = cfg.part_grids[name]
            if cfg.pwl or cfg.pwl_hw:
                b.set_rest(rest[name])
            return b

        self.footsteps = block("footsteps", self.footsteps)
        self.ringers = {n: block(n, f) for n, f in self.ringers.items()}
        self.filter_block = {n: self.ringers.get(n, self.footsteps) for n in self.filter_block}
        self.noise_amp = block("noise_amp", self.noise_amp)
        self.scream = block("scream", self.scream)
        self.out = block("out", self.out)
        if cfg.pwl_hw if cfg.hw_noise is None else cfg.hw_noise:
            self.noise = HwNoiseSource(p.noise_density, P.NOISE_HP_HZ, p.fs, p.seed, P.NOISE_NT, dc=P.NOISE_C_DC)

    def blocks(self):
        return {"footsteps": self.footsteps, **self.ringers, "noise_amp": self.noise_amp,
                "scream": self.scream, "out": self.out}
