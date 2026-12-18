"""The sound engine's clock budget on MiSTer: does the FIFO in rtl/mister/westerngun_sound.v
keep the 192 kHz output fed through the busiest sounds?

    python tests/sound/fx/budget.py                  # every scenario that must pass
    python tests/sound/fx/budget.py walk_shot        # one
    python tests/sound/fx/budget.py walk_fire_80ms   # the stress case (it does not pass)
    python tests/sound/fx/budget.py --sounds         # clocks a sample in the check's scenarios

Each sample's clocks come from the fixed-point twin with the cores' static schedule
(sched.py): the six filters and M start together, M waits for the filters, S and G run
alongside, and about 6 clocks of handshake follow. Against the Verilog's own count this
is a little high (walking with a shot: 1738 samples behind against 1707), so the check
errs on the safe side. Then the wrapper's FIFO, clock by clock: the engine starts a
sample when there is room (fewer than AHEAD samples waiting), and the output takes one
every 621 clocks from when AHEAD / 2 are waiting. A sample made after its output time is
a hold (an audible gap): the check fails on any.

The scenarios are both gunmen walking with the 4.7 uF capacitor (a step each 0.113 s,
WALK_CAP_NF), the noise on, with no shot, one shot, two shots 80 ms apart (the second
just after the first's one-shot ends: a shot during it is not taken), and a shot every
130 ms for a second; the last two also with VR8 (the shot's input trimmer) at 50 k, a
louder shot that takes more Newton evaluations (no other trimmer changes the cost).

Footsteps alone cost little. During a shot M takes about three Newton evaluations a
sample (TR3 is driven in and out of saturation by the noise), and with both gunmen
walking it also waits for the footstep filters (about 190 clocks). It evaluates its
first iteration meanwhile (newton.py), so the shot's samples take about 620 clocks on
average against 621: the FIFO's lead hardly moves at a shot every 130 ms, and a shot
every 100 ms still passes. A shot every 80 ms (the one-shot's own limit), sustained
(STRESS), is about 3 % too slow and empties the FIFO after about 0.6 s of it; it is not
a must-pass case.
"""
import re
import sys
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT))

from model.sound import check as C                          # noqa: E402
from model.sound.board import pin_levels                    # noqa: E402
from model.sound.fixed import sched                         # noqa: E402
from model.sound.fixed.board import CORES, Board            # noqa: E402

PERIOD = 621            # clk_snd clocks a 192 kHz sample (119.27 MHz)
HANDSHAKE = 6           # clocks between two steps
STEP, HIGH = 0.113, 0.0489      # walking at 4.7 uF: tests/tb_wnr00003_walk.v


def ahead():
    """AHEAD, as the wrapper sets it."""
    text = (ROOT / "rtl" / "mister" / "westerngun_sound.v").read_text()
    return int(re.search(r"parameter\s+integer\s+AHEAD\s*=\s*(\d+)", text).group(1))


def walking(phase, tstop):
    edges, t = [], phase
    while t < tstop:
        edges += [(t, 0), (t + STEP - HIGH, 1)]
        t += STEP
    return edges, 1


def shots(*times):
    return [e for t in times for e in ((t, 1), (t + 1e-5, 0))], 0


def both_walk(tstop, *shot_times, **trimmers):
    """(tstop, pins, trimmers): both gunmen walking, shots at shot_times, and trimmer
    settings other than the default (Params.trimmers, ohms)."""
    pins = {7: walking(0.010, tstop), 8: walking(0.040, tstop)}
    if shot_times:
        pins[10] = shots(*shot_times)
    return tstop, pins, trimmers


SCENARIOS = {
    "walk": both_walk(0.45),
    "walk_shot": both_walk(0.45, 0.150),
    "walk_two_shots": both_walk(0.45, 0.150, 0.230),
    "walk_shots_130ms": both_walk(1.25, *np.arange(0.150, 1.15, 0.130)),
    # the shot's input trimmer at half its 100 k: a louder shot, more Newton evaluations
    "walk_two_shots_vr8_50k": both_walk(0.45, 0.150, 0.230, vr8=50e3),
    "walk_shots_130ms_vr8_50k": both_walk(1.25, *np.arange(0.150, 1.15, 0.130), vr8=50e3),
}
STRESS = {
    "walk_fire_80ms": both_walk(1.25, *np.arange(0.150, 1.15, 0.080)),
}


def clocks(tstop, inputs, trimmers=None, noise=True):
    """Clocks of each sample, as the hardware's step sequence takes them."""
    pp = C.reference.params()
    if not noise:
        pp["noise_na"] = 0
    mp = C.params_from_spice(pp)
    mp.trimmers = {**mp.trimmers, **(trimmers or {})}
    t = np.arange(0, tstop, 1 / mp.fs)
    pins = pin_levels(inputs, t)
    b = Board(mp, {p: pins[p][0] for p in pins})
    for c in CORES:
        b.cores[c].cost = sched.schedule(b.progs[c], 4 if c == "M" else 1).cost
    out = np.zeros(len(t), int)
    for k in range(len(t)):
        b.step({p: pins[p][k] for p in pins})
        cy = {c: b.cores[c].cycles for c in CORES}
        f = max(v for c, v in cy.items() if c.startswith("F_"))
        m = b.cores["M"]
        out[k] = max(max(f, m.cycles_wait) + cy["M"] - m.cycles_wait, cy["S"], cy["G"]) + HANDSHAKE
    return out


def fifo(c, depth):
    """The least lead of the engine over the output (samples), once the FIFO has first
    filled: below zero a sample was late."""
    n = len(c)
    out = np.full(n, np.inf)
    t = 0.0
    start = depth // 2 - 1
    least, full = np.inf, False
    for k in range(n):
        room = out[k - depth] if k >= depth else 0.0        # sample k - depth taken
        t = max(t, room) + c[k]
        if k == start:
            out[:] = t + PERIOD * (np.arange(n) - start)
        if k >= start:
            lead = (out[k] - t) / PERIOD
            full |= lead >= depth - 2
            if full or lead < 0:
                least = min(least, lead)
    return least


def sounds():
    """Clocks a sample through each of the check's scenarios (the README's table)."""
    for name, (scenario, *_) in C.reference.SCENARIOS.items():
        inputs, t_end, _, _ = scenario()
        c = clocks(t_end, inputs, noise=name in C.reference.NOISY)
        behind = max(0, np.max(np.cumsum(c) - PERIOD * np.arange(1, len(c) + 1))) / PERIOD
        print(f"{name}: clocks a sample mean {c.mean():.0f}, most {c.max()}; "
              f"at most {behind:.0f} samples behind a 192 kHz clock")
    return 0


def main(names):
    if names == ["--sounds"]:
        return sounds()
    depth = ahead()
    ok = True
    for name in names or SCENARIOS:
        c = clocks(*{**SCENARIOS, **STRESS}[name])
        w = np.convolve(c, np.ones(1024) / 1024, "valid")
        lead = fifo(c, depth)
        good = lead >= 0
        ok &= good
        print(f"{name}: clocks a sample mean {c.mean():.0f}, max {c.max()}, worst 1024-sample mean "
              f"{w.max():.0f}; least lead {lead:.0f} of AHEAD {depth} samples: {'ok' if good else 'LATE'}")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
