"""Constants for the Verilog: every block's per-mode matrices, reference inverses and PWL
tables in the formats of pwl_hw.py, the noise source's and the logic's, with a
self-check.

    python -m model.sound.twin.constants                  # write gen/ and check it
    python -m model.sound.twin.constants --out DIR        # elsewhere
    python -m model.sound.twin.constants --steps 4000     # a longer lock-step check
    python -m model.sound.twin.constants --no-check       # write only
    python -m model.sound.twin.constants --seed 2         # another noise realisation (default 1)

The board is built with the SPICE reference's parameters (trimmers as in
tests/spice/results/trimmer_defaults.json, LM3900s on +15 V, the switch on +5 V).

Formats (pwl_hw.py):
  fixed    48-bit two's complement, 40 fractional bits (volts; amplifier currents as
           i * 100 ohm, current inputs as i * 100 kohm)
  coef     27-bit two's complement, with a shift per row: value = coef * 2^-shift
  fp       48 bits: sign, 8-bit exponent (bias 127), 39 fraction bits (hidden bit):
           value = (-1)^s * 1.f * 2^(E - 127); 0 is all zeros; E is never 0 or 255
  int      small integers (indices, signs, counts)

Files (build output, not committed; gen/ is ignored):
  constants.json   the structure and every value: numbers as hex strings, row-major
  <block>.<name>.hex   one word per line ($readmemh), every mode's matrix in turn
  <block>.<memory>.hex, sound_blocks.vh   the same, padded to the layout rtl/sound reads,
                   with the engine parameters and indices as Verilog macros; also for the
                   AC check's lone filters (ac_<filter>)

Modes are numbered by bits: switch j (in the block's `switches` order) is bit j, and
amplifier k sinking is bit (switches + k).

The self-check:
  0. Fp's operations round exactly (against rational arithmetic);
  1. every value decodes back to the twin's own, bit for bit;
  2. every fp value's exponent is in range, and no fixed value is out of range;
  3. ConstStepper, which steps a block from the decoded constants alone (no netlist,
     no device models), runs in lock-step with the twin's blocks through the start of
     every transient scenario: before each step it takes the twin block's state, and
     after it the observed values, the capacitor states, the segments and M must agree
     bit for bit. This is what the Verilog has to do.
"""
import json
import math
import sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np

from .. import check
from .. import parts as P
from .board import TwinBoard, TwinConfig
from .hw import mat_fixed
from .noise_hw import COEF, N_UNIFORM, splitmix64
from .pwl_hw import ACC, FRAC, MANT, REFRESH, SCALE, WORD, Fp, to_fixed

HERE = Path(__file__).resolve().parent
FP_EXP = 8
FP_BIAS = (1 << (FP_EXP - 1)) - 1
FP_FRAC = MANT - 1
FP_BITS = 1 + FP_EXP + FP_FRAC
COEF_BITS = 27
assert FP_BITS == WORD == 48


# ---- encodings -------------------------------------------------------------------------

def enc_fixed(x):
    x = int(x)
    assert -(1 << (WORD - 1)) <= x < 1 << (WORD - 1), "fixed point out of range"
    return f"{x & ((1 << WORD) - 1):012x}"


def dec_fixed(h):
    x = int(h, 16)
    return x - (1 << WORD) if x >> (WORD - 1) else x


def enc_coef(x):
    x = int(x)
    assert -(1 << (COEF_BITS - 1)) <= x < 1 << (COEF_BITS - 1)
    return f"{x & ((1 << COEF_BITS) - 1):07x}"


def dec_coef(h):
    x = int(h, 16)
    return x - (1 << COEF_BITS) if x >> (COEF_BITS - 1) else x


def enc_fp(x):
    x = float(x)
    if x == 0.0:
        return "0" * 12
    m, e = math.frexp(abs(x))                  # |x| = m 2^e, m in [0.5, 1)
    sig = int(m * (1 << MANT))                 # MANT bits, top bit set
    assert sig * 2.0 ** (e - MANT) == abs(x), "not a MANT-bit value"
    E = e - 1 + FP_BIAS
    assert 0 < E < (1 << FP_EXP) - 1, f"exponent out of range: {x!r}"
    w = ((x < 0) << (WORD - 1)) | (E << FP_FRAC) | (sig & ((1 << FP_FRAC) - 1))
    return f"{w:012x}"


