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
    return cloth_lib.cloth_shade(color, normals, view, key=(0.6, 0.6, -0.55),
                                 rim_colour=(220, 235, 255), rim=0.4 if body else 0.0)


rp.shade = shade
render_mesh.main()
