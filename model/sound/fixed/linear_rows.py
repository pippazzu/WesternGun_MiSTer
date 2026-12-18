"""Coefficient rows of a block's exactly discretised network (perblock/linear.py's Step).

For the state z (FS), inputs u and port currents i (both held over the step):

    z[n+1] = z + (Ad - I) z + Bd u + Di i              (the increment is the row)
    e . v[n+1] = (e Hz Ad) z + (e (Hz Bd + Hu)) u + (e (Hz Di + Hi)) i
    port voltages with no current: pa z + pb u;  their impedance matrix: pk

so every node voltage at the end of the step comes from the step's own z, u and i, side
by side with the state's update. A block with modes gives one term list per mode.

A row can be emitted in parts (one mac each, the next taking the last as its start):
the state and some inputs early, the inputs that arrive later (the mixer's filter
outputs) once they have, the currents after the ports' solve. Each part is rounded to
the row's format.
"""
import numpy as np

from .isa import FI, FS


class Rows:
    def __init__(self, steps, z, u, ufrac, i=()):
        """steps: Step per mode (MODE order); z, u, i: registers."""
        self.steps, self.z, self.u, self.ufrac, self.i = list(steps), z, u, ufrac, list(i)

    def _coefs(self, st, kind, key):
        """(z row, u row, i row) of a row of one mode."""
        if kind == "state":
            D = st.Ad - np.eye(len(st.Ad))
            return D[key], st.Bd[key], st.Di[key]
        if kind == "node":
            e = key
            return e @ st.Hz @ st.Ad, e @ (st.Hz @ st.Bd + st.Hu), e @ (st.Hz @ st.Di + st.Hi)
        return st.pa[key], st.pb[key], np.zeros(st.pk.shape[0])

    def emit(self, p, kind, key, frac, parts=("z", "u", "i"), uidx=None, init=None, d=None, name=None):
        """kind 'state' (key: k), 'node' (key: node vector scaled to the result's unit) or
        'port' (key: j, its voltage with no port current). parts: which columns; uidx:
        which inputs of 'u'; init: the register the part adds to (a state row's first
        part starts from z[k])."""
        uidx = range(len(self.u)) if uidx is None else uidx
        rows = []
        for st in self.steps:
            a, b, c = self._coefs(st, kind, key)
            t = []
            if "z" in parts:
                t += [(self.z[j], a[j], FS) for j in range(len(self.z))]
            if "u" in parts:
                t += [(self.u[j], b[j], self.ufrac[j]) for j in uidx]
            if "i" in parts:
                t += [(self.i[j], c[j], FI) for j in range(len(self.i))]
            rows.append(t)
        if init is None:
            init = self.z[key] if kind == "state" and "z" in parts else 0
        if len(rows) == 1:
            return p.mac(rows[0], frac, init=init, d=d, name=name)
        return p.mac_moded(rows, frac, init=init, d=d, name=name)

    # whole rows
    def state(self, p, k, d):
        """z[k] at the end of the step into d."""
        return self.emit(p, "state", k, FS, d=d)

    def node(self, p, e, frac, d=None, name=None):
        """e . v at the end of the step."""
        return self.emit(p, "node", e, frac, d=d, name=name)

    def port_p(self, p, j, frac, name=None):
        """Port j's voltage with no port current."""
        return self.emit(p, "port", j, frac, parts=("z", "u"), name=name)
