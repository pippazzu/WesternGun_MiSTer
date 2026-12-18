"""The core's audio for each check scenario, as WAV files: what the MiSTer core plays.

    python tests/sound/fx/render_wav.py [OUTDIR] [scenario ...]    # default build/wav

The samples are the fixed-point twin's pin 5 (model/sound/fixed/board.py), which the
Verilog engine (rtl/sound/fx_board.v) gives bit for bit (tests/sound/fx/run.py); Icarus
runs the Verilog at a few samples a second, the twin at a few thousand. Pin 5 becomes
audio as in rtl/mister/westerngun_sound.v: volts with 28 fraction bits >> 14 (+-2 V full
scale), 16-bit signed, 192 kHz, mono. Each file has 0.3 s of the board at rest after
the scenario so that the sound can end.
"""
import sys
import wave
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT))

from model.sound import check as C                          # noqa: E402
from model.sound.board import pin_levels                    # noqa: E402
from model.sound.fixed.board import Board                   # noqa: E402

SCENARIOS = ["shot", "scream", "pon", "rock", "footsteps_left", "footsteps_right", "cactus", "mute"]
TAIL = 0.3


def render(scenario):
    inputs, t_end, _, _ = C.reference.SCENARIOS[scenario][0]()
    pp = C.reference.params()
    if scenario not in C.reference.NOISY:
        pp["noise_na"] = 0
    mp = C.params_from_spice(pp)
    t = np.arange(0, t_end + TAIL, 1 / mp.fs)
    pins = pin_levels(inputs, t)
    b = Board(mp, {pin: pins[pin][0] for pin in pins})
    out = np.empty(len(t), np.int16)
    for k in range(len(t)):
        b.step({pin: pins[pin][k] for pin in pins})
        out[k] = np.clip(b.out["p5"] >> 14, -32768, 32767)
    return out, mp.fs


def main(argv):
    outdir = Path(argv[0]) if argv and argv[0] not in SCENARIOS else ROOT / "build" / "wav"
    names = [a for a in argv if a in SCENARIOS] or SCENARIOS
    outdir.mkdir(parents=True, exist_ok=True)
    for name in names:
        y, fs = render(name)
        path = outdir / f"{name}.wav"
        with wave.open(str(path), "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(int(fs))
            w.writeframes(y.astype("<i2").tobytes())
        print(f"{path}: {len(y) / fs:.2f} s, peak {np.abs(y).max() / 32768 * 2:.2f} V")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
