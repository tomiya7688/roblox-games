#!/usr/bin/env python3
"""Night preview for hotarubi: render_mesh.py with warm light, see-through flames and a golden halo.

usage: render_hotarubi.py model.obj [-o preview.png]
The halo only approximates the Highlight/bloom in Roblox. NOT a Roblox render.
"""
import sys

sys.dont_write_bytecode = True
import numpy as np
from PIL import Image, ImageFilter

import cloth_lib
import render_mesh
import render_preview as rp
from build_hotarubi_mesh import TRANSPARENCY

FLAME_T = 0.25
EMISSIVE = ((255, 184, 70), (255, 240, 172), (255, 255, 255))
GOLD = np.array([255, 196, 90]) / 255
plain_render = render_mesh.render


def shade(color, material, pts, normals, view, lights):
    base = np.array(color) / 255
    if material == "Plastic":                              # ground
        key = np.array([0.45, 0.7, -0.55])
        key = key / np.linalg.norm(key)
        return np.clip(base * (0.45 + 0.55 * np.clip(normals @ key, 0, 1))[..., None], 0, 1)
    if any(np.allclose(color, e, atol=1) for e in EMISSIVE):
        return np.broadcast_to(base, pts.shape).copy()
    if max(color) < 200:                                   # face: no glow, no rim
        return cloth_lib.cloth_shade(color, normals, view, rim=0.0)
    # the sheet glows from within: warm on every side (front and back lit alike), never grey
    mirrored = np.array(normals)
    mirrored[..., 2] = -np.abs(mirrored[..., 2])
    k = np.array((0.6, 0.55, -0.55))
    lit = np.clip(mirrored @ (k / np.linalg.norm(k)) * 0.7 + 0.3, 0, 1)[..., None]
    shadow, light = np.array([0.88, 0.70, 0.54]), np.array([1.0, 0.99, 0.94])
    out = base * (shadow + (light - shadow) * lit)
    edge = (1 - np.clip(-(normals * view).sum(-1), 0, 1))[..., None] ** 2.2
    out = out + edge * 0.6 * (np.array((255, 244, 196)) / 255 - out)
    glow = np.array([255, 180, 90]) / 255 * 0.14
    return np.clip(1 - (1 - out) * (1 - glow), 0, 1)


def render(data, azimuth, centre, extent):
    v, vn, groups, colours = data

    see = {k: t for k, t in TRANSPARENCY.items() if k in groups}

    def draw(keep):
        sub = {k: g for k, g in groups.items() if keep(k)}
        return np.array(cloth_lib.render_veiled(plain_render, (v, vn, sub, colours), azimuth,
                                                centre, extent, see), float) / 255

    outer = lambda k: k.startswith("Flame") and "Core" not in k
    full, inner, empty = draw(lambda k: True), draw(lambda k: not outer(k)), draw(lambda k: False)
    img = full * (1 - FLAME_T) + inner * FLAME_T
    white = np.array(plain_render((v, vn, groups, {k: [255, 255, 255] for k in colours}),
                                  azimuth, centre, extent), float) / 255
    cov = np.clip((white - empty).max(-1) / np.maximum((1 - empty).max(-1), 1e-3), 0, 1)
    m = Image.fromarray((cov * 255).astype(np.uint8))
    halo = sum(np.array(m.filter(ImageFilter.GaussianBlur(r)), float) / 255 * k
               for r, k in ((5, 0.75), (16, 0.55)))
    img = img + (np.clip(halo, 0, 0.8) * (1 - cov))[..., None] * GOLD * (1 - empty)
    flames = np.abs(full - draw(lambda k: not k.startswith("Flame"))).max(-1) > 0.05
    f = Image.fromarray((flames * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(9))
    img = 1 - (1 - img) * (1 - np.array(f, float)[..., None] / 255 * 0.45 * GOLD)
    return Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8))


rp.shade = shade
render_mesh.render = render
render_mesh.main()
