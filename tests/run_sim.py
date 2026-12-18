"""Compile and run one comparison testbench with Icarus Verilog.

    python tests/run_sim.py wnr00002_timing [+vcd] [-DNAME ...]

Builds tests/tb_<name>.v with every module in rtl/, rtl/mister/ and tests/ref/
(tb_westerngun_emu also with the emu top, the framework's video modules and the
stand-ins in tests/mister_stub/; see FRAMEWORK). The PROM
drafts in prom_draft/*.bin are written as hex files into tests/build/, where
the simulation runs: one file a P-ROM for the testbenches, and the four
together as westerngun_proms.hex, the core's built-in images
(scripts/make_roms.py). Build output stays in tests/build/ (not committed).
Arguments starting with -D are passed to the compiler as defines, the others
to the simulator.

The simulator's output is printed. The exit code is 0 only if it prints PASS
and no FAIL line.
"""
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "tests" / "build"
sys.path.insert(0, str(ROOT / "scripts"))
import make_roms  # noqa: E402  (scripts/make_roms.py)


def tool(name: str) -> str:
    found = shutil.which(name)
    if found:
        return found
    for folder in (Path("C:/iverilog/bin"), Path("C:/Program Files/iverilog/bin")):
        exe = folder / f"{name}.exe"
        if exe.exists():
            return str(exe)
    sys.exit(f"{name} not found: install Icarus Verilog or put it on PATH")


# The emu-level testbench: mister/WesternGun.sv with the framework's own video
# path. sync_fix is defined in sys_top.v, which cannot be simulated whole: it
# is copied out of it, unchanged, into tests/build/. video_mixer.sv goes in
# through video_mixer_for_icarus() (below).
FRAMEWORK = {
    "westerngun_emu": [
        "mister/WesternGun.sv",
        "mister/sys/arcade_video.v",
        "mister/sys/video_freezer.sv",
        "mister/sys/gamma_corr.sv",
        "mister/sys/scandoubler.v",
        "tests/mister_stub/hq2x.v",
        "tests/mister_stub/hps_io.v",
        "tests/mister_stub/pll.v",
    ],
}


def extract_module(source: Path, name: str, target: Path) -> Path:
    text = source.read_text(encoding="utf-8", errors="replace")
    start = text.index(f"module {name}")
    end = text.index("endmodule", start) + len("endmodule")
    origin = source.relative_to(ROOT).as_posix()
    target.write_text(f"// copied from {origin}\n{text[start:end]}\n")
    return target


def video_mixer_for_icarus(target: Path) -> Path:
    """mister/sys/video_mixer.sv with one declaration moved, for Icarus only.

    video_mixer declares R_in, G_in and B_in inside the branches of an unnamed
    generate block and uses them after it. Quartus sees them there; Icarus
    scopes them to the block, makes 1-bit implicit nets of the later uses, and
    the picture comes out black. The copy declares the three wires once before
    the block (DWIDTH_SD wide, the width of both branches) and turns the
    branch declarations into assigns, which is what Quartus builds. Nothing
    else changes; it stops if the template's text is not as expected.
    """
    text = (ROOT / "mister/sys/video_mixer.sv").read_text(encoding="utf-8")
    decl = re.compile(r"wire \[[^\]]+\] ([RGB])_in\s*=")
    first = re.search(r"generate\s+if\(GAMMA && HALF_DEPTH\) begin", text)
    if first is None:
        sys.exit("video_mixer.sv: the generate block with R_in/G_in/B_in is not there")
    end = text.index("endgenerate", first.start())
    block = text[first.start():end]
    if len(decl.findall(block)) != 6:
        sys.exit("video_mixer.sv: expected six R_in/G_in/B_in declarations")
    block = decl.sub(lambda m: f"assign {m.group(1)}_in =", block)
    text = (text[:first.start()] + "wire [DWIDTH_SD:0] R_in, G_in, B_in;\n"
            + block + text[end:])
    target.write_text("// mister/sys/video_mixer.sv with R_in/G_in/B_in declared before their"
                      " generate block (tests/run_sim.py)\n" + text)
    return target


def write_prom_hex() -> None:
    for binary in sorted((ROOT / "prom_draft").glob("*.bin")):
        data = binary.read_bytes()
        (BUILD / f"{binary.stem}.hex").write_text("".join(f"{b:02x}\n" for b in data))
    make_roms.write_hex(BUILD / make_roms.HEX_NAME)


def main() -> None:
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    name = sys.argv[1]
    defines = [a for a in sys.argv[2:] if a.startswith("-D")]
    plusargs = [a for a in sys.argv[2:] if not a.startswith("-D")]
    sources = [ROOT / "tests" / f"tb_{name}.v"]
    sources += sorted((ROOT / "rtl").glob("*.v"))
    sources += sorted((ROOT / "rtl" / "mister").glob("*.v"))
    sources += sorted((ROOT / "tests" / "ref").glob("*.v"))

    BUILD.mkdir(parents=True, exist_ok=True)
    write_prom_hex()
    includes = []
    if name in FRAMEWORK:
        sources += [ROOT / f for f in FRAMEWORK[name]]
        sources.append(extract_module(ROOT / "mister/sys/sys_top.v", "sync_fix",
                                      BUILD / "sync_fix.v"))
        sources.append(video_mixer_for_icarus(BUILD / "video_mixer.sv"))
        includes = ["-I", str(ROOT / "mister")]
    image = BUILD / f"tb_{name}.vvp"
    subprocess.run(
        [tool("iverilog"), "-g2012", "-Wall", *defines, *includes, "-s", f"tb_{name}",
         "-o", str(image), *map(str, sources)],
        check=True,
    )
    result = subprocess.run(
        [tool("vvp"), "-n", str(image), *plusargs],
        cwd=BUILD, capture_output=True, text=True,
    )
    print(result.stdout, end="")
    print(result.stderr, end="", file=sys.stderr)
    lines = result.stdout.splitlines()
    sys.exit(0 if "PASS" in lines and not any(l.startswith("FAIL") for l in lines) else 1)


if __name__ == "__main__":
    main()
