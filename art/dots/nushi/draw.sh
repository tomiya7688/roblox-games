#!/usr/bin/env bash
# Reproduces nushi.json (editable 48x48 project) and nushi.png (480x480, nearest-neighbour, transparent).
# 「ぬし」 (legendary): an old, gentle, majestic guardian ghost of the night mansion.
# Marks of legend: a small crooked gold crown, a short bushy gold handlebar mustache under the nose (not across the body), a faint gold aura.
# Still a ghost: one soft fluffy tube-sheet silhouette, domed top, widening naturally to a billowy hem.
# No pinched waist, no legs, spikes or antennae. Hands are tiny bumps only.
# Eyes: closed, content arcs (not plain dots, not the reference's tall blocks).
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
CX = 24.0

# ---- palette: pale violet-white ghost, dark indigo outline, gold for legend marks ----
K = (40, 34, 72, 255)            # 1px outline
G5 = (136, 128, 188, 255)        # deepest shade
G4 = (164, 156, 210, 255)        # shade
G3 = (188, 182, 228, 255)        # base
G2 = (210, 204, 240, 255)        # light
G1 = (228, 224, 250, 255)        # bright
G0 = (246, 244, 255, 255)        # highlight
GOLD = (236, 186, 84, 255)       # crown / mustache base
GOLD_L = (255, 226, 138, 255)    # gold light
GOLD_D = (176, 118, 52, 255)     # gold shadow
GEM = (226, 72, 108, 255)        # crown gem
AURA = (255, 232, 160, 255)      # aura sparkle (outside the ghost)

# ---- body silhouette ----
DOME_TOP = 8.0
DOME_CY = 19.0
R = 12.0

def half_width(py):
    t = min(1.0, max(0.0, (py - DOME_CY) / 21.0))
    w = 11.2 + 4.8 * (t ** 1.5)            # round shoulders, then a soft billow down to the hem: no pinch
    w += 0.15 * math.sin(py * 0.8)          # soft cloth undulation
    return w

def hem_y(px):
    dx = px - CX
    return 40.0 + 3.2 * (math.cos(math.pi * dx / 8.0) ** 2) ** 0.7   # three round lobes

def body(px, py):
    if py < DOME_CY:
        if py < DOME_TOP:
            return False
        half = R * math.sqrt(max(0.0, 1.0 - ((DOME_CY - py) / R) ** 2))
        return abs(px - CX) <= half
    if abs(px - CX) > half_width(py):
        return False
    return py <= hem_y(px)

HANDS = ((CX - 12.6, 31.0), (CX + 12.6, 31.0))

def hand(px, py):
    for cx, cy in HANDS:
        if ((px - cx) / 1.2) ** 2 + ((py - cy) / 1.5) ** 2 <= 1.0:
            return True
    return False

def nb(p):
    x, y = p
    return ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1))

# ---- crown: solid gold, crooked (right side tilted and drooping) ----
CROWN_BAND = {(x, y) for y in (6, 7, 8) for x in range(16, 32)}
CROWN_TIPS = ({(16, 4), (17, 4), (16, 5), (17, 5), (17, 3)}
              | {(21, 3), (22, 3), (21, 4), (22, 4), (23, 2), (23, 3), (22, 2), (23, 4), (22, 5), (23, 5)}
              | {(30, 4), (31, 4), (30, 5), (31, 5), (32, 5)})
CROWN = CROWN_BAND | CROWN_TIPS
GEM_PIX = {(23, 7)}

# ---- mustache: short bushy gold handlebar under the nose, tips curling up; well inside the body ----
# rows: 25-26 = short upturned tips, 27 = full bar, 28 = thick centre under the nose (mirrored around x = 23.5)
_LEFT = [(18, 25),
         (19, 26), (20, 26),
         (20, 27), (21, 27), (22, 27), (23, 27),
         (21, 28), (22, 28), (23, 28)]
