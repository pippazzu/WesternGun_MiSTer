"""The TTL parts of WNR00001: input inverters, the 74107 toggles and the 74121 one-shots.

They are exact at the model's sample rate except for two shortcuts:
- the 220 ohm / 0.01 uF input filters and the 7414 thresholds delay an edge by about
  2 us, which is ignored (one sample is 10 us);
- a 74121 pulse lasts round(tw / dt) samples, with tw from the datasheet equation.
"""
from dataclasses import dataclass

from . import parts as P


@dataclass
class OneShot:
    """74121 with A1 = A2 = GND: triggered by a rising edge on B, not retriggerable."""
    width_samples: int
    remaining: int = 0

    def step(self, b_rising: bool) -> bool:
        if self.remaining == 0 and b_rising:
            self.remaining = self.width_samples
        if self.remaining:
            self.remaining -= 1
            return True
        return False


class Logic:
    """Turns the connector's logic inputs into the clamp states and switch controls.

    Pins 7/8 (footsteps): IC2 inverts, the 74107 toggles on the falling edge of its
    clock, i.e. on each rising edge of the pin. Filter A is clamped while Q is low,
    filter B while /Q is low.
    Pins 11/13 (pon/rock): clamped while the pin is high (IC2 output low).
    Pins 10/12: one-shots IC6/IC7 drive IC5 switches A/B. Pin 6 drives switch D.
    """

    def __init__(self, dt, ff_left_q=False, ff_right_q=False):
        self.q = {"left": ff_left_q, "right": ff_right_q}     # 74107 FF2 / FF1
        self.prev = {}
        self.ic6 = OneShot(round(P.one_shot_width(22e3, 4.7e-6) / dt))
        self.ic7 = OneShot(round(P.one_shot_width(33e3, 4.7e-6) / dt))

    def _rising(self, pin, level):
        r = level and not self.prev.get(pin, level)
        self.prev[pin] = level
        return r

    def start(self, pins: dict) -> dict:
        """State at power-on with the inputs at `pins` (no edges, one-shots idle)."""
        for pin, level in pins.items():
            self.prev[pin] = level
        return self._state(pins, gun=False, scream=False)

    def step(self, pins: dict) -> dict:
        """pins: logic level (bool) of each input pin 6..13. Returns the board state."""
        for side, pin in (("left", 7), ("right", 8)):
            if self._rising(pin, pins[pin]):
                self.q[side] = not self.q[side]
        gun = self.ic6.step(self._rising(10, pins[10]))
        scream = self.ic7.step(self._rising(12, pins[12]))
        return self._state(pins, gun, scream)

    def _state(self, pins, gun, scream):
        return {
            "clamp": {
                "fsl_a": not self.q["left"], "fsl_b": self.q["left"],
                "fsr_a": not self.q["right"], "fsr_b": self.q["right"],
                "pon": pins[11], "rock": pins[13],
            },
            "sw_a": gun, "sw_b": scream, "sw_d": pins[6],
            "q": dict(self.q),
        }
