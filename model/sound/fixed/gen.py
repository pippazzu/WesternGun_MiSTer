"""The cores' memories and parameters for the Verilog (rtl/sound/fx_*.v).

    python -m model.sound.fixed.gen OUTDIR [--lanes-m 4]

builds the programs from the per-block model at power-on (board.build, the default
Params and pins all low), schedules them (sched.py) and writes, for each core,

    <core>.code.hex     the instructions in issue order, each with its delay to the next
    <core>.coef.hex     the mac coefficients, one word per group of L lanes
    <core>.tab.hex      the table entries
    <core>.sfu.hex      the special functions' tables it uses (two banks of 1024), each
                        entry with its slope to the next
    <core>.rf.hex       the register file at power-on (constants and the board's state)

and fx_gen.vh: the instruction fields and opcodes, every core's sizes, lanes, table
descriptors and ports, the board's signal numbers, the noise and the logic constants.
All of it is build output (not committed); the RBF build runs this first.

The hardware word layout differs from isa.Program's in three ways, all mechanical:
- the code is in the schedule's issue order, branch targets renumbered;
- a mac's terms are laid out a group a word (L terms, padded with zero terms that add
  nothing); a moded mac's modes side by side, a group's modes in 2^NMB words from an
  aligned base: word = base + g 2^NMB + MODE (so the core ORs MODE in);
- a special function's entry holds the slope to the next entry beside it (the core
  reads one word, not two).
"""
import argparse
from pathlib import Path

from .. import parts as P
from ..board import Params
from ..perblock import board as FB
from . import isa, sched
from .board import CORES, Board, build
from .isa import ABITS, BBITS, NREG, SFU_BITS, SFU_FRAC, W
from .noise import COEF, N_UNIFORM, Noise

OPS = ["end", "wait", "jmp", "bt", "bf", "add", "sub", "min", "max", "abs", "shl", "shr",
       "sel", "get", "put", "mode", "lt", "le", "fand", "for", "fnot", "mul", "tab", "tabs",
       "exp2", "log2", "rcp", "mac"]
# instruction fields: (name, bits), from bit 0 up
FIELDS = [("op", 5), ("d", 8), ("a", 8), ("b", 8), ("f", 4), ("k", 6), ("k2", 6), ("s", 6),
          ("va", 1), ("moded", 1), ("base", 12), ("g", 5), ("next", 7)]
COEF_BITS = 8 + 1 + BBITS + 6           # src, view, m, s
TAB_BITS = ABITS                        # entries below 2^34 in magnitude
SFU_W = SFU_FRAC + 1                    # table values below 2^31 (the last, 2^31 at most)
SFU_D = 23                              # an entry's slope to the next (signed)
SFU_FUNCS = ("exp2", "log2", "rcp")
SHIFT_MAX = 15                          # shl/shr amounts the ALU takes
LANES = {"M": 4}                        # mac lanes (the rest: 1)

# the board's signals (cores' input ports), in fx_board.v's order
FILTERS = ("fsl_a", "fsl_b", "fsr_a", "fsr_b", "pon", "rock")
SIGNALS = ([f"clamp_{f}" for f in FILTERS] + ["sw_a", "sw_b", "sw_d", "ttl9", "noise"]
           + [f"probe_{f}" for f in FILTERS] + ["probe_m"]
           + ["x_mix_b", "x_v_gun", "x_v_scr"] + [f"il_{f}" for f in FILTERS]
           + [f"f_{f}" for f in FILTERS])


def _field_pos():
    pos, out = 0, {}
    for name, bits in FIELDS:
        out[name] = (pos, bits)
        pos += bits
    return out, pos


FPOS, IW = _field_pos()


def _put(word, name, value):
    pos, bits = FPOS[name]
    assert 0 <= value < (1 << bits), (name, value)
    return word | (value << pos)


def _twos(x, bits):
    assert -(1 << (bits - 1)) <= x < (1 << (bits - 1)), (x, bits)
    return x & ((1 << bits) - 1)