def dec_fp(h):
    w = int(h, 16)
    if w == 0:
        return 0.0
    s, E, f = w >> (WORD - 1), (w >> FP_FRAC) & ((1 << FP_EXP) - 1), w & ((1 << FP_FRAC) - 1)
    v = math.ldexp((1 << FP_FRAC) | f, E - FP_BIAS - FP_FRAC)
    return -v if s else v


ENC = {"fixed": (enc_fixed, dec_fixed), "coef": (enc_coef, dec_coef), "fp": (enc_fp, dec_fp)}


def encode(kind, a):
    enc = ENC[kind][0]
    a = np.asarray(a)
    return {"shape": list(a.shape), "kind": kind, "hex": [enc(x) for x in a.reshape(-1).tolist()]}


def decode(d):
    if d["kind"] == "int":
        return np.array(d["values"], dtype=np.int64).reshape(d["shape"])
    dec = ENC[d["kind"]][1]
    vals = [dec(h) for h in d["hex"]]
    dtype = float if d["kind"] == "fp" else np.int64
    return np.array(vals, dtype=dtype).reshape(d["shape"])


def ints(a):
    a = np.asarray(a, dtype=np.int64)
    return {"shape": list(a.shape), "kind": "int", "values": a.reshape(-1).tolist()}


# ---- what the generator emits -------------------------------------------------------------

SEED = 1                        # the noise source's seed (the check's realisation)


def board_params():
    """The SPICE reference's parameter set, with its noise (seed SEED)."""
    p = check.params_from_spice(check.reference.params())
    p.seed = SEED
    return p


def mode_key(blk, bits):
    sw, amps = list(blk.c.switches), list(blk.c.amp_names)
    on = {name: bool(bits >> j & 1) for j, name in enumerate(sw)}
    modes = {name: "sink" if bits >> (len(sw) + k) & 1 else "follow" for k, name in enumerate(amps)}
    return on, modes


def mode_index(blk, on, amp_modes):
    sw, amps = list(blk.c.switches), list(blk.c.amp_names)
    return (sum(bool(on[n]) << j for j, n in enumerate(sw))
            + sum((amp_modes[n] == "sink") << (len(sw) + k) for k, n in enumerate(amps)))


def block_modes(blk):
    """The block's mode objects, in the generator's order (bits 0, 1, ...)."""
    nbits = len(blk.c.switches) + len(blk.c.amp_names)
    saved = dict(blk.on), dict(blk.amp_modes)
    mds = []
    for bits in range(1 << nbits):
        on, am = mode_key(blk, bits)
        blk.on.update(on)
        blk.amp_modes.update(am)
        mds.append(blk.mode())
    blk.on.update(saved[0])
    blk.amp_modes.update(saved[1])
    return mds


def block_constants(blk):
    """Everything a block's engine needs, in the hardware's formats (and its mode
    objects, for the self-check)."""
    c = blk.c
    mds = block_modes(blk)
    tables, table_ids, modes = [], {}, []
    for bits, md in enumerate(mds):
        parts = []
        for tb in md.tables:
            if tb.name not in table_ids:
                table_ids[tb.name] = len(tables)
                tables.append({"name": tb.name, "x": encode("fixed", tb.x), "f": encode("fp", tb.f),
                               "slope": encode("fp", tb.slope), "ref": tb.ref})
            parts.append({"table": table_ids[tb.name], "rows": tb.rows, "cols": tb.cols, "sign": tb.sign})
        modes.append({"bits": bits, "m": md.m,
                      "P": encode("coef", md.Pq), "P_shift": ints(md.P_sh),
                      "Y": encode("coef", md.Yq), "Y_shift": ints(md.Y_sh),
                      "F": encode("fp", md.F), "Y_I": encode("fp", md.Y_I), "M_ref": encode("fp", md.M_ref),
                      "N_V": ints(md.N_V_obs), "parts": parts})
    amps = []
    for k, name in enumerate(c.amp_names):
        amp = c.amps[name]
        x, f, slope, drop = blk._pulldown(k)
        amps.append({"name": name, "out": blk.pos[c.nodes[amp.out]], "gain": blk.pos[c.nodes[amp.c]],
                     "current": blk.pos[c._amp_row(k)], "drop": enc_fixed(int(drop)),
                     "pulldown": {"x": encode("fixed", x), "f": encode("fp", f), "slope": encode("fp", slope)}})
    names = {i: n for n, i in c.nodes.items()}
    return {
        "inputs": [{"name": n, "scale": float(s)} for n, s in zip(blk.inputs, blk.in_scale)],
        "switches": list(c.switches),
        "capacitors": len(blk.trap), "trapezoidal": [bool(t) for t in blk.trap],
        "observed": [names.get(x, f"amplifier current {x}") for x in blk.observed],
        "observed_scale": [float(s) for s in blk.y_scale],
        "amps": amps, "tables": tables, "modes": modes,
        "start": {"s": encode("fixed", blk.s), "y": encode("fixed", blk.y),
                  "u": encode("fixed", to_fixed(np.array([blk.value[k] for k in blk.inputs]) * blk.in_scale)),
                  "mode": mode_index(blk, blk.on, blk.amp_modes)},
    }, mds


