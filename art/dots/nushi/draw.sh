#!/usr/bin/env bash
# Reproduces nushi.json (editable 64x64 project) and nushi.png (640x640, nearest-neighbour, transparent).
# 「ぬし」 (legendary): master of the night mansion. Big crown, billowing royal mantle with a
# night-sky lining, pale pearl face, translucent fluffy hem, glowing rim, orbiting ghost-fires.
# One continuous soft silhouette: no legs, spikes, belts or pinched waist.
# Drawing goes through the dot_editor backend (PixelCommandAPI) in one process.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOT_EDITOR="${DOT_EDITOR:-/home/user/tomiya7688/dot_editor}"

cd "$HERE"
PYTHONDONTWRITEBYTECODE=1 PYTHONPATH="$DOT_EDITOR/src" python3 - "$HERE" <<'PY'
import math
import sys
from pathlib import Path

from pixel_commands import PixelCommandAPI

out_dir = Path(sys.argv[1])
W = H = 64
CX = 32.0

def rgb(h, a=255):
    return (int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16), a)

K = rgb("1c1440")                                   # outline
# mantle outer cloth (royal violet), dark -> light
M = [rgb(c) for c in ("35207a", "4a2e9c", "6440bc", "8259d6", "a47cec", "cbabff")]
# night lining
N = [rgb(c) for c in ("0e0a2a", "171245", "232063", "33318a")]
# pale pearl body, dark -> light
P = [rgb(c) for c in ("8fa0d8", "abc0ea", "c9dcf6", "e2f0fc", "f4fbff", "ffffff")]
GD, GM, GL, GW = rgb("a8641c"), rgb("eaae2e"), rgb("ffd95a"), rgb("fff6c0")
RUBY, RUBY_L = rgb("d8285c"), rgb("ff8aa8")
AQ, AQ_L = rgb("2fd8d8"), rgb("b8fff4")
BLUSH = rgb("ffaacb")

def nb4(p):
    x, y = p
    return ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1))

def interp(y, keys):
    if y <= keys[0][0]:
        return keys[0][1]
    for (a, va), (b, vb) in zip(keys, keys[1:]):
        if y <= b:
            return va + (vb - va) * (y - a) / (b - a)
    return keys[-1][1]

def scallop(dx, base, depth, period):
    return base + depth * abs(math.cos(math.pi * dx / period)) ** 0.6

def ellipse(px, py, cx, cy, rx, ry):
    return ((px - cx) / rx) ** 2 + ((py - cy) / ry) ** 2 <= 1.0

# ---- masks (all mirrored around x = 32) ----
def mantle_half(y):   # only ever widens downward, with a convex billow
    return interp(y, [(27, 22.5), (31, 23.5), (37, 26.5), (43, 29.0), (49, 30.0), (55, 31.0), (64, 31.0)])

# high standing royal collar, flaring out in two soft rounded wings (right half, mirrored)
COLLAR = [(0, 27), (8, 22), (13, 18), (17, 15), (20.5, 14), (23, 15), (23.8, 17.5),
          (23.2, 21), (22.4, 25), (22.6, 29), (22, 34), (0, 34)]

def inside(px, py, poly):
    hit = False
    for (x1, y1), (x2, y2) in zip(poly, poly[1:] + poly[:1]):
        if (y1 > py) != (y2 > py) and px < x1 + (x2 - x1) * (py - y1) / (y2 - y1):
            hit = not hit
    return hit

def mantle(px, py):
    dx = px - CX
    if inside(abs(dx), py, COLLAR):
        return True
    if py < 27:
        return False
    # hem sweeps up at the outer corners, like cloth full of air
    lift = 3.0 * max(0.0, (abs(dx) - 20.0) / 10.0)
    return abs(dx) <= mantle_half(py) and py <= scallop(dx, 56.6, 3.4, 11.0) - lift

def head(px, py):
    return ellipse(px, py, CX, 27.0, 13.5, 15.0)

def body_half(y):
    return interp(y, [(27, 13.5), (36, 14.0), (44, 15.5), (52, 18.0), (64, 19.5)])

def body(px, py):
    if head(px, py) and py <= 27:
        return True
    dx = px - CX
    return py > 27 and abs(dx) <= body_half(py) and py <= scallop(dx, 58.4, 3.6, 9.0)

