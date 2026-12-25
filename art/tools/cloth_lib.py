"""Reusable 'soft cloth' look for tube sheet-ghosts: drape folds, see-through hem, soft preview shading.

Geometry: add drape_folds() to the radius of the sheet.
Transparency: split the sheet's faces with veil_part() (same vertices/normals, so no shading seam).
Preview: cloth_shade() for matte light + rim, render_veiled() for the see-through parts.
"""
import numpy as np
from PIL import Image


def _smooth(x):
    x = np.clip(x, 0, 1)
    return x * x * (3 - 2 * x)


def drape_folds(th, v, top, bottom, lobes=5, hem_depth=0.8, pleats=8, pleat_depth=1.2,
                face_calm=0.8):
    """Radius offset (art px) of vertical folds that open out from v=top to v=bottom.

    th = 0 is the front. `lobes` line up with a cos(lobes*th) hem; `pleats` are finer,
    slightly slanted folds. face_calm damps folds on the upper front so the face stays clean.
    """
    low = _smooth((v - top) / (bottom - top))
    sway = 0.7 * np.sin(2 * th + 1.0) - 1.6 * low          # folds wander like hanging cloth
    fine = np.cos(pleats * th + sway) * (0.75 + 0.25 * np.cos(2 * th - 0.7))
    front = np.clip(np.cos(th), 0, 1) ** 2 * (1 - _smooth((low - 0.45) / 0.4))
    calm = 1 - face_calm * front
    return calm * (pleat_depth * low * fine) + hem_depth * low ** 2 * np.cos(lobes * th)


def veil_rows(th, t, wave=0.05, lobes=5):
    """Warp grid rows t (0..1) so they dip and rise with the folds; returns s[th, t].

    Faces are then assigned to veil parts by row (veil_part), so the borders stay smooth curves.
    """
    w = np.cos(lobes * th) + 0.4 * np.sin(3 * th + 0.5)
    return t - wave * w * np.sin(np.pi * t) ** 0.5 * _smooth(t * 1.4)


def veil_part(t, edges=(0.55, 0.62, 0.69, 0.75, 0.81, 0.87, 0.93)):
    """0 = opaque, 1.. = increasingly see-through, from the unwarped row position t."""
    return int(sum(t > e for e in edges))


def cloth_shade(color, normals, view, key=(0.75, 0.5, -0.45), rim_colour=(235, 250, 255), rim=0.45):
    """Matte wrapped diffuse plus a soft rim light. No specular."""
    base = np.array(color) / 255
    k = np.array(key) / np.linalg.norm(key)
    lit = np.clip(normals @ k * 0.7 + 0.3, 0, 1)[..., None]
    shadow, light = np.array([0.66, 0.70, 0.78]), np.array([1.02, 1.02, 1.01])
    out = base * (shadow + (light - shadow) * lit)
    edge = (1 - np.clip(-(normals * view).sum(-1), 0, 1))[..., None] ** 2.2
    return np.clip(out + edge * rim * (np.array(rim_colour) / 255 - out), 0, 1)


def render_veiled(plain_render, data, azimuth, centre, extent, transparency):
    """Approximate Part.Transparency: transparency = {group name: 0..1}."""
    v, vn, groups, colours = data

    def draw(skip=None):
        sub = {k: g for k, g in groups.items() if k != skip}
        return np.array(plain_render((v, vn, sub, colours), azimuth, centre, extent), float)

    full = draw()
    img = full.copy()
    for name, t in transparency.items():
        img += t * (draw(name) - full)
    return Image.fromarray(np.clip(img, 0, 255).astype(np.uint8))


def camera_key(view, side=-0.85, up=0.45, towards=0.4):
    """Preview key light that rakes across the model from the camera's side, so folds read in every view."""
    fwd = view.reshape(-1, 3).mean(0)
    fwd /= np.linalg.norm(fwd)
    right = np.cross(fwd, [0.0, 1.0, 0.0])
    right /= np.linalg.norm(right)
    k = right * side + np.array([0.0, up, 0.0]) - fwd * towards
    return k / np.linalg.norm(k)


def soft_pleats(th, v, top, bottom, n=8, depth=0.9, calm_v=None, calm=0.9):
    """Radius offset (art px) of round-ridged hanging folds, deepening from v=top to v=bottom.

    Vertical only (never bands). calm_v damps the upper front down to that row (the face).
    """
    low = _smooth((v - top) / (bottom - top))
    phi = n / 2 * th + 0.55 * np.sin(2 * th + 1.0) + 0.3 * np.sin(3 * th) - 0.5 * low
    ridge = np.sqrt(np.cos(phi) ** 2 + 0.02) - 0.66
    amp = 1 + 0.25 * np.sin(2 * th - 0.7)
    if calm_v is not None:
        front = np.clip(np.cos(th), 0, 1) ** 1.5 * (1 - _smooth((v - calm_v) / 7.0))
        amp = amp * (1 - calm * front)
    return 2 * depth * low * amp * ridge
