"""Build and check the sound engine's Verilog (rtl/sound) against the Python twin.

    python tests/sound/run_rtl.py fp                 # fp48.vh against pwl_hw.Fp
    python tests/sound/run_rtl.py block pon          # one block, lock-step against PwlHwBlock
    python tests/sound/run_rtl.py board shot         # the whole board on a SPICE scenario
    python tests/sound/run_rtl.py check              # every scenario: bit for bit, then the 56 features

Needs Icarus Verilog (iverilog, vvp) on PATH or in C:/iverilog/bin, and the constants
from `python -m model.sound.twin.constants` (model/sound/twin/gen/, regenerated here if
missing). Build output stays in tests/build/sound/ (not committed).
"""
import math
import random
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))

import numpy as np  # noqa: E402

from model.sound.twin import constants as C  # noqa: E402
from model.sound.twin.pwl_hw import Fp, MANT, SCALE  # noqa: E402

BUILD = ROOT / "tests" / "build" / "sound"
RTL = ROOT / "rtl" / "sound"
TESTS = ROOT / "tests" / "sound"
GEN = ROOT / "model" / "sound" / "twin" / "gen"


def tool(name):
    found = shutil.which(name)
    if found:
        return found
    for folder in (Path("C:/iverilog/bin"), Path("C:/Program Files/iverilog/bin")):
        exe = folder / f"{name}.exe"
        if exe.exists():
            return str(exe)
    sys.exit(f"{name} not found: install Icarus Verilog or put it on PATH")


def simulate(top, sources, cwd, defines=(), plusargs=(), include=()):
    """Compile `top` from sources and run it in cwd; returns its stdout."""
    cwd.mkdir(parents=True, exist_ok=True)
    image = cwd / f"{top}.vvp"
    subprocess.run([tool("iverilog"), "-g2012", "-Wall", "-I", str(RTL), "-I", str(GEN),
                    *[f"-I{x}" for x in include],
                    *[f"-D{d}" for d in defines], "-s", top, "-o", str(image), *map(str, sources)],
                   check=True)
    r = subprocess.run([tool("vvp"), "-n", str(image), *plusargs], cwd=cwd, capture_output=True, text=True)
    if r.returncode or "DONE" not in r.stdout:
        sys.exit(f"{top} failed:\n{r.stdout}\n{r.stderr}")
    return r.stdout


# ---- fp48.vh against Fp -----------------------------------------------------------------

def fp_vectors(n, seed=1):
    fp = Fp(MANT)
    rnd = random.Random(seed)
    rows = []

    def val():
        return fp.cvt1(rnd.uniform(-1, 1) * 2.0 ** rnd.randint(-40, 40))

    for _ in range(n):
        a, b = val(), val()
        r = rnd.random()
        if r < 0.25:
            b = fp.cvt1(-a * (1 + 2.0 ** -rnd.randint(1, MANT)))          # near cancellation
        elif r < 0.4:
            b = fp.cvt1(a * 2.0 ** -rnd.randint(MANT - 3, MANT + 50))      # far apart
        elif r < 0.45:
            a = fp.cvt1(rnd.uniform(1, 2) * 2.0 ** -100)                   # near the flush
            b = fp.cvt1(rnd.uniform(0.25, 1) * 2.0 ** -27)
        elif r < 0.5:
            b = 0.0
        for op, f in ((0, fp.add1), (1, fp.mul1), (2, fp.div1)):
            if op == 2 and b == 0.0:
                continue
            rows.append((op, a, b, f(a, b)))
        rows.append((5, a, b, float(a < b)))
        v = rnd.choice([rnd.randint(-(1 << 47), 1 << 47), rnd.randint(-(1 << 20), 1 << 20),
                        rnd.randint(-(1 << 52), 1 << 52)])   # the twin converts differences below 2^49
        rows.append((3, v, 0.0, fp.cvt1(v * SCALE)))
        if abs(a) < 2.0 ** 6:
            rows.append((4, a, 0.0, int(np.floor(a * 2.0 ** 40 + 0.5))))
    return rows


