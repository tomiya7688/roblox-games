#!/usr/bin/env python3
"""Procedural tube sheet-ghost 'kakurenbo' -> OBJ + MTL + set_appearance.lua.

usage: build_ghost_mesh.py [out_dir]
Design is laid out in pixel coordinates of dots/kakurenbo/kakurenbo.png (48x48 grid):
u = image right, v = image down. Model space: studs, Y up, front faces -Z
(so image right = -X).
The body is one surface of revolution (dome + straight tube + wavy hem); the hands
are only soft bumps pushed out of that same surface.
"""
import os
import sys

import numpy as np

S = 0.13          # studs per art pixel
LIFT = 0.8        # hem floats this high
CU, BOTTOM = 24.0, 41.5
TOP, DOME_CY, R = 5.0, 16.0, 11.0
HEM, WAVE, LOBES = 40.0, 1.0, 5
DOME_S = 0.36                     # share of the surface parameter spent on the dome
HAND_V, HAND_OUT = 26.5, 1.9      # hand bump height / protrusion (art pixels)
FACE_U, FACE_V, FACE_W, FACE_H, FACE_DEPTH = 24.0, 20.8, 6.4, 5.0, 1.1

# gentle horizontal gradation: (v of the band's lower edge, colour) top to bottom
BANDS = [
    (9.0,  (208, 197, 242)), (12.0, (201, 189, 239)), (15.0, (194, 181, 236)),
    (18.0, (187, 173, 232)), (21.0, (180, 165, 228)), (24.0, (173, 157, 224)),
    (27.0, (166, 149, 219)), (30.0, (159, 141, 214)), (33.0, (152, 133, 208)),
    (36.0, (145, 126, 202)), (99.0, (138, 119, 195)),
]

# name: (colour, material)
COLOURS = {f"Body{i + 1:02d}": (c, "SmoothPlastic") for i, (_, c) in enumerate(BANDS)}
ROOT = "Body06"
COLOURS.update({
    "Underside": ((86, 70, 138), "SmoothPlastic"),
    "Face":      ((26, 20, 42), "SmoothPlastic"),
    "EyeHalo":   ((84, 122, 50), "Neon"),
    "Eyes":      ((180, 236, 70), "Neon"),
    "Glints":    ((240, 255, 185), "Neon"),
    "Patch":     ((118, 98, 176), "SmoothPlastic"),
    "Stitches":  ((214, 206, 240), "SmoothPlastic"),
})


def smoothstep(x):
    x = np.clip(x, 0, 1)
    return x * x * (3 - 2 * x)


def hem(th):
    return HEM + WAVE * np.cos(LOBES * th)


def profile(th, s):
    """(radius, v) in art pixels of the plain tube."""
    phi = np.clip(s / DOME_S, 0, 1) * np.pi / 2
    k = np.clip((s - DOME_S) / (1 - DOME_S), 0, 1)
    v = np.where(s < DOME_S, DOME_CY - (DOME_CY - TOP) * np.cos(phi), DOME_CY + (hem(th) - DOME_CY) * k)
    r = R * np.where(s < DOME_S, np.sin(phi), 1.0)
    low = smoothstep((v - 28) / 13)
    r = r + low * (0.35 + 0.35 * np.cos(LOBES * th))      # faint flare and folds
    return r, v


def face_radius(th, s):
    r, v = profile(th, s)
    d = np.hypot((CU + r * np.sin(th) - FACE_U) / FACE_W, (v - FACE_V) / FACE_H)
    return np.where(np.cos(th) > 0.2, d, 9.0)


def surface(th, s):
    th, s = np.asarray(th, float), np.asarray(s, float)
    r, v = profile(th, s)
    for side in (-1, 1):                                   # hand bumps
        da = np.angle(np.exp(1j * (th - side * 1.50)))
        d2 = (da * R / 3.4) ** 2 + ((v - HAND_V) / 3.0) ** 2
        r = r + HAND_OUT * np.exp(-d2 ** 1.25)
    r = r - FACE_DEPTH * smoothstep((1.12 - face_radius(th, s)) / 0.55)
    x = -r * np.sin(th) * S
    y = (BOTTOM - v) * S + LIFT
    z = -r * np.cos(th) * S
    return np.stack([x, y, z], -1)


