#!/usr/bin/env python3
"""Procedural tube sheet-ghost 'nebosuke' -> Nebosuke.obj + .mtl + set_appearance.lua.

usage: build_nebosuke_mesh.py [out_dir]
Layout is in art pixels of dots/nebosuke/nebosuke.png (48x48 grid): u = image right,
v = image down. Model space: studs, Y up, front faces -Z (so image right = -X).
Same approach as build_ghost_mesh.py, whose mesh helpers are reused.
"""
import os
import sys

sys.dont_write_bytecode = True
import numpy as np

from build_ghost_mesh import Mesh, blob, clip, smoothstep

S, LIFT = 0.13, 0.8
CU, BOTTOM = 24.0, 42.2
DOME_CY, DOME_H, R = 17.0, 10.0, 11.0
BRIM_V = 14.2
HEM, WAVE, LOBES = 40.8, 1.0, 5
HAND_V, HAND_OUT = 27.2, 1.75
N_TH = 40

# gentle horizontal gradation: (v of the band's lower edge, colour) top to bottom
BANDS = [
    (19.0, (238, 253, 246)), (23.0, (229, 250, 241)), (27.0, (220, 247, 236)),
    (31.0, (210, 243, 231)), (35.0, (200, 238, 224)), (38.5, (189, 231, 217)),
    (99.0, (177, 222, 208)),
]
COLOURS = {f"Body{i + 1:02d}": (c, "SmoothPlastic") for i, (_, c) in enumerate(BANDS)}
ROOT = "Body04"
COLOURS.update({k: (c, "SmoothPlastic") for k, c in {
    "Underside":   (122, 172, 160),
    "Cap":         (172, 196, 240),
    "CapBrim":     (128, 154, 208),
    "Pompom":      (248, 249, 255),
    "Lids":        (40, 54, 66),
    "Mouth":       (46, 32, 50),
    "MouthInside": (128, 76, 96),
    "Cheeks":      (248, 180, 194),
}.items()})


def hem(th):
    return HEM + WAVE * np.cos(LOBES * th)


def dome_radius(v):
    return R * np.sqrt(np.clip(1 - (np.clip(DOME_CY - v, 0, None) / DOME_H) ** 2, 0, 1))


def profile(th, s):
    """(radius, v) of the plain tube; s = 0 under the cap brim, 1 at the hem."""
    v = BRIM_V + (hem(th) - BRIM_V) * s
    low = smoothstep((v - 29) / 13)
    return dome_radius(v) + low * (0.45 + 0.45 * np.cos(LOBES * th)), v


def surface(th, s):
    th, s = np.asarray(th, float), np.asarray(s, float)
    r, v = profile(th, s)
    for side in (-1, 1):                                   # tiny hand bumps
        da = np.angle(np.exp(1j * (th - side * 1.50)))
        d2 = (da * R / 2.7) ** 2 + ((v - HAND_V) / 2.4) ** 2
        r = r + HAND_OUT * np.exp(-d2 ** 1.25)
    return np.stack([-r * np.sin(th) * S, (BOTTOM - v) * S + LIFT, -r * np.cos(th) * S], -1)


def surface_normal(th, s):
    th, s = np.asarray(th, float), np.asarray(s, float)
    e = 1e-4
    n = np.cross(surface(th, s + e) - surface(th, s - e), surface(th + e, s) - surface(th - e, s))
    return n / np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-12)


def build_body(meshes):
    ths = np.linspace(-np.pi, np.pi, N_TH + 1)
    mids = (ths[1:] + ths[:-1]) / 2                       # extra columns so the hands stay smooth
    ths = np.sort(np.r_[ths, mids[np.abs(np.abs(mids) - 1.5) < 0.36]])
    n_col = len(ths) - 1
    ts = np.r_[np.linspace(0, 0.12, 3), np.linspace(0.12, 1, 17)[1:]]
    cuts = [(f"Body{i + 1:02d}", lambda th, s, e=e: e - profile(th, s)[1])
            for i, (e, _) in enumerate(BANDS[:-1])]

    def emit(name, poly):
        if len(poly) < 3:
            return
        m = meshes.setdefault(name, Mesh())
        a = np.array(poly)
        ids = [m.vert(p, n) for p, n in zip(surface(a[:, 0], a[:, 1]), surface_normal(a[:, 0], a[:, 1]))]
        for i in range(1, len(ids) - 1):
            m.tri(ids[0], ids[i], ids[i + 1])

    for i in range(n_col):
        for j in range(len(ts) - 1):
            poly = [np.array(p) for p in ((ths[i], ts[j]), (ths[i + 1], ts[j]),
                                          (ths[i + 1], ts[j + 1]), (ths[i], ts[j + 1]))]
            for name, fn in cuts:
                inside, poly = clip(poly, fn)
                emit(name, inside)
                if len(poly) < 3:
                    break
            emit(f"Body{len(BANDS):02d}", poly)

    # underside: the hem turns inwards into a shallow hollow
    rim = surface(ths[:-1], np.ones(n_col))
    centre = np.array([0, rim[:, 1].mean(), 0])
    rings = []
    for k in (0.0, 0.35, 0.7, 1.0):
        ring = centre + (rim - centre) * (1 - k * 0.999)
        ring[:, 1] = rim[:, 1] * (1 - smoothstep(k)) + (centre[1] + 0.7) * smoothstep(k)
        rings.append(ring)
    loft(meshes.setdefault("Underside", Mesh()), np.array(rings), lambda k, p: np.array([0, -1.0, 0]))


