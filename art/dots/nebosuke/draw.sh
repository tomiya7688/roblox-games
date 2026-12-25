#!/usr/bin/env bash
# Reproduces nebosuke.json (editable 48x48 project) and nebosuke.png (480x480, nearest-neighbour, transparent).
# 「ねぼすけ」 (common): sleepy sheet ghost in pale mint-white. Tube-shaped body with a rounded dome,
# straight sides, gently wavy hem, one continuous dark outline. Tiny rounded hand bumps only.
# A floppy pale-blue nightcap flops over to the right from the top of the dome (part of the silhouette).
# Closed ∪-shaped eyes, a small round yawning mouth, two faint blush dots. No legs, no spikes.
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

# ---- palette -------------------------------------------------------------
K = (30, 44, 52, 255)          # 1px dark outline
M1 = (128, 180, 166, 255)      # deep mint shade
M2 = (160, 208, 194, 255)      # mint shade
M3 = (192, 232, 218, 255)      # base mint-white
M4 = (216, 244, 232, 255)      # light
M5 = (238, 252, 246, 255)      # highlight
B1 = (104, 132, 186, 255)      # cap deep shade
B2 = (136, 162, 216, 255)      # cap shade
B3 = (166, 190, 234, 255)      # cap base (pale blue)
B4 = (196, 214, 244, 255)      # cap light
BSEAM = (88, 112, 166, 255)    # cap band seam
POM = (246, 248, 255, 255)     # pom-pom
EYE = (46, 60, 70, 255)        # closed eye lines
MOUTH = (44, 34, 52, 255)      # yawning mouth
MOUTH_IN = (96, 62, 80, 255)   # inside of mouth
BLUSH = (246, 180, 190, 255)   # blush

# ---- silhouette ----------------------------------------------------------
DOME_TOP = 7.0
DOME_CY = 17.0
R = 11.0

def hem_y(px):
    return 41.0 + 1.2 * math.sin(0.5 * (px - CX) + 0.6)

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
    for cx in (12.6, 35.4):
        if ((px - cx) / 2.0) ** 2 + ((py - 27.0) / 2.4) ** 2 <= 1.0:
            return True
    return False

def bezier(t, p0, p1, p2):
    return ((1 - t) ** 2 * p0[0] + 2 * (1 - t) * t * p1[0] + t * t * p2[0],
            (1 - t) ** 2 * p0[1] + 2 * (1 - t) * t * p1[1] + t * t * p2[1])

# floppy nightcap tip: a tapered curl from the top of the dome down to the right
TIP_P = ((19.0, 10.0), (30.0, -3.0), (39.0, 7.0))
def tip(px, py):
    for i in range(0, 61):
        cx, cy = bezier(i / 60.0, *TIP_P)
        r = 3.6 - 1.2 * (i / 60.0)        # narrows toward the end
        if (px - cx) ** 2 + (py - cy) ** 2 <= r * r:
            return True
    return False

def cap_band(px, py):
    # the nightcap covers the dome down to a soft, slightly wavy brim line
    return py < 13.5 + 0.5 * math.sin(0.9 * (px - CX))

def nb(p):
    x, y = p
    return ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1))

def inside(px, py):
    return sheet(px, py) or hand_bump(px, py) or tip(px, py)

MASK = {(x, y) for x in range(W) for y in range(H) if inside(x + 0.5, y + 0.5)}
BOUNDARY = {p for p in MASK if any(n not in MASK for n in nb(p))}

DIST = {p: 1 for p in BOUNDARY}
q = deque(BOUNDARY)
while q:
    p = q.popleft()
    for n in nb(p):
        if n in MASK and n not in DIST:
            DIST[n] = DIST[p] + 1
            q.append(n)

CAP = {p for p in MASK if (cap_band(p[0] + 0.5, p[1] + 0.5) or tip(p[0] + 0.5, p[1] + 0.5))
       and p[1] < 15}
CAP_SEAM = {p for p in CAP if p not in BOUNDARY and any(
    n in MASK and n not in CAP and n[1] > p[1] for n in nb(p))}
POM_SET = {(x, y) for x in range(W) for y in range(H) if (x + 0.5 - 38.5) ** 2 + (y + 0.5 - 8.5) ** 2 <= 2.2 ** 2 and (x, y) in MASK}

# ---- shading -------------------------------------------------------------
def light(x, y):
    d = math.hypot((x + 0.5 - (CX - 4.0)) / R, (y + 0.5 - 14.0) / 20.0)
    return 1.0 - 0.8 * d

LEVELS = [(0.6, M5), (0.3, M4), (-0.05, M3), (-0.4, M2)]

def body_shade(x, y):
    v = light(x, y)
    for threshold, col in LEVELS:
        if v > threshold:
            return col
    return M1

CAP_LEVELS = [(0.6, B4), (0.25, B3), (-0.1, B2)]

def cap_shade(x, y):
    v = light(x, y)
    for threshold, col in CAP_LEVELS:
        if v > threshold:
            return col
    return B1

color = {}
for p in MASK:
    x, y = p
    if p in BOUNDARY:
        color[p] = K
        continue
    c = cap_shade(x, y) if p in CAP else body_shade(x, y)
    if DIST.get(p, 9) == 2:
        if c in (M4, M5, B4):
            c = M3 if p not in CAP else B3
        elif c in (M3, B3):
            c = M2 if p not in CAP else B2
    color[p] = c

for p in CAP_SEAM:
    color[p] = BSEAM
for p in POM_SET:
    color[p] = POM

# closed sleepy eyes: ∪-shaped lines (ends raised)
for p in [(18, 22), (19, 23), (20, 23), (21, 22),
          (27, 22), (28, 23), (29, 23), (30, 22)]:
    color[p] = EYE

# blush dots
for p in [(16, 27), (17, 27), (30, 27), (31, 27)]:
    if p in MASK and p not in BOUNDARY:
        color[p] = BLUSH

# small round yawning mouth
for p in [(23, 29), (24, 29), (25, 29),
          (22, 30), (23, 30), (24, 30), (25, 30), (26, 30),
          (22, 31), (23, 31), (24, 31), (25, 31), (26, 31),
          (23, 32), (24, 32), (25, 32)]:  # 5x4 with rounded corners, a small "o" yawn
    color[p] = MOUTH
for p in [(24, 30), (24, 31), (25, 31)]:
    color[p] = MOUTH_IN

# ---- ASCII preview -------------------------------------------------------
glyph = {K: "#", M1: "5", M2: "4", M3: "3", M4: "2", M5: "1",
         B1: "D", B2: "C", B3: "B", B4: "A", BSEAM: "=", POM: "p",
         EYE: "e", MOUTH: "o", MOUTH_IN: "i", BLUSH: "b"}
for y in range(H):
    print("".join(glyph.get(color[(x, y)], "?") if (x, y) in color else "." for x in range(W)))

api = PixelCommandAPI.new(W, H, layered=False)
for (x, y), col in sorted(color.items(), key=lambda kv: (kv[0][1], kv[0][0])):
    api.paint(x, y, col)

out_json = out_dir / "nebosuke.json"
out_png = out_dir / "nebosuke.png"
api.save(out_json)
api.export_png(out_png, output_resolution=(480, 480))
print(f"wrote {out_json}")
print(f"wrote {out_png}")
PY