def encode(prog: isa.Program, lanes: int):
    """(code words, coef words, schedule) of a program in the hardware's layout."""
    sc = sched.schedule(prog, lanes)
    order = sc.order
    pos = {i: p for p, i in enumerate(order)}
    # the block each scheduled position is in, and where blocks start
    block_of, starts = {}, set()
    for b, (first, last, length) in enumerate(sc.blocks):
        assert sc.issue[order[first]] == 0, (prog.name, b)
        starts.add(first)
        for p in range(first, last + 1):
            block_of[p] = b
    # a branch target is the first instruction (in issue order) of the target's block
    first_of_block = {}
    for start, end in sched.blocks_of(prog.code):
        first_of_block[start] = min(pos[i] for i in range(start, end + 1))
    # the mac coefficients, a group a word; a moded mac's modes side by side
    nmb = mode_bits(prog)
    coef_words, mac_base = [], {}
    for i, ins in enumerate(prog.code):
        if ins.op != "mac":
            continue
        g = sched.groups(ins, lanes)
        modes = ins.k2 if ins.moded else 1
        key = (ins.base, ins.n, modes)
        if key in mac_base:
            continue
        stride = (1 << nmb) if ins.moded else 1
        while len(coef_words) % stride:
            coef_words.append(0)
        mac_base[key] = len(coef_words)
        for gi in range(g):
            for m in range(stride):
                terms = prog.coef[ins.base + m * ins.n: ins.base + (m + 1) * ins.n] if m < modes else []
                word = 0
                for lane in range(lanes):
                    j = gi * lanes + lane
                    src, view, mm, s = terms[j] if j < len(terms) else (0, 0, 0, 0)
                    t = src | (view << 8) | (_twos(mm, BBITS) << 9) | (s << (9 + BBITS))
                    assert 0 <= s < 64
                    word |= t << (lane * COEF_BITS)
                coef_words.append(word)
    code = []
    for p, i in enumerate(order):
        ins = prog.code[i]
        op = ins.op
        # the delay to the next issue: within a block the schedule's distance; after a
        # block's control instruction, BRANCH; after a block that falls through, the rest
        # of its length (the next block starts at cycle 0 of its own)
        b = block_of[p]
        first, last, length = sc.blocks[b]
        if p < last:
            nxt = sc.issue[order[p + 1]] - sc.issue[i]
        elif op in sched.CONTROL:
            nxt = sched.BRANCH
        else:
            nxt = length - sc.issue[i]
        assert 1 <= nxt < 128, (prog.name, p, op, nxt)
        w = _put(0, "op", OPS.index(op))
        w = _put(w, "next", nxt)
        if op in ("jmp", "bt", "bf"):
            w = _put(w, "f", ins.f)
            w = _put(w, "base", first_of_block[ins.target])
        elif op == "mac":
            g = sched.groups(ins, lanes)
            w = _put(w, "d", ins.d)
            w = _put(w, "a", ins.a)
            w = _put(w, "base", mac_base[(ins.base, ins.n, ins.k2 if ins.moded else 1)])
            w = _put(w, "g", g)
            w = _put(w, "moded", ins.moded)
        else:
            if op in ("shl", "shr"):
                assert ins.k <= SHIFT_MAX, (prog.name, op, ins.k)
            if op == "mul":
                assert ins.k2 <= SHIFT_MAX, (prog.name, "mul sb", ins.k2)
            if op == "log2":
                assert ins.k2 <= SFU_FRAC, (prog.name, "log2 output bits", ins.k2)
            for name in ("d", "a", "b", "f", "k", "k2", "s", "va", "moded"):
                w = _put(w, name, getattr(ins, name))
        code.append(w)
    return code, coef_words, sc


def mode_bits(prog):
    """Bits of MODE a moded mac's coefficients are laid out by."""
    modes = [ins.k2 for ins in prog.code if ins.op == "mac" and ins.moded]
    return max([0] + [(m - 1).bit_length() for m in modes])


