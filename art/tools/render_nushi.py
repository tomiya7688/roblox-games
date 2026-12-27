#!/usr/bin/env python3
"""Night preview of the nushi: cloth light, rim, see-through hems, glowing fires. NOT a Roblox render.

usage: render_nushi.py model.obj [-o preview.png]
"""
import argparse
import os
import sys

sys.dont_write_bytecode = True
import numpy as np
from PIL import Image, ImageDraw

import cloth_lib
import render_mesh
import render_preview as rp
from build_nushi_mesh import ALPHA, COLOURS, PEARL


def shade(color, material, pts, normals, view, lights):
    if material == "Plastic":                              # ground
        return np.clip(np.array(color) / 255 * (0.45 + 0.55 * np.clip(normals[..., 1:2], 0, 1)), 0, 1)
    name, (_, mat) = min(COLOURS.items(), key=lambda kv: np.abs(np.subtract(kv[1][0], color)).sum())
    base = np.array(color) / 255
    if mat == "Neon" or name in ("Eyes", "Iris", "Mouth", "Blush"):
        return np.broadcast_to(base, normals.shape)
    facing = np.clip(-(normals * view).sum(-1), 0, 1)[..., None]
    key = cloth_lib.camera_key(view)
    if mat in ("Metal", "Glass"):
        lit = np.clip(normals @ key, 0, 1)[..., None]
        half = key - view
        half /= np.linalg.norm(half, axis=-1, keepdims=True)
        spec = np.clip((normals * half).sum(-1), 0, 1)[..., None] ** 30
        return np.clip(base * (0.66 + 0.5 * lit) + 0.65 * spec, 0, 1)
    pearl = np.allclose(color, PEARL, atol=1)
    out = cloth_lib.cloth_shade(color, normals, view, rim=0.0, key=key)
    edge = (1 - facing) ** (2.4 if pearl else 3.0)
    rim = np.array((226, 214, 255) if pearl else (196, 168, 255)) / 255
    return np.clip(out + edge * (0.75 if pearl else 0.55) * (rim - out), 0, 1)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("model")
    ap.add_argument("-o", "--out")
    a = ap.parse_args()
    rp.shade = shade
    data = render_mesh.load_obj(a.model)
    lo, hi = data[0].min(0), data[0].max(0)
    lo[1] = min(lo[1], 0)
    centre = (lo + hi) / 2
    w, h = rp.W, rp.H
    extent = max(hi[1] - lo[1], (hi[0] - lo[0]) * h / w, (hi[2] - lo[2]) * h / w)
    views = [("front", 0), ("3/4", 38), ("side", 90), ("back", 180)]
    sheet = Image.new("RGB", (w * len(views), h))
    for i, (label, az) in enumerate(views):
        im = cloth_lib.render_veiled(render_mesh.render, data, az, centre, extent, ALPHA)
        ImageDraw.Draw(im).text((12, 10), label, fill=(170, 180, 210))
        sheet.paste(im, (w * i, 0))
    out = a.out or os.path.join(os.path.dirname(os.path.abspath(a.model)), "preview.png")
    sheet.save(out)
    print("wrote", out)


if __name__ == "__main__":
    main()