MUSTACHE = set(_LEFT) | {(47 - x, y) for x, y in _LEFT}   # mirror around the centre axis

# ---- face: closed content arcs ----
EYES = {(17, 23), (18, 22), (19, 22), (20, 22), (21, 23),
        (27, 23), (28, 22), (29, 22), (30, 22), (31, 23)}

MOUTH = {(22, 30), (23, 31), (24, 31), (25, 31), (26, 30)}   # soft smile under the mustache line

# ---- build masks ----
BODY = {(x, y) for x in range(W) for y in range(H)
        if body(x + 0.5, y + 0.5) or hand(x + 0.5, y + 0.5)}
MASK = BODY | CROWN
BOUNDARY = {p for p in MASK if any(n not in MASK for n in nb(p))}

DIST = {p: 1 for p in BOUNDARY}
q = deque(BOUNDARY)
while q:
    p = q.popleft()
    for n in nb(p):
        if n in MASK and n not in DIST:
            DIST[n] = DIST[p] + 1
            q.append(n)

# ---- shading: light from upper left, soft cloth bands, rounded rim ----
def light(x, y):
    d = math.hypot((x + 0.5 - (CX - 4.0)) / R, (y + 0.5 - 15.0) / 19.0)
    return 1.0 - 0.8 * d

LEVELS = [(0.62, G0), (0.36, G1), (0.1, G2), (-0.12, G3), (-0.38, G4)]

def base_shade(x, y):
    v = light(x, y) + 0.2 * math.sin(2.0 * math.pi * (x - 0.35 * y) / 8.0)
    for threshold, col in LEVELS:
        if v > threshold:
            return col
    return G5

color = {}
for p in BODY:
    x, y = p
    if p in BOUNDARY:
        color[p] = K
        continue
    c = base_shade(x, y)
    if DIST.get(p, 9) == 2 and c in (G0, G1, G2):
        c = G3
    elif DIST.get(p, 9) == 2 and c == G3:
        c = G4
    if y >= hem_y(x + 0.5) - 2.2 and c in (G1, G2):
        c = G3
    color[p] = c

# crown: gold with a lit top edge and shadowed right side
for p in CROWN:
    if p in BOUNDARY:
        color[p] = K
        continue
    x, y = p
    color[p] = GOLD_L if y <= 6 and x < 24 else (GOLD_D if x >= 29 else GOLD)
for p in GEM_PIX:
    color[p] = GEM

# mustache: bright gold bar with lit curled tips, slightly shadowed underside
for p in MUSTACHE:
    if p in MASK and p not in BOUNDARY:
        x, y = p
        color[p] = GOLD_L if y <= 26 else GOLD

for p in EYES:
    color[p] = K
for p in MOUTH:
    color[p] = K

# ---- aura: faint gold sparkles outside the ghost ----
AURA_PIX = {(4, 9), (6, 5), (42, 7), (44, 13), (3, 21), (45, 23), (5, 36), (43, 38), (40, 3), (8, 42)}
for p in AURA_PIX:
    if p not in MASK:
        color[p] = AURA

# ---- ASCII preview ----
glyph = {K: "#", G5: "5", G4: "4", G3: "3", G2: "2", G1: "1", G0: "0",
         GOLD: "g", GOLD_L: "G", GOLD_D: "d", GEM: "r", AURA: "*"}
for y in range(H):
    print("".join(glyph.get(color[(x, y)], "?") if (x, y) in color else "." for x in range(W)))

# ---- write the project ----
api = PixelCommandAPI.new(W, H, layered=False)
for (x, y), col in sorted(color.items(), key=lambda kv: (kv[0][1], kv[0][0])):
    api.paint(x, y, col)

out_json = out_dir / "nushi.json"
out_png = out_dir / "nushi.png"
api.save(out_json)
api.export_png(out_png, output_resolution=(480, 480))
print(f"wrote {out_json}")
print(f"wrote {out_png}")
PY