def surface_normal(th, s):
    th, s = np.asarray(th, float), np.asarray(s, float)
    sc = np.clip(s, 0.002, 1.0)
    e = 1e-4
    a = surface(th + e, sc) - surface(th - e, sc)
    b = surface(th, sc + e) - surface(th, sc - e)
    n = np.cross(b, a)
    n = n / np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-12)
    return np.where((s < 0.002)[..., None], [0.0, 1.0, 0.0], n)


class Mesh:
    def __init__(self):
        self.v, self.n, self.f, self.index = [], [], [], {}

    def vert(self, p, n):
        key = tuple(np.round(np.r_[p, n], 4))
        if key not in self.index:
            self.index[key] = len(self.v)
            self.v.append(p)
            self.n.append(n)
        return self.index[key]

    def tri(self, a, b, c):
        if len({a, b, c}) < 3:
            return
        pa, pb, pc = self.v[a], self.v[b], self.v[c]
        fn = np.cross(pb - pa, pc - pa)
        if np.linalg.norm(fn) < 1e-7:
            return
        if fn @ (self.n[a] + self.n[b] + self.n[c]) < 0:   # wind CCW towards the normal
            b, c = c, b
        self.f.append((a, b, c))


def clip(poly, fn):
    """Split a (th, t) polygon into the parts with fn > 0 and fn <= 0."""
    vals = [float(fn(p[0], p[1])) for p in poly]
    inside, outside = [], []
    for i, p in enumerate(poly):
        q, a, b = poly[(i + 1) % len(poly)], vals[i], vals[(i + 1) % len(poly)]
        (inside if a > 0 else outside).append(p)
        if (a > 0) != (b > 0):
            lo, hi = 0.0, 1.0
            for _ in range(20):
                m = (lo + hi) / 2
                pm = p + (q - p) * m
                if (float(fn(pm[0], pm[1])) > 0) == (a > 0):
                    lo = m
                else:
                    hi = m
            cut = p + (q - p) * lo
            inside.append(cut)
            outside.append(cut)
    return inside, outside


def build_body(meshes):
    n_th = 50
    ths = np.linspace(-np.pi, np.pi, n_th + 1)
    ts = np.r_[np.linspace(0, DOME_S, 10), np.linspace(DOME_S, 1, 17)[1:]]
    cuts = [("Face", lambda th, s: 1.0 - face_radius(th, s))]
    for i, (edge, _) in enumerate(BANDS[:-1]):
        cuts.append((f"Body{i + 1:02d}", lambda th, s, edge=edge: edge - profile(th, s)[1]))
    last = f"Body{len(BANDS):02d}"

    def emit(name, poly):
        if len(poly) < 3:
            return
        m = meshes.setdefault(name, Mesh())
        arr = np.array(poly)
        ps, ns = surface(arr[:, 0], arr[:, 1]), surface_normal(arr[:, 0], arr[:, 1])
        ids = [m.vert(p, n) for p, n in zip(ps, ns)]
        for i in range(1, len(ids) - 1):
            m.tri(ids[0], ids[i], ids[i + 1])

    for i in range(n_th):
        for j in range(len(ts) - 1):
            a, b = np.array([ths[i], ts[j]]), np.array([ths[i + 1], ts[j]])
            c, d = np.array([ths[i + 1], ts[j + 1]]), np.array([ths[i], ts[j + 1]])
            poly = [a, b, c, d] if j else [a, c, d]
            for name, fn in cuts:
                inside, poly = clip(poly, fn)
                emit(name, inside)
                if len(poly) < 3:
                    break
            emit(last, poly)

    # underside: the hem turns inwards into a shallow hollow (closes the mesh)
    rim = surface(ths[:-1], np.ones(n_th))
    centre = np.array([0, rim[:, 1].mean(), rim[:, 2].mean()])
    rings = []
    for k in (0.0, 0.3, 0.62, 1.0):
        ring = centre + (rim - centre) * (1 - k * 0.999)
        ring[:, 1] = rim[:, 1] * (1 - smoothstep(k)) + (centre[1] + 0.7) * smoothstep(k)
        rings.append(ring)
    m = meshes.setdefault("Underside", Mesh())
    grid = np.array(rings)
    nrm = np.zeros_like(grid)
    for k in range(len(rings)):
        da = np.roll(grid[k], -1, 0) - np.roll(grid[k], 1, 0)
        db = grid[min(k + 1, len(rings) - 1)] - grid[max(k - 1, 0)]
        nn = np.cross(da, db)
        nn[nn[:, 1] > 0] *= -1
        nn[np.linalg.norm(nn, axis=1) < 1e-6] = (0, -1, 0)
        nrm[k] = nn / np.linalg.norm(nn, axis=1, keepdims=True)
    ids = [[m.vert(grid[k, i], nrm[k, i]) for i in range(n_th)] for k in range(len(rings))]
    for k in range(len(rings) - 1):
        for i in range(n_th):
            j = (i + 1) % n_th
            m.tri(ids[k][i], ids[k][j], ids[k + 1][j])
            m.tri(ids[k][i], ids[k + 1][j], ids[k + 1][i])


