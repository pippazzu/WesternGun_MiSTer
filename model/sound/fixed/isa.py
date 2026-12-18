"""The fixed-point sound cores: instruction set, arithmetic and interpreter.

The per-block model (model/sound/perblock) runs in the FPGA on a few small cores, one per
block or group of blocks. Every core is the same machine with its own program, and the
programs are generated from the floating-point model (ringer.py, shot.py, scream.py,
mixer.py; board.py builds them). This file is the machine's definition: the Verilog
(rtl/sound/fx_core.v) does exactly what Core.run does, bit for bit.

A core has
  - 256 registers of W = 52 bits (two's complement). Register 0 reads 0. The others start
    from an image (constants, the board's state at power-on).
  - 16 one-bit flags, a mode register (selects mode-dependent coefficients).
  - a coefficient ROM of terms (source register, view, m, s);
  - a table ROM (entries below 2^34 in magnitude) with descriptors (base, n, x0, F);
  - input ports (the board's state for this step) and output ports.

Arithmetic:
  - mul(a, b, s) = (a b + 2^(s-1)) >> s: a 36-bit first operand, a 27-bit second one;
    the product rounded half up (s = 0: exact).
  - A register as a first operand is its "view": the register itself, or (view 1) the
    register >> 16 (a capacitor state with 44 fraction bits seen as a signal with 28),
    saturated to 36 bits.
  - Every result is saturated to W bits when written.
  - Tables: Monaco GP's interpolated read (tests/sound/d3_fixed.py there): the input less
    x0, split into an index (>> F) and a fraction (F bits), clamped to the table; the two
    neighbouring entries interpolated with mul.
  - 2^x, log2 x, 1/x: a 1025-entry table (30 fraction bits) on [1, 2) read the same way,
    with the input split into its exponent and mantissa.

Instructions (fields in brackets):
  mac   d, base, n, init, moded   d = R[init] + sum over the n terms at base (+ mode * n
                                  if moded) of mul(view(R[src]), m, s)
  mul   d, a, va, b, sb, s, moded d = mul(view_va(R[a]), sat27(R[b (+ mode if moded)] >> sb), s)
  add sub min max  d, a, b
  abs   d, a
  shl shr  d, a, k                arithmetic shifts (shr: floor)
  lt le f, a, b                   F[f] = R[a] < R[b] (<=)
  fand for  f, x, y ; fnot f, x
  sel   d, f, a, b                d = F[f] ? R[a] : R[b]
  tab tabs  d, a, t               interpolated read of table t at R[a]; tabs: the slope
                                  (difference of the two entries)
  exp2 log2 rcp  d, a, fi, fo     fixed point with fi fraction bits in, fo out
  mode  a                         MODE = R[a]
  get   d, port ; put port, a
  jmp   L ; bt f, L ; bf f, L
  wait                            until the ports written this step by other cores are
                                  (the mixer's filter inputs); here a no-op, the board
                                  having run those cores first
  end                             the step is done
"""
from dataclasses import dataclass, field

W = 52                      # register width
ABITS = 36                  # first multiplier operand
BBITS = 27                  # second multiplier operand
NREG = 256
NFLAG = 16
MAXV, MINV = (1 << (W - 1)) - 1, -(1 << (W - 1))

# number formats (fraction bits) used by the programs
FV = 28                     # voltages
FS = 44                     # capacitor states (seen with view 1 as FV)
FI = 40                     # currents in amperes
FL = 24                     # log2 of a current in units of 2^-FI A
FD = 32                     # dimensionless ratios

SFU_BITS = 10               # 2^10 segments on [1, 2)
SFU_FRAC = 30


def sat(x, bits=W):
    lo, hi = -(1 << (bits - 1)), (1 << (bits - 1)) - 1
    return lo if x < lo else hi if x > hi else x


def mul(a, b, s):
    return (a * b + (1 << (s - 1))) >> s if s > 0 else a * b


def rshift_round(x, s):
    """x / 2^s rounded half up (s >= 0); a left shift for s < 0."""
    if s <= 0:
        return x << -s
    return (x + (1 << (s - 1))) >> s


