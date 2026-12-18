"""Draft Western Gun rock PROMs (C3, D4), rebuilt from screenshots.

Address (both PROMs): A0..A2 = 32V,64V,128V (V cell 0-7), A3 = C4.QA, A4 = C4.QB
  (C4 = 7493 clocked by HIT3, one count per kill; C4.QC selects cactus set via A4 74157).
D3 74150 select A..D = 32H,64H,128H,256H (H cell 0-15):
  H cell 0-7  <- C3 B7..B0 (cell 0 = B7)
  H cell 8-15 <- D4 B7..B0 (cell 8 = B7)
74150 W is inverted -> /ROCKS WINDOW active low -> bit = 1 means rock (assumed).

Screen mapping (from H/V timing on WNR00002 + screenshots):
  H: 455 clocks/line (reset at 454), H-blank 0-79; screenshot column c -> H cell c+3
  V: 262 lines (reset at 261), V-blank 0-15;  screenshot row r -> V cell r+1
     (rock drawn in the lower 16 lines of its cell)
Page order from kill counts (score/2): A -> C -> D -> B -> A ...; the cactus set flips
between kill 12 and 13, which puts layout A at counter value 0 (QC/QB/QA = x00).
"""
import os
LAYOUTS = {  # screenshot (row, [cols]) -- rows 0-6, cols 0-11
 "A": {1:[3,8], 3:[2,7], 4:[5], 5:[0,3], 6:[9]},          # frames 3,5
 "C": {0:[4], 1:[1], 2:[3,7,10], 3:[4], 4:[9], 5:[1,6]},  # frame 6
 "D": {1:[2,9], 2:[3,7], 3:[5], 4:[2,8], 5:[0,5]},        # frames 7,10
 "B": {0:[2], 1:[4,8], 2:[9], 3:[3,7], 4:[1,5], 5:[9]},   # frames 4,8,9,11
}
PAGE = {"A":0, "C":1, "D":2, "B":3}
c3 = bytearray(32); d4 = bytearray(32)
for name, rows in LAYOUTS.items():
    for r, cols in rows.items():
        vc = r + 1
        addr = vc | (PAGE[name] << 3)
        for c in cols:
            hc = c + 3
            if hc < 8: c3[addr] |= 0x80 >> hc
            else:      d4[addr] |= 0x80 >> (hc - 8)
here = os.path.dirname(os.path.abspath(__file__))
open(os.path.join(here, "rocks_c3.bin"), "wb").write(c3)
open(os.path.join(here, "rocks_d4.bin"), "wb").write(d4)
with open(os.path.join(here, "rocks_map.txt"), "w") as f:
    for name, p in sorted(PAGE.items(), key=lambda kv: kv[1]):
        f.write(f"page {p} (layout {name})   H cell 0..15, '#' = rock\n")
        for vc in range(8):
            a = vc | (p << 3)
            bits = (c3[a] << 8) | d4[a]
            row = "".join("#" if bits & (0x8000 >> h) else "." for h in range(16))
            f.write(f"  V cell {vc}  addr {a:02X}  C3={c3[a]:02X} D4={d4[a]:02X}  {row}\n")
        f.write("\n")
print(open(os.path.join(here, "rocks_map.txt")).read())
