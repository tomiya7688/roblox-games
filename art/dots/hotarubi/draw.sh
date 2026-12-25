#!/usr/bin/env bash
# Reproduces hotarubi.json (editable 48x48 project) and hotarubi.png (480x480, nearest-neighbour, transparent).
# 「ほたるび」: a calm, super-rare sheet ghost with a soft golden glow. Tube-shaped body, rounded dome,
# straight sides, gently wavy hem, one continuous dark outline, tiny hand bumps, closed calm eyes.
# Three small will-o'-wisp flames (teardrops with a bright core, no wings or legs) float around it.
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

# ---- palette ---------------------------------------------------------------
K = (34, 28, 52, 255)          # 1px dark outline
HI = (255, 252, 240, 255)      # warm highlight
L1 = (248, 241, 224, 255)      # light
B = (236, 226, 208, 255)       # base cream
SH = (212, 196, 188, 255)      # shade
DP = (182, 162, 178, 255)      # deep shade (lower right)
EYE = K                        # closed eyes are dark arcs
MOUTH = (160, 112, 120, 255)   # tiny soft mouth
FO = (226, 128, 40, 255)       # flame outer (orange-gold)
FM = (255, 188, 72, 255)       # flame mid (gold)
FC = (255, 244, 180, 255)      # flame core (pale yellow)
GLOW1 = (255, 200, 84, 190)   # soft golden glow, touching the outline
GLOW2 = (255, 200, 84, 80)    # outer glow fade

# ---- body silhouette (pixel centres are used for tests) ---------------------
DOME_TOP = 6.0                 # top of the dome
DOME_CY = 17.0                 # dome centre line; straight sides start here
R = 10.5                       # tube half-width

def hem_y(px):
    # gently wavy hem: about two soft undulations across the body
    return 40.4 + 1.1 * math.cos(0.6 * (px - CX))

def body(px, py):
    if abs(px - CX) > R:
        return False
    if py < DOME_CY:
        if py < DOME_TOP:
            return False
        ry = DOME_CY - DOME_TOP
        half = R * math.sqrt(max(0.0, 1.0 - ((DOME_CY - py) / ry) ** 2))
        return abs(px - CX) <= half
    return py <= hem_y(px)

def hand(px, py):
    # tiny rounded hand bumps on each side, merged into the outline
    for cx in (CX - R - 0.3, CX + R + 0.3):
        if ((px - cx) / 1.8) ** 2 + ((py - 27.0) / 2.2) ** 2 <= 1.0:
            return True
    return False

BODY = {(x, y) for x in range(W) for y in range(H)
        if body(x + 0.5, y + 0.5) or hand(x + 0.5, y + 0.5)}

# ---- will-o'-wisp flames (teardrops, tip up, lean for flicker) --------------
# (centre x, centre y, height, max half-width, lean of the tip)
WISPS = [(7.5, 19.0, 8.5, 2.8, -1.0),
         (40.5, 11.0, 7.5, 2.6, 0.9),
         (39.0, 33.5, 6.5, 2.4, 0.7)]

def wisp_pixels(fx, fy, h, wmax, lean):
    """Return {pixel: (v, dx)} where v runs 0 (tip) .. 1 (round bottom)."""
    out = {}
    top = fy - h / 2.0
    for x in range(W):
        for y in range(H):
            px, py = x + 0.5, y + 0.5
            v = (py - top) / h
            if v < 0.0 or v > 1.0:
                continue
            hw = wmax * math.sqrt(max(0.0, 1.0 - (1.0 - v) ** 2))
            if hw <= 0.0:
                continue
            cxv = fx + lean * (1.0 - v)          # tip leans, base stays put
            dx = abs(px - cxv)
            if dx <= hw:
                out[(x, y)] = (v, dx / hw)
    return out

WISP_MAPS = [wisp_pixels(*w) for w in WISPS]
WISP_ALL = set().union(*[set(m) for m in WISP_MAPS])

SHAPE = BODY | WISP_ALL

def nb(p):
    x, y = p
    return ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1))

BOUNDARY = {p for p in SHAPE if any(n not in SHAPE for n in nb(p))}

# distance from the silhouette edge (for rounded rim shading on the body)
DIST = {p: 1 for p in BOUNDARY}
q = deque(BOUNDARY)
while q:
    p = q.popleft()
    for n in nb(p):
        if n in BODY and n not in DIST:
            DIST[n] = DIST[p] + 1
            q.append(n)

# ---- body shading: light from upper left, rounded rim -----------------------
def light(x, y):
    d = math.hypot((x + 0.5 - (CX - 3.5)) / R, (y + 0.5 - 13.0) / 19.0)
    return 1.0 - 0.85 * d

LEVELS = [(0.62, HI), (0.32, L1), (-0.05, B), (-0.42, SH)]

def base_shade(x, y):
    v = light(x, y)
    for threshold, col in LEVELS:
        if v > threshold:
            return col
    return DP

color = {}
for p in BODY:
    if p in BOUNDARY:
        color[p] = K
        continue
    c = base_shade(*p)
    if DIST.get(p, 9) == 2 and c in (HI, L1):
        c = B
    elif DIST.get(p, 9) == 2 and c == B:
        c = SH
    color[p] = c

# closed calm eyes (dark downward arcs) and a tiny soft mouth
EYE_L = [(17, 21), (18, 22), (19, 22), (20, 21)]
EYE_R = [(47 - x, y) for x, y in EYE_L]
for p in EYE_L + EYE_R:
    if p in BODY:
        color[p] = EYE
for p in [(23, 27), (24, 27)]:
    if p in BODY:
        color[p] = MOUTH

# ---- flames: outline, outer ring, mid, bright core --------------------------
for m in WISP_MAPS:
    for p, (v, dxn) in m.items():
        if p in BOUNDARY:
            color[p] = K
            continue
        if v < 0.25 or dxn > 0.7:
            col = FO
        elif v > 0.4 and dxn < 0.5:
            col = FC
        else:
            col = FM
        color[p] = col

# ---- glow: translucent gold just outside the outline ------------------------
ring1 = {n for p in SHAPE for n in nb(p) if n not in SHAPE and 0 <= n[0] < W and 0 <= n[1] < H}
ring2 = {n for p in ring1 for n in nb(p)
         if n not in SHAPE and n not in ring1 and 0 <= n[0] < W and 0 <= n[1] < H}
for p in ring2:
    color[p] = GLOW2
for p in ring1:
    color[p] = GLOW1

# ---- ASCII preview (for quick iteration; not part of the output) -----------
glyph = {K: "#", HI: "1", L1: "2", B: "3", SH: "4", DP: "5", EYE: "e",
         MOUTH: "m", FO: "o", FM: "f", FC: "c", GLOW1: "g", GLOW2: "."}
for y in range(H):
    print("".join(glyph.get(color[(x, y)], "?") if (x, y) in color else " " for x in range(W)))

# ---- write the project ---------------------------------------------------
api = PixelCommandAPI.new(W, H, layered=False)
for (x, y), col in sorted(color.items(), key=lambda kv: (kv[0][1], kv[0][0])):
    api.paint(x, y, col)

out_json = out_dir / "hotarubi.json"
out_png = out_dir / "hotarubi.png"
api.save(out_json)
api.export_png(out_png, output_resolution=(480, 480))
print(f"wrote {out_json}")
print(f"wrote {out_png}")
PY
