#!/usr/bin/env python3
"""render_mesh.py with soft cloth lighting and the see-through hem of nebosuke.

usage: render_nebosuke.py model.obj [-o preview.png]
Only approximates Roblox (Fabric texture and Highlight are not reproduced).
"""
import sys

sys.dont_write_bytecode = True
import numpy as np

import cloth_lib
import render_mesh
import render_preview as rp
from build_nebosuke_mesh import TRANSPARENCY

plain_render = render_mesh.render


def shade(color, material, pts, normals, view, lights):
    if material == "Plastic":                              # ground
        return np.clip(np.array(color) / 255 * (0.45 + 0.55 * np.clip(normals[..., 1:2], 0, 1)), 0, 1)
    soft = max(color) < 100                                # dark face parts get no rim
    return cloth_lib.cloth_shade(color, normals, view, rim=0.0 if soft else 0.3)


def render(data, azimuth, centre, extent):
    return cloth_lib.render_veiled(plain_render, data, azimuth, centre, extent, TRANSPARENCY)


rp.shade = shade
render_mesh.render = render
render_mesh.main()