def run_fp(n=20000):
    rows = fp_vectors(n)
    cwd = BUILD / "fp"
    cwd.mkdir(parents=True, exist_ok=True)

    def h(x, kind):
        if kind == "fix":
            return f"{int(x) & ((1 << 64) - 1):016x}"
        return C.enc_fp(x)

    with open(cwd / "fp_in.hex", "w") as f:
        for op, a, b, _ in rows:
            f.write(f"{op:x} {h(a, 'fix' if op == 3 else 'fp')} {h(b, 'fp')}\n")
    simulate("tb_fp48", [TESTS / "tb_fp48.v"], cwd)
    got = (cwd / "fp_out.hex").read_text().split()
    bad = 0
    names = {0: "add", 1: "mul", 2: "div", 3: "fixed->fp", 4: "fp->fixed", 5: "less"}
    for (op, a, b, want), g in zip(rows, got):
        g = int(g, 16)
        if op in (0, 1, 2, 3):
            ok = g == int(C.enc_fp(want), 16)
        elif op == 4:
            ok = (g - (1 << 64) if g >> 63 else g) == want
        else:
            ok = g == int(want)
        if not ok:
            bad += 1
            if bad <= 10:
                print(f"  {names[op]}({a!r}, {b!r}): want {want!r}, got {g:x}")
    assert len(got) == len(rows), (len(got), len(rows))
    print(f"fp48: {len(rows)} operations, {bad} differ from pwl_hw.Fp")
    return bad == 0


# ---- one block ------------------------------------------------------------------------------

def blk_header(cwd, name):
    M = C._macro(name)
    (cwd / "blk.vh").write_text(chr(10).join([
        f"`define BLK_PARAMS `PWL_{M}_PARAMS", f"`define BLK_NIN `{M}_NIN",
        f"`define BLK_NOBS `{M}_NOBS", f"`define BLK_NSW `{M}_NSW", ""]))


def hex64(v):
    return f"{int(v) & ((1 << 64) - 1):016x}"


def unhex64(h):
    v = int(h, 16)
    return v - (1 << 64) if v >> 63 else v


def run_block(name, u_rows, cwd, steps=None, start=None):
    """Step block `name` (gen/<name>) in Verilog from u_rows [(sw, [u...]), ...]; returns
    the observed values per step (int arrays)."""
    cwd.mkdir(parents=True, exist_ok=True)
    blk_header(cwd, name)
    with open(cwd / "u.hex", "w") as f:
        for sw, u in u_rows:
            f.write(" ".join([f"{sw:x}"] + [hex64(x) for x in u]) + chr(10))
    shutil.copy(start or GEN / f"{name}.start.hex", cwd / f"{name}.start.hex")
    out = simulate("tb_pwl_block", [TESTS / "tb_pwl_block.v", RTL / "pwl_engine.v"], cwd,
                   plusargs=[f"+steps={steps}"] if steps else [], include=[cwd])
    print("  " + out.splitlines()[0])
    rows = (cwd / "y.hex").read_text().splitlines()
    return np.array([[unhex64(h) for h in line.split()] for line in rows], dtype=np.int64)


def ac_python(name, amplitude, n):
    """The Python twin's lone filter (constants.ac_blocks) after a pulse on its mirror
    input at step 0: its inputs per step (fixed) and observed values per step."""
    from model.sound.twin.pwl_hw import to_fixed
    p = C.board_params()
    blk = C.ac_blocks(p)[name]
    filt = name[3:]
    key = f"{filt}.mirror"
    mirror = blk.value[key]
    u_rows, ys = [], []
    for i in range(n):
        blk.set(**{key: mirror - (amplitude if i == 0 else 0.0)})
        u = to_fixed(np.array([blk.value[k] for k in blk.inputs]) * blk.in_scale)
        u_rows.append((0, u.tolist()))
        blk.step()
        ys.append(blk.y.copy())
    return u_rows, np.array(ys)


def run_ac_block(name, n, amplitude=1e-7):
    u_rows, ref = ac_python(name, amplitude, n)
    got = run_block(name, u_rows, BUILD / name)
    bad = np.argwhere(got != ref)
    if len(bad):
        i, j = bad[0]
        print(f"{name}: first difference at step {i}, observed value {j}: {got[i, j]} vs {ref[i, j]}")
        return False
    print(f"{name}: {n} steps, every observed value bit for bit")
    return True


