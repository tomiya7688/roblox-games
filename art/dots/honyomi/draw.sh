#!/usr/bin/env bash
# Reproduces honyomi.json (editable 48x48 project) and honyomi.png (480x480, nearest-neighbour, transparent).
# 「ほんよみ」: a scholar ghost holding an OPEN book low on its belly.
# Soft, fluffy sheet: domed top, gently bulging sides (widest around the belly), billowy scalloped hem.
# One continuous dark outline, no legs, spikes or antennae.
# Two tiny rounded hand bumps on the sides hold the open book: two cream pages with a centre fold,
# text lines, and a rose cover rim. The book sits well below the face (thin round frames with clear lenses, small vertical dot eyes, small smile).
# Drawing goes through the dot_editor backend (PixelCommandAPI) in one process.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOT_EDITOR="${DOT_EDITOR:-/home/user/tomiya7688/dot_editor}"

cd "$HERE"
PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$DOT_EDITOR/src" python3 - "$HERE" <<'PY'
import math
import sys
from collections import deque
from pathlib import Path

from pixel_commands import PixelCommandAPI

out_dir = Path(sys.argv[1])
W = H = 48
CX = 24.0                     # symmetry axis (pixel-centre space)

# ---- palette (pale dusty blue ramp, dark 1px outline) --------------------
K = (30, 34, 54, 255)        # 1px dark outline / ink
S1 = (80, 98, 126, 255)      # deep shade (lower right)
S2 = (102, 122, 150, 255)    # shade
S3 = (130, 150, 176, 255)    # base dusty blue
S4 = (162, 180, 202, 255)    # light
S5 = (198, 212, 226, 255)    # highlight
LENS = (226, 238, 246, 255)  # glass fill
LENS_GLINT = (252, 255, 255, 255)
BC_D = (110, 62, 76, 255)    # book cover, lower rim (dark rose)
BC = (142, 88, 102, 255)     # book cover rim (muted rose)
PAGE = (240, 234, 216, 255)  # page (cream)
PAGE_D = (196, 184, 162, 255)  # centre fold shade
TEXT = (138, 128, 138, 255)  # text lines (muted mauve-grey)

# ---- silhouette (pixel centres are used for tests) -----------------------
DOME_TOP = 5.0               # top of the dome
DOME_CY = 16.0               # dome centre line; sides start here
R = 11.0                     # tube half-width at the top of the sides
BULGE = 1.2                  # how much the belly swells out past R (soft, curved sides)

def half_width(py):
    # widest around the belly (y ~ 28), easing back to R toward the hem
    t = min(1.0, max(0.0, (py - DOME_CY) / 24.0))
    return R + BULGE * math.sin(math.pi * t)

def hem_y(px):
    # billowy hem: rounded lobes (cos^2 keeps every bend smooth, no sharp points)
    dx = px - CX
    return 40.6 - 1.4 * (math.cos(math.pi * dx / 6.0) ** 2)

def sheet(px, py):
    if py < DOME_CY:
        if py < DOME_TOP:
            return False
        half = R * math.sqrt(max(0.0, 1.0 - ((DOME_CY - py) / R) ** 2))
        return abs(px - CX) <= half
    if abs(px - CX) > half_width(py):
        return False
    return py <= hem_y(px)

HAND_CY = 34.0
HANDS = ((CX - 12.0, HAND_CY), (CX + 12.0, HAND_CY))   # 12 and 36

def hand_bump(px, py):
    for cx, cy in HANDS:
        if ((px - cx) / 2.6) ** 2 + ((py - cy) / 2.6) ** 2 <= 1.0:
            return True
    return False

def nb(p):
    x, y = p
    return ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1))

MASK = {(x, y) for x in range(W) for y in range(H)
        if sheet(x + 0.5, y + 0.5) or hand_bump(x + 0.5, y + 0.5)}
BOUNDARY = {p for p in MASK if any(n not in MASK for n in nb(p))}

# distance from the silhouette edge (for the rounded rim shading)
DIST = {p: 1 for p in BOUNDARY}
q = deque(BOUNDARY)
while q:
    p = q.popleft()
    for n in nb(p):
        if n in MASK and n not in DIST:
            DIST[n] = DIST[p] + 1
            q.append(n)

# ---- open book (held low, in front of the belly) --------------------------
# Left page covers x 15..23, right page is its mirror (x 24..32 about CX=24).
# Pages fan out: the outer top edge rises and the outer bottom drops, so the
# spread reads as an open book with a centre fold, not a mouth.
def page_extent(x):
    u = (CX - (x + 0.5)) / 8.0          # 0 at the fold, 1 at the outer edge
    u = min(1.0, max(0.0, u))
    top = 29.5 - 2.4 * u                 # top edge of the page (continuous y)
    bottom = 36.0 + 1.0 * u              # bottom edge of the page
    return top, bottom

