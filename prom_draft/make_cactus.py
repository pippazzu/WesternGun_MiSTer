"""Draft Western Gun C7 PROM (cactus + rock shapes), rebuilt from screenshots.

C7 address: A0..A3 = 2V,4V,8V,16V (2-line rows within a 32-line V cell), A4 = /CACTUS WINDOW.
  A4 = 0 (inside cactus window) -> addresses 00-0F = cactus, 16 rows x 2 lines = 32 lines
  A4 = 1 (outside)              -> addresses 10-1F = rock triangle (read in the rock window)
C8 74151: D0..D7 = C7 B0..B7, select A,B,C = 4H^256H, 8H^256H, 16H^256H.
  So each bit is 4 pixels wide and pixel p (0 = left) within a 32-pixel H cell = bit p.
  On the right half of the screen (256H = 1) the order is reversed -> shapes appear mirrored.
C8 output W (inverted) = /CACTUS & ROCKS -> bit = 1 draws the pixel.
"""
import os
CACTUS = [  # left-half orientation, pixel 0 first; one string per 2-line row
 "...#....", "...#....",
 ".#.#....", ".#.#....", ".#.#....",
 ".#.#.#..",
 ".###.#..", ".###.#..",
 "...###..", "...###..",
 "...#....", "...#....", "...#....", "...#....", "...#....", "...#....",
]
ROCK = ["........"] * 8 + [  # lopsided: measured separately on left-half and right-half rocks
 "...#....",
 "...##...",
 "..###...",
 "..####..", "..####..",
 ".######.",
 ".#######",
 "########",
]
def byte(s): return sum(1 << p for p, ch in enumerate(s) if ch == "#")
data = bytes(byte(s) for s in CACTUS + ROCK)
assert len(data) == 32
here = os.path.dirname(os.path.abspath(__file__))
open(os.path.join(here, "cactus_c7.bin"), "wb").write(data)
with open(os.path.join(here, "cactus_map.txt"), "w") as f:
    for a, b in enumerate(data):
        if a in (0, 16): f.write(("cactus (A4=0)" if a == 0 else "\nrock (A4=1)") + "   bit0 (left) .. bit7\n")
        f.write(f"  addr {a:02X}  {b:02X}  " + "".join("#" if b >> p & 1 else "." for p in range(8)) + "\n")
print(open(os.path.join(here, "cactus_map.txt")).read())
