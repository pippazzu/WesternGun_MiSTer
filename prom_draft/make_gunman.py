"""Draft Western Gun N6 PROM (gunman body), rebuilt from the TV Game Museum diagram.

N6 address: A0..A3 = gunman line counter 1V..8V (O6 74157 picks L or R gunman) -> 16 rows, 1 scanline each.
            A4 = K6 4Y = hit state of the gunman being drawn -> 00-0F standing, 10-1F hit/dead.
N7 74151: D7..D0 = N6 B0..B7 (reversed), select A,B,C = 4HC,8HC,16HC
          (gunman H counter XOR facing, via M6/M2/O1) -> 8 columns of 4 pixels, pixel p = bit (7-p).
When hit, the same signal disables the 74154 (O5) that drives the diode matrix, so a dead gunman
is drawn from N6 alone.

Standing page: N6 holds the whole still figure: hat, face, torso, trousers and the back leg. The
diode and gun matrices add only the moving parts (holster arm, gun, front leg, boots). N6 does not
say which pixels are dark: WNR00004's mixer darkens body pixels on gunman rows 1, 2 and 10, and on
rows 7-9 for the right player, so the hat and belt are black on both gunmen, the right gunman's
torso is black, and the face, the left gunman's torso and the trousers are white.

Read from 14 gunmen in seven full-screen cabinet photos, each sampled on the game's
pixel grid with the hat brim as the anchor. The eight clean ones agree on every
cell; the others are torn by interlace or stand on a rock. The parts the matrices draw (gun in
its three poses, front leg and boots in walking frames 0 and 2) land on the same grid exactly
where rtl/wnr00003_gunman.v draws them, which fixes the columns: the hat crown is pixels 8-19.

The draft before this one held only the black parts (hat and torso), on the reading that the
matrix drew the white ones; the trace has no diodes for them. It was also one column (4 pixels)
too far from the gun: it was not mirrored when the facing was settled (FACE_FROM_E = 1). On the
MiSTer the gunmen showed as a hat and a torso with no face or trousers, and bullets passed
through the missing parts.

ASSUMPTIONS (to check):
- Pixel 0 is the back of the gunman: column 0 is drawn first on a gunman facing right.
- Hit page measured from two screenshots; both agree once drawn at the same scale.
"""
import os
STANDING = [  # pixel 0 first, one string per scanline; '#' = body pixel (4 px wide)
 "........",  # 0
 "..###...",  # 1 hat crown (dark)
 ".#####..",  # 2 brim (dark)
 "..###...",  # 3 face
 "..##....",  # 4 face, open at the front
 "..###...",  # 5 face
 "...#....",  # 6 neck
 "..###...",  # 7 torso (right player: vest, dark)
 "..###...",  # 8
 "..###...",  # 9
 "..###...",  # 10 belt (dark on both players)
 ".####...",  # 11 trousers
 ".##.....",  # 12 back leg; the front leg is the diode matrix's (columns 8-9, or 10-11 in frame 2)
 "..#.....",  # 13 back leg
 "........",  # 14 boots: drawn by the animated diode matrix (foot path, rows 14-15), not N6
 "........",  # 15
]
# Rows: the mixer's dark rows (1, 2, 10; 7-9 for the right player) are the hat, the belt and the
# right gunman's vest, as seen on real cabinets.
DEAD = [  # the right-hand player as it falls: mirrored against the first draft (see below)
 "....###.",  # 0 hat crown (hat lies off to one side)
 "...#####",  # 1 brim
 "........",  # 2
 "........",  # 3
 "........",  # 4
 "..###...",  # 5
 "....#...",  # 6
 "..#.#.##",  # 7
 "#####.##",  # 8
 "#.######",  # 9   feet: the lone pixel at the start of rows 9 and 12
 "..######",  # 10
 "#####.##",  # 11
 "#.###.##",  # 12
 "........",  # 13
 "........",  # 14
 "........",  # 15
]
# Measured from two TV Game Museum frames: the wide shot (05:54) gives the whole figure; the
# close-up (07:11) gives sharper rows but a cactus covers two of its columns. The two frames mirror
# each other, so which way the page is stored was a guess. The gunman simulation settled
# it: with the facing that makes standing gunmen face the right way (the gun is drawn by the diode
# matrix, so only the facing can turn it), the first draft drew dead gunmen backwards, and the
# dead gunmen were already right before. So this page is the first draft bit-reversed.
def byte(s): return sum(1 << (7 - p) for p, ch in enumerate(s) if ch == "#")
data = bytes(byte(s) for s in STANDING + DEAD)
here = os.path.dirname(os.path.abspath(__file__))
open(os.path.join(here, "gunman_n6.bin"), "wb").write(data)
with open(os.path.join(here, "gunman_map.txt"), "w") as f:
    for a, b in enumerate(data):
        if a in (0, 16): f.write(("standing (A4=0)" if a == 0 else "\nhit/dead (A4=1)") + "   pixel 0 (left) .. 7\n")
        f.write(f"  addr {a:02X}  {b:02X}  " + "".join("#" if b >> (7 - p) & 1 else "." for p in range(8)) + "\n")
print(open(os.path.join(here, "gunman_map.txt")).read())