def loft(mesh, grid, facing):
    """Smooth surface through closed rings grid[k][i]; facing(k, p) picks the outer side."""
    K, N = grid.shape[:2]
    nrm = np.zeros_like(grid)
    for k in range(K):
        for i in range(N):
            da = grid[k, (i + 1) % N] - grid[k, i - 1]
            db = grid[min(k + 1, K - 1), i] - grid[max(k - 1, 0), i]
            n = np.cross(da, db)
            f = facing(k, grid[k, i])
            length = np.linalg.norm(n)
            n = n / length if length > 1e-7 else f / np.linalg.norm(f)
            nrm[k, i] = n if n @ f >= 0 else -n
    ids = [[mesh.vert(grid[k, i], nrm[k, i]) for i in range(N)] for k in range(K)]
    for k in range(K - 1):
        for i in range(N):
            j = (i + 1) % N
            mesh.tri(ids[k][i], ids[k][j], ids[k + 1][j])
            mesh.tri(ids[k][i], ids[k + 1][j], ids[k + 1][i])


def world(u, v, z=0.0):
    return np.array([-(u - CU) * S, (BOTTOM - v) * S + LIFT, z * S])


# nightcap spine: (u, v, radius) from the brim, up, then flopping to image right
SPINE = [(24.0, BRIM_V, None), (24.0, 11.4, 10.0), (24.2, 8.6, 8.1), (24.9, 6.0, 5.8),
         (26.8, 4.0, 4.1), (30.2, 3.0, 3.1), (34.0, 3.4, 2.5), (36.8, 5.0, 2.0), (38.3, 7.8, 1.4)]


def catmull(points, per):
    p = np.array([points[0]] + points + [points[-1]], float)
    out = []
    for i in range(1, len(p) - 2):
        for t in np.linspace(0, 1, per, endpoint=False):
            out.append(0.5 * (2 * p[i] + (p[i + 1] - p[i - 1]) * t
                              + (2 * p[i - 1] - 5 * p[i] + 4 * p[i + 1] - p[i + 2]) * t ** 2
                              + (3 * p[i] - p[i - 1] - 3 * p[i + 1] + p[i + 2]) * t ** 3))
    out.append(p[-2])
    return np.array(out)


def brim_wave(a):
    return BRIM_V + 0.3 * np.cos(7 * a)


def build_cap(meshes):
    seg = 28
    pts = [(u, v, r if r else dome_radius(BRIM_V) + 0.25) for u, v, r in SPINE]
    path = catmull(pts, 2)
    ang = np.linspace(-np.pi, np.pi, seg, endpoint=False)
    centres = np.array([world(u, v) for u, v, _ in path])
    rings = []
    for k, (u, v, r) in enumerate(path):
        t = centres[min(k + 1, len(path) - 1)] - centres[max(k - 1, 0)]
        t = np.array([0, 1.0, 0]) if k == 0 else t / np.linalg.norm(t)
        z = np.array([0, 0, -1.0])
        side = np.cross(t, z)
        side /= np.linalg.norm(side)
        rings.append(centres[k] + r * S * (np.cos(ang)[:, None] * z + np.sin(ang)[:, None] * side))
    tip = centres[-1] + (centres[-1] - centres[-2]) * 0.5
    rings.append(np.tile(tip, (seg, 1)) + (rings[-1] - centres[-1]) * 0.02)
    centres = np.vstack([centres, tip - (centres[-1] - centres[-2])])
    rings = np.array(rings)
    loft(meshes.setdefault("Cap", Mesh()), rings, lambda k, p: p - centres[k])

    # soft rolled brim hiding the seam between cap and sheet
    n, tube = 36, 6
    a = np.linspace(-np.pi, np.pi, n, endpoint=False)
    major = (dome_radius(BRIM_V) + 0.2) * S
    y = (BOTTOM - brim_wave(a)) * S + LIFT
    mid = np.stack([-major * np.sin(a), y, -major * np.cos(a)], -1)
    out = np.stack([-np.sin(a), 0 * a, -np.cos(a)], -1)
    grid = []
    for b in np.linspace(0, 2 * np.pi, tube + 1):
        grid.append(mid + out * (0.65 * S * np.cos(b)) + np.array([0, 0.95 * S, 0]) * np.sin(b))
    grid = np.array(grid)
    # loft() closes along i (round the head); k runs round the tube section
    loft(meshes.setdefault("CapBrim", Mesh()), grid,
         lambda k, p: p - mid[np.argmin(((mid - p) ** 2).sum(1))])

    blob(meshes.setdefault("Pompom", Mesh()), world(38.6, 9.0), np.eye(3),
         np.full(3, 2.15 * S), 14, 9)


