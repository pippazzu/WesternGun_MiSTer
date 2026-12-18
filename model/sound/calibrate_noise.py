"""Measure the noise density and high-pass corner (parts.NOISE_DENSITY, NOISE_HP_HZ)
from the SPICE reference.

The SPICE stand-in for TR1's avalanche noise has an arbitrary level, and the model
replaces the noise transistors with shaped white noise at TR2's collector (noise.py).
This script finds the corner at which the model's shot amplifier (IC4 amp 1) has the
same spectral shape as the reference (power in 0.5-1 kHz relative to 2-8 kHz), then the
density at which it has the same noise power in 2-8 kHz.

Needs the SPICE raw waveforms (tests/spice/results/raw/shot__default__seed*.npz, made by
`python tests/spice/reference.py shot`).

    python -m model.sound.calibrate_noise
"""
from pathlib import Path

import numpy as np
from scipy.signal import welch

from . import blocks
from . import parts as P
from .noise import NoiseSource

RAW = Path(__file__).resolve().parents[2] / "tests" / "spice" / "results" / "raw"
LOW_BAND = (500.0, 1000.0)
FLAT_BAND = (2000.0, 8000.0)
FS = 192e3
TEST_DENSITY = 1e-4            # V/sqrt(Hz): small enough to keep the amplifier linear


def band_psd(x, fs, band):
    f, p = welch(x - x.mean(), fs=fs, nperseg=8192)
    m = (f >= band[0]) & (f < band[1])
    return p[m].mean()


def spice_psd(band):
    vals = []
    for path in sorted(RAW.glob("shot__default__seed*.npz")):
        d = np.load(path)
        t = d["t"]
        vals.append(band_psd(d["xb_gun_amp"], 1 / (t[1] - t[0]), band))
    if not vals:
        raise SystemExit(f"no SPICE shot waveforms in {RAW}")
    return float(np.mean(vals))


def model_output(hp_hz, seconds=1.0, seed=0):
    """Output of the model's shot amplifier driven by the noise source."""
    amp = blocks.noise_amplifier(1 / FS, 100e3, P.V15, P.NOISE_C_DC)
    src = NoiseSource(TEST_DENSITY, hp_hz, FS, seed, P.NOISE_NT)
    out = np.empty(int(seconds * FS))
    for n in range(len(out)):
        amp.set(noise_c=P.NOISE_C_DC + src.sample())
        amp.step()
        out[n] = amp.v("out")
    return out[int(0.05 * FS):]


def main():
    target = spice_psd(LOW_BAND) / spice_psd(FLAT_BAND)
    # the low-band ratio falls monotonically as the corner rises: bisect on it
    lo, hi = 100.0, 3000.0
    while hi / lo > 1.02:
        mid = (lo * hi) ** 0.5
        out = model_output(mid)
        ratio = band_psd(out, FS, LOW_BAND) / band_psd(out, FS, FLAT_BAND)
        lo, hi = (mid, hi) if ratio > target else (lo, mid)
    corner = (lo * hi) ** 0.5
    out = model_output(corner)
    gain2 = band_psd(out, FS, FLAT_BAND) / TEST_DENSITY ** 2
    density = float(np.sqrt(spice_psd(FLAT_BAND) / gain2))
    print(f"SPICE gun_amp: PSD ratio {LOW_BAND} / {FLAT_BAND} = {target:.3f}")
    print(f"NOISE_HP_HZ = {corner:.0f}")
    print(f"NOISE_DENSITY = {density:.4e}  # V/sqrt(Hz)")


if __name__ == "__main__":
    main()
