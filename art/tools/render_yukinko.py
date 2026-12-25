#!/usr/bin/env python3
"""Night preview with matte cloth light, rim and see-through hem. NOT a Roblox render.

usage: render_yukinko.py model.obj [-o preview.png]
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
from build_yukinko_mesh import COLOURS, VEIL_ALPHA

SHEET = COLOURS["Body"][0]


def shade(color, material, pts, normals, view, lights):
    if material == "Plastic":                              # ground
        return np.clip(np.array(color) / 255 * (0.45 + 0.55 * np.clip(normals[..., 1:2], 0, 1)), 0, 1)
    if material == "Neon":
        return np.broadcast_to(np.array(color) / 255, normals.shape)
    body = np.allclose(color, SHEET, atol=1)
    out = cloth_lib.cloth_shade(color, normals, view, rim=0.0,
                                key=cloth_lib.camera_key(view) if body else (0.5, 0.6, -0.6))
    if body:
        edge = (1 - np.clip(-(normals * view).sum(-1), 0, 1))[..., None] ** 2.4
        out = out + edge * 0.7 * (np.array((240, 250, 255)) / 255 - out)
    return np.clip(out, 0, 1)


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
        im = cloth_lib.render_veiled(render_mesh.render, data, az, centre, extent, VEIL_ALPHA)
        ImageDraw.Draw(im).text((12, 10), label, fill=(170, 180, 210))
        sheet.paste(im, (w * i, 0))
    out = a.out or os.path.join(os.path.dirname(os.path.abspath(a.model)), "preview.png")
    sheet.save(out)
    print("wrote", out)


if __name__ == "__main__":
    main()
