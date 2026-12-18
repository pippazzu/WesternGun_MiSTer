"""Builder of core programs (isa.py): registers, constants, coefficient rows, tables, labels.

The block programs (ringer.py, shot.py, scream.py, mixer.py) are written with it, so
that they read like the model:

    p = Prog("shot")
    z = [p.reg(f"z{k}", init) for k, init in ...]
    zn = p.mac([(z[0], 0.98, FS), (one, 1e-3, FV)], FS, init=z[0])

A coefficient is quantized as m / 2^s with |m| < 2^26, scaled from its source's format
to the result's (Monaco GP's Coef): every term keeps 26 significant bits whatever its
size. A source in FS (a capacitor state) is read with view 1, as FV.
"""
import math
from contextlib import contextmanager

from . import isa
from .isa import FS, FV, Ins, NFLAG, NREG, Program, Table

B_MAX = 1 << (isa.BBITS - 1)


def quantize(k):
    """k as (m, s): m / 2^s, |m| < 2^26, s in 0..63, as many bits as fit."""
    if k == 0:
        return 0, 1
    s = 0
    while s < 63 and abs(k) * 2.0 ** (s + 1) < B_MAX:
        s += 1
    m = int(round(k * 2.0 ** s))
    if abs(m) >= B_MAX:
        s -= 1
        m = int(round(k * 2.0 ** s))
    assert s >= 0 and abs(m) < B_MAX, ("coefficient out of range", k)
    return m, s


