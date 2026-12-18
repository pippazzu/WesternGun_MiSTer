"""The noise source (model/sound/noise.py) in integer arithmetic, as the hardware makes it.

noise.NoiseSource draws Gaussian values every NT = 5 us, interpolates them linearly at
the model's samples and high-passes the result, in double precision. Here (as in the
earlier twin):

- Uniform bits: a 64-bit xorshift generator (x ^= x << 13, x ^= x >> 7, x ^= x << 17),
  seeded through splitmix64. Three steps give twelve 16-bit uniforms.
- Gaussian values: their sum less its mean (Irwin-Hall): standard deviation within
  1e-10 of 65536, tails to 6 sigma.
- Interpolation: at 192 kHz a sample is exactly 25/24 of NT, so the position between
  two points is k / 24 and 24 x = 24 p0 + k (p1 - p0) is exact.
- Scale to volts (FV) with one coefficient m / 2^s; the high-pass y = b (x - x') + a y'
  with 27-bit coefficients (2^26 = 1), the exact sum rounded once.

sample() gives the noise at TR2's collector less its DC, in FV units.
"""
import math
from fractions import Fraction

from .asm import quantize
from .isa import FV, rshift_round

MASK = (1 << 64) - 1
N_UNIFORM = 12
COEF = 26


def splitmix64(x):
    x = (x + 0x9E3779B97F4A7C15) & MASK
    z = x
    z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & MASK
    z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & MASK
    return z ^ (z >> 31)


class Noise:
    def __init__(self, density, hp_hz, fs, seed, nt):
        ratio = Fraction(1) / (Fraction(fs) * Fraction(nt).limit_denominator(10 ** 9))
        assert ratio.denominator <= 64, "the step must be a simple fraction of NT"
        self.step_num, self.den = ratio.numerator, ratio.denominator      # 25, 24 at 192 kHz
        sigma = density / math.sqrt(2 * nt)
        self.scale_m, self.scale_s = quantize(sigma / (self.den * 65536.0) * 2.0 ** FV)
        k = math.tan(math.pi * hp_hz / fs)
        a = (1 - k) / (1 + k)
        self.a_q = round(a * (1 << COEF))
        self.b_q = round((1 + a) / 2 * (1 << COEF))
        self.seed0 = splitmix64(seed) or 1
        self.reset()

    def reset(self):
        self.state = self.seed0
        self.k = 0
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

    def sample(self):
        self.k += self.step_num
        while self.k > self.den:
            self.k -= self.den
            self.points = [self.points[1], self._draw()]
        p0, p1 = self.points
        x24 = self.den * p0 + self.k * (p1 - p0)
        x = rshift_round(x24 * self.scale_m, self.scale_s)
        y = rshift_round(self.b_q * (x - self.x_prev) + self.a_q * self.y_prev, COEF)
        self.x_prev, self.y_prev = x, y
        return y
