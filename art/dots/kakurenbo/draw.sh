#!/usr/bin/env bash
# Reproduces kakurenbo.json (editable 48x48 project) and kakurenbo.png (480x480, nearest-neighbour, transparent).
# Design: classic floating bedsheet ghost. One lavender sheet silhouette: pointed drooping hood tip,
# rounded dome, straight-flaring sides, broad gently waving hem. Shaded hood opening with two eyes,
# one stitched square patch inside the hood cloth, two small mitten hands at the hood edge.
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

# ---- palette (lavender ramp, dark 1px outline) ---------------------------
K = (34, 28, 52, 255)        # 1px dark outline
S1 = (92, 74, 146, 255)      # deep shade (lower right)
S2 = (124, 104, 182, 255)    # shade
S3 = (156, 138, 212, 255)    # base lavender
S4 = (186, 172, 230, 255)    # light
S5 = (218, 208, 246, 255)    # highlight
ST = (206, 198, 232, 255)    # stitch thread
OPEN = (26, 20, 42, 255)     # hood shadow / opening
HALO = (84, 118, 52, 255)    # dim eye glow in the shadow
EYE = (180, 236, 70, 255)    # yellow-green eye
CORE = (236, 255, 170, 255)  # eye glint

def in_tri(px, py, a, b, c):
    def s(p1, p2, p3):
        return (p1[0]-p3[0])*(p2[1]-p3[1]) - (p2[0]-p3[0])*(p1[1]-p3[1])
    d1, d2, d3 = s((px, py), a, b), s((px, py), b, c), s((px, py), c, a)
    neg = d1 < 0 or d2 < 0 or d3 < 0
    pos = d1 > 0 or d2 > 0 or d3 > 0
    return not (neg and pos)

# ---- silhouette (pixel centres are used for tests) -----------------------
def hem_y(px):
    # broad hem that waves gently: about three soft undulations
    return 40.5 + 2.0 * math.sin(0.45 * (px - 24.0) + 0.8)

def half_width(py):
    # sides are straight at the shoulders and flare slightly toward the hem
    return 11.0 + max(0.0, py - 19.0) * 0.22

def in_poly(px, py, poly):
    inside = False
    n = len(poly)
    for i in range(n):
        x1, y1 = poly[i]
        x2, y2 = poly[(i + 1) % n]
        if (y1 > py) != (y2 > py):
            if px < (x2 - x1) * (py - y1) / (y2 - y1) + x1:
                inside = not inside
    return inside

# hood outline: a smooth dome whose top-left runs out into a pointed tip that droops
HOOD_POLY = [(5.0, 13.5), (8.5, 9.0), (13.0, 6.5), (18.0, 5.8), (24.0, 5.8), (29.0, 6.6),
             (33.0, 9.5), (35.5, 13.5), (35.2, 18.6), (13.0, 18.6), (8.0, 16.0)]

def sheet(px, py):
    if py <= 18.6 and in_poly(px, py, HOOD_POLY):
        return True
    # body: sheet sides down to the wavy hem
    if 17.5 < py <= hem_y(px) and abs(px - 24.0) <= half_width(py):
        return True
    return False

def hands(x, y):
    # small mittens at the hood edge, each attached to the side of the sheet
    left = 8 <= x <= 11 and 24 <= y <= 27 and (x, y) not in {(8, 24), (8, 27), (11, 24), (11, 27)}
    right = 36 <= x <= 39 and 24 <= y <= 27 and (x, y) not in {(36, 24), (36, 27), (39, 24), (39, 27)}
    return left or right

def nb(p):
    x, y = p
    return ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1))

MASK = {(x, y) for x in range(W) for y in range(H)
        if sheet(x + 0.5, y + 0.5) or hands(x, y)}
BOUNDARY = {p for p in MASK if any(n not in MASK for n in nb(p))}

# inner distance from the silhouette edge (for rim shading)
DIST = {p: 1 for p in BOUNDARY}
q = deque(BOUNDARY)
while q:
    p = q.popleft()
    for n in nb(p):
        if n in MASK and n not in DIST:
            DIST[n] = DIST[p] + 1
            q.append(n)

# ---- face opening, eyes, patch ------------------------------------------
OPENING = {(x, y) for x in range(18, 31) for y in range(13, 24)
           if ((x + 0.5 - 24.0) / 6.0) ** 2 + ((y + 0.5 - 18.5) / 4.6) ** 2 <= 1.0} & MASK
EYES = [{(x, y) for x in (20, 21) for y in (17, 18, 19)},
        {(x, y) for x in (26, 27) for y in (17, 18, 19)}]
PATCH = {(x, y) for x in range(27, 31) for y in range(10, 14)}
PATCH_RIM = {p for p in PATCH if any(n not in PATCH for n in nb(p))}

# ---- colour per pixel ----------------------------------------------------
color = {}
LX, LY = 18.0, 10.0   # light source, upper left
for p in MASK:
    if p in BOUNDARY:
        color[p] = K
        continue
    x, y = p
    d = math.hypot(x + 0.5 - LX, y + 0.5 - LY)
    if d < 9.0:
        c = S5
    elif d < 14.0:
        c = S4
    elif d < 20.0:
        c = S3
    else:
        c = S2
    # lower-right shade, and the hem band
    if (x - 24) * 0.5 + (y - 30) > 9:
        c = S1
    if DIST.get(p, 9) <= 2 and y >= 36:
        c = S2 if c in (S3, S4, S5) else c
    color[p] = c

# hands are a little lighter than the sheet
for p in MASK:
    if hands(*p) and p not in BOUNDARY:
        color[p] = S4

# patch: lavender square with a stitched rim
for p in PATCH:
    if p in BOUNDARY:
        continue
    color[p] = ST if (p in PATCH_RIM and (p[0] + p[1]) % 2 == 0) else S2

# hood opening: shadow, then the eyes and their glow
for p in OPENING:
    color[p] = OPEN
for eye in EYES:
    for p in eye:
        for n in nb(p):
            if n in OPENING and n not in eye:
                color[n] = HALO
for eye in EYES:
    for p in eye:
        color[p] = EYE
    top = min(eye, key=lambda p: (p[1], p[0]))
    color[top] = CORE

# ---- write the project ---------------------------------------------------
# ASCII preview (for quick iteration; not part of the output)
glyph = {K: "#", S1: "5", S2: "4", S3: "3", S4: "2", S5: "1", ST: "s",
         OPEN: "o", HALO: "h", EYE: "E", CORE: "c"}
for y in range(H):
    print("".join(glyph.get(color[(x, y)], "?") if (x, y) in color else "." for x in range(W)))

api = PixelCommandAPI.new(W, H, layered=False)
for (x, y), col in sorted(color.items(), key=lambda kv: (kv[0][1], kv[0][0])):
    api.paint(x, y, col)

out_json = out_dir / "kakurenbo.json"
out_png = out_dir / "kakurenbo.png"
api.save(out_json)
api.export_png(out_png, output_resolution=(480, 480))
print(f"wrote {out_json}")
print(f"wrote {out_png}")
PY