PAGES = set()
for x in range(16, 24):
    top, bottom = page_extent(x)
    for y in range(H):
        if top <= y + 0.5 < bottom:
            PAGES.add((x, y))
            PAGES.add((47 - x, y))      # mirror to the right page

# cover rim: one pixel around the pages (dilate by 1, 4-neighbour)
BOOK = set(PAGES)
for p in PAGES:
    for n in nb(p):
        BOOK.add(n)
BOOK &= MASK
BOOK_RIM = {p for p in BOOK if any(n not in BOOK for n in nb(p))}
COVER = BOOK - PAGES - BOOK_RIM

# thin round frames: one 8x7 lens template (1px dark ring), mirrored about x=23.5 for the other eye.
# Lenses are clear: the body colour shows through, with at most one tiny glint.
# Each eye is a small separate vertical dot (2 wide x 3 tall) centred inside its lens (E),
# so it is clearly smaller than the lens. A 2px bridge joins the frames.
LENS_ROWS = [
    ".KKKKKK.",
    "K......K",
    "KW.EE..K",
    "K..EE..K",
    "K..EE..K",
    "K......K",
    ".KKKKKK.",
]
FRAME = set()
GLINT = set()
EYES = set()
for ox in (15, 25):                       # left lens x15..22, right lens x25..32
    for r, row in enumerate(LENS_ROWS):
        for c, ch in enumerate(row):
            p = (ox + c, 17 + r)
            if ch == "K":
                FRAME.add(p)
            elif ch == "W":
                GLINT.add(p)
            elif ch == "E":
                EYES.add(p)
FRAME |= {(23, 18), (24, 18)}            # bridge

# small smile, below the lenses and well above the book
SMILE = {(21, 25), (22, 26), (23, 26), (24, 26), (25, 26), (26, 25)}

# text lines on each page (short lines, kept off the fold and the outer margin)
TEXT_PIX = set()
for y in (30, 32, 34):
    for x in range(17, 22):
        TEXT_PIX.add((x, y))
    for x in range(26, 31):
        TEXT_PIX.add((x, y))
TEXT_PIX = {p for p in TEXT_PIX if p in PAGES}
# shorter last line on each page so the text reads as writing
TEXT_PIX -= {(x, 34) for x in (20, 21)} | {(x, 34) for x in (27, 28, 29, 30)}

# ---- colour per pixel ----------------------------------------------------
def light(x, y):
    # rounded light from a spot upper left of centre: 1 (lit) .. -1 (shadowed)
    d = math.hypot((x + 0.5 - (CX - 4.0)) / R, (y + 0.5 - 12.0) / 19.0)
    return 1.0 - 0.8 * d

LEVELS = [(0.6, S5), (0.3, S4), (-0.05, S3), (-0.4, S2)]

def base_shade(x, y):
    v = light(x, y)
    c = S1
    for threshold, col in LEVELS:
        if v > threshold:
            c = col
            break
    return c

color = {}
for p in MASK:
    x, y = p
    if p in BOUNDARY:
        color[p] = K
        continue
    c = base_shade(x, y)
    # rounded rim: the second ring in is one step darker, so edges curve away
    if DIST.get(p, 9) == 2 and c in (S4, S5):
        c = S3
    elif DIST.get(p, 9) == 2 and c == S3:
        c = S2
    color[p] = c

# book: dark outline, rose cover rim (darker along the bottom), cream pages with fold and text
for p in BOOK_RIM:
    color[p] = K
for p in COVER:
    x, y = p
    color[p] = BC_D if y >= 36 else BC
for p in PAGES:
    x, y = p
    color[p] = PAGE
for p in PAGES:
    x, y = p
    if x in (23, 24):
        color[p] = PAGE_D               # centre fold
for p in TEXT_PIX:
    color[p] = TEXT

# glasses: clear lenses (body colour left as is), tiny glints, thin dark frame; eyes; smile
for p in GLINT:
    color[p] = LENS_GLINT
for p in FRAME:
    color[p] = K
for p in EYES:
    color[p] = K
for p in SMILE:
    color[p] = K

# ---- write the project ---------------------------------------------------
glyph = {K: "#", S1: "5", S2: "4", S3: "3", S4: "2", S5: "1",
         LENS: "g", LENS_GLINT: "w", BC_D: "d", BC: "b",
         PAGE: "p", PAGE_D: "q", TEXT: "t"}
for y in range(H):
    print("".join(glyph.get(color[(x, y)], "?") if (x, y) in color else "." for x in range(W)))

api = PixelCommandAPI.new(W, H, layered=False)
for (x, y), col in sorted(color.items(), key=lambda kv: (kv[0][1], kv[0][0])):
    api.paint(x, y, col)

out_json = out_dir / "honyomi.json"
out_png = out_dir / "honyomi.png"
api.save(out_json)
api.export_png(out_png, output_resolution=(480, 480))
print(f"wrote {out_json}")
print(f"wrote {out_png}")
PY
