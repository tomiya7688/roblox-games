#!/usr/bin/env bash
# Reproduces tomoshibi.json (editable 32x32 project) and tomoshibi.png (512x512, nearest-neighbour, transparent).
# Drawing goes through the dot_editor backend (PixelCommandAPI) in one process; the CLI would reload the JSON per edit.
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
W = H = 32

K = (30, 36, 58, 255)        # dark outline
A = (244, 252, 255, 255)     # highlight
B = (190, 226, 247, 255)     # base pale blue
C = (138, 184, 220, 255)     # shade
WHITE = (255, 255, 255, 255) # eye glint
E = (27, 31, 59, 255)        # eye / mouth dark
O = (255, 226, 150, 255)     # lantern light core
R = (255, 150, 60, 255)      # lantern glass
F = (140, 78, 36, 255)       # lantern frame (drawn as outline-colour boundary anyway)


def body(x, y):
    px, py = x + 0.5, y + 0.5
    return ((px - 16) / 10.0) ** 2 + ((py - 12) / 9.0) ** 2 <= 1.0


def tail(x, y):
    if not (6 <= x <= 25) or y < 14:
        return False
    t = (x - 6) / 19.0
    # three wavy scallop tips at the bottom
    yb = 21 + round(4 * abs(math.sin(3 * math.pi * t)))
    half = 10 - max(0, y - 18) * 0.5
    return y <= yb and abs(x + 0.5 - 16) <= half


ARM = {(25, 16), (26, 16), (27, 16), (5, 17), (6, 17)}  # right arm holds the lantern, left arm is a stub
HANDLE = {(26, 17), (27, 17), (28, 17)}  # bail over the lantern, joins hand and cap
CAP = {(x, 18) for x in range(25, 30)}
GLASS = {(x, y) for x in range(25, 30) for y in range(19, 23)}
BOTTOM_CAP = {(x, 23) for x in range(25, 30)}
LANTERN = HANDLE | CAP | GLASS | BOTTOM_CAP
LANTERN_CORE = {(x, y) for x in (27, 28) for y in (20, 21)}

mask = set()
for y in range(H):
    for x in range(W):
        if body(x, y) or tail(x, y):
            mask.add((x, y))
mask |= ARM | LANTERN


def neighbours(x, y):
    return ((x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1))


boundary = {p for p in mask if any(n not in mask for n in neighbours(*p))}

api = PixelCommandAPI.new(W, H, layered=False)

# 1) closed dark outline, then flood-fill the inside with the base colour (tool's fill)
for (x, y) in boundary:
    api.paint(x, y, K)
api.fill(16, 8, B)

# 2) shading on the body (upper-left highlight, lower-right / tail shade)
for (x, y) in mask - boundary:
    if (x, y) in LANTERN or (x, y) in ARM:
        continue
    # smooth diagonal bands: light from upper-left, shade toward lower-right and the tail
    s = ((x + 0.5 - 16) / 10.0) * 0.8 + ((y + 0.5 - 12) / 9.0) * 0.6
    if s < -0.55:
        api.paint(x, y, A)
    elif s > 0.55 or y >= 21:
        api.paint(x, y, C)

# 3) arm and lantern
for (x, y) in ARM:
    if (x, y) not in boundary:
        api.paint(x, y, B)
for (x, y) in LANTERN:
    if (x, y) in boundary:
        continue
    api.paint(x, y, O if (x, y) in LANTERN_CORE else R)

# 4) big dark eyes with glints
for ex in (10, 19):
    for y in range(12, 16):
        for x in range(ex, ex + 3):
            api.paint(x, y, E)
    api.paint(ex, 12, WHITE)

# 5) small open mouth
api.paint(15, 17, E)
api.paint(16, 17, E)

out_json = out_dir / "tomoshibi.json"
out_png = out_dir / "tomoshibi.png"
api.save(out_json)
api.export_png(out_png, output_resolution=(512, 512))
print(f"wrote {out_json}")
print(f"wrote {out_png}")
PY