def ac_blocks(p):
    """The lone filters of the AC check (model/sound/check.small_signal with the twin's
    wrap), as blocks of their own; the mixer's is the board's output network."""
    from .. import blocks as B
    from .pwl_hw import PwlHwBlock
    ground = {"fsl_a": 10e3, "fsl_b": 10e3, "fsr_a": p.trimmers["vr2"], "fsr_b": p.trimmers["vr1"],
              "pon": p.trimmers["vr5"], "rock": p.trimmers["vr6"]}
    v_amp = P.V15 if p.amp15 else P.VCC
    return {f"ac_{n}": PwlHwBlock(B.ringing_filter(1 / p.fs, n, rg, v_amp), [f"{n}.out"], 50, 6)
            for n, rg in ground.items()}


def generate():
    p = board_params()
    board = TwinBoard(p, twin=TwinConfig(pwl_hw=True))
    blocks, mds = {}, {}
    for name, blk in board.blocks().items():
        blocks[name], mds[name] = block_constants(blk)
    ac = {}
    for name, blk in ac_blocks(p).items():
        ac[name], mds[name] = block_constants(blk)
    n = board.noise
    logic = board.logic
    data = {
        "formats": {"fixed": {"bits": WORD, "frac": FRAC}, "coef": {"bits": COEF_BITS},
                    "fp": {"bits": FP_BITS, "exponent": FP_EXP, "bias": FP_BIAS, "fraction": FP_FRAC},
                    "accumulators": ACC},
        "solve": {"refresh": REFRESH, "max_passes": board.footsteps.max_passes,
                  "mode_passes": board.footsteps.mode_passes},
        "sample_rate": p.fs, "scream_oversample": p.scream_oversample,
        "blocks": blocks,
        "ac_blocks": ac,
        "noise": {"seed_state": f"{splitmix64(p.seed) or 1:016x}",   # before its two first draws
                  "step": n.step_num, "den": n.den,
                  "scale": n.scale_q, "scale_shift": n.scale_sh, "a": n.a_q, "b": n.b_q, "coef_shift": COEF,
                  "dc": enc_fixed(n.dc_q), "uniforms": N_UNIFORM},
        "logic": {"ic6_samples": logic.ic6.width_samples, "ic7_samples": logic.ic7.width_samples,
                  "ttl_low": enc_fixed(int(to_fixed(P.TTL_LOW))), "ttl_high": enc_fixed(int(to_fixed(P.TTL_HIGH)))},
    }
    return data, mds


def write(data, out):
    out.mkdir(parents=True, exist_ok=True)
    (out / "constants.json").write_text(json.dumps(data, indent=1), encoding="utf-8")
    for bname, b in data["blocks"].items():
        for key in ("P", "Y", "F", "Y_I", "M_ref"):
            words = [h for md in b["modes"] for h in md[key]["hex"]]
            (out / f"{bname}.{key}.hex").write_text("\n".join(words) + "\n", encoding="ascii")
        for key in ("x", "f", "slope"):
            words = [h for tb in b["tables"] for h in tb[key]["hex"]]
            (out / f"{bname}.table_{key}.hex").write_text("\n".join(words) + "\n", encoding="ascii")


# ---- memory images for the Verilog (rtl/sound) ----------------------------------------------

def _macro(name):
    return "".join(ch if ch.isalnum() else "_" for ch in name).upper()


def block_dims(b):
    ms = b["modes"]
    return {
        "NMODES": len(ms),
        "MMAX": max(md["m"] for md in ms),
        "NIN": len(b["inputs"]),
        "NC": b["capacitors"],
        "NOBS": len(b["observed"]),
        "NSW": len(b["switches"]),
        "NAMP": len(b["amps"]),
        "PMAX": max(len(md["parts"]) for md in ms),
        "NT": len(b["tables"]),
        "SEGMAX": max(len(t["x"]["hex"]) - 1 for t in b["tables"]),
        "NPD": max([len(a["pulldown"]["x"]["hex"]) for a in b["amps"]] or [2]),
    }


