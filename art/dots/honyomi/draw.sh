#!/usr/bin/env bash
# Reproduces honyomi.json (editable 48x48 project) and honyomi.png (480x480, nearest-neighbour, transparent).
# 「ほんよみ」: a bookworm-like scholar ghost, not a worm or bug. Same tube-shaped sheet silhouette as the
# other ghosts (symmetric rounded dome, straight sides, gently wavy hem, one continuous dark outline).
# Two tiny rounded hand bumps sit on the sides and hold a small closed book in front of the body.
# Round wire glasses with dark dot eyes and a small mouth. Pale dusty-blue body; book has a muted rose cover.
# No legs, spikes or antennae. Drawing goes through the dot_editor backend (PixelCommandAPI) in one process.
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
BC_D = (110, 62, 76, 255)    # book cover, spine side (dark rose)
BC = (142, 88, 102, 255)     # book cover (muted rose)
BC_H = (170, 118, 128, 255)  # book cover highlight (top edge)
LABEL = (214, 178, 168, 255) # small cover label
PAGE = (236, 230, 212, 255)  # page edge (cream)
PAGE_D = (208, 200, 180, 255)

# ---- silhouette (pixel centres are used for tests) -----------------------
DOME_TOP = 5.0               # top of the dome
DOME_CY = 16.0               # dome centre line; sides start here
R = 11.0                     # tube half-width (straight sides)

def hem_y(px):
    # gently wavy hem: about two soft undulations across the body
    return 40.3 + 1.3 * math.sin(0.5 * (px - CX) + 0.6)

def sheet(px, py):
    if abs(px - CX) > R:
        return False
    if py < DOME_CY:
        if py < DOME_TOP:
            return False
        half = R * math.sqrt(max(0.0, 1.0 - ((DOME_CY - py) / R) ** 2))
        return abs(px - CX) <= half
    return py <= hem_y(px)

def hand_bump(px, py):
    # tiny rounded hand bumps on each side, merged into the silhouette
    for cx in (14.0, 34.0):
        if ((px - cx) / 2.4) ** 2 + ((py - 30.0) / 2.4) ** 2 <= 1.0:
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

# ---- book (closed, held in front), glasses, face --------------------------
BOOK_BOX = {(x, y) for x in range(16, 32) for y in range(27, 34)}
BOOK = BOOK_BOX & MASK
BOOK_RIM = {p for p in BOOK if any(n not in BOOK for n in nb(p))}

# round wire glasses: one 7x6 lens template, mirrored for the other eye, with a 2px bridge
LENS_ROWS = [
    ".KKKKK.",
    "KWGGGGK",
    "KGGKGGK",
    "KGGKGGK",
    "KGGGGGK",
    ".KKKKK.",
]
FRAME = set()
GLASS = set()
GLINT = set()
EYES = set()
for ox in (16, 25):                       # left lens x16..22, right lens x25..31
    for r, row in enumerate(LENS_ROWS):
        for c, ch in enumerate(row):
            p = (ox + c, 17 + r)
            if ch == "K":
                FRAME.add(p)
            elif ch == "G":
                GLASS.add(p)
            elif ch == "W":
                GLINT.add(p)
            if ch == "K" and False:
                pass
    EYES |= {(ox + 3, 19), (ox + 3, 20)}
FRAME |= {(23, 18), (24, 18)}            # bridge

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

# book: rose cover, dark spine on the left, cream page edge on the right, small label
for p in BOOK:
    if p in BOOK_RIM:
        color[p] = K
        continue
    x, y = p
    if x in (17, 18):
        color[p] = BC_D
    elif x == 30:
        color[p] = PAGE if y % 2 == 0 else PAGE_D
    elif y == 28:
        color[p] = BC_H
    else:
        color[p] = BC
for x in range(21, 27):
    for y in (30, 31):
        if (x, y) in BOOK and (x, y) not in BOOK_RIM:
            color[(x, y)] = LABEL

# glasses: lens glass, glints, dark frame; eyes
for p in GLASS:
    color[p] = LENS
for p in GLINT:
    color[p] = LENS_GLINT
for p in FRAME:
    color[p] = K
for p in EYES:
    color[p] = K

# ---- write the project ---------------------------------------------------
glyph = {K: "#", S1: "5", S2: "4", S3: "3", S4: "2", S5: "1",
         LENS: "g", LENS_GLINT: "w", BC_D: "d", BC: "b", BC_H: "h",
         LABEL: "l", PAGE: "p", PAGE_D: "q"}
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
