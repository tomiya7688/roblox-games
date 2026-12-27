#!/usr/bin/env bash
# Reproduces yukinko.json (editable 48x48 project) and yukinko.png (480x480, nearest-neighbour, transparent).
# 「ゆきんこ」 (uncommon): a little snow ghost, pale white-blue, with a soft blue scarf and two snowflakes.
# Soft, fluffy sheet: domed top, gently bulging sides, billowy hem with rounded lobes.
# Cloth folds are painted into the shading (diagonal soft bands), so the sides never look flat or concrete.
# One continuous dark outline, no legs, spikes or antennae. Hands are tiny bumps only.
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
CX = 24.0                      # symmetry axis (pixel-centre space)

# ---- palette (pale white-blue ramp, dark 1px outline) ---------------------
K = (38, 56, 84, 255)          # 1px dark outline
W5 = (132, 162, 198, 255)      # deepest shade (lower right)
W4 = (156, 184, 216, 255)      # shade
W3 = (182, 206, 232, 255)      # base pale blue-white
W2 = (204, 224, 242, 255)      # light
W1 = (226, 238, 250, 255)      # bright
W0 = (246, 251, 255, 255)      # highlight
SC_D = (78, 124, 176, 255)     # scarf shadow
SC = (112, 162, 216, 255)      # scarf base
SC_L = (150, 192, 232, 255)    # scarf light fold
SC_STRIPE = (236, 244, 252, 255)  # scarf stripe (pale)
BLUSH = (232, 186, 204, 255)   # cheek
SNOW = (120, 160, 206, 255)    # snowflake (mid blue, readable on transparent)

# ---- silhouette ------------------------------------------------------------
DOME_TOP = 4.0                 # top of the dome
DOME_CY = 15.0                 # dome centre line; sides start here
R = 11.0                       # dome radius
BELLY = 3.0                    # belly bulge: the skirt swells out, round and soft (never straight)

def half_width(py):
    # even, gentle widening from the shoulders down to the hem: no pinch at the scarf,
    # no belly-only bulge
    t = min(1.0, max(0.0, (py - DOME_CY) / 23.0))
    w = 10.9 + 2.0 * (t ** 1.3)
    # very soft undulation of the sides (cloth waves, no sharp corners)
    w += 0.15 * math.sin(py * 0.9)
    return w

def hem_y(px):
    # billowy hem: three rounded lobes, centred at dx = 0 and +-8 (cusps between them)
    dx = px - CX
    return 37.8 + 4.0 * (math.cos(math.pi * dx / 8.0) ** 2) ** 0.7   # broad, round-bottomed lobes

def sheet(px, py):
    if py < DOME_CY:
        if py < DOME_TOP:
            return False
        half = R * math.sqrt(max(0.0, 1.0 - ((DOME_CY - py) / R) ** 2))
        return abs(px - CX) <= half
    if abs(px - CX) > half_width(py):
        return False
    return py <= hem_y(px)

# two tiny rounded hand bumps on the sides (not limbs)
HANDS = ((CX - 12.1, 29.5), (CX + 12.1, 29.5))   # centred on the side edge: 1px rounded nub, not a spike

def hand_bump(px, py):
    for cx, cy in HANDS:
        if ((px - cx) / 1.3) ** 2 + ((py - cy) / 1.6) ** 2 <= 1.0:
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

# ---- scarf: a lower U-shaped wrap under the head, with a side knot and a short tail on the right ----
def scarf_top(px):
    dx = px - CX
    return 27.5 - 0.025 * dx * dx        # U-shaped wrap: centre a touch lower, ends rise (never a frown)

# neck wrap (x 16..31), short so it never runs edge to edge like a belt, clearly below the face so it reads as a scarf, not a mouth
SCARF = set()
for x in range(16, 32):
    for y in range(H):
        p = (x, y)
        if p not in MASK or p in BOUNDARY:
            continue
        top = scarf_top(x + 0.5)
        if top <= y + 0.5 < top + 3.0:
            SCARF.add(p)

# side knot: a small bulge on the right end of the wrap
KNOT = {(28, 26), (29, 26), (30, 26), (28, 27), (29, 27), (30, 27), (29, 28), (30, 28)}
KNOT = {p for p in KNOT if p in MASK and p not in BOUNDARY}
SCARF |= KNOT

# short tail hanging from the knot, slightly swaying, 2px wide
TAIL = set()
for yy in range(29, 35):
    sway = 0.5 * math.sin((yy - 29) * 0.5)
    for xx in range(28, 31):
        cx = 29.0 + sway
        if abs(xx + 0.5 - cx) <= 1.0 and (xx, yy) in MASK and (xx, yy) not in BOUNDARY:
            TAIL.add((xx, yy))
