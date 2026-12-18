"""Render the gunman frames dumped by tests/tb_wnr00003_gunman.v.

    python tests/render_gunman.py [out_dir]

Reads tests/build/gunman_<scene>.txt (first line a header, then one character
per pixel, counts 80-453 by lines 16-261: . background, S score/cactus,
R rock, W light gunman, K dark gunman) and writes to out_dir (default
tests/build/render_gunman):

  gunmen.png      every scene's two gunmen, cropped to their windows and enlarged,
                  with the playfield left out
  frame_<scene>.png  the whole frame

Colours: light gunman parts use the rock grey and dark parts the cactus
black; background, cacti and rocks as in
render_system.py. A pixel is drawn 1 wide and a line 2 tall.

Which gunman parts are dark comes from WNR00004's DIM_BODY / DIM_FOOT gates,
applied in the testbench as a stand-in.
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "tests" / "build"


def level(volts: float) -> int:
    return max(0, min(255, round((volts - 2.0) / 0.9 * 255)))


GREY = {".": level(2.47), "S": level(2.27), "R": level(2.58)}
GREY["W"] = GREY["R"]        # light gunman parts: the rock colour
GREY["K"] = GREY["S"]        # dark gunman parts: the cactus colour
SCENES = ["stand_holster", "stand_up", "stand_level", "stand_down",
          "walk_frame0", "walk_frame1", "walk_frame2", "dead"]
SCALE = 6


def load(scene: str) -> tuple[str, np.ndarray, list[tuple[int, int]]]:
    """Header, pixels, and each gunman's window origin (H, V) in the frame."""
    lines = (BUILD / f"gunman_{scene}.txt").read_text().splitlines()
    header, rows, footer = lines[0].lstrip("# "), lines[1:-1], lines[-1].split()
    windows = [(int(footer[3]), int(footer[4])), (int(footer[6]), int(footer[7]))]
    return header, np.array([list(r) for r in rows]), windows


def to_image(chars: np.ndarray) -> Image.Image:
    lut = np.vectorize(GREY.get)
    img = Image.fromarray(lut(chars).astype(np.uint8))
    return img.resize((img.width, img.height * 2), Image.NEAREST)


def main() -> None:
    out = Path(sys.argv[1]) if len(sys.argv) > 1 else BUILD / "render_gunman"
    out.mkdir(parents=True, exist_ok=True)
    cell_w, cell_h = 40 * SCALE, 18 * 2 * SCALE
    sheet = Image.new("L", (cell_w * 2 * len(SCENES) // 2 + 40, (cell_h + 30) * 2 + 20), 255)
    draw = ImageDraw.Draw(sheet)
    for n, scene in enumerate(SCENES):
        header, chars, windows = load(scene)
        to_image(chars).save(out / f"frame_{scene}.png")
        x0 = (n % 4) * (cell_w * 2 + 10)
        y0 = (n // 4) * (cell_h + 30) + 15
        draw.text((x0, y0 - 13), header, fill=0)
        for k, (wh, wv) in enumerate(windows):
            # the gunman's 32 x 16 window with a 4-pixel, 1-line margin
            # (dumped frames start at count 80, line 16)
            x, y = wh - 80, wv - 16
            box = chars[max(y - 1, 0):y + 17, max(x - 4, 0):x + 36].copy()
            box[~np.isin(box, ["W", "K"])] = "."     # the gunman alone, no rocks or cacti
            crop = to_image(box).resize((box.shape[1] * SCALE, box.shape[0] * 2 * SCALE),
                                        Image.NEAREST)
            sheet.paste(crop, (x0 + k * cell_w, y0))
    sheet.save(out / "gunmen.png")
    print(f"wrote {out / 'gunmen.png'} and {len(SCENES)} frames")


if __name__ == "__main__":
    main()