def blob(mesh, centre, axes, radii, seg, rings, bump=None):
    """Smooth ellipsoid (optionally with a bump) in the frame `axes` (rows)."""
    def point(a, b):
        d = np.array([np.cos(b), np.sin(b) * np.cos(a), np.sin(b) * np.sin(a)])
        p = d * radii
        if bump is not None:
            p = p * (1 + bump(d))
        return np.array(centre) + p @ axes

    def normal(a, b):
        b = np.clip(b, 1e-3, np.pi - 1e-3)
        e = 1e-4
        n = np.cross(point(a, b + e) - point(a, b - e), point(a + e, b) - point(a - e, b))
        if n @ (point(a, b) - np.array(centre)) < 0:
            n = -n
        return n / np.linalg.norm(n)

    ids = [[mesh.vert(point(2 * np.pi * i / seg, np.pi * j / rings),
                      normal(2 * np.pi * i / seg, np.pi * j / rings))
            if 0 < j < rings else
            mesh.vert(point(0, np.pi * j / rings), normal(0, np.pi * j / rings))
            for i in range(seg)] for j in range(rings + 1)]
    for j in range(rings):
        for i in range(seg):
            k = (i + 1) % seg
            mesh.tri(ids[j][i], ids[j][k], ids[j + 1][k])
            mesh.tri(ids[j][i], ids[j + 1][k], ids[j + 1][i])


def front_point(u, v, lift):
    """Point on the front of the sheet above art pixel (u, v), lifted along the normal."""
    th = np.arcsin(np.clip((u - CU) / R, -0.985, 0.985))
    s = DOME_S + (1 - DOME_S) * (v - DOME_CY) / (hem(th) - DOME_CY)
    n = surface_normal(th, s)
    return surface(th, s) + n * lift, n


def decal(mesh, corners, lift, div):
    """Quad (4 art-pixel corners) draped over the front surface."""
    c = np.array(corners, float)
    ids = []
    for j in range(div + 1):
        b = j / div
        row = []
        for i in range(div + 1):
            a = i / div
            p = (c[0] * (1 - a) + c[1] * a) * (1 - b) + (c[3] * (1 - a) + c[2] * a) * b
            row.append(mesh.vert(*front_point(p[0], p[1], lift)))
        ids.append(row)
    for j in range(div):
        for i in range(div):
            mesh.tri(ids[j][i], ids[j][i + 1], ids[j + 1][i + 1])
            mesh.tri(ids[j][i], ids[j + 1][i + 1], ids[j + 1][i])


def rotated(cu, cv, hw, hh, deg):
    a = np.radians(deg)
    rot = np.array([[np.cos(a), -np.sin(a)], [np.sin(a), np.cos(a)]])
    return [np.array([cu, cv]) + rot @ np.array(p) for p in ((-hw, -hh), (hw, -hh), (hw, hh), (-hw, hh))]