def lining_half(y):
    return interp(y, [(13, 20.5), (17, 19.5), (22, 18.0), (30, 17.5), (40, 19.5), (50, 23.0), (64, 25.0)])

pix = [(x, y) for y in range(H) for x in range(W)]
BODY = {(x, y) for x, y in pix if body(x + .5, y + .5)}
MANTLE = {(x, y) for x, y in pix if mantle(x + .5, y + .5)}
SIL = BODY | MANTLE
LINING = {(x, y) for x, y in MANTLE - BODY
          if abs(x + .5 - CX) <= lining_half(y + .5) and y >= 15}

color = {}

# ---- outer mantle: soft vertical folds flaring from the shoulders, lit from upper left ----
for x, y in MANTLE - BODY - LINING:
    dx = x + .5 - CX
    u = dx / max(mantle_half(y + .5), 19.0)
    fold = math.sin(abs(u) * 19.0 + 0.6)
    v = 2.3 + 1.5 * fold - (0.5 if dx > 0 else -0.4) - max(0, y - 50) * 0.08 + max(0, 30 - y) * 0.07
    color[(x, y)] = M[max(0, min(5, int(round(v))))]

# lit folds on the collar wings
for x, y in MANTLE - BODY - LINING:
    if y < 27:
        dx = abs(x + .5 - CX)
        color[(x, y)] = M[4] if dx > 20.5 else M[3]

# ---- night lining with tiny stars ----
for x, y in LINING:
    dx = abs(x + .5 - CX)
    edge = lining_half(y + .5) - dx
    v = 1 + (1 if y > 46 else 0) + (1 if y > 54 else 0)
    if dx - body_half(max(y, 27)) < 1.6 and y > 30:
        v = 0
    color[(x, y)] = N[v]
# gold piping where the lining folds out into the mantle
for p in LINING:
    if any(n in MANTLE and n not in LINING and n not in BODY for n in nb4(p)):
        color[p] = GL if p[0] < CX else GM
for x, y, c in [(14, 38, GW), (13, 47, AQ_L), (11, 53, GL), (15, 54, AQ), (49, 36, AQ_L),
                (50, 45, GW), (52, 52, AQ), (47, 54, GL), (14, 19, AQ_L), (50, 18, GW), (13, 23, GW), (49, 23, AQ_L)]:
    if (x, y) in LINING:
        color[(x, y)] = c

# ---- pearl body ----
for x, y in BODY:
    px, py = x + .5, y + .5
    d = math.hypot((px - (CX - 4)) / 15.0, (py - 24) / 23.0)
    v = 5.9 - 3.0 * d
    if py > 44:   # soft cloth folds fanning toward the hem
        t = min(1.0, (py - 44) / 9.0)
        v += 0.9 * t * math.sin((px - CX) / body_half(py) * 11.0)
    v = max(1, min(5, int(round(v))))
    if abs(px - CX) > body_half(max(py, 27)) - 1.5 and py > 27:
        v = max(1, v - 1) if px > CX else min(5, v + 1)
    color[(x, y)] = P[v]

# ---- outline + inner glowing rim ----
edge = {p for p in SIL if any(n not in SIL for n in nb4(p))}
for p in SIL - edge:
    if any(n in edge for n in nb4(p)):
        color[p] = M[5] if p not in BODY else P[4]
for p in edge:
    color[p] = K
# soft line separating the face/body from the night lining
for p in BODY:
    if any(n in LINING for n in nb4(p)):
        color[p] = P[1]

# ---- translucent hem ----
for x, y in SIL:
    if y >= 52:
        a = {52: 250, 53: 245, 54: 240, 55: 232, 56: 225, 57: 215, 58: 205, 59: 195}.get(y, 180)
        c = color[(x, y)]
        if c == K:
            c = rgb("6a50c0")
        elif (x, y) in BODY and y >= 58:
            c = P[4] if y < 60 else AQ_L
        color[(x, y)] = c[:3] + (a,)

# ---- face: tall glossy eyes (white glint, aqua light below), proud little smile ----
def put(rows, ox, oy, pal):
    for j, row in enumerate(rows):
        for i, ch in enumerate(row):
            if ch != ".":
                color[(ox + i, oy + j)] = pal[ch]