# ---- the board ---------------------------------------------------------------------------------

PROBES = ["p5", "xb.mix_b", "xb.mix_c", "xb.mix_e", "xb.env", "xb.tr4_b", "xb.tr4_c", "xb.sw_b_out",
          "xb.fs_bus", "xb.fsl_a_out", "xb.fsl_b_out", "xb.fsr_a_out", "xb.fsr_b_out", "xb.pon_out",
          "xb.rock_out", "xb.gun_amp", "xb.scr_out", "xb.noise_c", "xb.gun_gate", "xb.scr_gate",
          "xb.fsl_q", "xb.fsr_q"]                 # tb_wnr00001_sound's order


def scenario(name, seconds=None):
    from model.sound import check
    from model.sound.board import pin_levels
    inputs, tstop, vec, analyse = check.reference.SCENARIOS[name][0]()
    sp = check.reference.params()
    noisy = name in check.reference.NOISY
    if not noisy:
        sp["noise_na"] = 0
    p = check.params_from_spice(sp)
    t = np.arange(0, seconds or tstop, 1 / p.fs)
    return p, pin_levels(inputs, t), noisy, vec, analyse, t


def board_python(name, seconds=None):
    """The Python twin on scenario `name`: every probe at every sample (fixed point), and
    each block's start state."""
    from model.sound.twin.board import TwinBoard, TwinConfig
    p, pins, noisy, vec, analyse, t = scenario(name, seconds)
    board = TwinBoard(p, {pin: pins[pin][0] for pin in pins}, twin=TwinConfig(pwl_hw=True))
    starts = {}
    for bname, blk in board.blocks().items():
        sink = sum((blk.amp_modes[a] == "sink") << k for k, a in enumerate(blk.c.amp_names))
        starts[bname] = ([C.enc_fixed(int(v)) for v in blk.s], [C.enc_fixed(int(v)) for v in blk.y], sink)
    rec = np.empty((len(t), len(PROBES)), dtype=np.int64)
    for n in range(len(t)):
        out = board.step({pin: pins[pin][n] for pin in pins})
        rec[n] = [int(np.floor(out[k] * 2.0 ** 40 + 0.5)) for k in PROBES]
    return starts, rec


def board_rtl(name, starts, seconds=None, cwd=None):
    p, pins, noisy, vec, analyse, t = scenario(name, seconds)
    cwd = cwd or BUILD / "board" / name
    cwd.mkdir(parents=True, exist_ok=True)
    for bname, (s_hex, y_hex, sink) in starts.items():
        C.write_start(cwd / f"{bname}.start.hex", s_hex, y_hex, sink)
    with open(cwd / "pins.hex", "w") as f:
        for n in range(len(t)):
            f.write(f"{sum(int(bool(pins[6 + i][n])) << i for i in range(8)):02x}\n")
    srcs = [TESTS / "tb_wnr00001_sound.v"] + [RTL / f for f in
            ("wnr00001_sound.v", "pwl_engine.v", "sound_logic.v", "noise_hw.v")]
    out = simulate("tb_wnr00001_sound", srcs, cwd, plusargs=[f"+noise={int(noisy)}"])
    print(f"  {name}: {out.splitlines()[0]}", flush=True)
    rows = (cwd / "probes.hex").read_text().splitlines()
    return np.array([[unhex64(h) for h in line.split()] for line in rows], dtype=np.int64)


def features(name, rec, seconds=None):
    """The SPICE scenario's features from probes in fixed point (check.run_scenario's
    analysis)."""
    from model.sound import check
    p, pins, noisy, vec, analyse, t = scenario(name, seconds)
    from model.sound import parts as P
    from model.sound.twin.pwl_hw import to_fixed
    hi, dc = int(to_fixed(P.TTL_HIGH)), int(to_fixed(P.NOISE_C_DC))
    res = {}
    for k in vec:
        v = rec[:, PROBES.index(k)]
        if k.endswith("_gate") or k.endswith("_q"):      # the board's TTL levels, exactly
            res[k] = np.where(v == hi, P.TTL_HIGH, P.TTL_LOW)
        elif k == "xb.noise_c":                          # NOISE_C_DC + the noise, as Board adds them
            res[k] = P.NOISE_C_DC + (v - dc) * 2.0 ** -40
        else:
            res[k] = v * 2.0 ** -40
    res["time"] = t + 1 / p.fs
    tt, r = check.reference.sim.resample(res, 100e3, vec)
    return analyse(tt, r)


