#!/usr/bin/env python3
"""Procedural legendary ghost 'nushi' -> Nushi.obj + .mtl + set_appearance.lua.

usage: build_nushi_mesh.py [out_dir]
Layout is in art pixels of dots/nushi/nushi.png (64x64 grid): u = image right, v = image down.
Model space: studs, Y up, front faces -Z (so image right = -X). One ghost sheet from crown to
hem, a high-collared royal mantle behind it, gold crown, chest jewel and ghost fires.
"""
import os
import sys

sys.dont_write_bytecode = True
import numpy as np

from build_ghost_mesh import Mesh, smoothstep
from build_nebosuke_mesh import loft
from build_yukinko_mesh import open_strip
from cloth_lib import soft_pleats, veil_part, veil_rows

S, LIFT = 0.115, 0.9
CU, BOTTOM = 32.0, 62.0
TOP, DOME_CY, R = 12.6, 27.0, 13.0
DOME_S = 0.36
DRIFT = 1.2
N_TH = 52
# hem fades: many thin slices with tiny steps, so each reads as one smooth gradient
VEILS = 8
VEIL_EDGES = tuple(np.linspace(0.80, 1.0, VEILS + 1)[:-1])
VEIL_ALPHA = {f"Veil{k}": round(0.007 * k, 3) for k in range(1, VEILS + 1)}
CAPE_VEILS = 8
GRADS = 24                               # shoulder gradient: the ghost's own pearl turns violet
CAPE_EDGES = tuple(np.linspace(0.80, 1.0, CAPE_VEILS + 1))
ALPHA = {**VEIL_ALPHA, "GlintFlame": 0.38,
         **{f"CapeHem{k}": round(0.012 * k, 3) for k in range(1, CAPE_VEILS + 1)}}

PEARL = (232, 238, 254)
LAVENDER = (184, 168, 238)
VIOLET, DEEP = (112, 78, 198), (142, 112, 224)


def mix(a, b, k):
    return tuple(int(round(x + (y - x) * k)) for x, y in zip(a, b))


def ramp(k):
    """Pearl -> lavender -> violet as one smooth curve."""
    return mix(mix(PEARL, LAVENDER, k), mix(LAVENDER, VIOLET, k), k)


COLOURS = {
    "Body":       (PEARL, "Fabric"),
    **{name: (PEARL, "Fabric") for name in VEIL_ALPHA},
    **{f"Shoulder{k}": (ramp(k / GRADS), "Fabric") for k in range(GRADS)},
    "Cape":       (VIOLET, "Fabric"),
    **{f"CapeHem{k}": (mix(VIOLET, DEEP, k / CAPE_VEILS), "Fabric") for k in range(1, CAPE_VEILS + 1)},
    "Lining":     ((46, 36, 104), "Fabric"),
    "Trim":       ((240, 188, 62), "Metal"),
    "Crown":      ((250, 196, 56), "Metal"),
    "CrownShade": ((184, 122, 36), "Metal"),
    "Ruby":       ((226, 42, 100), "Glass"),
    "Aqua":       ((60, 216, 222), "Glass"),
    "Eyes":       ((30, 24, 66), "SmoothPlastic"),
    "Iris":       ((52, 190, 212), "SmoothPlastic"),
    "Mouth":      ((66, 34, 80), "SmoothPlastic"),
    "Glint":      ((252, 254, 255), "Neon"),
    "Blush":      ((246, 172, 204), "SmoothPlastic"),
    "GlintFlame": ((54, 190, 226), "Neon"),
    "GlintCore":  ((206, 255, 250), "Neon"),
    "GlintSpark": ((255, 222, 128), "Neon"),
}


def mesh_of(meshes, name):
    return meshes.setdefault(name, Mesh())


# ---------------------------------------------------------------- ghost sheet
def hem(th):
    lobe = np.abs(np.cos(4 * th + 0.12 * np.sin(2 * th))) ** 0.65
    return 57.2 + 3.6 * lobe + 0.5 * np.cos(2 * th + 0.6) * np.sin(th / 2) ** 2


def side_radius(v):
    """Below the dome the sheet only ever widens."""
    return R + 5.6 * np.clip((v - DOME_CY) / 33.0, 0, 1.15) ** 1.25