def write_block_rtl(name, b, out):
    """One block's memories, padded to its largest mode and table (rtl/sound/pwl_engine.v
    documents the layout), and its start state."""
    D = block_dims(b)
    MM, NE, NY = D["MMAX"], D["NIN"] + D["NC"] + 1, D["NC"] + D["NOBS"]
    files = {}

    def mat(key, rows, cols, width, zero):
        words = []
        for md in b["modes"]:
            a = md[key]
            r0, c0 = a["shape"] if len(a["shape"]) == 2 else (a["shape"][0], 1)
            for r in range(rows):
                for c in range(cols):
                    words.append(a["hex"][r * c0 + c] if r < r0 and c < c0 else zero)
        files[key] = words

    mat("P", MM, NE, 7, "0000000")
    mat("Y", NY, NE, 7, "0000000")
    mat("F", MM, MM, 12, "0" * 12)
    mat("M_ref", MM, MM, 12, "0" * 12)
    mat("Y_I", NY, MM, 12, "0" * 12)
    for key, rows in (("P_shift", MM), ("Y_shift", NY)):
        files[key] = [f"{v & 0xff:02x}" for md in b["modes"]
                      for v in md[key]["values"] + [0] * (rows - len(md[key]["values"]))]
    nv = []
    for md in b["modes"]:
        r0, c0 = md["N_V"]["shape"]
        vals = md["N_V"]["values"]
        for r in range(MM):
            for c in range(D["NOBS"]):
                v = vals[r * c0 + c] if r < r0 else 0
                assert v in (-1, 0, 1)
                nv.append({0: "0", 1: "1", -1: "3"}[v])
    files["N_V"] = nv
    files["minfo"] = [f"{md['m']:02x}{len(md['parts']):02x}" for md in b["modes"]]
    parts = []
    for md in b["modes"]:
        for j in range(D["PMAX"]):
            if j < len(md["parts"]):
                pt = md["parts"][j]
                rows = pt["rows"] + [0]
                cols = pt["cols"] + [0]
                sg = [int(x < 0) for x in pt["sign"]] + [0]
                parts.append(f"{pt['table']:02x}{len(pt['rows']):x}{rows[0]:02x}{rows[1]:02x}"
                             f"{len(pt['cols']):x}{cols[0]:02x}{cols[1]:02x}{sg[0]:x}{sg[1]:x}")
            else:
                parts.append("0" * 14)
    files["part"] = parts
    tx, tf, ts, ti = [], [], [], []
    for t in b["tables"]:
        x = t["x"]["hex"]
        nseg = len(x) - 1
        tx += x + [x[-1]] * (D["SEGMAX"] + 1 - len(x))
        nout = t["f"]["shape"][1]
        for k in range(D["SEGMAX"]):
            for o in range(2):
                ok = k < nseg and o < nout
                tf.append(t["f"]["hex"][k * nout + o] if ok else "0" * 12)
                ts.append(t["slope"]["hex"][k * nout + o] if ok else "0" * 12)
        ti.append(f"{nseg:02x}{t['ref']:02x}")
    files.update(table_x=tx, table_f=tf, table_slope=ts, tinfo=ti)
    amp, drop, px, pf, ps = [], [], [], [], []
    for a in b["amps"] or [None]:
        if a is None:
            amp.append("000000"); drop.append("0" * 12)
            px += ["0" * 12] * D["NPD"]; pf += ["0" * 12] * (D["NPD"] - 1); ps += ["0" * 12] * (D["NPD"] - 1)
            continue
        amp.append(f"{a['out']:02x}{a['gain']:02x}{a['current']:02x}")
        drop.append(a["drop"])
        x = a["pulldown"]["x"]["hex"]
        px += x + [x[-1]] * (D["NPD"] - len(x))
        n = len(x) - 1
        pf += a["pulldown"]["f"]["hex"] + ["0" * 12] * (D["NPD"] - 1 - n)
        ps += a["pulldown"]["slope"]["hex"] + ["0" * 12] * (D["NPD"] - 1 - n)
    files.update(amp=amp, drop=drop, pd_x=px, pd_f=pf, pd_slope=ps)
    files["trap"] = ["1" if t else "0" for t in b["trapezoidal"]]
    for key, words in files.items():
        (out / f"{name}.{key}.hex").write_text("\n".join(words) + "\n", encoding="ascii")
    write_start(out / f"{name}.start.hex", b["start"]["s"]["hex"], b["start"]["y"]["hex"],
                b["start"]["mode"] >> D["NSW"])
    return D


