"""The noise source (model/sound/noise.py) in integer arithmetic, as the hardware makes it.

noise.NoiseSource draws Gaussian values from numpy's generator every NT = 5 us,
interpolates them linearly at the model's samples and high-passes the result, all in
double precision. Here:

- Uniform bits: a 64-bit xorshift generator (Marsaglia: x ^= x << 13, x ^= x >> 7,
  x ^= x << 17), seeded from Params.seed through splitmix64. Three steps give twelve
  16-bit uniforms.
- Gaussian values: their sum minus its mean, 12 * 65535 / 2 (Irwin-Hall). The sum has
  standard deviation sqrt(65536^2 - 1), within 1e-10 of 65536; its tails stop at 6
  sigma, where a Gaussian has 2e-9 of its mass.
- Interpolation: the model's step is exactly 25/24 of NT at 192 kHz (1 / (192 kHz *
  5 us)), so the position between two points is k/24 with an integer k, and
  24 x = 24 p0 + k (p1 - p0) is exact.
- Scale: 24 x times the constant sigma / (24 * 65536) gives volts, as a fixed-point
  number (pwl_hw.FRAC fractional bits): one 27-bit coefficient with a shift, the exact
  product rounded once, half up.
- High-pass: y = b (x - x_prev) + a y_prev with a, b as 27-bit fractions, the exact sum
  rounded once, half up, to fixed point.

The output is TR2's collector, NOISE_C_DC plus the noise, in fixed point.

    python -m model.sound.twin.noise_hw      # its statistics against numpy's source
"""
from fractions import Fraction
import math

import numpy as np

from .hw import quantise_rows
from .pwl_hw import FRAC

MASK = (1 << 64) - 1
N_UNIFORM = 12
COEF = 26                       # fractional bits of the high-pass coefficients (27-bit signed)


def splitmix64(x):
    x = (x + 0x9E3779B97F4A7C15) & MASK
    z = x
    z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & MASK
    z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & MASK
    return z ^ (z >> 31)


def _round_shift(acc, sh):
    """acc * 2^-sh rounded half up (exact integers)."""
    return (acc + (1 << (sh - 1))) >> sh if sh > 0 else acc << -sh


class HwNoiseSource:
    """Drop-in for noise.NoiseSource: sample() returns the noise in volts (a fixed-point
    number, so exactly representable); sample_fixed() the integer."""

    def __init__(self, density, hp_hz, fs, seed, nt, dc=0.0):
        ratio = Fraction(1) / (Fraction(fs) * Fraction(nt).limit_denominator(10 ** 9))
        assert ratio.denominator <= 64, "the step must be a simple fraction of NT"
        self.step_num, self.den = ratio.numerator, ratio.denominator   # 25, 24 at 192 kHz
        sigma = density / math.sqrt(2 * nt)
        cq, sh = quantise_rows(np.array([[sigma / (self.den * 65536.0) * 2.0 ** FRAC]]))
        self.scale_q, self.scale_sh = int(cq[0, 0]), int(sh[0])
        k = math.tan(math.pi * hp_hz / fs)
        a = (1 - k) / (1 + k)
        self.a_q = round(a * (1 << COEF))
        self.b_q = round((1 + a) / 2 * (1 << COEF))
        self.dc_q = int(math.floor(dc * 2.0 ** FRAC + 0.5))
        self.state = splitmix64(seed) or 1
        self.k = 0                                  # position between the points, in 1/den
        self.points = [self._draw(), self._draw()]
        self.x_prev = 0
        self.y_prev = 0

    def _next(self):
        x = self.state
        x ^= (x << 13) & MASK
        x ^= x >> 7
        x ^= (x << 17) & MASK
        self.state = x
        return x

    def _draw(self):
        total = 0
        for _ in range(N_UNIFORM // 4):
            r = self._next()
            for j in range(4):
                total += (r >> (16 * j)) & 0xFFFF
        return total - N_UNIFORM * 65535 // 2

    def sample_fixed(self):
        self.k += self.step_num
        while self.k > self.den:
            self.k -= self.den
            self.points = [self.points[1], self._draw()]
        p0, p1 = self.points
        x24 = self.den * p0 + self.k * (p1 - p0)
        x = _round_shift(x24 * self.scale_q, self.scale_sh)
        y = _round_shift(self.b_q * (x - self.x_prev) + self.a_q * self.y_prev, COEF)
        self.x_prev, self.y_prev = x, y
        return self.dc_q + y

    def sample(self):
        return (self.sample_fixed() - self.dc_q) * 2.0 ** -FRAC


def compare(seconds=3.0, seed=1):
    """Level, kurtosis, peak and band densities of numpy's noise source and this one."""
    from scipy.signal import welch
    from scipy.stats import kurtosis

    from .. import parts as P
    from ..noise import NoiseSource
    fs = 192e3
    bands = [(200, 500), (500, 1000), (2000, 8000), (20e3, 40e3), (60e3, 90e3)]
    print("| Source | RMS (V) | kurtosis | peak / RMS | " + " | ".join(f"{a / 1e3:g}-{b / 1e3:g} kHz" for a, b in bands)
          + " (V/sqrt(Hz)) |")
    print("|---|---|---|---|" + "---|" * len(bands))
    for label, cls in (("numpy (model/sound)", NoiseSource), ("integer (noise_hw.py)", HwNoiseSource)):
        n = cls(P.NOISE_DENSITY, P.NOISE_HP_HZ, fs, seed, P.NOISE_NT)
        x = np.array([n.sample() for _ in range(int(seconds * fs))])
        f, p = welch(x, fs, nperseg=8192)
        dens = [np.sqrt(p[(f >= a) & (f < b)].mean()) for a, b in bands]
        print(f"| {label} | {x.std():.5f} | {kurtosis(x) + 3:.2f} | {np.abs(x).max() / x.std():.2f} | "
              + " | ".join(f"{d:.3e}" for d in dens) + " |")


if __name__ == "__main__":
    compare()