def profile(th, s):
    phi = np.clip(s / DOME_S, 0, 1) * np.pi / 2
    k = np.clip((s - DOME_S) / (1 - DOME_S), 0, 1)
    dome_v = DOME_CY - (DOME_CY - TOP) * np.clip(np.cos(phi), 0, 1) ** (2 / 2.15)
    v = np.where(s < DOME_S, dome_v, DOME_CY + (hem(th) - DOME_CY) * k)
    r = np.where(s < DOME_S, R * np.sin(phi) ** (2 / 2.15), side_radius(v))
    under = smoothstep((deg(th) - 40) / 35.0) * smoothstep((v - cape_top(th)) / 6.0)  # hidden by mantle
    plain = r
    r = r + soft_pleats(th, v, 24.0, 52.0, 10, 4.0, calm_v=42.0, calm=0.85)
    r = r + soft_pleats(th + 0.37, v, 34.0, 56.0, 13, 0.8, calm_v=46.0, calm=1.0)
    r = r - (r - plain) * under
    front = np.clip(np.cos(th), 0, 1) ** 0.5
    air = np.sin(np.clip((v - 30) / 24, 0, 1) * np.pi / 2) ** 1.6
    r = r + (1 - 0.8 * front) * air * (1.2 + 0.4 * np.sin(3 * th + 1))
    r = r - 1.6 * np.clip((s - 0.9) / 0.1, 0, 1) ** 2
    return r, v


def surface(th, s):
    th, s = np.asarray(th, float), np.asarray(s, float)
    r, v = profile(th, s)
    drift = DRIFT * smoothstep((v - 34) / 28) ** 1.5
    r_z = r * (1 - 0.08 * np.cos(th) ** 2) * (1 - 0.08 * np.clip(-np.cos(th), 0, 1))
    return np.stack([-r * np.sin(th) * S, (BOTTOM - v) * S + LIFT,
                     (-r_z * np.cos(th) + drift) * S], -1)


def surface_normal(th, s):
    th, s = np.asarray(th, float), np.asarray(s, float)
    sc = np.clip(s, 0.002, 1.0)
    e = 1e-4
    n = np.cross(surface(th, sc + e) - surface(th, sc - e), surface(th + e, sc) - surface(th - e, sc))
    n = n / np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-12)
    return np.where((s < 0.002)[..., None], [0.0, 1.0, 0.0], n)


def s_of(th, v):
    if v < DOME_CY:
        c = ((DOME_CY - v) / (DOME_CY - TOP)) ** (2.15 / 2)
        return DOME_S * np.arccos(np.clip(c, 0, 1)) / (np.pi / 2)
    return DOME_S + (1 - DOME_S) * (v - DOME_CY) / (hem(th) - DOME_CY)


def front_point(u, v, lift):
    rad = profile(0.0, s_of(0.0, v))[0]
    th = np.arcsin(np.clip((u - CU) / rad, -0.985, 0.985))
    s = s_of(th, v)
    n = surface_normal(th, s)
    return surface(th, s) + n * lift * S, n


def build_body(meshes):
    ths = np.linspace(-np.pi, np.pi, N_TH + 1)
    ts = np.r_[np.linspace(0, DOME_S, 9), np.linspace(DOME_S, VEIL_EDGES[0], 8)[1:-1],
                VEIL_EDGES, 1.0]
    TH, T = np.meshgrid(ths, ts, indexing="ij")
    W = veil_rows(TH, T, 0.032, 8)
    W[:, -1] = 1.0
    P, N = surface(TH, W), surface_normal(TH, W)
    parts = ["Body", *VEIL_ALPHA]
    for i in range(N_TH):
        for j in range(len(ts) - 1):
            m = mesh_of(meshes, parts[veil_part((ts[j] + ts[j + 1]) / 2, VEIL_EDGES)])
            a, b, c, d = (m.vert(P[x, y], N[x, y])
                          for x, y in ((i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)))
            if j:
                m.tri(a, b, c)
            m.tri(a, c, d)
    edge = surface(ths[:-1], np.array([s_of(t, 50.0) for t in ths[:-1]]))   # inner floor
    centre = edge.mean(0)
    rings = []
    for k in (0.0, 0.5, 1.0):
        ring = centre + (edge - centre) * (1 - k * 0.999)
        ring[:, 1] += 0.5 * k
        rings.append(ring)
    loft(meshes["Body"], np.array(rings), lambda k, p: np.array([0, -1.0, 0]))


# ---------------------------------------------------------------- royal mantle
# The mantle is not a separate cloak: it is the ghost's own sheet, thickened from the shoulders down.
HEM_DROP = 0.6


def deg(th):
    return np.degrees(np.abs((th + np.pi) % (2 * np.pi) - np.pi))


def cape_top(th):
    """Row where the violet begins: at the chest clasp in front, on the nape behind."""
    return np.interp(deg(th), [0, 12, 30, 50, 75, 110, 180], [43.5, 42.8, 40.2, 37.0, 33.0, 30.5, 29.5])