def write_start(path, s_hex, y_hex, sink_bits):
    """A block's state at power-on: its capacitor states, observed values (fixed point)
    and its amplifiers' modes (bit k set: amplifier k sinking)."""
    path.write_text("\n".join(list(s_hex) + list(y_hex) + [f"{sink_bits:012x}"]) + "\n", encoding="ascii")


def write_rtl(data, out):
    """gen/<block>.<memory>.hex for every block (board and AC), and gen/sound_blocks.vh:
    each block's engine parameters, the indices of its inputs and observed values, the
    constant inputs, and the board's constants."""
    lines = ["// Written by model/sound/twin/constants.py: build output, not committed.", ""]
    d = data["solve"]
    lines += [f"`define PWL_REFRESH {d['refresh']}", f"`define PWL_MAX_PASSES {d['max_passes']}",
              f"`define PWL_MODE_PASSES {d['mode_passes']}", ""]
    for name, b in {**data["blocks"], **data["ac_blocks"]}.items():
        D = write_block_rtl(name, b, out)
        prefix = (out / name).as_posix()
        params = ", ".join(f".{k}({v})" for k, v in D.items())
        lines.append(f"`define PWL_{_macro(name)}_PARAMS #({params}, .PREFIX(\"{prefix}\"), "
                     f".START(\"{name}.start.hex\"))")
        for k, v in D.items():
            lines.append(f"`define {_macro(name)}_{k} {v}")
        for j, obs in enumerate(b["observed"]):
            lines.append(f"`define {_macro(name)}_OBS_{_macro(obs)} {j}")
        for j, (inp, u) in enumerate(zip(b["inputs"], b["start"]["u"]["hex"])):
            lines.append(f"`define {_macro(name)}_IN_{_macro(inp['name'])} {j}")
            lines.append(f"`define {_macro(name)}_U0_{_macro(inp['name'])} 64'sh{u if int(u[0], 16) < 8 else 'ffff' + u}")
        for j, sw in enumerate(b["switches"]):
            lines.append(f"`define {_macro(name)}_SW_{_macro(sw)} {j}")
        lines.append("")
    n, lg = data["noise"], data["logic"]
    lines += [f"`define NOISE_SEED 64'h{n['seed_state']}", f"`define NOISE_STEP {n['step']}",
              f"`define NOISE_DEN {n['den']}", f"`define NOISE_SCALE {n['scale']}",
              f"`define NOISE_SCALE_SHIFT {n['scale_shift']}", f"`define NOISE_A {n['a']}",
              f"`define NOISE_B {n['b']}", f"`define NOISE_COEF_SHIFT {n['coef_shift']}",
              f"`define NOISE_DC 64'sh{n['dc']}", f"`define NOISE_UNIFORMS {n['uniforms']}",
              f"`define IC6_SAMPLES {lg['ic6_samples']}", f"`define IC7_SAMPLES {lg['ic7_samples']}",
              f"`define TTL_LOW 64'sh{lg['ttl_low']}", f"`define TTL_HIGH 64'sh{lg['ttl_high']}", ""]
    (out / "sound_blocks.vh").write_text("\n".join(lines), encoding="ascii")


# ---- self-check ---------------------------------------------------------------------------

