"""Noise at TR2's collector, standing in for the noise transistors TR1/TR2.

The SPICE reference's noise source (a white current across TR1's broken-down junction)
has an arbitrary level, and the real avalanche noise is unknown. What the model must
reproduce is the reference's noise as it appears at TR2's collector: flat from about
2 kHz up, falling below that like a first-order high-pass. calibrate_noise.py measures
the density and the corner from the reference's waveforms.

Above the audio band the reference's noise is not white either. ngspice's transient
noise (TRNOISE in wnr00001.cir) draws a new value every NT = 5 us and interpolates
linearly in between, so its spectrum falls as sinc^4(f NT): to half its power near
50 kHz and to nothing at 200 kHz. The model draws its noise the same way. With white
noise up to the model's Nyquist frequency instead, the scream oscillator (whose
switching instants are sensitive to fast noise) ran 1.3 % fast against the reference's
0.7 % (README).
"""
import math

import numpy as np


class NoiseSource:
    """Gaussian noise with a one-sided low-frequency density (V/sqrt(Hz)): a new value
    every nt seconds, linearly interpolated at the model's samples (1/fs apart), then a
    first-order high-pass at hp_hz (bilinear transform)."""

    def __init__(self, density, hp_hz, fs, seed, nt):
        # linear interpolation of independent values sigma apart by nt has the one-sided
        # density 2 sigma^2 nt at low frequencies
        self.sigma = density / math.sqrt(2 * nt)
        self.nt = nt
        self.dt = 1 / fs
        k = math.tan(math.pi * hp_hz / fs)
        self.a = (1 - k) / (1 + k)               # pole of the discrete high-pass
        self.b = (1 + self.a) / 2                # its gain at high frequencies is 1
        self.rng = np.random.default_rng(seed)
        self.t = 0.0                             # time of the last sample, from the first point
        self.points = [self._draw(), self._draw()]   # values at 0 and nt (shifted as t passes)
        self.x_prev = 0.0
        self.y_prev = 0.0

    def _draw(self):
        return self.sigma * self.rng.standard_normal()

    def sample(self):
        self.t += self.dt
        while self.t > self.nt:
            self.t -= self.nt
            self.points = [self.points[1], self._draw()]
        x = self.points[0] + (self.points[1] - self.points[0]) * self.t / self.nt
        y = self.b * (x - self.x_prev) + self.a * self.y_prev
        self.x_prev, self.y_prev = x, y
        return y