def opening(v):
    """Half angle (deg) of the front opening below the clasp."""
    return np.interp(v, [43.5, 46, 52, 58, 64], [7, 16, 36, 48, 56])


def cape_coords(a, t):
    """a: -1..1 around the back between the two front edges, t: 0 shoulders .. 1 hem."""
    th = np.pi + a * np.radians(172)
    for _ in range(12):
        v = cape_top(th) + (hem(th) + HEM_DROP - cape_top(th)) * t
        th = 0.5 * th + 0.5 * (np.pi + a * (np.pi - np.radians(opening(v))))
    v = cape_top(th) + (hem(th) + HEM_DROP - cape_top(th)) * t
    return th, v


def blend_rows(a):
    """Mantle rows (t) of one column. The colour steps are iso-lines of a wide, uneven fade that
    runs further up or down with the folds, so pearl melts into violet with no seam."""
    th = cape_coords(a, 0.4)[0]
    fold = np.cos(3.5 * th + 0.25 * np.sin(2 * th)) ** 2 - 0.5          # ridges stay pale longer
    wisp = 0.6 * np.sin(6 * th + 1.3) + 0.4 * np.sin(11 * th + 0.4)
    t0 = 0.14 + 0.15 * fold + 0.08 * wisp
    t1 = 0.69 + 0.15 * fold - 0.07 * wisp + 0.03 * np.sin(5 * th)
    k = np.linspace(0, 1, GRADS + 1)
    x = 0.5 - np.sin(np.arcsin(1 - 2 * k) / 3)                          # inverse smoothstep
    x = 0.5 * x + 0.5 * k                                               # softer tails
    return np.r_[np.linspace(0, t0, 4)[:-1], t0 + (t1 - t0) * x,
                 np.linspace(t1, CAPE_EDGES[0], 4)[1:-1], CAPE_EDGES]


def cape_offset(th, v):
    """How far (art px) the mantle stands off the body: nothing at the shoulders, fluffy at the hem."""
    k = np.clip((v - 33) / 27.0, 0, 1.1)
    edge = smoothstep((deg(th) - opening(v)) / 60.0)          # hug the body along the front edges
    side = 0.45 + 0.55 * np.abs(np.sin(th))
    flare = 9.0 * k ** 1.55 * side * (0.2 + 0.8 * edge)
    ripple = 2.2 * (np.sqrt(np.cos(3.5 * th + 0.25 * np.sin(2 * th)) ** 2 + 0.05) - 0.65)  # round ridges
    folds = 3.6 * smoothstep((v - 33) / 19.0) * ripple * (0.12 + 0.88 * edge)
    root = smoothstep((v - cape_top(th)) / 8.0)               # clear of the body's own pleats
    return np.maximum(0.25 + 1.1 * root + flare + folds, 0.25 + 1.05 * root)


def cape_point(th, v, extra=0.0):
    r = profile(th, s_of(th, min(v, hem(th))))[0] + cape_offset(th, v) + extra
    drift = DRIFT * smoothstep((v - 34) / 28) ** 1.5
    drift += 2.6 * smoothstep((v - 36) / 24) * np.clip(-np.cos(th), 0, 1)     # soft trailing back
    r_z = r * (1 - 0.08 * np.cos(th) ** 2) * (1 - 0.08 * np.clip(-np.cos(th), 0, 1))
    return np.array([-r * np.sin(th) * S, (BOTTOM - v) * S + LIFT, (-r_z * np.cos(th) + drift) * S])


def cape_normal(th, v, extra=0.0):
    e = 0.02
    dv = cape_point(th, v + e, extra) - cape_point(th, v - e, extra)
    dt = cape_point(th + e, v, extra) - cape_point(th - e, v, extra)
    n = np.cross(dt, dv)
    n /= np.linalg.norm(n)
    out = np.array([-np.sin(th), 0.0, -np.cos(th)])
    return n if n @ out >= 0 else -n


def seam_normal(th, v):
    """Shade the top of the mantle like the body under it, easing into the mantle's own folds."""
    k = smoothstep((v - cape_top(th)) / 11.0)
    n = (1 - k) * surface_normal(th, s_of(th, min(v, hem(th)))) + k * cape_normal(th, v)
    return n / np.linalg.norm(n)


