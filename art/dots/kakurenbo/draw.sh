#!/usr/bin/env bash
# Reproduces kakurenbo.json (editable 48x48 project) and kakurenbo.png (480x480, nearest-neighbour, transparent).
# Design: simple tube-shaped sheet ghost. One lavender silhouette: symmetric rounded dome,
# straight near-vertical sides, gently wavy hem, one continuous dark outline. Two tiny rounded
# hand bumps are part of the outline (no thumbs, no separate shapes). Shaded hollow face with two
# yellow-green eyes, one small stitched patch. No hood flap, no legs, no spikes.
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

# ---- palette (lavender ramp, dark 1px outline) ---------------------------
K = (34, 28, 52, 255)        # 1px dark outline
S1 = (92, 74, 146, 255)      # deep shade (lower right)
S2 = (124, 104, 182, 255)    # shade
S3 = (156, 138, 212, 255)    # base lavender
S4 = (186, 172, 230, 255)    # light
S5 = (218, 208, 246, 255)    # highlight
ST = (206, 198, 232, 255)    # stitch thread
OPEN = (26, 20, 42, 255)     # hollow face
HALO = (84, 118, 52, 255)    # dim eye glow inside the hollow
EYE = (180, 236, 70, 255)    # yellow-green eye
CORE = (236, 255, 170, 255)  # eye glint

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
        # symmetric dome: half-width follows a circle of radius R
        if py < DOME_TOP:
            return False
        half = R * math.sqrt(max(0.0, 1.0 - ((DOME_CY - py) / R) ** 2))
        return abs(px - CX) <= half
    return py <= hem_y(px)

def hand_bump(px, py):
    # tiny rounded bumps on each side, merged into the silhouette
    for cx in (12.6, 35.4):
        if ((px - cx) / 2.0) ** 2 + ((py - 26.0) / 2.6) ** 2 <= 1.0:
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

# ---- hollow face, eyes, patch -------------------------------------------
HOLLOW = {(x, y) for x in range(17, 32) for y in range(15, 28)
          if ((x + 0.5 - CX) / 6.0) ** 2 + ((y + 0.5 - 21.5) / 4.8) ** 2 <= 1.0} & MASK
EYES = [{(x, y) for x in (20, 21) for y in (19, 20, 21)},
        {(x, y) for x in (26, 27) for y in (19, 20, 21)}]
PATCH = {(x, y) for x in range(15, 19) for y in range(29, 33)}
PATCH_RIM = {p for p in PATCH if any(n not in PATCH for n in nb(p))}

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

# patch: a small lavender square with a stitched rim
for p in PATCH:
    if p in BOUNDARY:
        continue
    color[p] = ST if (p in PATCH_RIM and (p[0] + p[1]) % 2 == 0) else S2

# hollow face: dark opening, a dim glow around the eyes, then the eyes
for p in HOLLOW:
    color[p] = OPEN
for eye in EYES:
    for p in eye:
        for n in nb(p):
            if n in HOLLOW and n not in eye:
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
