#!/usr/bin/env bash
# Reproduces kakurenbo.json (editable 48x48 project) and kakurenbo.png (480x480, nearest-neighbour, transparent).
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

# ---- palette -------------------------------------------------------------
K = (34, 28, 52, 255)          # 1px dark outline
L1 = (100, 80, 150, 255)       # lavender deep shade
L2 = (138, 116, 192, 255)      # lavender shade
L3 = (170, 150, 218, 255)      # lavender base
L4 = (198, 184, 234, 255)      # lavender light
L5 = (230, 220, 250, 255)      # lavender highlight
H1 = (56, 46, 90, 255)         # hood deep plum
H2 = (80, 68, 122, 255)        # hood shade
H3 = (106, 92, 150, 255)       # hood base
H4 = (132, 118, 176, 255)      # hood light
PA = (74, 104, 116, 255)       # teal-grey patch
PB = (118, 90, 130, 255)       # mauve patch
ST = (178, 172, 194, 255)      # stitch thread
OPEN = (24, 18, 38, 255)       # hood interior
HALO = (88, 124, 50, 255)      # dim eye glow
EYE = (186, 240, 72, 255)      # yellow-green eye
CORE = (240, 255, 176, 255)    # eye glint

# ---- silhouette ----------------------------------------------------------
def hood(x, y):
    """Hood: rounded dome, slightly peaked toward the back-top, with a skirt that
    droops to points at the sides and dips in the middle (the hem)."""
    px, py = x + 0.5, y + 0.5
    # dome leans a bit to the left for a cloth-hood silhouette
    dome = ((px - 23.5) / 13.5) ** 2 + ((py - 18.5) / 12.8) ** 2 <= 1.0
    if py <= 18.5:
        return dome
    if abs(px - 24) > 14.0:
        return False
    hem = 27.0 - 4.0 * (abs(px - 24) / 14.0) ** 2
    return py <= hem

def body(x, y):
    px, py = x + 0.5, y + 0.5
    if py < 24 or py > 34:
        return False
    half = 13.5 - (py - 24) * 0.3
    return abs(px - 24) <= half

def tail(x, y):
    px, py = x + 0.5, y + 0.5
    if py < 32 or py > 46.5:
        return False
    if py <= 38:
        half = 10.5 - max(0.0, py - 36) * 0.15
        return abs(px - 24) <= half
    # three tapering wisps that come to a point: (tip x, tip y)
    for tx, ty in ((17.5, 45.5), (24.5, 46.5), (31.5, 45.5)):
        if py > ty:
            continue
        w = 3.2 * (ty - py) / (ty - 38.0) + 0.6
        if abs(px - tx) <= w:
            return True
    return False

def hands(x, y):
    # hands wrap the hood's hem: a palm on each side, with a fingertip under it
    left = (8 <= x <= 10 and 25 <= y <= 27) or (x in (8, 10) and y == 28)
    right = (37 <= x <= 39 and 25 <= y <= 27) or (x in (37, 39) and y == 28)
    return left or right

HANDS = {(x, y) for x in range(W) for y in range(H) if hands(x, y)}
HOOD = {(x, y) for x in range(W) for y in range(H) if hood(x, y)}
BODY = {(x, y) for x in range(W) for y in range(H) if body(x, y) or tail(x, y)}
MASK = HOOD | BODY | HANDS

def nb(p):
    x, y = p
    return ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1))

BOUNDARY = {p for p in MASK if any(n not in MASK for n in nb(p))}

# inner distance from the silhouette edge, for rounded shading
DIST = {p: 1 for p in BOUNDARY}
q = deque(BOUNDARY)
while q:
    p = q.popleft()
    for n in nb(p):
        if n in MASK and n not in DIST:
            DIST[n] = DIST[p] + 1
            q.append(n)

api = PixelCommandAPI.new(W, H, layered=False)

# 1) outline the whole silhouette
for p in BOUNDARY:
    api.paint(p[0], p[1], K)

