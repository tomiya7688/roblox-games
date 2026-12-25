#!/usr/bin/env python3
"""render_mesh.py with soft matte cloth lighting. NOT a Roblox render.

usage: render_honyomi.py model.obj [-o preview.png]
"""
import sys

sys.dont_write_bytecode = True
import numpy as np

import cloth_lib
import render_mesh
import render_preview as rp


def shade(color, material, pts, normals, view, lights):
    if material == "Plastic":                              # ground
        return np.clip(np.array(color) / 255 * (0.45 + 0.55 * np.clip(normals[..., 1:2], 0, 1)), 0, 1)
    body = np.allclose(color, (160, 180, 205), atol=1)
    out = cloth_lib.cloth_shade(color, normals, view, rim=0.0,
                                key=cloth_lib.camera_key(view) if body else (0.6, 0.6, -0.55))
    if body:
        edge = (1 - np.clip(-(normals * view).sum(-1), 0, 1))[..., None] ** 2.4
        out = out + edge * 0.6 * (np.array((226, 240, 255)) / 255 - out)
    return np.clip(out, 0, 1)


rp.shade = shade
render_mesh.main()