pal = {"#": K, "w": rgb("ffffff"), "a": AQ, "l": AQ_L, "b": BLUSH, "m": rgb("7a2a66"),
       "s": P[1], "g": GM, "G": GL, "W": GW, "d": GD, "r": RUBY, "R": RUBY_L, "k": K}
EYE = [".####.",
       "#ww###",
       "#ww###",
       "######",
       "####w#",
       "#aaaa#",
       "#alla#",
       ".####."]
put(EYE, 23, 25, pal)
put(EYE, 35, 25, pal)
# dignified brows
put([".kkkk", "k...."], 23, 22, pal)
put(["kkkk.", "....k"], 36, 22, pal)
put(["bbbb"], 20, 34, pal)
put(["bbbb"], 40, 34, pal)
put(["k....k",
     ".kkkk.",
     "..mm.."], 29, 34, pal)

# ---- chest jewel (a single round brooch, no chain or band) ----
put([".ddd.",
     "dGWGd",
     "dGrRd",
     "dgrrd",
     ".ddd."], 30, 40, pal)
put(["G"], 32, 45, pal)

# ---- crown: tall, five rounded points, ruby and aqua gems ----
CROWN = [
    "..........kkk..........",
    ".........kWWGk.........",
    ".........kGGgk.........",
    "..........kgk..........",
    "....kk...kWGgk...kk....",
    "...kWGk..kGGgk..kGgk...",
    ".kkkGgk.kWGGggk.kggkkk.",
    "kWGkkGkkWGGGgggkkgkkGgk",
    "kGgkkGGkGGGGggggkggkgdk",
    ".kGGWGGGGGGrrggggggddk.",
    ".kGGGGGGGGrRrrgggggddk.",
    ".kWaaGGWGGrrrrgggaaddk.",
    ".kGaaGGGGGGrrggggaaddk.",
    ".kddddddddddddddddddkk.",
    "..kkkkkkkkkkkkkkkkkk...",
]
put(CROWN, 21, 2, pal)

# ---- outer glow ----
solid = set(color)
def ring(src):
    out = set()
    for x, y in src:
        for n in nb4((x, y)):
            if 0 <= n[0] < W and 0 <= n[1] < H and n not in src:
                out.add(n)
    return out
r1 = ring(solid)
r2 = ring(solid | r1)
for p in r1:
    color[p] = rgb("c9a8ff", 150) if p[1] > 15 else rgb("ffe27a", 150)
for p in r2:
    color[p] = rgb("a98cff", 60) if p[1] > 15 else rgb("ffe27a", 60)

# ---- orbiting ghost-fires ----
def flame(ox, oy, rows, flip=False):
    fp = {"o": rgb("1f8fc4"), "a": AQ, "l": AQ_L, "w": rgb("ffffff")}
    cells = {}
    for j, row in enumerate(rows):
        row = row[::-1] if flip else row
        for i, ch in enumerate(row):
            if ch != ".":
                cells[(ox + i, oy + j)] = fp[ch]
    for p in ring(set(cells)):
        color[p] = rgb("5ff0f0", 100)
    color.update(cells)

BIG = ["..o....",
       "..oo...",
       "..oao..",
       ".oaaao.",
       "oaallao",
       "oalwwlo",
       "oalwwao",
       ".oaaao.",
       "..ooo.."]
SMALL = [".o...",
         ".oo..",
         "oaao.",
         "alwao",
         "oaao.",
         ".oo.."]
flame(0, 8, BIG)
flame(57, 8, BIG, True)
flame(1, 27, SMALL)
flame(58, 27, SMALL, True)
flame(12, 3, SMALL, True)
flame(47, 3, SMALL)

# ---- sparkles ----
for sx, sy in [(8, 2), (55, 2), (19, 9), (44, 9), (3, 42), (60, 41)]:
    color[(sx, sy)] = GW
    for n in nb4((sx, sy)):
        if n not in solid:
            color[n] = GL[:3] + (170,)

# ---- write the project ----
api = PixelCommandAPI.new(W, H, layered=False)
for (x, y), col in sorted(color.items(), key=lambda kv: (kv[0][1], kv[0][0])):
    if 0 <= x < W and 0 <= y < H:
        api.paint(x, y, col)
api.save(out_dir / "nushi.json")
api.export_png(out_dir / "nushi.png", output_resolution=(640, 640))
print("ok")
PY