def view(x, v):
    return sat(x >> 16 if v else x, ABITS)


def _sfu_tables():
    import math
    n = 1 << SFU_BITS
    one = 1 << SFU_FRAC
    exp2 = [round(2.0 ** (i / n) * one) for i in range(n + 1)]
    log2 = [round(math.log2(1 + i / n) * one) for i in range(n + 1)]
    rcp = [round(one / (1 + i / n)) for i in range(n + 1)]
    return exp2, log2, rcp


T_EXP2, T_LOG2, T_RCP = _sfu_tables()


def _sfu_interp(table, frac40):
    """Table on [1, 2) at the 40-bit mantissa fraction frac40."""
    i = frac40 >> (40 - SFU_BITS)
    f = (frac40 >> 4) & ((1 << (40 - SFU_BITS - 4)) - 1)
    v0 = table[i]
    return v0 + mul(table[i + 1] - v0, f, 40 - SFU_BITS - 4)


def _mantissa40(x):
    """x > 0 as 2^e (1 + frac40 / 2^40): (e, frac40); bits below 2^-40 dropped."""
    e = x.bit_length() - 1
    m = x << (40 - e) if e <= 40 else x >> (e - 40)
    return e, m - (1 << 40)


def exp2(x, fi, fo):
    """2^(x / 2^fi) in fo fraction bits."""
    assert fi >= 10
    n = x >> fi
    fr = x - (n << fi)
    frac40 = fr << (40 - fi) if fi <= 40 else fr >> (fi - 40)
    m = _sfu_interp(T_EXP2, frac40)
    sh = n + fo - SFU_FRAC
    if sh >= 0:
        return MAXV if sh >= W else sat(m << sh)
    return 0 if -sh > 62 else rshift_round(m, -sh)


def log2(x, fi, fo):
    """log2(x / 2^fi) in fo fraction bits (fo <= 30); x <= 0 gives the most negative value."""
    if x <= 0:
        return MINV
    e, frac40 = _mantissa40(x)
    return sat(((e - fi) << fo) + rshift_round(_sfu_interp(T_LOG2, frac40), SFU_FRAC - fo))


def rcp(x, fi, fo):
    """2^(fi+fo) / x in fo fraction bits; x <= 0 gives the largest value."""
    if x <= 0:
        return MAXV
    e, frac40 = _mantissa40(x)
    m = _sfu_interp(T_RCP, frac40)
    sh = fo - SFU_FRAC - e + fi
    if sh >= 0:
        return MAXV if sh >= W else sat(m << sh)
    return 0 if -sh > 62 else rshift_round(m, -sh)


@dataclass
class Table:
    name: str
    x0: int                 # input at entry 0
    F: int                  # input fraction bits per entry
    values: list
    base: int = 0


def tab_read(rom, t: Table, x, slope=False):
    r = x - t.x0
    n = len(t.values)
    if r < 0:
        i, f = 0, 0
    else:
        i, f = r >> t.F, r & ((1 << t.F) - 1)
        if i >= n - 1:
            i, f = n - 2, 1 << t.F
    v0, v1 = rom[t.base + i], rom[t.base + i + 1]
    if slope:
        return v1 - v0
    return v0 + mul(v1 - v0, f, t.F)


@dataclass
class Ins:
    op: str
    d: int = 0              # destination register (or flag for lt/le/fand/for/fnot)
    a: int = 0
    b: int = 0
    f: int = 0              # flag read by sel, bt, bf
    k: int = 0              # shift, table id, port, fi
    k2: int = 0             # fo, sb
    s: int = 0
    va: int = 0
    base: int = 0           # mac: coefficient address
    n: int = 0              # mac: terms
    moded: int = 0
    target: int = 0         # branches: instruction index
    label: str = ""