def compare_board(name, seconds=None):
    starts, ref = board_python(name, seconds)
    got = board_rtl(name, starts, seconds)
    if got.shape != ref.shape:
        print(f"{name}: {got.shape[0]} samples from the Verilog, {ref.shape[0]} from Python")
        return False
    bad = np.argwhere(got != ref)
    if len(bad):
        i, j = bad[0]
        print(f"{name}: first difference at sample {i}, probe {PROBES[j]}: {got[i, j]} vs {ref[i, j]} "
              f"({len(bad)} differing values)")
        return False
    print(f"{name}: {ref.shape[0]} samples x {len(PROBES)} probes, bit for bit")
    return True


# ---- every check: bit for bit, then the features --------------------------------------------

RESULTS = RTL / "results"
CHECK = BUILD / "check"
AC_FILTERS = {"vr4": "fsl_a", "vr3": "fsl_b", "vr2": "fsr_a", "vr1": "fsr_b", "vr5": "pon", "vr6": "rock"}
AC_AMPLITUDE = 1e-7


def board_starts(name):
    """Each block's state at the scenario's power-on (the twin's DC start)."""
    from model.sound.twin.board import TwinBoard, TwinConfig
    p, pins, noisy, vec, analyse, t = scenario(name, 1 / 192e3)
    board = TwinBoard(p, {pin: pins[pin][0] for pin in pins}, twin=TwinConfig(pwl_hw=True))
    starts = {}
    for bname, blk in board.blocks().items():
        sink = sum((blk.amp_modes[a] == "sink") << k for k, a in enumerate(blk.c.amp_names))
        starts[bname] = ([C.enc_fixed(int(v)) for v in blk.s], [C.enc_fixed(int(v)) for v in blk.y], sink)
    return starts


def ac_setup(block):
    """The AC check's block (a lone filter, or the board's output network for the
    mixer), its input to pulse, the output read, the pulse's input rows and length."""
    from model.sound.twin.board import TwinBoard, TwinConfig
    from model.sound.twin.pwl_hw import to_fixed
    p = C.board_params()
    if block == "out":
        blk = TwinBoard(p, twin=TwinConfig(pwl_hw=True)).out
        key, base, read, n = "probe", 0.0, "p5", int(0.5 * p.fs)
    else:
        blk = C.ac_blocks(p)[block]
        filt = block[3:]
        key, read, n = f"{filt}.mirror", f"{filt}.out", int(1.0 * p.fs)
        base = blk.value[key]
    pulse = base - AC_AMPLITUDE if block != "out" else AC_AMPLITUDE

    def rows(pulsed):
        out = []
        for v in ((pulse if pulsed else base), base):
            blk.value[key] = v
            out.append((0, to_fixed(np.array([blk.value[k] for k in blk.inputs]) * blk.in_scale).tolist()))
        blk.value[key] = base
        return out
    return blk, key, base, pulse, read, n, rows


def task(job):
    """One run, saved to tests/build/sound/check/<side>_<what>.npy."""
    side, what = job
    CHECK.mkdir(parents=True, exist_ok=True)
    out = CHECK / f"{side}_{what}.npy"
    if what.startswith("ac_") or what.startswith("mix_"):
        block, pulsed = (what[3:-4] if what.startswith("ac_") else "out"), what.endswith("_imp")
        blk, key, base, pulse, read, n, rows = ac_setup(block)
        j = blk.names[read]
        if side == "py":
            ys = np.empty(n, dtype=np.int64)
            for i in range(n):
                blk.set(**{key: (pulse if (pulsed and i == 0) else base)})
                blk.step()
                ys[i] = blk.y[j]
        else:
            ys = run_block(block, rows(pulsed), CHECK / f"rtl_{what}", steps=n)[:, j]
        np.save(out, ys)
    elif side == "py":
        np.save(out, board_python(what)[1])
    else:
        np.save(out, board_rtl(what, board_starts(what), cwd=CHECK / f"rtl_{what}"))
    return job