def flat_star(mesh, th, v, size):
    """Four-point star lying on the mantle (size in art px)."""
    rad = profile(th, s_of(th, v))[0] + cape_offset(th, v)

    def on(dx, dv):
        return cape_point(th + dx / rad, v - dv, 0.4)

    out = cape_normal(th, v)
    ring = [on(size * q * np.cos(w), size * q * np.sin(w) * 1.25)
            for w, q in zip(np.linspace(0, 2 * np.pi, 8, endpoint=False), [1.3, .32] * 4)]
    hub = on(0, 0) + out * 0.15 * S
    for i in range(8):
        facet(mesh, (hub, ring[i], ring[(i + 1) % 8]), out)


def build_cape(meshes):
    angles = np.linspace(-1, 1, 37)
    cols = [blend_rows(a) for a in angles]
    ts = np.array(cols).T
    names = (["Shoulder0"] * 3 + [f"Shoulder{k}" for k in range(GRADS)]
             + ["Cape"] * (len(ts) - 4 - GRADS - CAPE_VEILS) + [f"CapeHem{k}" for k in range(1, CAPE_VEILS + 1)])
    co = [[cape_coords(a, t) for a, t in zip(angles, row)] for row in ts]
    pts = [[cape_point(*c) for c in row] for row in co]
    nrm = [[seam_normal(*c) for c in row] for row in co]
    for j, name in enumerate(names):
        m = mesh_of(meshes, name)
        a, b = ([m.vert(p, n) for p, n in zip(pts[r], nrm[r])] for r in (j, j + 1))
        for i in range(len(angles) - 1):
            m.tri(a[i], a[i + 1], b[i + 1])
            m.tri(a[i], b[i + 1], b[i])

    # inside of the fluffy hem, so it is not hollow seen from low down
    inner = np.array([[cape_point(*cape_coords(a, t), -0.6) for a in angles[::2]] for t in (0.66, 0.82, 0.97)])
    away = inner * [1.0, 0, 1.0]
    open_strip(mesh_of(meshes, "Lining"), inner, -away)

    for side in (-1, 1):
        # night-blue lining turned out along the front edges, piped in gold
        ts2 = np.linspace(0.04, 0.985, 22)
        edge = [cape_coords(side, t) for t in ts2]
        width = 11.0 * smoothstep((ts2 - 0.04) / 0.6)
        grid = np.array([[cape_point(th + side * np.radians(w * k), min(v, hem(th + side * np.radians(w * k)) - 0.4), 1.0 + 0.5 * np.sin(np.pi * k))
                          for (th, v), w in zip(edge, width)] for k in (0.0, 0.33, 0.67, 1.0)])
        normals = np.array([cape_normal(th, v) for th, v in edge])
        open_strip(mesh_of(meshes, "Lining"), grid, normals)
        tube(mesh_of(meshes, "Trim"), grid[0], 0.6 * S, 4)
        for t, size in ((.5, .8), (.68, 1.1), (.86, .7)):
            th, v = cape_coords(side, t)
            w = 11.0 * smoothstep((t - 0.04) / 0.6)
            star(mesh_of(meshes, "GlintSpark"), cape_point(th + side * np.radians(w * 0.5), v, 1.7), size * S)

    hemline = [cape_point(*cape_coords(a, 0.965), 0.6) for a in np.linspace(-1, 1, 45)]
    tube(mesh_of(meshes, "Trim"), np.array(hemline), 0.65 * S, 4)

    # royal crest on the back: flat gold stars lying on the cloth
    for d, v, size in ((180, 43, 3.0), (145, 41, 1.2), (215, 41, 1.2), (170, 50, 0.9),
                       (190, 50, 0.9), (180, 53.5, 1.2), (112, 49, 1.0), (248, 49, 1.0)):
        flat_star(mesh_of(meshes, "GlintSpark"), np.radians(d), v, size)


def tube(mesh, path, radius, sides):
    tang = np.gradient(path, axis=0)
    tang /= np.linalg.norm(tang, axis=1, keepdims=True)
    side = np.cross(tang[0], [0.3, 0.2, 1.0])
    rings = []
    for k, (p, t) in enumerate(zip(path, tang)):
        side = side - t * (side @ t)
        side /= np.linalg.norm(side)
        other = np.cross(t, side)
        rad = radius * min(1.0, 0.35 + 0.3 * min(k, len(path) - 1 - k))
        dirs = [np.cos(a) * side + np.sin(a) * other
                for a in np.linspace(0, 2 * np.pi, sides, endpoint=False)]
        rings.append([mesh.vert(p + rad * d, d) for d in dirs])
    for a, b in zip(rings, rings[1:]):
        for i in range(sides):
            j = (i + 1) % sides
            mesh.tri(a[i], a[j], b[j])
            mesh.tri(a[i], b[j], b[i])