def build_patch(meshes):
    cu, cv, h, ang = 17.6, 31.0, 2.2, -6
    decal(meshes.setdefault("Patch", Mesh()), rotated(cu, cv, h, h, ang), 0.014, 6)
    st = meshes.setdefault("Stitches", Mesh())
    a = np.radians(ang)
    rot = np.array([[np.cos(a), -np.sin(a)], [np.sin(a), np.cos(a)]])
    for k in (-1.0, 1.0):
        for off, turn in (((k, -h), 90), ((k, h), 90), ((-h, k), 0), ((h, k), 0)):
            c = np.array([cu, cv]) + rot @ np.array(off)
            decal(st, rotated(c[0], c[1], 0.6, 0.24, ang + turn), 0.024, 2)


def build_eyes(meshes):
    for u in (21.0, 27.0):
        p, n = front_point(u, 20.4, 0.0)
        out = np.array([n[0], 0.0, n[2]])
        out /= np.linalg.norm(out)
        up = np.array([0, 1.0, 0])
        side = np.cross(out, up)                           # points to image right
        axes = np.array([out, up, side])
        for name, du, dv, hw, hh, depth, fwd, seg, rings in (
                ("EyeHalo", 0, 0, 1.85, 2.55, 0.04, 0.010, 14, 4),
                ("Eyes", 0, 0, 1.30, 1.95, 0.075, 0.030, 14, 6),
                ("Glints", -0.35, -0.75, 0.45, 0.55, 0.03, 0.103, 8, 4)):
            centre = p + out * fwd + side * du * S - up * dv * S
            blob(meshes.setdefault(name, Mesh()), centre, axes,
                 np.array([depth, hh * S, hw * S]), seg, rings)


def write(meshes, out):
    with open(os.path.join(out, "Kakurenbo.mtl"), "w") as f:
        for name, (col, _) in COLOURS.items():
            rgb = " ".join(f"{c / 255:.4f}" for c in col)
            f.write(f"newmtl {name}\nKd {rgb}\nKa 0 0 0\nKs 0 0 0\nillum 1\n\n")
    base = 1
    with open(os.path.join(out, "Kakurenbo.obj"), "w") as f:
        f.write("# kakurenbo ghost; units = studs; Y up; front = -Z\nmtllib Kakurenbo.mtl\n")
        for name in COLOURS:
            m = meshes[name]
            used = sorted({i for t in m.f for i in t})
            remap = {i: base + k for k, i in enumerate(used)}
            f.write(f"o {name}\nusemtl {name}\n")
            f.writelines("v %.5f %.5f %.5f\n" % tuple(m.v[i]) for i in used)
            f.writelines("vn %.4f %.4f %.4f\n" % tuple(m.n[i]) for i in used)
            f.writelines("f " + " ".join(f"{remap[i]}//{remap[i]}" for i in t) + "\n" for t in m.f)
            base += len(used)
    rows = "\n".join(f'\t{n} = {{Color3.fromRGB({c[0]}, {c[1]}, {c[2]}), Enum.Material.{mat}}},'
                     for n, (c, mat) in COLOURS.items())
    with open(os.path.join(out, "set_appearance.lua"), "w") as f:
        f.write(f"""-- Generated by build_ghost_mesh.py.
-- Studio: import Kakurenbo.obj with the 3D Importer, select the imported Model, run this in the Command Bar.
local model = game:GetService("Selection"):Get()[1]
assert(model and model:IsA("Model"), "Select the imported Kakurenbo model first")
local look = {{
{rows}
}}
local root = model:FindFirstChild("{ROOT}", true)
assert(root, "{ROOT} mesh not found: check the mesh names after import")
for _, part in model:GetDescendants() do
\tif part:IsA("MeshPart") then
\t\tlocal entry = look[part.Name]
\t\tif entry then
\t\t\tpart.Color, part.Material = entry[1], entry[2]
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
model.Name = "Kakurenbo"
local glow = Instance.new("PointLight")
glow.Color, glow.Range, glow.Brightness = Color3.fromRGB(205, 255, 110), 6, 0.6
glow.Parent = model:FindFirstChild("Eyes", true) or root
""")


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "models", "kakurenbo")
    meshes = {}
    build_body(meshes)
    build_eyes(meshes)
    build_patch(meshes)
    write(meshes, out)
    total = 0
    for name in COLOURS:
        n = len(meshes[name].f)
        total += n
        print(f"{name:10s} {n:5d} tris")
    print("total", total)


if __name__ == "__main__":
    main()