@dataclass
class Program:
    """Everything a core holds: code, coefficient ROM, tables, the register image and the
    port names."""
    name: str
    code: list = field(default_factory=list)
    coef: list = field(default_factory=list)        # (src, view, m, s)
    tables: list = field(default_factory=list)      # Table
    rom: list = field(default_factory=list)         # table entries
    image: list = field(default_factory=lambda: [0] * NREG)
    in_ports: list = field(default_factory=list)
    out_ports: list = field(default_factory=list)
    names: dict = field(default_factory=dict)       # register -> name (for reading)


class Core:
    """Interpreter of one core: the reference for the Verilog."""

    def __init__(self, prog: Program, cost=None):
        """cost: optional {index of a block's last instruction: cycles} (sched.py); each
        step then counts its cycles in self.cycles."""
        self.p = prog
        self.cost = cost
        self.cycles = 0
        self.cycles_wait = 0
        self.reset()

    def reset(self):
        self.r = list(self.p.image)
        self.flag = [False] * NFLAG
        self.mode = 0
        self.steps = 0

    def run(self, inputs, outputs, trace=None):
        """One step: inputs[port] -> values; fills outputs[port]. Returns the instruction
        count."""
        p, r, F = self.p, self.r, self.flag
        code, coef = p.code, p.coef
        pc = 0
        count = 0
        cost, cycles = self.cost, 0
        while True:
            if cost is not None:
                cycles += cost.get(pc, 0)
            ins = code[pc]
            op = ins.op
            pc += 1
            count += 1
            if op == "mac":
                base = ins.base + (self.mode * ins.n if ins.moded else 0)
                acc = r[ins.a] if ins.a else 0
                for src, v, m, s in coef[base:base + ins.n]:
                    acc += mul(view(r[src], v), m, s)
                val = acc
            elif op == "mul":
                b = ins.b + self.mode if ins.moded else ins.b
                val = mul(view(r[ins.a], ins.va), sat(r[b] >> ins.k2, BBITS), ins.s)
            elif op == "add":
                val = r[ins.a] + r[ins.b]
            elif op == "sub":
                val = r[ins.a] - r[ins.b]
            elif op == "min":
                val = min(r[ins.a], r[ins.b])
            elif op == "max":
                val = max(r[ins.a], r[ins.b])
            elif op == "abs":
                val = abs(r[ins.a])
            elif op == "shl":
                val = r[ins.a] << ins.k
            elif op == "shr":
                val = r[ins.a] >> ins.k
            elif op == "sel":
                val = r[ins.a] if F[ins.f] else r[ins.b]
            elif op == "tab" or op == "tabs":
                val = tab_read(p.rom, p.tables[ins.k], r[ins.a], op == "tabs")
            elif op == "exp2":
                val = exp2(r[ins.a], ins.k, ins.k2)
            elif op == "log2":
                val = log2(r[ins.a], ins.k, ins.k2)
            elif op == "rcp":
                val = rcp(r[ins.a], ins.k, ins.k2)
            elif op == "get":
                val = inputs[p.in_ports[ins.k]]
            elif op == "lt":
                F[ins.d] = r[ins.a] < r[ins.b]
                continue
            elif op == "le":
                F[ins.d] = r[ins.a] <= r[ins.b]
                continue
            elif op == "fand":
                F[ins.d] = F[ins.a] and F[ins.b]
                continue
            elif op == "for":
                F[ins.d] = F[ins.a] or F[ins.b]
                continue
            elif op == "fnot":
                F[ins.d] = not F[ins.a]
                continue
            elif op == "mode":
                self.mode = r[ins.a]
                continue
            elif op == "put":
                outputs[p.out_ports[ins.k]] = r[ins.a]
                continue
            elif op == "jmp":
                pc = ins.target
                continue
            elif op == "bt":
                if F[ins.f]:
                    pc = ins.target
                continue
            elif op == "bf":
                if not F[ins.f]:
                    pc = ins.target
                continue
            elif op == "wait":
                if cost is not None:
                    self.cycles_wait = cycles
                continue
            elif op == "end":
                self.steps += 1
                self.cycles = cycles
                return count
            else:
                raise ValueError(op)
            if ins.d:
                r[ins.d] = sat(val)
                if trace is not None:
                    trace.append((pc - 1, ins.d, r[ins.d]))