class ConstStepper:
    """A block stepped from the decoded constants alone, as the Verilog will: the solve
    of pwl_hw.PwlHwBlock and the step and mode rule of dk.Block, over arrays."""

    def __init__(self, b, data):
        self.fp = Fp(MANT)
        self.refresh = data["solve"]["refresh"]
        self.max_passes = data["solve"]["max_passes"]
        self.mode_passes = data["solve"]["mode_passes"]
        self.nc = b["capacitors"]
        self.trap = np.array(b["trapezoidal"])
        self.tables = []
        for t in b["tables"]:
            x = decode(t["x"]).tolist()
            self.tables.append({"x": x, "f": decode(t["f"]), "slope": decode(t["slope"]),
                                "ref": t["ref"], "nseg": len(x) - 1})
        self.modes = []
        for md in b["modes"]:
            d = {k: decode(md[k]) for k in ("P", "P_shift", "Y", "Y_shift", "F", "Y_I", "M_ref", "N_V")}
            d.update(m=md["m"], parts=md["parts"])
            self.modes.append(d)
        self.amps = [{"out": a["out"], "gain": a["gain"], "current": a["current"], "drop": dec_fixed(a["drop"]),
                      "x": decode(a["pulldown"]["x"]).tolist(), "f": decode(a["pulldown"]["f"]),
                      "slope": decode(a["pulldown"]["slope"])} for a in b["amps"]]
        self.nsw = len(b["switches"])

    def _w(self, part, v):
        return sum(sg * int(v[c]) for c, sg in zip(part["cols"], part["sign"]))

    def _dw(self, part, d):
        c, sg = part["cols"], part["sign"]
        return sg[0] * d[c[0]] if len(c) == 1 else self.fp.add1(sg[0] * d[c[0]], sg[1] * d[c[1]])

    @staticmethod
    def _locate(x, w):
        k = int(np.searchsorted(x, w, side="right")) - 1
        return min(max(k, 0), len(x) - 2)

    def _update(self, md, M, part, old, new):
        fp, t = self.fp, self.tables[part["table"]]
        ds = fp.add(t["slope"][new], -t["slope"][old])
        u = np.zeros(md["m"])
        for o, row in enumerate(part["rows"]):
            u = fp.add(u, fp.mul(md["F"][:, row], ds[o]))
        Mu = fp.matvec(M, u)
        c, sg = part["cols"], part["sign"]
        tM = sg[0] * M[c[0]] if len(c) == 1 else fp.add(sg[0] * M[c[0]], sg[1] * M[c[1]])
        den = fp.add1(1.0, self._dw(part, Mu))
        g = fp.div(Mu, den)
        return fp.add(M, -fp.mul(g[:, None], tM[None, :])), den

    def _solve(self, mi, e, start, hold):
        fp = self.fp
        md = self.modes[mi]
        parts = md["parts"]
        tabs = [self.tables[pt["table"]] for pt in parts]
        p = mat_fixed(md["P"], md["P_shift"], e)
        v0 = md["N_V"] @ start
        w0 = [self._w(pt, v0) for pt in parts]
        if hold is not None and hold[0] == mi and hold[3] < self.refresh:
            segs, M, since = list(hold[1]), hold[2], hold[3]
        else:
            segs = [self._locate(t["x"], w) for t, w in zip(tabs, w0)]
            M = md["M_ref"]
            for pt, t, k in zip(parts, tabs, segs):
                if k != t["ref"]:
                    M, _ = self._update(md, M, pt, t["ref"], k)
            since = 0
        i = np.zeros(md["m"])
        for pt, t, k, w in zip(parts, tabs, segs, w0):
            dx = fp.cvt1((w - t["x"][k]) * SCALE)
            for o, row in enumerate(pt["rows"]):
                i[row] = fp.add1(i[row], fp.add1(t["f"][k, o], fp.mul1(t["slope"][k, o], dx)))
        res = fp.add(fp.cvt((p - v0) * SCALE), -fp.matvec(md["F"], i))
        D = np.zeros(md["m"])
        tpar, sigma = 0.0, 1.0
        for _ in range(self.max_passes):
            d = fp.matvec(M, res)
            if sigma < 0:
                d = -d
            lam, k, nxt = (fp.add1(1.0, -tpar), None, None) if sigma > 0 else (math.inf, None, None)
            for j, (pt, t, seg) in enumerate(zip(parts, tabs, segs)):
                dw = self._dw(pt, d)
                if dw > 0 and seg < t["nseg"] - 1:
                    bnd, nj = t["x"][seg + 1], seg + 1
                elif dw < 0 and seg > 0:
                    bnd, nj = t["x"][seg], seg - 1
                else:
                    continue
                lj = max(fp.div1(fp.add1(fp.cvt1((bnd - w0[j]) * SCALE), -self._dw(pt, D)), dw), 0.0)
                if lj < lam:
                    lam, k, nxt = lj, j, nj
            if lam == math.inf:
                raise RuntimeError("PWL path runs backwards without an end")
            step = fp.mul(d, lam)
            for pt, t, seg in zip(parts, tabs, segs):
                ds = self._dw(pt, step)
                if ds != 0.0:
                    for o, row in enumerate(pt["rows"]):
                        i[row] = fp.add1(i[row], fp.mul1(t["slope"][seg, o], ds))
            D = fp.add(D, step)
            if k is None:
                break
            tpar = fp.add1(tpar, sigma * lam)
            M, den = self._update(md, M, parts[k], segs[k], nxt)
            segs[k] = nxt
            if den < 0:
                sigma = -sigma
        else:
            raise RuntimeError("PWL solve did not end")
        y = mat_fixed(md["Y"], md["Y_shift"], e) - to_fixed(fp.matvec(md["Y_I"], i))
        return y, (mi, segs, M, since + 1)

    def _modes(self, y, sink):
        fp = self.fp
        new = list(sink)
        for k, a in enumerate(self.amps):
            out, gain, cur = int(y[a["out"]]), int(y[a["gain"]]), int(y[a["current"]])
            if not sink[k]:
                x = a["x"]
                j = self._locate(x, out)
                i_pd = fp.add1(a["f"][j], fp.mul1(a["slope"][j], fp.cvt1((out - x[j]) * SCALE)))
                if cur > int(to_fixed(i_pd)):
                    new[k] = True
            elif out < gain - a["drop"]:
                new[k] = False
        return new

    def step(self, e, y, switches, sink, hold):
        """One step from the extended input e = [inputs, s, 1] (fixed point), the last
        observed values y, the switch states, the amplifiers' modes (True: sinking)
        and the solver's state hold = (mode, segments, M, solves since a rebuild).
        Returns the new (s, y, sink, hold)."""
        s = e[len(e) - 1 - self.nc:len(e) - 1]
        start = y
        sink = list(sink)
        for passes in range(1, self.mode_passes + 1):
            mi = (sum(int(b) << j for j, b in enumerate(switches))
                  + sum(int(b) << (self.nsw + k) for k, b in enumerate(sink)))
            yy, hold = self._solve(mi, e, start, hold)
            start = yy[self.nc:]
            new = self._modes(start, sink)
            if new == sink or passes == self.mode_passes:
                break
            sink = new
        v_cap = yy[:self.nc]
        return np.where(self.trap, 2 * v_cap - s, v_cap), start, sink, hold