class Prog:
    def __init__(self, name):
        self.P = Program(name)
        self.next_reg = 1
        self.next_const = NREG - 1
        self.next_flag = 0
        self.consts = {}
        self.blocks = {}
        self.labels = {}
        self.n_labels = 0
        self.ports_in = {}
        self.ports_out = {}

    # ---- registers, flags, constants
    def reg(self, name=None, init=0):
        r = self.next_reg
        assert r <= self.next_const, f"{self.P.name}: out of registers"
        self.next_reg += 1
        self.P.image[r] = int(init)
        if name:
            self.P.names[r] = name
        return r

    def regs(self, name, inits):
        return [self.reg(f"{name}{k}", v) for k, v in enumerate(inits)]

    def state(self, name, init=0):
        """A register kept from step to step: taken from the top with the constants, so
        no block's temporaries (scopes) ever reuse it."""
        r = self.next_const
        assert r >= self.next_reg, f"{self.P.name}: out of registers"
        self.next_const -= 1
        self.P.image[r] = int(init)
        self.P.names[r] = name
        return r

    def states(self, name, inits):
        return [self.state(f"{name}{k}", v) for k, v in enumerate(inits)]

    def const(self, value):
        value = int(value)
        if value == 0:
            return 0
        if value not in self.consts:
            r = self.next_const
            assert r >= self.next_reg, f"{self.P.name}: out of registers"
            self.next_const -= 1
            self.P.image[r] = value
            self.P.names[r] = f"#{value}"
            self.consts[value] = r
        return self.consts[value]

    def cf(self, x, frac=FV):
        """Constant register holding x with frac fraction bits."""
        return self.const(round(x * 2.0 ** frac))

    def flag(self):
        f = self.next_flag
        assert f < NFLAG, f"{self.P.name}: out of flags"
        self.next_flag += 1
        return f

    @contextmanager
    def scope(self):
        """Registers and flags taken inside are free again after it (not constants)."""
        r, f = self.next_reg, self.next_flag
        yield
        for k in range(r, self.next_reg):
            self.P.image[k] = 0
            self.P.names.pop(k, None)
        self.next_reg, self.next_flag = r, f

    @contextmanager
    def flags(self):
        """Flags taken inside are free again after it (registers stay)."""
        f = self.next_flag
        yield
        self.next_flag = f

    # ---- emitting
    def emit(self, op, **kw):
        self.P.code.append(Ins(op, **kw))

    def _dest(self, d, name):
        return self.reg(name) if d is None else d

    def _terms(self, terms, out_frac):
        """[(src, coef, src_frac)] -> [(src, view, k)] with k the real multiplier."""
        out = []
        for src, coef, frac in terms:
            if coef == 0 or src == 0:
                continue
            v = 1 if frac == FS else 0
            eff = FV if v else frac
            out.append((src, v, coef * 2.0 ** (out_frac - eff)))
        return out

    def mac(self, terms, out_frac, init=0, d=None, name=None):
        """d = R[init] + sum coef * src, in out_frac fraction bits."""
        d = self._dest(d, name)
        base = len(self.P.coef)
        for src, v, k in self._terms(terms, out_frac):
            m, s = quantize(k)
            self.P.coef.append((src, v, m, s))
        self.emit("mac", d=d, a=init, base=base, n=len(self.P.coef) - base)
        return d

    def mac_moded(self, terms_by_mode, out_frac, init=0, d=None, name=None):
        """As mac with one term list per mode (indexed by the MODE register)."""
        d = self._dest(d, name)
        keys = []
        for terms in terms_by_mode:
            for src, v, _ in self._terms(terms, out_frac):
                if (src, v) not in keys:
                    keys.append((src, v))
        base = len(self.P.coef)
        for terms in terms_by_mode:
            ks = {(src, v): k for src, v, k in self._terms(terms, out_frac)}
            for key in keys:
                m, s = quantize(ks.get(key, 0.0))
                self.P.coef.append((key[0], key[1], m, s))
        self.emit("mac", d=d, a=init, base=base, n=len(keys), moded=1, k2=len(terms_by_mode))
        return d

    def mov(self, a, d=None, name=None):
        d = self._dest(d, name)
        self.emit("add", d=d, a=a, b=0)
        return d

    def scale(self, a, k_by_mode, src_frac, out_frac, d=None, name=None):
        """d = k a (k: a number, or one per mode), one multiply: a mac's single term with
        the multiplier's latency. Per mode the constants sit in consecutive registers
        (mul reads b + MODE) and share the shift."""
        ks = list(k_by_mode) if isinstance(k_by_mode, (list, tuple)) else [k_by_mode]
        ks = [0.0 if k is None else k for k in ks]
        (_, va, _), = self._terms([(a, 1.0, src_frac)], out_frac) or [(a, 0, 0.0)]
        eff = FV if va else src_frac
        kk = [k * 2.0 ** (out_frac - eff) for k in ks]
        s = min(quantize(k)[1] for k in kk if k) if any(kk) else 1
        ms = [int(round(k * 2.0 ** s)) for k in kk]
        assert all(abs(m) < B_MAX for m in ms), ("scale out of range", ks)
        if len(set(ms)) == 1:
            return self.mul(a, self.const(ms[0]), s, va=va, d=d, name=name)
        b = self.const_block(ms)
        d = self._dest(d, name)
        self.emit("mul", d=d, a=a, va=va, b=b, k2=0, s=s, moded=1)
        return d

    def const_block(self, values):
        """Consecutive constant registers (lowest first), shared by equal blocks, from a
        register aligned to the block's size rounded up to a power of two (so the core
        ORs MODE into the first's number)."""
        key = tuple(int(v) for v in values)
        if key in self.blocks:
            return self.blocks[key]
        n = len(values)
        size = 1 << (n - 1).bit_length()
        r0 = (self.next_const - n + 1) // size * size
        assert r0 >= self.next_reg, f"{self.P.name}: out of registers"
        for j, v in enumerate(values):
            self.P.image[r0 + j] = int(v)
            self.P.names[r0 + j] = f"#{v}"
        self.next_const = r0 - 1
        self.blocks[key] = r0
        return r0

    def mul(self, a, b, s, sb=0, va=0, d=None, name=None):
        """mul(view(R[a]), sat27(R[b] >> sb), s)."""
        d = self._dest(d, name)
        self.emit("mul", d=d, a=a, va=va, b=b, k2=sb, s=s)
        return d

    def _alu(self, op, a, b=0, d=None, name=None, k=0):
        d = self._dest(d, name)
        self.emit(op, d=d, a=a, b=b, k=k)
        return d

    def add(self, a, b, **kw): return self._alu("add", a, b, **kw)
    def sub(self, a, b, **kw): return self._alu("sub", a, b, **kw)
    def min(self, a, b, **kw): return self._alu("min", a, b, **kw)
    def max(self, a, b, **kw): return self._alu("max", a, b, **kw)
    def abs(self, a, **kw): return self._alu("abs", a, **kw)
    def shl(self, a, k, **kw): return self._alu("shl", a, k=k, **kw)
    def shr(self, a, k, **kw): return self._alu("shr", a, k=k, **kw)

    def sel(self, f, a, b, d=None, name=None):
        d = self._dest(d, name)
        self.emit("sel", d=d, f=f, a=a, b=b)
        return d

    def lt(self, a, b, f=None):
        f = self.flag() if f is None else f
        self.emit("lt", d=f, a=a, b=b)
        return f

    def le(self, a, b, f=None):
        f = self.flag() if f is None else f
        self.emit("le", d=f, a=a, b=b)
        return f

    def gt(self, a, b, f=None): return self.lt(b, a, f)
    def ge(self, a, b, f=None): return self.le(b, a, f)

    def fand(self, x, y, f=None):
        f = self.flag() if f is None else f
        self.emit("fand", d=f, a=x, b=y)
        return f

    def for_(self, x, y, f=None):
        f = self.flag() if f is None else f
        self.emit("for", d=f, a=x, b=y)
        return f

    def fnot(self, x, f=None):
        f = self.flag() if f is None else f
        self.emit("fnot", d=f, a=x)
        return f

    # ---- tables and the special functions
    def table(self, t: Table):
        for i, (name, tt) in enumerate((x.name, x) for x in self.P.tables):
            if name == t.name:
                return i
        assert len(t.values) >= 2 and 0 <= t.F <= isa.BBITS - 2, t.name
        assert all(abs(v) < 2 ** (isa.ABITS - 2) for v in t.values), t.name
        t.base = len(self.P.rom)
        self.P.rom.extend(int(v) for v in t.values)
        self.P.tables.append(t)
        return len(self.P.tables) - 1

    def tab(self, t, x, d=None, name=None):
        return self._alu("tab", x, d=d, name=name, k=self.table(t))

    def tabs(self, t, x, d=None, name=None):
        return self._alu("tabs", x, d=d, name=name, k=self.table(t))

    def _sfu(self, op, a, fi, fo, d, name):
        d = self._dest(d, name)
        self.emit(op, d=d, a=a, k=fi, k2=fo)
        return d

    def exp2(self, a, fi, fo, d=None, name=None): return self._sfu("exp2", a, fi, fo, d, name)
    def log2(self, a, fi, fo, d=None, name=None): return self._sfu("log2", a, fi, fo, d, name)
    def rcp(self, a, fi, fo, d=None, name=None): return self._sfu("rcp", a, fi, fo, d, name)

    # ---- ports, mode, control
    def get(self, port, d=None, name=None):
        k = self.ports_in.setdefault(port, len(self.ports_in))
        d = self._dest(d, name or port)
        self.emit("get", d=d, k=k)
        return d

    def put(self, port, a):
        assert port not in self.ports_out, f"{port} written twice"
        k = self.ports_out.setdefault(port, len(self.ports_out))
        self.emit("put", a=a, k=k)

    def wait(self):
        self.emit("wait")

    def setmode(self, a):
        self.emit("mode", a=a)

    def new_label(self, hint="L"):
        self.n_labels += 1
        return f"{hint}{self.n_labels}"

    def label(self, name):
        assert name not in self.labels, name
        self.labels[name] = len(self.P.code)

    def jmp(self, name):
        self.emit("jmp", label=name)

    def bt(self, f, name):
        self.emit("bt", f=f, label=name)

    def bf(self, f, name):
        self.emit("bf", f=f, label=name)

    @contextmanager
    def if_(self, f, negate=False):
        """Code inside runs when flag f is set (clear, with negate)."""
        skip = self.new_label("skip")
        (self.bt if negate else self.bf)(f, skip)
        yield
        self.label(skip)

    def end(self):
        self.emit("end")

    def finish(self):
        P = self.P
        for ins in P.code:
            if ins.op in ("jmp", "bt", "bf"):
                ins.target = self.labels[ins.label]
        P.in_ports = [None] * len(self.ports_in)
        for name, k in self.ports_in.items():
            P.in_ports[k] = name
        P.out_ports = [None] * len(self.ports_out)
        for name, k in self.ports_out.items():
            P.out_ports[k] = name
        return P


def log2_units(volts_per_e):
    """log2 per volt of exp(v / volts_per_e)."""
    return 1.0 / (volts_per_e * math.log(2))