SCARF |= TAIL

# ---- face ---------------------------------------------------------------
# close-set, half-lidded dull eyes: flat 2px lid lines (level, no slant, so not angry or sad)
EYES = {(20, 15), (21, 15), (26, 15), (27, 15)}
EYE_GLINT = set()                          # no shine: the look stays blank and dopey
MOUTH = {(23, 16), (24, 16), (25, 16), (23, 17), (25, 17), (23, 18), (24, 18), (25, 18)}   # hollow 3x3 "o", right under the eyes
MOUTH_HOLE = {(24, 17)}                    # the open middle of the "o" (deep shade, not black)
BLUSH_PIX = {(17, 16), (18, 16), (17, 17), (18, 17),
             (29, 16), (30, 16), (29, 17), (30, 17)}   # just outside and below the eyes

# ---- colour per pixel ----------------------------------------------------
def light(x, y):
    # rounded light from upper left: 1 (lit) .. -1 (shadowed)
    d = math.hypot((x + 0.5 - (CX - 4.0)) / R, (y + 0.5 - 12.0) / 19.0)
    return 1.0 - 0.8 * d

LEVELS = [(0.62, W0), (0.36, W1), (0.1, W2), (-0.12, W3), (-0.38, W4)]

def base_shade(x, y):
    # soft cloth folds: diagonal bands fall across the body so the sides read as fabric
    v = light(x, y) + 0.2 * math.sin(2.0 * math.pi * (x - 0.35 * y) / 8.0)
    for threshold, col in LEVELS:
        if v > threshold:
            return col
    return W5

color = {}
for p in MASK:
    x, y = p
    if p in BOUNDARY:
        color[p] = K
        continue
    c = base_shade(x, y)
    # rounded rim: the second ring in is one step darker, so edges curve away
    if DIST.get(p, 9) == 2 and c in (W0, W1, W2):
        c = W3
    elif DIST.get(p, 9) == 2 and c == W3:
        c = W4
    # the underside of each hem lobe is a touch darker, so the hem billows
    if y >= hem_y(x + 0.5) - 2.2 and c in (W1, W2):
        c = W3
    color[p] = c

# scarf: base blue, lighter top edge, darker underside; knot and tail get their own light/dark split
for p in SCARF:
    x, y = p
    c = SC
    if p in TAIL:
        c = SC if x < 29 else SC_D
    elif p in KNOT:
        c = SC_L if y == 26 else (SC_D if y == 28 else SC)
    elif y + 0.5 < scarf_top(x + 0.5) + 1.0:
        c = SC_L                       # lit top edge of the wrap
    elif y + 0.5 >= scarf_top(x + 0.5) + 2.0:
        c = SC_D                       # shadowed underside
    color[p] = c

for p in EYES:
    color[p] = K
for p in EYE_GLINT:
    color[p] = W0
for p in MOUTH:
    color[p] = K
for p in MOUTH_HOLE:
    color[p] = W5
for p in BLUSH_PIX:
    if p in MASK and p not in BOUNDARY:
        color[p] = BLUSH

# ---- snowflakes (separate, outside the ghost) -----------------------------
FLAKE_A = {(5, 7), (4, 8), (6, 8), (8, 8), (5, 9), (4, 10), (6, 10), (5, 11), (6, 6)}
FLAKE_B = {(40, 30), (39, 31), (41, 31), (40, 32), (40, 29), (40, 33)}
for p in FLAKE_A | FLAKE_B:
    if p not in MASK:
        color[p] = SNOW

# ---- ASCII preview -------------------------------------------------------
glyph = {K: "#", W5: "5", W4: "4", W3: "3", W2: "2", W1: "1", W0: "0",
         SC: "s", SC_D: "S", SC_L: "l", SC_STRIPE: "=", BLUSH: "b", SNOW: "*"}
for y in range(H):
    print("".join(glyph.get(color[(x, y)], "?") if (x, y) in color else "." for x in range(W)))

# ---- write the project ---------------------------------------------------
api = PixelCommandAPI.new(W, H, layered=False)
for (x, y), col in sorted(color.items(), key=lambda kv: (kv[0][1], kv[0][0])):
    api.paint(x, y, col)

out_json = out_dir / "yukinko.json"
out_png = out_dir / "yukinko.png"
api.save(out_json)
api.export_png(out_png, output_resolution=(480, 480))
print(f"wrote {out_json}")
print(f"wrote {out_png}")
PY