def facet(mesh, pts, outward):
    p, q, r = pts
    n = np.cross(q - p, r - p)
    n /= np.linalg.norm(n)
    if n @ outward < 0:
        n = -n
    mesh.tri(mesh.vert(p, n), mesh.vert(q, n), mesh.vert(r, n))


def star(mesh, c, size):
    """Four-point sparkle, two crossed so it never goes edge-on."""
    for yaw in (np.radians(20), np.radians(110)):
        right = np.array([np.cos(yaw), 0, np.sin(yaw)])
        front = np.array([np.sin(yaw), 0, -np.cos(yaw)])
        up = np.array([0, 1.0, 0])
        ring = [c + size * r * (np.cos(a) * right + np.sin(a) * up)
                for a, r in zip(np.linspace(0, 2 * np.pi, 8, endpoint=False), [1.3, .3] * 4)]
        for sign in (1, -1):
            hub = c + sign * front * size * 0.25
            for i in range(8):
                facet(mesh, (hub, ring[i], ring[(i + 1) % 8]), sign * front)


# ---------------------------------------------------------------- crown and jewels
def ellipsoid(mesh, c, rx, ry, rz, seg=10, rows=6, axes=np.eye(3)):
    rings = []
    for phi in np.linspace(0, np.pi, rows + 1):
        ring = []
        for a in np.linspace(0, 2 * np.pi, seg, endpoint=False):
            d = np.array([np.sin(phi) * np.sin(a), np.cos(phi), np.sin(phi) * np.cos(a)])
            n = d / np.array([rx, ry, rz])
            ring.append(mesh.vert(c + axes @ (d * [rx, ry, rz]), axes @ (n / np.linalg.norm(n))))
        rings.append(ring)
    for a, b in zip(rings, rings[1:]):
        for i in range(seg):
            j = (i + 1) % seg
            mesh.tri(a[i], a[j], b[j])
            mesh.tri(a[i], b[j], b[i])


CROWN_BASE = 16.6


def crown_top(th):
    """Top edge (art v) of the crown: eight points, the front one tallest."""
    k = np.round(th / (np.pi / 4))
    d = abs(th - k * np.pi / 4) / (np.pi / 8)
    tall = {0: 6.0, 1: 4.2, 2: 4.8, 3: 3.8, 4: 4.6}[abs(int(k))]
    return 11.0 - tall * max(0.0, 1 - d) ** 1.25


CROWN_SCALE, CROWN_TILT = 0.92, np.radians(12)
CROWN_HOME = np.array([-1.6 * S, (BOTTOM - 11.6) * S + LIFT, 0.3 * S])     # floating, a touch off centre


def crown_turn():
    c, s = np.cos(CROWN_TILT), np.sin(CROWN_TILT)
    roll = np.array([[c, -s, 0], [s, c, 0], [0, 0, 1.0]])
    c2, s2 = np.cos(np.radians(-7)), np.sin(np.radians(-7))                   # tip back a little
    return roll @ np.array([[1.0, 0, 0], [0, c2, -s2], [0, s2, c2]])


def crown_point(th, v, grow=0.0):
    r = np.interp(v, [3, 11, CROWN_BASE], [12.4, 11.3, 9.9]) + grow
    return np.array([-r * np.sin(th) * S, (BOTTOM - v) * S + LIFT, -r * np.cos(th) * 0.93 * S])


def build_crown(meshes):
    crown = {}
    build_crown_upright(crown)
    turn = crown_turn()
    base = np.array([0, (BOTTOM - CROWN_BASE) * S + LIFT, 0])
    for name, m in crown.items():
        m.v = [CROWN_HOME + CROWN_SCALE * (turn @ (p - base)) for p in m.v]
        m.n = [turn @ n for n in m.n]
        dst = mesh_of(meshes, name)
        for tri in m.f:
            dst.tri(*[dst.vert(m.v[i], m.n[i]) for i in tri])
    for dx, v, size in ((-10.5, 12.5, 1.0), (8.5, 14.0, 0.8), (0.5, 13.4, 0.6), (10.5, 8.0, 0.6)):
        star(mesh_of(meshes, "GlintSpark"),
             np.array([-dx * S, (BOTTOM - v) * S + LIFT, -8 * S]), size * S)


