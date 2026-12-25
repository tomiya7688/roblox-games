#!/usr/bin/env python3
"""Procedural sheet-ghost 'kakurenbo' -> OBJ + MTL + set_appearance.lua.

usage: build_ghost_mesh.py [out_dir]
Design is laid out in pixel coordinates of dots/kakurenbo/kakurenbo.png (48x48 grid):
u = image right, v = image down. Model space: studs, Y up, front faces -Z
(so image right = -X).
"""
import os
import sys

import numpy as np

S = 0.13          # studs per art pixel
LIFT = 0.8        # hem floats this high
CU, BOTTOM = 23.5, 41.5
TOP = 5.7

# name: (colour, material)
COLOURS = {
    "BodyLight": ((214, 203, 246), "SmoothPlastic"),
    "BodyMid":   ((183, 168, 230), "SmoothPlastic"),
    "BodyBase":  ((154, 136, 212), "SmoothPlastic"),
    "BodyShade": ((124, 104, 182), "SmoothPlastic"),
    "Underside": ((86, 70, 138), "SmoothPlastic"),
    "Face":      ((24, 18, 40), "SmoothPlastic"),
    "HandL":     ((188, 174, 234), "SmoothPlastic"),
    "HandR":     ((188, 174, 234), "SmoothPlastic"),
    "EyeHalo":   ((84, 122, 50), "Neon"),
    "Eyes":      ((180, 236, 70), "Neon"),
    "Glints":    ((240, 255, 185), "Neon"),
    "Patch":     ((112, 90, 170), "SmoothPlastic"),
    "Stitches":  ((226, 218, 250), "SmoothPlastic"),
}


def smooth_profile(vs, us, sigma=0.55):
    grid = np.linspace(TOP, 43, 750)
    val = np.interp(grid, vs, us)
    off = np.linspace(-2 * sigma, 2 * sigma, 17)
    w = np.exp(-0.5 * (off / sigma) ** 2)
    out = sum(wi * np.interp(grid + o, grid, val) for o, wi in zip(off, w)) / w.sum()
    # keep the apex closed
    k = np.clip((grid - TOP) / 1.2, 0, 1)
    return grid, out * k + val * (1 - k)


LEFT = smooth_profile([5.7, 6, 6.6, 7.5, 9, 11, 13.5, 16, 18, 20.5, 24, 28, 32, 36, 40, 43],
                      [21, 17.5, 14.6, 12.4, 11, 10.3, 10.4, 11.6, 12.8, 12.9, 12, 11.2, 10.6, 10, 9.3, 9])
RIGHT = smooth_profile([5.7, 6, 6.6, 7.5, 9, 11, 13, 16, 22, 28, 34, 40, 43],
                       [21, 25, 28, 30.4, 32.6, 34, 34.5, 34.8, 35.5, 36.5, 37.4, 38.8, 39.2])


def smoothstep(x):
    x = np.clip(x, 0, 1)
    return x * x * (3 - 2 * x)


def hem(th):
    return 39.5 + 1.8 * np.cos(4 * th)


def pix(th, t):
    """(u, v) of the undeformed sheet, used for silhouette and colour regions."""
    v = TOP + (hem(th) - TOP) * t
    l, r = np.interp(v, *LEFT), np.interp(v, *RIGHT)
    return (l + r) / 2 + (r - l) / 2 * np.sin(th), v


def face_radius(th, t):
    u, v = pix(th, t)
    r = np.hypot((u - 23.6) / 5.7, (v - 18.4) / 4.7)
    return np.where(np.cos(th) > 0.2, r, 9.0)


def surface(th, t):
    th, t = np.asarray(th, float), np.asarray(t, float)
    u, v = pix(th, t)
    l, r = np.interp(v, *LEFT), np.interp(v, *RIGHT)
    half = (r - l) / 2
    # hood tip: a narrow pull of the same sheet towards image-left, drooping
    ext = np.interp(v, [6.5, 8.5, 10.5, 12.3, 13.4, 14.6, 16, 17.5], [0, .7, 2.4, 4.6, 5.6, 3.6, 1.2, 0])
    w = np.clip(-np.sin(th), 0, 1) ** 7
    u = u - ext * w
    droop = 0.22 * ext * w
    # soft cloth folds that grow towards the hem (in step with the wavy edge)
    fold = smoothstep((v - 25) / 15) * np.cos(4 * th)
    u = u + 0.55 * fold * np.sin(th)
    x = -(u - CU) * S
    y = (BOTTOM - v - droop) * S + LIFT
    z = -(half * S * 0.84 + 0.085 * fold) * np.cos(th)
    z = z + 0.34 * smoothstep((v - 22) / 20) ** 2           # skirt trails backwards
    z = z + 0.55 * ext * S * w                               # tip curls back
    # hood opening: smooth hollow with a slightly raised cloth rim
    fr = face_radius(th, t)
    z = z + 0.30 * smoothstep((1.08 - fr) / 0.70)
    return np.stack([x, y, z], -1)


