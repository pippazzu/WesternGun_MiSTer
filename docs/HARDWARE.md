# Western Gun: the hardware

How the board works, as far as the core depends on it. The MiSTer side is in [MISTER_CORE.md](MISTER_CORE.md), the P-ROM method in [PROM_RECOVERY.md](PROM_RECOVERY.md).

## The four PROMs

All are 32×8 PROMs (82S123 / 6331 type), IC27–IC30 in the parts list.

| PROM | Address | Holds | Confidence |
|---|---|---|---|
| **C3 + D4** (`rocks_c3.bin`, `rocks_d4.bin`) | A0–A2 = 32V/64V/128V, A3–A4 = hit counter C4 QA/QB | Rock layout map: 4 layouts × 8 rows × 16 columns (H cell via 74150 on 32H–256H) | High |
| **C7** (`cactus_c7.bin`) | A0–A3 = 2V–16V, A4 = /CACTUS WINDOW | 00–0F cactus shape, 10–1F rock triangle (lopsided) | High |
| **N6** (`gunman_n6.bin`) | A0–A3 = gunman 1V–8V, A4 = hit | 00–0F standing body (hat, face, torso, trousers, back leg), 10–1F dead body | Standing: high (re-read 2026-12-12); dead: medium |

### Findings that the core needs

- **Timing:** 14.314 MHz crystal, pixel clock 7.157 MHz; 455 clocks per line (H-blank 0–79,
  H-sync counts 32–63), 262 lines (V-blank 0–15, V-sync lines 4–7). Traced and simulated:
  see `docs/TIMING.md`.
- **Right-half mirroring:** the C7 readout (74151 C8) selects on 4H/8H/16H XOR 256H, so cacti and
  rocks on the right half of the screen are drawn mirrored.
- **Rock layout order:** the hit counter (7493 C4, one count per kill, no reset) steps the layouts
  A → C → D → B, i.e. pages 0, 1, 2, 3. Derived from scores (each kill = +2 points to the winner).
- **Cactus positions** come from logic, not a PROM: C4 QC selects horizontal positions for three
  of the four cacti through 74157 A4; the fourth (row 3) never moves. Shot cacti are removed by latches.
- **Gunman:** N6 draws the still figure (4-pixel resolution): hat, face, torso, belt, trousers and
  the back leg. The mixer darkens its rows 1, 2 and 10 (hat and belt), and rows 7–9 for the
  right-hand player, so the two players have different vests. A dead gunman is drawn from N6 alone
  because the hit signal disables the 74154 (O5) feeding the diode matrix. The diode matrix
  (2-pixel resolution) draws the moving parts: the holster arm, the gun positions (G1–G3) with the
  black gun barrel and holster hand, the front leg, and the **boots, which are a walking
  animation** (foot path enabled on rows 14–15 via J7/K2; walking counter J5/K5/K6).

### Open questions

- **Facing convention for N6:** settled with the gunman simulation: the facing takes E,
  not /E, and the dead page was bit-reversed from the first draft. The standing page has pixel 0
  at the gunman's back, the hat on rows 1-2 and the torso on rows 7-10 (the mixer's dark rows).
  It was re-read from cabinet photos: an earlier draft held
  only the black parts and sat one column off the gun.
- **Assumed:** a PROM bit of 1 means "draw"; cells never seen on screen are stored empty.
- **Walking speed:** the walking clock (555 at J4, 4.7 kΩ and 15 kΩ) has a 47 µF capacitor on
  the schematic but 4.7 µF on the assembly drawing: 1.13 s or 0.113 s per walking frame. The
  gunman module takes it as the parameter `WALK_CAP_NF`: default 4.7 µF, which the real
  cabinet's walking speed confirms; 47 µF is the tested alternative.

## Regenerating the PROM images

```
cd prom_draft
python make_rocks.py
python make_cactus.py
python make_gunman.py
```

Each script's header documents the wiring and assumptions behind its data.
