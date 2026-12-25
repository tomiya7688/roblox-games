#!/usr/bin/env python3
"""Night preview of an OBJ+MTL model (front, 3/4, side, back), smooth shaded.

usage: render_mesh.py model.obj [-o preview.png]
Materials named Eye*/Glint* are drawn as Neon. NOT a Roblox render.
"""
import argparse
import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

import render_preview as rp

W, H, SS = rp.W, rp.H, rp.SS
LIGHT = (np.array([0, 3.7, -1.45]), np.array([205, 255, 110]) / 255, 6, 0.6)


def load_obj(path):
    colours, name = {}, None
    with open(os.path.splitext(path)[0] + ".mtl") as f:
        for line in f:
            p = line.split()
            if p[:1] == ["newmtl"]:
                name = p[1]
            elif p[:1] == ["Kd"]:
                colours[name] = [float(x) * 255 for x in p[1:]]
    v, n, groups = [], [], {}
    with open(path) as f:
        for line in f:
            p = line.split()
            if not p:
                continue
            if p[0] == "v":
                v.append([float(x) for x in p[1:]])
            elif p[0] == "vn":
                n.append([float(x) for x in p[1:]])
            elif p[0] == "usemtl":
                cur = groups.setdefault(p[1], [])
            elif p[0] == "f":
                cur.append([[int(i) - 1 for i in c.split("//")] for c in p[1:]])
    return np.array(v), np.array(n), {k: np.array(g) for k, g in groups.items()}, colours


def render(data, azimuth, centre, extent):
    v, vn, groups, colours = data
    w, h = W * SS, H * SS
    az, elev = math.radians(azimuth), math.radians(8)
    to_cam = np.array([math.sin(az) * math.cos(elev), math.sin(elev), -math.cos(az) * math.cos(elev)])
    fov = math.radians(24)
    dist = extent / 2 / math.tan(fov / 2) * 1.18
    origin = centre + to_cam * dist
    fwd = -to_cam
    right = np.cross(fwd, [0, 1, 0])
    right /= np.linalg.norm(right)
    up = np.cross(right, fwd)
    scale = math.tan(fov / 2)

    rel = v - origin
    depth = rel @ fwd
    sx = (rel @ right) / depth / scale * (h / 2) + w / 2
    sy = h / 2 - (rel @ up) / depth / scale * (h / 2)

    xs = (np.arange(w) + 0.5 - w / 2) / (h / 2) * scale
    ys = (h / 2 - np.arange(h) - 0.5) / (h / 2) * scale
    dirs = fwd + xs[None, :, None] * right + ys[:, None, None] * up
    dirs /= np.linalg.norm(dirs, axis=-1, keepdims=True)
    grad = np.linspace(0, 1, h)[:, None, None]
    out = np.array(rp.BG_TOP * (1 - grad) + rp.BG_BOT * grad)
    out = np.broadcast_to(out, (h, w, 3)).copy()
    tg = np.where(dirs[..., 1] < -1e-6, -origin[1] / np.minimum(dirs[..., 1], -1e-6), np.inf)
    m = tg < dist * 3
    if m.any():
        pts = origin + tg[m][:, None] * dirs[m]
        nn = np.broadcast_to([0.0, 1.0, 0.0], pts.shape)
        floor = rp.shade([40, 46, 62], "Plastic", pts, nn, dirs[m], [LIGHT])
        fade = np.clip(1 - np.linalg.norm(pts[:, [0, 2]], axis=1) / 11, 0, 1)[:, None]
        out[m] = out[m] * (1 - fade) + floor * fade

    zbuf = np.full((h, w), np.inf)
    glow = np.zeros((h, w, 3))
    for name, faces in groups.items():
        neon = name.startswith(("Eye", "Glint"))
        for tri in faces:
            i, j = tri[:, 0], tri[:, 1]
            x, y, z = sx[i], sy[i], depth[i]
            area = (x[1] - x[0]) * (y[2] - y[0]) - (x[2] - x[0]) * (y[1] - y[0])
            if area >= 0:          # back face (Roblox culls these too)
                continue
            x0, x1 = max(int(x.min()), 0), min(int(x.max()) + 1, w)
            y0, y1 = max(int(y.min()), 0), min(int(y.max()) + 1, h)
            if x0 >= x1 or y0 >= y1:
                continue
            px, py = np.meshgrid(np.arange(x0, x1) + 0.5, np.arange(y0, y1) + 0.5)
            b1 = ((px - x[0]) * (y[2] - y[0]) - (x[2] - x[0]) * (py - y[0])) / area
            b2 = ((x[1] - x[0]) * (py - y[0]) - (px - x[0]) * (y[1] - y[0])) / area
            bary = np.stack([1 - b1 - b2, b1, b2], -1)
            persp = bary / z
            zz = 1 / persp.sum(-1)
            hit = (bary >= -1e-6).all(-1) & (zz < zbuf[y0:y1, x0:x1])
            if not hit.any():
                continue
            wts = persp[hit] * zz[hit][:, None]
            pts = wts @ v[i]
            nrm = wts @ vn[j]
            nrm /= np.linalg.norm(nrm, axis=1, keepdims=True)
            view = pts - origin
            view /= np.linalg.norm(view, axis=1, keepdims=True)
            col = rp.shade(colours[name], "Neon" if neon else "SmoothPlastic", pts, nrm, view, [LIGHT])
            sub = (slice(y0, y1), slice(x0, x1))
            zbuf[sub][hit] = zz[hit]
            out[sub][hit] = col
            glow[sub][hit] = col if neon else 0

    def small(a):
        return Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8)).resize((W, H), Image.LANCZOS)

    img = np.array(small(out), float) / 255
    g = small(glow)
    for radius, k in ((5, 0.4), (18, 0.4)):
        halo = np.array(g.filter(ImageFilter.GaussianBlur(radius)), float) / 255
        img = 1 - (1 - img) * (1 - np.clip(halo * k, 0, 1))
    return Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8))


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("model")
    ap.add_argument("-o", "--out")
    a = ap.parse_args()
    data = load_obj(a.model)
    lo, hi = data[0].min(0), data[0].max(0)
    lo[1] = min(lo[1], 0)
    centre = (lo + hi) / 2
    extent = max(hi[1] - lo[1], (hi[0] - lo[0]) * H / W, (hi[2] - lo[2]) * H / W)
    views = [("front", 0), ("3/4", 38), ("side", 90), ("back", 180)]
    sheet = Image.new("RGB", (W * len(views), H))
    for i, (label, az) in enumerate(views):
        im = render(data, az, centre, extent)
        ImageDraw.Draw(im).text((12, 10), label, fill=(170, 180, 210))
        sheet.paste(im, (W * i, 0))
    out = a.out or os.path.join(os.path.dirname(os.path.abspath(a.model)), "preview.png")
    sheet.save(out)
    print("wrote", out)


if __name__ == "__main__":
    main()
