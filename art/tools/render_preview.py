#!/usr/bin/env python3
"""Ray-cast an approximate preview of model.json (front, 3/4, side; night).

usage: render_preview.py model.json [-o preview.png]
Needs numpy + Pillow. NOT a Roblox render: no shadows, Future lighting,
bloom settings or material textures.
"""
import argparse
import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

import model_lib

W, H, SS = 460, 560, 2
BG_TOP, BG_BOT = np.array([10, 12, 30]) / 255, np.array([24, 28, 52]) / 255


def dot(a, b):
    return (a * b).sum(-1)


def quadratic(o, d):
    """Nearest hit of rays o + t d with the unit sphere/circle."""
    a, b, c = dot(d, d), dot(o, d), (o * o).sum() - 1
    disc = b * b - a * c
    t = np.where(disc > 0, (-b - np.sqrt(np.maximum(disc, 0))) / np.maximum(a, 1e-12), np.inf)
    return t, disc


def convex(o, d, planes):
    """Ray vs convex solid given as (outward normal, offset) planes."""
    near = np.full(d.shape[:-1], -np.inf)
    far = np.full(d.shape[:-1], np.inf)
    nn = np.zeros(d.shape)
    for n, k in planes:
        n = np.array(n, float)
        k = k / np.linalg.norm(n)
        n = n / np.linalg.norm(n)
        denom = d @ n
        denom = np.where(np.abs(denom) < 1e-9, 1e-9, denom)
        t = (k - o @ n) / denom
        enter = (denom < 0) & (t > near)
        near = np.where(enter, t, near)
        nn[enter] = n
        far = np.where(denom > 0, np.minimum(far, t), far)
    return np.where(near <= far, near, np.inf), nn


def intersect(p, origin, dirs):
    rot = np.array(model_lib.rotation_matrix(p["rotation"]))
    o = (origin - np.array(p["position"])) @ rot  # into local space
    d = dirs @ rot
    half = np.array(p["size"]) / 2
    shape = p["shape"]
    if shape in ("Ball", "Ellipsoid"):
        r = np.full(3, half.min()) if shape == "Ball" else half
        t, _ = quadratic(o / r, d / r)
        hit = o + np.where(np.isfinite(t), t, 0)[..., None] * d
        n = hit / (r * r)
    elif shape == "Cylinder":
        r = min(half[1], half[2])
        t, _ = quadratic(o[1:] / r, d[..., 1:] / r)
        x = o[0] + np.where(np.isfinite(t), t, 0) * d[..., 0]
        side = np.where(np.abs(x) <= half[0], t, np.inf)
        hit = o + np.where(np.isfinite(side), side, 0)[..., None] * d
        n = hit * np.array([0, 1, 1])
        dx = np.where(np.abs(d[..., 0]) < 1e-9, 1e-9, d[..., 0])
        cap_x = np.where(dx > 0, -half[0], half[0])
        tc = (cap_x - o[0]) / dx
        ch = o + tc[..., None] * d
        cap = np.where(ch[..., 1] ** 2 + ch[..., 2] ** 2 <= r * r, tc, np.inf)
        use_cap = cap < side
        t = np.where(use_cap, cap, side)
        n[use_cap] = 0
        n[..., 0] = np.where(use_cap, np.sign(cap_x), n[..., 0])
    else:
        hx, hy, hz = half
        planes = [((1, 0, 0), hx), ((-1, 0, 0), hx), ((0, -1, 0), hy), ((0, 0, 1), hz)]
        if shape == "Block":
            planes += [((0, 1, 0), hy), ((0, 0, -1), hz)]
        else:  # Wedge: slope from bottom-front (-Z) edge up to top-back edge
            planes += [((0, hz, -hy), 0)]
        t, n = convex(o, d, planes)
    n = n / np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-9)
    return t, n @ rot.T


def shade(color, material, pts, normals, view, lights):
    base = np.array(color) / 255
    if material == "Neon":
        rim = 0.85 + 0.25 * np.clip(-dot(normals, view), 0, 1)[..., None]
        return np.clip(base * rim, 0, 1)
    key = np.array([0.45, 0.7, -0.55])
    key = key / np.linalg.norm(key)
    light = np.array([0.42, 0.45, 0.58]) + np.clip(normals @ key, 0, 1)[..., None] * np.array([0.50, 0.53, 0.62])
    for pos, col, rng, bright in lights:
        v = pos - pts
        dist = np.linalg.norm(v, axis=-1)
        wrap = np.clip((dot(normals, v) / np.maximum(dist, 1e-6) + 0.3) / 1.3, 0, 1)
        fall = np.clip(1 - dist / rng, 0, 1) ** 2
        light = light + (wrap * fall * bright * 0.6)[..., None] * col
    out = base * light
    if material in ("Glass", "SmoothPlastic", "Metal"):
        half = key - view
        half = half / np.linalg.norm(half, axis=-1, keepdims=True)
        out = out + (np.clip(dot(normals, half), 0, 1) ** 40 * 0.12)[..., None]
    return np.clip(out, 0, 1)