def check_fp(n=3000, seed=1):
    """Self-check 0: Fp's add, multiply and divide against exact rational arithmetic
    (round to nearest, ties to even, flushed below 2^-126), on random operands, near
    cancellations and far-apart magnitudes. Returns the number of operations."""
    import random
    from fractions import Fraction
    fp = Fp(MANT)

    def exact(x):
        if x == 0:
            return 0.0
        sgn, x = (1, x) if x > 0 else (-1, -x)
        e = math.frexp(float(x))[1] - 1
        while Fraction(2) ** e > x:
            e -= 1
        while Fraction(2) ** (e + 1) <= x:
            e += 1
        ulp = Fraction(2) ** (e - MANT + 1)
        q, fr = divmod(x / ulp, 1)
        q += fr > Fraction(1, 2) or (fr == Fraction(1, 2) and q % 2 == 1)
        r = sgn * float(q * ulp)
        return 0.0 if abs(r) < 2.0 ** -126 else r

    rnd = random.Random(seed)
    count = 0
    for _ in range(n):
        a = fp.cvt1(rnd.uniform(-1, 1) * 2.0 ** rnd.randint(-30, 30))
        b = fp.cvt1(rnd.uniform(-1, 1) * 2.0 ** rnd.randint(-30, 30))
        r = rnd.random()
        if r < 0.3:
            b = fp.cvt1(-a * (1 + 2.0 ** -rnd.randint(1, MANT)))
        elif r < 0.5:
            b = fp.cvt1(a * 2.0 ** -rnd.randint(MANT - 3, MANT + 30))
        for f1, fv, x in ((fp.add1, fp.add, Fraction(a) + Fraction(b)), (fp.mul1, fp.mul, Fraction(a) * Fraction(b)),
                          (fp.div1, fp.div, Fraction(a) / Fraction(b))):
            want = exact(x)
            assert f1(a, b) == want and float(fv(np.array([a]), np.array([b]))[0]) == want, (a, b)
            count += 1
    return count


def check_values(data, mds):
    """Self-check 1 and 2: decoding gives the twin's values bit for bit (the encoders
    assert the ranges)."""
    n = 0
    for bname, b in {**data["blocks"], **data["ac_blocks"]}.items():
        for md, d in zip(mds[bname], b["modes"]):
            for key, ref in (("P", md.Pq), ("P_shift", md.P_sh), ("Y", md.Yq), ("Y_shift", md.Y_sh),
                             ("F", md.F), ("Y_I", md.Y_I), ("M_ref", md.M_ref), ("N_V", md.N_V_obs)):
                got = decode(d[key])
                assert got.shape == np.shape(ref) and np.array_equal(got, ref), f"{bname} mode {d['bits']} {key}"
                n += got.size
            for tb, pd in zip(md.tables, d["parts"]):
                t = b["tables"][pd["table"]]
                assert decode(t["x"]).tolist() == tb.x and np.array_equal(decode(t["f"]), tb.f)
                assert np.array_equal(decode(t["slope"]), tb.slope) and t["ref"] == tb.ref
    return n


