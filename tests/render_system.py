"""Render the frames dumped by tests/tb_wnr00004_system.v.

    python tests/render_system.py [out_dir]

Reads tests/build/system_<scene>.txt (first line a header, then one character
per pixel, counts 80-453 by lines 16-261: . background, S score/cactus,
R rock, B bullet, W light gunman, K dark gunman) and writes to out_dir
(default tests/build/render_system):

  frames.png         every scene, captioned with its header
  frame_<scene>.png  each scene alone

Colours: background, score/cactus, rock and bullet are the WNR00004 mixer's
node voltages for those pictures (2.47, 2.27, 2.58 and 2.89 V, from the drawn
resistors with V_OH = 3.4 V and V_OL = 0.2 V), stretched from 2.0-2.9 V to
0-255. Gunmen: light parts
in the rock grey, dark parts in the cactus black. A pixel is drawn 1 wide and
a line 2 tall.
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "tests" / "build"


def level(volts: float) -> int:
    return max(0, min(255, round((volts - 2.0) / 0.9 * 255)))


GREY = {".": level(2.47), "S": level(2.27), "R": level(2.58), "B": level(2.89)}
GREY["W"] = GREY["R"]        # light gunman parts: the rock colour
GREY["K"] = GREY["S"]        # dark gunman parts: the cactus colour


def load(path: Path) -> tuple[str, Image.Image]:
    lines = path.read_text().splitlines()
    header, rows = lines[0].lstrip("# "), lines[1:]
    lut = np.zeros(256, np.uint8)
    for ch, g in GREY.items():
        lut[ord(ch)] = g
    pixels = lut[np.array([[ord(c) for c in row] for row in rows], np.uint8)]
    img = Image.fromarray(pixels)
    return header, img.resize((img.width, img.height * 2), Image.NEAREST)


def main() -> None:
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else BUILD / "render_system"
    out.mkdir(parents=True, exist_ok=True)
    scenes = sorted(BUILD.glob("system_*.txt"), key=lambda p: p.stat().st_mtime)
    frames = [(p.stem.removeprefix("system_"), *load(p)) for p in scenes]
    for name, _, img in frames:
        img.save(out / f"frame_{name}.png")
    cols = 2
    w, h = frames[0][2].size
    cap = 18
    sheet = Image.new("L", (cols * (w + 8), ((len(frames) + cols - 1) // cols) * (h + cap + 8)), 255)
    draw = ImageDraw.Draw(sheet)
    for i, (name, header, img) in enumerate(frames):
        x, y = (i % cols) * (w + 8), (i // cols) * (h + cap + 8)
        draw.text((x, y), header, fill=0)
        sheet.paste(img, (x, y + cap))
    sheet.save(out / "frames.png")
    print(f"wrote {out / 'frames.png'} and {len(frames)} frames")


if __name__ == "__main__":
    main()