def build_crown_upright(meshes):
    ths = np.linspace(-np.pi, np.pi, 49)[:-1]
    gold, shade = mesh_of(meshes, "Crown"), mesh_of(meshes, "CrownShade")
    for mesh, grow, sign in ((gold, 0.0, 1), (shade, -0.8, -1)):
        grid = np.array([[crown_point(th, v0 + (crown_top(th) - v0) * k, grow) for th in ths]
                         for k, v0 in ((k, CROWN_BASE) for k in (0, 0.5, 1.0))])
        loft(mesh, grid, lambda k, p, s=sign: np.array([p[0], 0, p[2]]) * s)
    rim = np.array([[crown_point(th, crown_top(th), g) for th in ths] for g in (0.0, -0.8)])
    loft(gold, rim, lambda k, p: np.array([0, 1.0, 0]))
    closed = np.linspace(-np.pi, np.pi, 33)
    tube(shade, np.array([crown_point(t, CROWN_BASE - 0.5, 0.15) for t in closed]), 0.8 * S, 5)
    for k in range(-3, 5):                                   # pearls of gold on the tips
        th = k * np.pi / 4
        big = 1.5 if k == 0 else 0.95
        ellipsoid(gold, crown_point(th, crown_top(th) - big * 0.6, -0.4), *[big * S] * 3, seg=6, rows=4)
    for k in range(8):                                       # gems set into the band
        th = k * np.pi / 4
        name = "Ruby" if k % 2 == 0 else "Aqua"
        rx, ry = (2.0, 2.3) if k == 0 else (1.15, 1.35)
        axes = np.array([[np.cos(th), 0, -np.sin(th)], [0, 1, 0], [-np.sin(th), 0, -np.cos(th)]])
        axes[:, 0] = [-np.cos(th), 0, np.sin(th)]
        c = crown_point(th, 13.2, 0.1)
        ellipsoid(mesh_of(meshes, name), c, rx * S, ry * S, 0.9 * S, seg=8, rows=4, axes=axes)


def build_jewel(meshes):
    c, n = front_point(32, 44.2, 0.3)
    right = np.cross([0, 1.0, 0], n)
    right /= np.linalg.norm(right)
    axes = np.stack([right, np.cross(n, right), n], 1)
    gold = mesh_of(meshes, "Trim")
    ellipsoid(gold, c, 3.0 * S, 3.0 * S, 1.0 * S, seg=12, rows=6, axes=axes)
    ellipsoid(mesh_of(meshes, "Ruby"), c + n * 0.8 * S, 1.8 * S, 1.9 * S, 1.1 * S,
              seg=10, rows=6, axes=axes)
    for k in range(8):
        a = k * np.pi / 4
        p = c + axes @ (np.array([np.sin(a), np.cos(a), 0]) * 3.0 * S)
        ellipsoid(gold, p, *[0.62 * S] * 3, seg=6, rows=4)
    ellipsoid(gold, c - axes[:, 1] * 4.4 * S, 0.7 * S, 1.3 * S, 0.6 * S, seg=8, rows=4, axes=axes)
    ellipsoid(mesh_of(meshes, "Glint"), c + axes @ (np.array([-0.6, 0.7, 1.95]) * S),
              *[0.34 * S] * 3, seg=6, rows=4)


# ---------------------------------------------------------------- face
def patch(mesh, points):
    """Fan over face points [(u, v, lift)] around their middle."""
    mid = np.mean(points, 0)
    hub = mesh.vert(*front_point(mid[0], mid[1], mid[2] + 0.12))
    ring = [mesh.vert(*front_point(*p)) for p in points]
    for a, b in zip(ring, ring[1:] + ring[:1]):
        mesh.tri(hub, a, b)


def oval(mesh, u, v, ru, rv, lift, seg=16, square=1.0):
    patch(mesh, [(u + ru * np.sign(np.cos(a)) * abs(np.cos(a)) ** square,
                  v + rv * np.sign(np.sin(a)) * abs(np.sin(a)) ** square, lift)
                 for a in np.linspace(0, 2 * np.pi, seg, endpoint=False)])


def stroke(mesh, pts, half, lift):
    """Thin tapered face line through (u, v) points."""
    us, vs = np.array(pts).T
    q = np.linspace(0, 1, 9)
    x = np.interp(q, np.linspace(0, 1, len(us)), us)
    y = np.interp(q, np.linspace(0, 1, len(vs)), vs)
    w = half * (0.45 + 0.55 * np.sin(np.pi * q) ** 0.6)
    grid = np.array([[front_point(a, b + s * h, lift)[0] for a, b, h in zip(x, y, w)] for s in (-1, 1)])
    normals = np.array([front_point(a, b, 0)[1] for a, b in zip(x, y)])
    open_strip(mesh, grid, normals)