def ac_jobs():
    jobs = []
    for filt in AC_FILTERS.values():
        jobs += [f"ac_ac_{filt}_imp", f"ac_ac_{filt}_qui"]
    return jobs + ["mix_out_imp", "mix_out_qui"]


def run_check(workers=15):
    from concurrent.futures import ProcessPoolExecutor
    import json
    from model.sound import check
    names = [n for n in check.reference.SCENARIOS if n != "idle"]
    whats = names + ac_jobs()
    jobs = [(side, w) for w in whats for side in ("rtl", "py") if not (CHECK / f"{side}_{w}.npy").exists()]
    jobs.sort(key=lambda j: j[1] not in ("shot", "footsteps_left", "footsteps_right"))   # longest first
    with ProcessPoolExecutor(workers) as pool:
        for side, what in pool.map(task, jobs):
            print(f"  {side} {what} done", flush=True)
    RESULTS.mkdir(parents=True, exist_ok=True)
    lines = ["| Run | Samples | Values compared | Differences |", "|---|---|---|---|"]
    ok = True
    for w in whats:
        a, b = np.load(CHECK / f"rtl_{w}.npy"), np.load(CHECK / f"py_{w}.npy")
        diff = int(np.sum(a != b)) if a.shape == b.shape else -1
        ok &= diff == 0
        lines.append(f"| {w} | {len(a)} | {a.size} | {diff if diff >= 0 else 'length differs'} |")
    (RESULTS / "bitexact.md").write_text(
        "The Verilog (rtl/sound) against the Python twin (model/sound/twin, pwl_hw), every value "
        "of every sample: the 22 probes of the board, and the AC check's read-out.\n\n"
        + "\n".join(lines) + "\n", encoding="utf-8")
    # the features, from the Verilog's output only
    for name in names:
        feats = features(name, np.load(CHECK / f"rtl_{name}.npy"))
        (RESULTS / f"{name}.json").write_text(json.dumps(feats, indent=1, default=float))
    fs = C.board_params().fs
    ac = {"filters": {}}
    for vr, filt in AC_FILTERS.items():
        y = (np.load(CHECK / f"rtl_ac_ac_{filt}_imp.npy") - np.load(CHECK / f"rtl_ac_ac_{filt}_qui.npy")) * 2.0 ** -40
        f0, h0, f_lo, f_hi = check.features.resonance(*check.transfer(y, AC_AMPLITUDE, fs))
        ac["filters"][vr] = {"f0_hz": f0, "q": f0 / (f_hi - f_lo), "peak_ohms": h0}
    y = (np.load(CHECK / "rtl_mix_out_imp.npy") - np.load(CHECK / "rtl_mix_out_qui.npy")) * 2.0 ** -40
    _, h0, f_lo, f_hi = check.features.resonance(*check.transfer(y, AC_AMPLITUDE, fs, 30000.0))
    ac["mixer_from_base_current"] = {"p5": {"peak_ohms": h0, "f_low_3db_hz": f_lo, "f_high_3db_hz": f_hi}}
    (RESULTS / "ac.json").write_text(json.dumps(ac, indent=1, default=float))
    n_pass, n_all = check.report(RESULTS)
    twin = ROOT / "model" / "sound" / "twin" / "results" / "pwl_hw"
    same = all(json.loads((RESULTS / f"{n}.json").read_text()) == json.loads((twin / f"{n}.json").read_text())
               for n in names + ["ac"])
    print(f"bit for bit: {'yes' if ok else 'NO'}; features {n_pass} of {n_all}; "
          f"identical to the twin's results/pwl_hw: {'yes' if same else 'NO'}")
    return ok and n_pass == n_all and same


def main(argv):
    if not argv:
        sys.exit(__doc__)
    if argv[0] == "fp":
        sys.exit(0 if run_fp() else 1)
    if argv[0] == "block":
        n = int(argv[2]) if len(argv) > 2 else 2000
        sys.exit(0 if run_ac_block(argv[1], n) else 1)
    if argv[0] == "board":
        secs = float(argv[2]) if len(argv) > 2 else None
        sys.exit(0 if compare_board(argv[1], secs) else 1)
    if argv[0] == "check":
        sys.exit(0 if run_check() else 1)
    sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