# 2) lavender body: radial (rounded) shading from a light near the upper-left
LX, LY, LR = 20.0, 28.0, 17.0   # light centre and falloff radius
for p in (BODY | HANDS) - HOOD - BOUNDARY:
    x, y = p
    r = math.hypot(x + 0.5 - LX, (y + 0.5 - LY) * 1.1) / LR   # 0 near light, ~1 far
    d = DIST.get(p, 9)
    lower_right = (x - 24) + (y - 30) > 4
    if r < 0.45 and d >= 3:
        col = L5
    elif r < 0.7 and d >= 2:
        col = L4
    elif r < 0.95:
        col = L3
    elif lower_right or d <= 2:
        col = L1
    else:
        col = L2
    if p in HANDS and p not in BODY:
        col = L4 if r < 0.8 else L3
    api.paint(x, y, col)

# 3) hood: plum cloth, radial shading from its own light
HX, HY, HR = 19.0, 12.0, 15.0
for p in HOOD - BOUNDARY:
    x, y = p
    r = math.hypot(x + 0.5 - HX, (y + 0.5 - HY) * 1.1) / HR
    d = DIST.get(p, 9)
    if r < 0.4 and d >= 3:
        col = H4
    elif r < 0.75:
        col = H3
    elif r < 1.0 or d <= 2:
        col = H2
    else:
        col = H1
    api.paint(x, y, col)

# 4) patched cloth: small squares with a stitched rim (alternating thread pixels)
def rect(x0, y0, x1, y1):
    return {(x, y) for x in range(x0, x1 + 1) for y in range(y0, y1 + 1)}

PATCHES = [(rect(11, 10, 16, 14), PA), (rect(30, 9, 35, 12), PB), (rect(33, 17, 35, 19), PA)]
for cells, col in PATCHES:
    rim = {p for p in cells if any(n not in cells for n in nb(p))}
    for (x, y) in cells:
        if (x, y) not in HOOD or (x, y) in BOUNDARY:
            continue
        if (x, y) in rim:
            api.paint(x, y, ST if (x + y) % 2 == 0 else col)
        else:
            api.paint(x, y, col)

# hem seam: a dark line where the hood's hem meets the lavender body
for p in HOOD - BOUNDARY:
    below = (p[0], p[1] + 1)
    if below in BODY and below not in HOOD:
        api.paint(p[0], p[1], K)

# hood fold: a soft crease running from the crown down toward the opening
CREASE = [(29, 8), (30, 9), (31, 10), (31, 11), (32, 12), (32, 13), (33, 14), (33, 15)]
for (x, y) in CREASE:
    if (x, y) in HOOD and (x, y) not in BOUNDARY:
        api.paint(x, y, H1)

# 5) hood opening with two glowing eyes peeking out
OPENING = {(x, y) for x in range(18, 31) for y in range(15, 25)
           if ((x + 0.5 - 24.0) / 6.0) ** 2 + ((y + 0.5 - 19.5) / 4.4) ** 2 <= 1.0}
for (x, y) in OPENING & HOOD:
    api.paint(x, y, OPEN)

EYES = [rect(20, 17, 21, 20), rect(26, 17, 27, 20)]
for eye in EYES:
    for (x, y) in eye:
        for n in nb((x, y)):
            if n in OPENING and n not in eye:
                api.paint(n[0], n[1], HALO)
for eye in EYES:
    for (x, y) in eye:
        api.paint(x, y, EYE)
    top = min(eye, key=lambda p: (p[1], p[0]))
    api.paint(top[0], top[1], CORE)

# 6) hands: lavender fingers holding the hood's lower edge, drawn on top
for (x, y) in HANDS - BOUNDARY:
    api.paint(x, y, L4 if (x, y) not in BODY else L3)

out_json = out_dir / "kakurenbo.json"
out_png = out_dir / "kakurenbo.png"
api.save(out_json)
api.export_png(out_png, output_resolution=(480, 480))
print(f"wrote {out_json}")
print(f"wrote {out_png}")
PY