def lockstep(name, steps, out):
    """Self-check 3 on one scenario: the twin's blocks and ConstStepper side by side."""
    from ..board import pin_levels
    data = json.loads((out / "constants.json").read_text(encoding="utf-8"))
    inputs, tstop, _, _ = check.reference.SCENARIOS[name][0]()
    sp = check.reference.params()
    if name not in check.reference.NOISY:
        sp["noise_na"] = 0
    p = check.params_from_spice(sp)
    t = np.arange(0, min(tstop, steps / p.fs), 1 / p.fs)
    pins = pin_levels(inputs, t)
    board = TwinBoard(p, {pin: pins[pin][0] for pin in pins}, twin=TwinConfig(pwl_hw=True))
    seen = {"steps": 0, "modes": set(), "rebuilds": 0}
    for bname, blk in board.blocks().items():
        cs = ConstStepper(data["blocks"][bname], data)
        index = {id(md): i for i, md in enumerate(block_modes(blk))}
        real = blk.step

        def step(blk=blk, cs=cs, index=index, real=real, bname=bname):
            e = blk._extended_input()
            sw = [blk.on[k] for k in blk.c.switches]
            sink = [blk.amp_modes[k] == "sink" for k in blk.c.amp_names]
            hold = None
            if blk._hold is not None:
                md, segs, M, since = blk._hold
                hold = (index[id(md)], list(segs), M.copy(), since)
            s1, y1, sink1, hold1 = cs.step(e, blk.y.copy(), sw, sink, hold)
            result = real()
            md, segs, M, since = blk._hold
            where = f"{name}/{bname} at step {seen['steps']}"
            assert np.array_equal(blk.s, s1), f"{where}: capacitor states differ"
            assert np.array_equal(blk.y, y1), f"{where}: observed values differ"
            assert [blk.amp_modes[k] == "sink" for k in blk.c.amp_names] == sink1, f"{where}: modes differ"
            assert (hold1[0], hold1[1], hold1[3]) == (index[id(md)], list(segs), since), f"{where}: solver state differs"
            assert np.array_equal(M, hold1[2]), f"{where}: M differs"
            seen["steps"] += 1
            seen["modes"].add((bname, hold1[0]))
            return result
        blk.step = step
    for n in range(len(t)):
        board.step({pin: pins[pin][n] for pin in pins})
    stats = [blk.stats for blk in board.blocks().values()]
    crossings = sum(sum(s["crossings"].values()) for s in stats)
    rebuilds = sum(s["refreshes"] for s in stats)
    return name, seen["steps"], len(seen["modes"]), crossings, rebuilds


def main(argv):
    global SEED
    opts = {a: argv[i + 1] for i, a in enumerate(argv) if a in ("--out", "--steps", "--seed")}
    SEED = int(opts.get("--seed", SEED))
    no_check = "--no-check" in argv
    argv = [a for a in argv if a != "--no-check"]
    out = Path(opts.get("--out", HERE / "gen"))
    steps = int(opts.get("--steps", 2000))
    names = [a for i, a in enumerate(argv) if not a.startswith("--") and (i == 0 or argv[i - 1] not in opts)]
    names = names or [n for n in check.reference.SCENARIOS if n != "idle"]
    print(f"Fp: {check_fp()} operations rounded exactly as rational arithmetic says", flush=True)
    data, mds = generate()
    write(data, out)
    write_rtl(data, out)
    nvals = check_values(data, mds)
    nmodes = sum(len(b["modes"]) for b in data["blocks"].values())
    print(f"wrote {out}: {len(data['blocks'])} blocks, {nmodes} modes; "
          f"{nvals} matrix entries and every table decode to the twin's values bit for bit", flush=True)
    if no_check:
        return
    with ProcessPoolExecutor(len(names)) as pool:
        for name, nsteps, nmodes_seen, crossings, rebuilds in pool.map(
                lockstep, names, [steps] * len(names), [out] * len(names)):
            print(f"  {name}: {nsteps} block steps, {nmodes_seen} modes, {crossings} crossings, "
                  f"{rebuilds} rebuilds of M: bit for bit", flush=True)
    print("self-check passed")


if __name__ == "__main__":
    main(sys.argv[1:])