def render(model, azimuth, centre, extent):
    w, h = W * SS, H * SS
    az = math.radians(azimuth)
    elev = math.radians(8)
    to_cam = np.array([math.sin(az) * math.cos(elev), math.sin(elev), -math.cos(az) * math.cos(elev)])
    fov = math.radians(24)
    dist = extent / 2 / math.tan(fov / 2) * 1.18
    origin = centre + to_cam * dist
    fwd = -to_cam
    right = np.cross(fwd, [0, 1, 0])
    right /= np.linalg.norm(right)
    up = np.cross(right, fwd)
    scale = math.tan(fov / 2)
    xs = (np.arange(w) + 0.5 - w / 2) / (h / 2) * scale
    ys = (h / 2 - np.arange(h) - 0.5) / (h / 2) * scale
    dirs = fwd + xs[None, :, None] * right + ys[:, None, None] * up
    dirs /= np.linalg.norm(dirs, axis=-1, keepdims=True)

    lights = [(np.array(p["position"], float), np.array(p["light"]["color"]) / 255,
               p["light"]["range"], p["light"]["brightness"])
              for p in model["parts"] if "light" in p]

    grad = np.linspace(0, 1, h)[:, None, None]
    back = np.broadcast_to(BG_TOP * (1 - grad) + BG_BOT * grad, (h, w, 3)).copy()
    # ground at y = 0 so the lamp light is visible
    tg = np.where(dirs[..., 1] < -1e-6, -origin[1] / np.minimum(dirs[..., 1], -1e-6), np.inf)
    m = tg < dist * 3
    if m.any():
        pts = origin + tg[m][:, None] * dirs[m]
        n = np.broadcast_to([0.0, 1.0, 0.0], pts.shape)
        floor = shade([40, 46, 62], "Plastic", pts, n, dirs[m], lights)
        fade = np.clip(1 - np.linalg.norm(pts[:, [0, 2]], axis=1) / 11, 0, 1)[:, None]
        back[m] = back[m] * (1 - fade) + floor * fade

    parts = [p for p in model["parts"] if p["transparency"] < 1]
    ts = np.full((len(parts), h, w), np.inf)
    cols = np.zeros((len(parts), h, w, 3), np.float32)
    for i, p in enumerate(parts):
        t, n = intersect(p, origin, dirs)
        m = np.isfinite(t) & (t > 0)
        ts[i][m] = t[m]
        cols[i][m] = shade(p["color"], p["material"], origin + t[m][:, None] * dirs[m], n[m], dirs[m], lights)

    order = np.argsort(ts, axis=0)
    out = np.zeros((h, w, 3))
    glow = np.zeros((h, w, 3))
    remain = np.ones((h, w, 1))
    alpha = np.array([1 - p["transparency"] for p in parts])
    neon = np.array([p["material"] == "Neon" for p in parts])
    for k in range(min(len(parts), 8)):
        idx = order[k]
        hit = np.isfinite(np.take_along_axis(ts, idx[None], 0)[0])[..., None]
        c = np.take_along_axis(cols, idx[None, ..., None], 0)[0]
        a = alpha[idx][..., None] * hit
        out += remain * a * c
        glow += remain * a * c * neon[idx][..., None]
        remain = remain * (1 - a)
    out += remain * back

    def small(x):
        return Image.fromarray((np.clip(x, 0, 1) * 255).astype(np.uint8)).resize((W, H), Image.LANCZOS)

    img = np.array(small(out), float) / 255
    g = small(glow)
    for radius, k in ((6, 0.55), (22, 0.6)):
        halo = np.array(g.filter(ImageFilter.GaussianBlur(radius)), float) / 255
        img = 1 - (1 - img) * (1 - np.clip(halo * k, 0, 1))
    return Image.fromarray((np.clip(img, 0, 1) * 255).astype(np.uint8))


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("model")
    ap.add_argument("-o", "--out")
    a = ap.parse_args()
    model = model_lib.load(a.model)
    out = a.out or os.path.join(os.path.dirname(os.path.abspath(a.model)), "preview.png")
    vis = [p for p in model["parts"] if p["transparency"] < 1]
    lo = np.min([np.array(p["position"]) - max(p["size"]) / 2 for p in vis], axis=0)
    hi = np.max([np.array(p["position"]) + max(p["size"]) / 2 for p in vis], axis=0)
    lo[1] = min(lo[1], 0)
    centre = (lo + hi) / 2
    extent = max(hi[1] - lo[1], (hi[0] - lo[0]) * H / W, (hi[2] - lo[2]) * H / W)
    views = [("front", 0), ("3/4", 38), ("side", 90)]
    sheet = Image.new("RGB", (W * len(views), H))
    for i, (label, az) in enumerate(views):
        im = render(model, az, centre, extent)
        ImageDraw.Draw(im).text((12, 10), label, fill=(170, 180, 210))
        sheet.paste(im, (W * i, 0))
    sheet.save(out)
    print("wrote", out)


if __name__ == "__main__":
    main()