def surface_normal(th, t):
    t = np.clip(t, 0.0015, 1.0)
    e = 1e-4
    a = surface(th + e, t) - surface(th - e, t)
    b = surface(th, t + e) - surface(th, t - e)
    n = np.cross(b, a)
    return n / np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-12)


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


def band(base, tilt):
    return lambda th, t: base - tilt * np.sin(th) - pix(th, t)[1]


def build_body(meshes):
    n_th, n_t = 50, 28
    s = np.linspace(-np.pi, np.pi, n_th + 1)
    ths = s - 0.22 * np.sin(s)
    ts = np.linspace(0, 1, n_t + 1)
    ts = 0.3 * ts + 0.7 * ts ** 1.6                          # denser at the dome
    cuts = [("Face", lambda th, t: 1.0 - face_radius(th, t)),
            ("BodyLight", band(13.5, 2.6)),
            ("BodyMid", band(23.0, 3.0)),
            ("BodyBase", band(31.5, 3.8))]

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
        for j in range(n_t):
            a, b = np.array([ths[i], ts[j]]), np.array([ths[i + 1], ts[j]])
            c, d = np.array([ths[i + 1], ts[j + 1]]), np.array([ths[i], ts[j + 1]])
            for poly in ([a, b, c], [a, c, d]):
                for name, fn in cuts:
                    inside, poly = clip(poly, fn)
                    emit(name, inside)
                    if len(poly) < 3:
                        break
                emit("BodyShade", poly)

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


def build_hands(meshes):
    # image-left hand is +X ("HandL" as seen from the front)
    for name, side, (l, r) in (("HandL", 1, (LEFT, None)), ("HandR", -1, (None, RIGHT))):
        v = 26.6
        edge = np.interp(v, *(l if l is not None else r))
        x = -(edge - CU) * S + side * 0.16
        out = np.array([side * 0.93, 0.20, -0.31])
        out /= np.linalg.norm(out)
        up = np.array([0, 1.0, 0]) - out * out[1]
        up /= np.linalg.norm(up)
        axes = np.array([out, up, np.cross(out, up)])
        mesh = meshes.setdefault(name, Mesh())
        palm = np.array([x, (BOTTOM - v) * S + LIFT, -0.18])
        blob(mesh, palm, axes, np.array([0.40, 0.23, 0.19]), 12, 8)
        # thumb: a short rounded nub pointing up from the palm
        tdir = np.array([side * 0.35, 0.94, -0.05])
        tdir /= np.linalg.norm(tdir)
        tside = np.cross(tdir, [0, 0, 1.0])
        tside /= np.linalg.norm(tside)
        taxes = np.array([tdir, tside, np.cross(tdir, tside)])
        blob(mesh, palm + out * 0.06 + tdir * 0.17, taxes, np.array([0.19, 0.125, 0.12]), 10, 6)


def front_point(u, v, lift):
    """Point on the front of the sheet above art pixel (u, v), lifted along the normal."""
    l, r = np.interp(v, *LEFT), np.interp(v, *RIGHT)
    th = np.arcsin(np.clip((u - (l + r) / 2) / ((r - l) / 2), -0.985, 0.985))
    t = (v - TOP) / (hem(th) - TOP)
    n = surface_normal(th, t)
    return surface(th, t) + n * lift, n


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
    cu, cv, h, ang = 29.6, 10.9, 2.0, 10
    decal(meshes.setdefault("Patch", Mesh()), rotated(cu, cv, h, h, ang), 0.03, 4)
    st = meshes.setdefault("Stitches", Mesh())
    a = np.radians(ang)
    rot = np.array([[np.cos(a), -np.sin(a)], [np.sin(a), np.cos(a)]])
    for k in (-1.0, 1.0):
        for off, turn in (((k, -h), 90), ((k, h), 90), ((-h, k), 0), ((h, k), 0)):
            c = np.array([cu, cv]) + rot @ np.array(off)
            decal(st, rotated(c[0], c[1], 0.62, 0.23, ang + turn), 0.05, 1)


def build_eyes(meshes):
    for u in (20.9, 26.5):
        v = 18.6
        # eyes sit just proud of the hollow
        p, _ = front_point(u, v, 0.0)
        for name, du, dv, hw, hh, depth, fwd, seg, rings in (
                ("EyeHalo", 0, 0, 1.70, 2.70, 0.025, -0.018, 12, 4),
                ("Eyes", 0, 0, 1.30, 2.25, 0.075, 0.015, 12, 6),
                ("Glints", -0.35, -0.95, 0.45, 0.60, 0.03, 0.085, 8, 4)):
            centre = (p[0] - du * S, p[1] - dv * S, p[2] - 0.08 - fwd)
            axes = np.array([[0, 0, -1.0], [0, 1.0, 0], [1.0, 0, 0]])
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
local root = model:FindFirstChild("BodyBase", true)
assert(root, "BodyBase mesh not found: check the mesh names after import")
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
    build_hands(meshes)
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