def front_point(u, v, lift):
    """Point on the front of the sheet above art pixel (u, v), lifted along the normal."""
    th = np.arcsin(np.clip((u - CU) / R, -0.985, 0.985))
    s = (v - BRIM_V) / (hem(th) - BRIM_V)
    n = surface_normal(th, s)
    return surface(th, s) + n * lift, n


def patch(mesh, grid):
    """Triangulate rows of (u, v, lift) draped on the front surface."""
    ids = [[mesh.vert(*front_point(u, v, lift)) for u, v, lift in row] for row in grid]
    for a, b in zip(ids, ids[1:]):
        for i in range(len(a) - 1):
            mesh.tri(a[i], a[i + 1], b[i + 1])
            mesh.tri(a[i], b[i + 1], b[i])


def disc(mesh, cu, cv, hw, hh, lift, seg=20, rings=3):
    a = np.linspace(0, 2 * np.pi, seg + 1)
    patch(mesh, [[(cu + hw * k * np.cos(t), cv + hh * k * np.sin(t), lift) for t in a]
                 for k in np.linspace(0.001, 1, rings + 1)])


def stroke(mesh, path, half, lift):
    """Round-capped ribbon along a polyline of art-pixel points."""
    path = np.array(path, float)
    tang = np.gradient(path, axis=0)
    tang /= np.linalg.norm(tang, axis=1, keepdims=True)
    nrm = np.stack([-tang[:, 1], tang[:, 0]], -1)
    patch(mesh, [[(*(p + q * half * k), lift) for p, q in zip(path, nrm)] for k in (-1, 0, 1)])
    for i in (0, -1):
        disc(mesh, *path[i], half, half, lift, seg=10, rings=1)


def build_face(meshes):
    lids = meshes.setdefault("Lids", Mesh())
    x = np.linspace(-1, 1, 11)
    for cu in (19.6, 28.4):                               # closed eyes: relaxed U curves
        stroke(lids, np.stack([cu + 2.0 * x, 22.3 + 1.35 * (1 - x * x)], -1), 0.48, 0.016)
    disc(meshes.setdefault("Mouth", Mesh()), 24.0, 30.4, 2.25, 2.35, 0.016, 24, 4)
    disc(meshes.setdefault("MouthInside", Mesh()), 24.0, 31.3, 1.45, 1.05, 0.028, 18, 2)
    cheeks = meshes.setdefault("Cheeks", Mesh())
    for cu in (16.5, 31.5):
        disc(cheeks, cu, 27.2, 1.65, 0.95, 0.015, 16, 2)


def write(meshes, out):
    with open(os.path.join(out, "Nebosuke.mtl"), "w") as f:
        for name, (col, _) in COLOURS.items():
            rgb = " ".join(f"{c / 255:.4f}" for c in col)
            f.write(f"newmtl {name}\nKd {rgb}\nKa 0 0 0\nKs 0 0 0\nillum 1\n\n")
    base = 1
    with open(os.path.join(out, "Nebosuke.obj"), "w") as f:
        f.write("# nebosuke ghost; units = studs; Y up; front = -Z\nmtllib Nebosuke.mtl\n")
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
        f.write(f"""-- Generated by build_nebosuke_mesh.py.
-- Studio: import Nebosuke.obj with the 3D Importer, select the imported Model, run this in the Command Bar.
local model = game:GetService("Selection"):Get()[1]
assert(model and model:IsA("Model"), "Select the imported Nebosuke model first")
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
model.Name = "Nebosuke"
""")


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "models", "nebosuke")
    meshes = {}
    build_body(meshes)
    build_cap(meshes)
    build_face(meshes)
    write(meshes, out)
    for name in COLOURS:
        print(f"{name:12s} {len(meshes[name].f):5d} tris")
    print("total", sum(len(meshes[n].f) for n in COLOURS))


if __name__ == "__main__":
    main()
