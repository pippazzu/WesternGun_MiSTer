"""Render the frames dumped by tests/tb_westerngun_core.v and compare the start
frame with the system test's.

    python tests/render_core.py [out_dir]

Reads tests/build/core_<scene>.txt (first line a header, then one character per
pixel, the core's 374 x 246 active picture: . background, S score/cactus,
R rock or light gunman, B bullet) and writes to out_dir (default
tests/build/render_core):

  frames.png         every scene, captioned with its header
  frame_<scene>.png  each scene alone, in the core's own greys
  gunmen.png         both gunmen of every scene, enlarged 8 times (the header
                     gives the first gunman pixel and the window's first line)
  start_vs_system.png  the core's start frame, the system test's, and their
                       differences in red

The comparison: tests/build/system_start.txt (tests/tb_wnr00004_system.v,
3 frames after its start pulse) against core_start.txt (2 frames after the
core's). The system dump marks gunman pixels W (light) and K (dark); the core
draws them in the rock and cactus greys, so W counts as R and K as S. Every
pixel must be equal; exit code 1 if any differs.

A pixel is drawn 1 wide and a line 2 tall, as in render_system.py.
"""
import re
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "tests" / "build"

# the core's greys (rtl/mister/westerngun_core.v, default: Lifted, 100 %)
GREY = {".": 146, "S": 0, "R": 180, "B": 255, "?": 128}


def load_chars(path: Path) -> tuple[str, np.ndarray]:
    lines = path.read_text().splitlines()
    header, rows = lines[0].lstrip("# "), lines[1:]
    return header, np.array([list(r) for r in rows])


def to_image(chars: np.ndarray) -> Image.Image:
    lut = np.zeros(256, np.uint8)
    for ch, g in GREY.items():
        lut[ord(ch)] = g
    pixels = lut[np.vectorize(ord)(chars).astype(np.uint8)]
    img = Image.fromarray(pixels)
    return img.resize((img.width, img.height * 2), Image.NEAREST)


def compare_start(out: Path) -> int:
    core_path, sys_path = BUILD / "core_start.txt", BUILD / "system_start.txt"
    if not sys_path.exists():
        print(f"no {sys_path.name}: run python tests/run_sim.py wnr00004_system first")
        return 1
    _, core = load_chars(core_path)
    _, system = load_chars(sys_path)
    if core.shape != system.shape:
        print(f"FAIL: core frame {core.shape}, system frame {system.shape}")
        return 1
    system_as_core = np.where(system == "W", "R", np.where(system == "K", "S", system))
    differ = core != system_as_core
    print(f"start frame: {differ.sum()} of {differ.size} pixels differ from the system test's "
          f"(the system frame has {np.isin(system, ['W', 'K']).sum()} gunman pixels)")
    a = np.array(to_image(core).convert("RGB"))
    b = np.array(to_image(system_as_core).convert("RGB"))
    d = b.copy()
    d[np.repeat(differ, 2, axis=0)] = (255, 0, 0)
    sheet = np.concatenate([a, np.full((a.shape[0], 8, 3), 255, np.uint8), b,
                            np.full((a.shape[0], 8, 3), 255, np.uint8), d], axis=1)
    Image.fromarray(sheet).save(out / "start_vs_system.png")
    if differ.any():
        print("FAIL: the core's start frame differs from the system test's")
        return 1
    print("PASS: the core's start frame equals the system test's")
    return 0


def gunmen_sheet(scenes: list[tuple[str, np.ndarray]], out: Path) -> None:
    """Both gunmen of each scene: 64 x 20 pixels around each, 8 times larger."""
    zoom, w, h, cap = 8, 64, 20, 14
    rows = [(header, chars, re.search(r"gunmen L=(-?\d+),(-?\d+) R=(-?\d+),(-?\d+)", header))
            for header, chars in scenes]
    rows = [(header, chars, [int(v) for v in m.groups()]) for header, chars, m in rows if m]
    rows = [row for row in rows if row[2][0] >= 0 or row[2][2] >= 0]      # scenes with a gunman
    if not rows:
        return
    sheet = Image.new("L", (2 * (w * zoom + 8), len(rows) * (h * 2 * zoom + cap + 8)), 255)
    draw = ImageDraw.Draw(sheet)
    for i, (header, chars, (lx, ly, rx, ry)) in enumerate(rows):
        y = i * (h * 2 * zoom + cap + 8)
        draw.text((0, y), header.split(" hits=")[0], fill=0)
        for j, (gx, gy) in enumerate(((lx, ly), (rx, ry))):
            if gx < 0:
                continue
            x0 = min(max(gx - 24, 0), chars.shape[1] - w)
            y0 = min(max(gy - 2, 0), chars.shape[0] - h)
            crop = to_image(chars[y0:y0 + h, x0:x0 + w])
            crop = crop.resize((w * zoom, h * 2 * zoom), Image.NEAREST)
            sheet.paste(crop, (j * (w * zoom + 8), y + cap))
    sheet.save(out / "gunmen.png")
    print(f"wrote {out / 'gunmen.png'}")


def main() -> int:
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else BUILD / "render_core"
    out.mkdir(parents=True, exist_ok=True)
    scenes = sorted(BUILD.glob("core_*.txt"), key=lambda p: p.stat().st_mtime)
    frames, loaded = [], []
    for p in scenes:
        header, chars = load_chars(p)
        loaded.append((header, chars))
        img = to_image(chars)
        img.save(out / f"frame_{p.stem.removeprefix('core_')}.png")
        frames.append((header, img))
    w, h = frames[0][1].size
    cols, cap = 2, 18
    sheet = Image.new("L", (cols * (w + 8), ((len(frames) + cols - 1) // cols) * (h + cap + 8)), 255)
    draw = ImageDraw.Draw(sheet)
    for i, (header, img) in enumerate(frames):
        x, y = (i % cols) * (w + 8), (i // cols) * (h + cap + 8)
        draw.text((x, y), header, fill=0)
        sheet.paste(img, (x, y + cap))
    sheet.save(out / "frames.png")
    print(f"wrote {out / 'frames.png'} and {len(frames)} frames")
    gunmen_sheet(loaded, out)
    return compare_start(out)


if __name__ == "__main__":
    sys.exit(main())