def flag_count(prog):
    """The flags a program uses, rounded up to a power of two (at least 2): the core's
    flag file."""
    top = 0
    for ins in prog.code:
        if ins.op in ("lt", "le"):
            top = max(top, ins.d)
        elif ins.op in ("fand", "for", "fnot"):
            top = max(top, ins.d, ins.a, ins.b if ins.op != "fnot" else 0)
        elif ins.op in ("bt", "bf", "sel"):
            top = max(top, ins.f)
    n = 2
    while n <= top:
        n *= 2
    return n


def sfu_banks(prog):
    used = sorted({ins.op for ins in prog.code if ins.op in SFU_FUNCS}, key=SFU_FUNCS.index)
    assert len(used) <= 2, (prog.name, used)
    return used


def _hex(path, words, bits):
    digits = (bits + 3) // 4
    with open(path, "w") as f:
        for w in words:
            f.write(f"{w:0{digits}x}\n")


def _aw(n):
    return max(1, (max(n, 2) - 1).bit_length())


def _pad(words, n):
    """words padded with zeros to the memory's depth n (the files fill their memories)."""
    assert len(words) <= n
    return list(words) + [0] * (n - len(words))


def write(out: Path, lanes_m=LANES["M"], pins=0):
    """pins: the levels at power-on (bit i: pin 6 + i), which set the board's starting
    state (the cores' register images and the exchanged values)."""
    out.mkdir(parents=True, exist_ok=True)
    out = out.resolve()
    levels = {6 + i: bool(pins >> i & 1) for i in range(8)}
    fb = FB.Board(Params(), levels)
    progs = build(fb)
    x0 = Board(Params(), levels, progs).x
    tables = {"exp2": isa.T_EXP2, "log2": isa.T_LOG2, "rcp": isa.T_RCP}
    vh = ["// Generated by model/sound/fixed/gen.py: do not edit.", "`ifndef FX_GEN_VH", "`define FX_GEN_VH", ""]
    vh.append("// instruction fields: position, width")
    for name, (p, bits) in FPOS.items():
        vh.append(f"`define FX_{name.upper()}_P {p}")
        vh.append(f"`define FX_{name.upper()}_W {bits}")
    vh.append(f"`define FX_IW {IW}")
    vh.append(f"`define FX_COEF_BITS {COEF_BITS}")
    vh.append(f"`define FX_SFU_W {SFU_W}")
    vh.append(f"`define FX_SFU_D {SFU_D}")
    for k, op in enumerate(OPS):
        vh.append(f"`define FX_OP_{op.upper()} 5'd{k}")
    vh.append("")
    for k, name in enumerate(SIGNALS):
        vh.append(f"`define FX_SIG_{name.upper()} {k}")
    vh.append(f"`define FX_NSIG {len(SIGNALS)}")
    vh.append("")
    report, inst, nout_all = [], [], 0
    for core in CORES:
        prog = progs[core]
        lanes = lanes_m if core == "M" else 1
        code, coef, sc = encode(prog, lanes)
        tag = core.upper()
        _hex(out / f"{core}.code.hex", _pad(code, 1 << _aw(len(code))), IW)
        _hex(out / f"{core}.coef.hex", _pad(coef, 1 << _aw(len(coef))), COEF_BITS * lanes)
        _hex(out / f"{core}.tab.hex", _pad([_twos(v, TAB_BITS) for v in prog.rom], 1 << _aw(len(prog.rom))), TAB_BITS)
        image = [_twos(isa.sat(v), W) for v in prog.image]
        assert len(image) == NREG and image[0] == 0
        _hex(out / f"{core}.rf.hex", image, W)
        banks = sfu_banks(prog)
        sfu = []
        for fn in banks:
            t = tables[fn]
            assert len(t) == (1 << SFU_BITS) + 1 and all(0 <= v < (1 << SFU_W) for v in t[:-1])
            sfu.extend(_twos(t[k + 1] - t[k], SFU_D) << SFU_W | t[k] for k in range(len(t) - 1))
        _hex(out / f"{core}.sfu.hex", _pad(sfu, 2 << SFU_BITS), SFU_W + SFU_D)
        vh.append(f"// ---- {core}: {len(code)} instructions, {len(coef)} coefficient words, "
                  f"{len(prog.rom)} table entries")
        vh.append(f"`define FX_{tag}_LANES {lanes}")
        vh.append(f"`define FX_{tag}_CODE_AW {_aw(len(code))}")
        vh.append(f"`define FX_{tag}_COEF_AW {_aw(len(coef))}")
        vh.append(f"`define FX_{tag}_TAB_AW {_aw(len(prog.rom))}")
        vh.append(f"`define FX_{tag}_HAS_TAB {int(bool(prog.tables))}")
        vh.append(f"`define FX_{tag}_HAS_SFU {int(bool(banks))}")
        vh.append(f"`define FX_{tag}_NMB {mode_bits(prog)}")
        used = sum(1 << OPS.index(op) for op in {ins.op for ins in prog.code})
        vh.append(f"`define FX_{tag}_OPS 32'h{used:08x}")
        vh.append(f"`define FX_{tag}_NF {flag_count(prog)}")
        # descriptor: {nm2 16, base 16, F 8, xhi 64, x0 64} per table, table 0 lowest; an
        # input at or above xhi = x0 + (n - 1) 2^F reads the last interval's end
        desc = 0
        for k, t in enumerate(prog.tables):
            n = len(t.values)
            d = (_twos(t.x0, 64) | (_twos(t.x0 + ((n - 1) << t.F), 64) << 64) | (t.F << 128)
                 | (t.base << 136) | ((n - 2) << 152))
            desc |= d << (168 * k)
        nt = max(1, len(prog.tables))
        vh.append(f"`define FX_{tag}_NTAB {nt}")
        vh.append(f"`define FX_{tag}_TABS {168 * nt}'h{desc:0{42 * nt}x}")
        # special functions: bank of exp2, log2, rcp (3: unused)
        bank = [banks.index(fn) if fn in banks else 3 for fn in SFU_FUNCS]
        vh.append(f"`define FX_{tag}_SFU_MAP 6'b{bank[2]:02b}{bank[1]:02b}{bank[0]:02b}")
        vh.append(f"`define FX_{tag}_NIN {len(prog.in_ports)}")
        vh.append(f"`define FX_{tag}_NOUT {len(prog.out_ports)}")
        inmap = [SIGNALS.index(n) for n in prog.in_ports]
        vh.append(f"`define FX_{tag}_IN_MAP {{" + ", ".join(f"8'd{k}" for k in reversed(inmap)) + "}")
        for k, name in enumerate(prog.out_ports):
            vh.append(f"`define FX_{tag}_O_{name.upper()} {k}")
        vh.append(f"`define FX_{tag}_OUT_AT {nout_all}")
        vh.append("")
        report.append((core, len(code), len(coef), len(prog.rom), banks))
        files = {kind: (out / f"{core}.{kind}.hex").as_posix() for kind in ("code", "coef", "tab", "sfu", "rf")}
        ins = ", ".join(f"sig[{SIGNALS.index(n)}]" for n in reversed(prog.in_ports))
        inst += [f"// {core}",
                 f"wire [{52 * len(prog.out_ports) - 1}:0] out_{core};",
                 f"wire done_{core};",
                 f"fx_core #(.CODE_FILE(\"{files['code']}\"), .COEF_FILE(\"{files['coef']}\"),",
                 f"    .TAB_FILE(\"{files['tab']}\"), .SFU_FILE(\"{files['sfu']}\"), .RF_FILE(\"{files['rf']}\"),",
                 f"    .L(`FX_{tag}_LANES), .CODE_AW(`FX_{tag}_CODE_AW), .COEF_AW(`FX_{tag}_COEF_AW),",
                 f"    .TAB_AW(`FX_{tag}_TAB_AW), .HAS_TAB(`FX_{tag}_HAS_TAB), .HAS_SFU(`FX_{tag}_HAS_SFU),",
                 f"    .NTAB(`FX_{tag}_NTAB), .TABS(`FX_{tag}_TABS), .SFU_MAP(`FX_{tag}_SFU_MAP),",
                 f"    .NMB(`FX_{tag}_NMB), .OPS(`FX_{tag}_OPS), .NF(`FX_{tag}_NF),",
                 f"    .NIN(`FX_{tag}_NIN), .NOUT(`FX_{tag}_NOUT))",
                 f"  core_{core} (.clk(clk), .start(go), .done(done_{core}), .busy(),",
                 f"    .late_ok({'late_ok' if core == 'M' else '1' + chr(39) + 'b1'}), .in_bus({{{ins}}}), .out_bus(out_{core}));",
                 ""]
        nout_all += len(prog.out_ports)
    vh.append(f"`define FX_NOUT_ALL {nout_all}")
    vh.append("`define FX_OUTS {" + ", ".join(f"out_{c}" for c in reversed(CORES)) + "}")
    vh.append("`define FX_DONES {" + ", ".join(f"done_{c}" for c in reversed(CORES)) + "}")
    vh.append("`define FX_F_DONES {" + ", ".join(f"done_{c}" for c in reversed(CORES) if c.startswith("F_")) + "}")
    vh.append(f"`define FX_NCORES {len(CORES)}")
    vh.append(f"`define FX_NF {sum(c.startswith('F_') for c in CORES)}")
    vh.append("")
    vh.append(f"// the exchanged values at power-on (pins {pins:#04x})")
    for name, v in x0.items():
        vh.append(f"`define FX_X0_{name.upper()} 52'h{_twos(v, W):013x}")
    vh.append("")
    # noise and logic
    p = Params()
    nz = Noise(p.noise_density, P.NOISE_HP_HZ, p.fs, p.seed, P.NOISE_NT)
    vh += ["// the noise (noise.py)",
           f"`define FX_NOISE_SEED 64'h{nz.seed0:016x}",
           f"`define FX_NOISE_STEP {nz.step_num}",
           f"`define FX_NOISE_DEN {nz.den}",
           f"`define FX_NOISE_UNIFORMS {N_UNIFORM}",
           f"`define FX_NOISE_SCALE {nz.scale_m}",
           f"`define FX_NOISE_SCALE_SHIFT {nz.scale_s}",
           f"`define FX_NOISE_A {nz.a_q}",
           f"`define FX_NOISE_B {nz.b_q}",
           f"`define FX_NOISE_COEF_SHIFT {COEF}", ""]
    from ..logic import Logic
    lg = Logic(1.0 / p.fs, p.ff_left_q, p.ff_right_q)
    vh += ["// the logic (model/sound/logic.py)",
           f"`define FX_IC6_SAMPLES {lg.ic6.width_samples}",
           f"`define FX_IC7_SAMPLES {lg.ic7.width_samples}",
           f"`define FX_Q_LEFT0 1'b{int(p.ff_left_q)}",
           f"`define FX_Q_RIGHT0 1'b{int(p.ff_right_q)}", "", "`endif", ""]
    (out / "fx_gen.vh").write_text("\n".join(vh))
    head = ["// Generated by model/sound/fixed/gen.py: do not edit.",
            "// The cores, inside fx_board: sig[] (the board's signals), go, late_ok, clk.", ""]
    (out / "fx_cores.vh").write_text("\n".join(head + inst))
    return report


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("out", type=Path)
    ap.add_argument("--lanes-m", type=int, default=LANES["M"])
    ap.add_argument("--pins", type=lambda x: int(x, 0), default=0,
                    help="levels at power-on, bit i = pin 6 + i (default 0: all low)")
    a = ap.parse_args(argv)
    for core, n_code, n_coef, n_rom, banks in write(a.out, a.lanes_m, a.pins):
        print(f"{core:8s} code {n_code:4d}  coef words {n_coef:4d}  table entries {n_rom:5d}  sfu {banks}")


if __name__ == "__main__":
    main()