def build_face(meshes):
    for u, side in ((26.2, -1), (37.8, 1)):
        oval(mesh_of(meshes, "Eyes"), u, 29.6, 2.8, 3.9, 0.25, square=0.85)
        oval(mesh_of(meshes, "Iris"), u, 31.6, 2.1, 1.65, 0.48)
        oval(mesh_of(meshes, "Glint"), u - 0.85, 27.8, 1.05, 1.2, 0.68, 10)
        oval(mesh_of(meshes, "Glint"), u + 1.0, 31.9, 0.5, 0.55, 0.72, 8)
        stroke(mesh_of(meshes, "Eyes"), [(u - side * 2.8, 23.5), (u - side * 0.3, 22.5),
                                         (u + side * 2.6, 23.4)], 0.48, 0.3)
        oval(mesh_of(meshes, "Blush"), u + side * 4.4, 35.0, 2.3, 1.05, 0.22, 12)
    stroke(mesh_of(meshes, "Eyes"), [(28.9, 34.7), (30.2, 35.9), (32, 36.3), (33.8, 35.9),
                                     (35.1, 34.7)], 0.45, 0.3)
    patch(mesh_of(meshes, "Mouth"), [(32 + 1.6 * np.cos(a), 36.3 + 1.8 * np.sin(a), 0.42)
                                     for a in np.linspace(0, np.pi, 9)])


# ---------------------------------------------------------------- ghost fire
def flame(meshes, u, v, rad, z, lean):
    """Plump teardrop whose tip curls; a bright core shows through the see-through shell."""
    c = np.array([-(u - CU) * S, (BOTTOM - v) * S + LIFT, z * S])
    for name, scale, drop in (("GlintFlame", 1.0, 0.0), ("GlintCore", 0.52, 0.2)):
        mesh = mesh_of(meshes, name)
        heights = np.array([-1, -0.75, -0.2, 0.45, 1.1, 1.75, 2.35])
        radii = np.array([0.02, 0.65, 0.98, 0.86, 0.5, 0.23, 0.01])
        ring = np.linspace(0, 2 * np.pi, 7 if name == "GlintFlame" else 5, endpoint=False)
        grid = []
        for h, w in zip(heights, radii):
            bend = lean * 0.75 * max(h, 0) ** 2 / 4 - lean * 0.2 * max(h - 1.5, 0)
            mid = c + np.array([bend, h - drop, 0]) * rad * S * scale - [0, drop * rad * S, 0]
            grid.append([mid + w * rad * S * scale * np.array([np.sin(a), 0, np.cos(a)]) for a in ring])
        loft(mesh, np.array(grid),
             lambda k, p, h=heights: np.array([p[0] - c[0], 0.6 * np.sign(h[k]) * rad * S, p[2] - c[2]])
             + [0, 1e-6, 0])


def build_fires(meshes):
    for u, v, rad, z, lean in ((3.0, 15.0, 3.2, -1, 1), (61.0, 15.0, 3.2, -1, -1),
                               (13.5, 6.5, 2.4, 5, 1), (50.5, 6.5, 2.4, 5, -1),
                               (0.5, 34.0, 2.3, -7, 1), (63.5, 34.0, 2.3, -7, -1)):
        flame(meshes, u, v, rad, z, lean)
    for u, v, size, z in ((8.5, 3.0, 1.5, 0), (55.0, 2.5, 1.4, 0), (20.5, 9.5, 1.3, -8),
                          (44.0, 9.0, 1.3, -8), (1.5, 45.0, 1.0, -6), (62.0, 42.0, 1.1, -6)):
        star(mesh_of(meshes, "GlintSpark"),
             np.array([-(u - CU) * S, (BOTTOM - v) * S + LIFT, z * S]), size * S)


