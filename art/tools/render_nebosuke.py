#!/usr/bin/env python3
"""render_mesh.py with neutral (not night-blue) lighting, so the mint colours read true.

usage: render_nebosuke.py model.obj [-o preview.png]
"""
import sys

sys.dont_write_bytecode = True
import numpy as np

import render_mesh
import render_preview as rp


def shade(color, material, pts, normals, view, lights):
    base = np.array(color) / 255
    key = np.array([0.45, 0.7, -0.55])
    key = key / np.linalg.norm(key)
    light = 0.76 + 0.24 * np.clip(normals @ key, 0, 1)[..., None]
    return np.clip(base * light, 0, 1) * np.ones(3)


rp.shade = shade
render_mesh.main()
