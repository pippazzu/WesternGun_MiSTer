# P-ROM recovery

Western Gun's four 32×8 P-ROMs (IC27–IC30: rocks C3 and D4, cactus C7, gunman N6) have never
been dumped. The images in `prom_draft/` were rebuilt from photos and video frames of real
cabinets, then checked by rendering them back over those frames. This page records how, so the
data can be re-checked. The photos themselves are not in this repository.

`prom_draft/make_*.py` regenerate every `.bin` and `_map.txt`; each header documents the wiring
and the assumptions. Edit the string tables there, never the `.bin` files directly.

## How the data was derived

- **Screen ↔ hardware mapping:** 455×262 timing; H-blank 0–79, V-blank 0–15. In the full-screen
  photos used: 1 H pixel ≈ 1.7375 image px, 1 line ≈ 2 px;
  screen column c → H cell c+3, screen row r → V cell r+1.
- **Rock layout order** came from the scores: each kill gives the winner +2 points, so kills =
  total ÷ 2. Frames 5→6→7→8→3 are one game (kills 9–13) and show layouts A→C→D→B→A. The cactus
  set flips between kills 12 and 13 (hit-counter bit QC), which puts layout A at counter value 0.
- **Shapes** were sampled on the PROM grid (4-pixel bits). Mirroring matters: the right half of
  the screen is drawn mirrored (256H XOR), so samples from the two halves must be split before
  averaging.
- **N6 split** (still figure vs diode matrix). The first reading came from the dead gunman: the hit
  signal disables the matrix decoder, and the dead gunman is all black, so N6 was taken to hold
  only the black parts. That was wrong (mistake 5 below): N6 holds the whole still figure, and
  the mixer makes some of its rows dark.
- **N6 standing** was read from 14 gunmen in seven full-screen photos, each
  sampled on the game's pixel grid with the hat brim as the anchor (`prom_draft/make_gunman.py`).
  The matrix-drawn gun, front leg and boots land on that grid exactly where the HDL draws them,
  which fixes the columns. **N6 dead** was measured from two frames of *TV Game Museum* vol. 1
  (a wide shot and a close-up). The two frames are mirror images of each other, probably different
  players.

## Mistakes made along the way

1. **Averaged across mirrored halves.** The rock came out as a symmetric pyramid; the real one is
   lopsided. Always split samples by screen half.
2. **Mis-scaled comparison render.** A render was stretched about 8% against its screenshot, which
   made the dead gunman's feet look one pixel too long. I then wrongly trimmed real data. When
   comparing, render on the exact measuring grid and crop (see how `gmcmp2` worked: same x0, bit
   width and line pitch as the measurement).
3. **Trusted the museum diagram over the screen.** The diagram is stylised, and its boots are one
   frozen walking frame. Screenshots win when they disagree.
4. **Treated animated parts as PROM data.** The boots are a walking animation drawn by the diode
   matrix on rows 14–15, not N6. Expect the same for anything that differs between frames.
5. **Left the white parts to the diode matrix without checking the trace.** The matrix has no
   diodes for the face or the trousers, so the first MiSTer build drew gunmen without them, and
   bullets passed through. The same draft also sat one column off the gun, because it
   was not mirrored when the facing was settled. Check a draft against the parts the circuit
   draws, on the pixel grid.

The facing convention, once an open question, was settled by the gunman simulation: see
`docs/GUNMAN_LOGIC.md` and the main README.