# ---------------------------------------------------------------- output
def write(meshes, out):
    with open(os.path.join(out, "Nushi.mtl"), "w") as f:
        for name, (col, _) in COLOURS.items():
            rgb = " ".join(f"{c / 255:.4f}" for c in col)
            f.write(f"newmtl {name}\nKd {rgb}\nKa 0 0 0\nKs 0 0 0\nillum 1\nd {1 - ALPHA.get(name, 0):.2f}\n\n")
    base = 1
    with open(os.path.join(out, "Nushi.obj"), "w") as f:
        f.write("# nushi legendary ghost; units = studs; Y up; front = -Z\nmtllib Nushi.mtl\n")
        for name in COLOURS:
            m = meshes[name]
            used = sorted({i for t in m.f for i in t})
            remap = {i: base + k for k, i in enumerate(used)}
            f.write(f"o {name}\nusemtl {name}\n")
            f.writelines("v %.5f %.5f %.5f\n" % tuple(m.v[i]) for i in used)
            f.writelines("vn %.4f %.4f %.4f\n" % tuple(m.n[i]) for i in used)
            f.writelines("f " + " ".join(f"{remap[i]}//{remap[i]}" for i in t) + "\n" for t in m.f)
            base += len(used)
    rows = "\n".join(f'\t{n} = {{Color3.fromRGB({c[0]}, {c[1]}, {c[2]}), Enum.Material.{mat}, '
                     f'{ALPHA.get(n, 0)}}},' for n, (c, mat) in COLOURS.items())
    with open(os.path.join(out, "set_appearance.lua"), "w") as f:
        f.write(f"""-- Generated by build_nushi_mesh.py.
-- Studio: import Nushi.obj with the 3D Importer, select the imported Model, run this in the Command Bar.
local model = game:GetService("Selection"):Get()[1]
assert(model and model:IsA("Model"), "Select the imported Nushi model first")
local look = {{ -- colour, material, transparency
{rows}
}}
local root = model:FindFirstChild("Body", true)
assert(root, "Body mesh not found: check the mesh names after import")
for _, part in model:GetDescendants() do
\tif part:IsA("MeshPart") then
\t\tlocal entry = look[part.Name]
\t\tif entry then
\t\t\tpart.Color, part.Material, part.Transparency = entry[1], entry[2], entry[3]
\t\telse
\t\t\twarn("no appearance for", part.Name)
\t\tend
\t\tpart.TextureID = ""
\t\tpart.CanCollide, part.CanTouch, part.CastShadow = false, false, false
\t\tpart.Massless = part ~= root
\t\tpart.Anchored = part == root
\t\tif part ~= root then
\t\t\tlocal weld = Instance.new("WeldConstraint")
\t\t\tweld.Part0, weld.Part1, weld.Parent = root, part, part
\t\tend
\tend
end
model.PrimaryPart = root
model.Name = "Nushi"
-- royal rim light around the whole ghost (Roblox shows at most 31 Highlights at once)
local rim = Instance.new("Highlight")
rim.Name = "SoftRim"
rim.FillColor, rim.FillTransparency = Color3.fromRGB(220, 208, 255), 0.95
rim.OutlineColor, rim.OutlineTransparency = Color3.fromRGB(212, 190, 255), 0.2
rim.DepthMode = Enum.HighlightDepthMode.Occluded
rim.Parent = model
-- the crown floats above the head: give it its own warm glow
local halo = Instance.new("Attachment")
halo.Name, halo.Parent = "CrownGlow", root
halo.WorldPosition = root.CFrame:PointToWorldSpace(Vector3.new(0, 4.4, 0))
local warm = Instance.new("PointLight")
warm.Color, warm.Range, warm.Brightness, warm.Parent = Color3.fromRGB(255, 214, 120), 4, 2.5, halo
-- soft light and rising golden motes (legendary)
local glow = Instance.new("PointLight")
glow.Color, glow.Range, glow.Brightness, glow.Parent = Color3.fromRGB(176, 150, 255), 14, 1.2, root
-- cool back-side lights so the cloth edges glow and the folds catch light
for _, x in {{-3.4, 3.4}} do
\tlocal at = Instance.new("Attachment")
\tat.Name, at.Parent = "RimLight", root
\tat.WorldPosition = root.CFrame:PointToWorldSpace(Vector3.new(x, 1.5, 2.6))
\tlocal rimLight = Instance.new("PointLight")
\trimLight.Color, rimLight.Range, rimLight.Brightness = Color3.fromRGB(190, 215, 255), 8, 2
\trimLight.Parent = at
end
local motes = Instance.new("ParticleEmitter")
motes.Name = "GoldMotes"
motes.Color = ColorSequence.new(Color3.fromRGB(255, 222, 128))
motes.LightEmission = 1
motes.Size = NumberSequence.new({{NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.3, 0.18),
\tNumberSequenceKeypoint.new(1, 0)}})
motes.Rate, motes.Lifetime, motes.Speed = 6, NumberRange.new(1.5, 2.5), NumberRange.new(0.3, 0.8)
motes.SpreadAngle = Vector2.new(180, 180)
motes.Parent = root
""")


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "models", "nushi")
    os.makedirs(out, exist_ok=True)
    meshes = {}
    for build in (build_body, build_cape, build_crown, build_jewel, build_face, build_fires):
        build(meshes)
    write(meshes, out)
    for name in COLOURS:
        print(f"{name:11s} {len(meshes[name].f):5d} tris")
    print("total", sum(len(meshes[n].f) for n in COLOURS))


if __name__ == "__main__":
    main()
