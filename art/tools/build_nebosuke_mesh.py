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

from cloth_lib import drape_folds, veil_part, veil_rows
from build_ghost_mesh import Mesh, blob, smoothstep

S, LIFT = 0.13, 0.8
CU, BOTTOM = 24.0, 42.2
R = 11.0                       # face layout radius
BRIM_V = 14.2
HEM, WAVE, LOBES = 40.6, 1.35, 5
HAND_V, HAND_OUT = 27.4, 2.3
DRIFT = 2.1                    # how far the hem trails backwards (art px)
N_TH = 48

# soft silhouette of the sheet: (v, radius) puffy head, gentle tuck, billowing hem
PROFILE_V = [14.2, 16.5, 19.5, 23.0, 26.5, 30.0, 33.0, 36.0, 38.5, 40.6, 43.0]
PROFILE_R = [10.4, 11.8, 12.6, 12.4, 11.75, 11.75, 12.45, 13.4, 14.2, 14.4, 14.4]
BRIM_R = PROFILE_R[0]

COLOURS = {k: (c, "SmoothPlastic") for k, c in {
    "Body":        (212, 244, 231),
    "Cap":         (172, 196, 240),
    "CapBrim":     (128, 154, 208),
    "Pompom":      (248, 249, 255),
    "Lids":        (40, 54, 66),
    "Mouth":       (46, 32, 50),
    "MouthInside": (128, 76, 96),
    "Cheeks":      (248, 180, 194),
}.items()}
SHEET = ("Body",) + tuple(f"Veil{i}" for i in range(1, 8))
COLOURS.update({k: (COLOURS["Body"][0], "SmoothPlastic") for k in SHEET[1:]})
for k in SHEET + ("Cap", "CapBrim"):     # matte, cloth-like
    COLOURS[k] = (COLOURS[k][0], "Fabric")
TRANSPARENCY = {k: round(0.02 * i, 2) for i, k in enumerate(SHEET) if i}   # hem fades into the air
ROOT = "Body"


def hem(th):
    """Lower edge of the sheet: uneven soft scallops, a little longer at the back."""
    return (HEM + WAVE * np.cos(LOBES * th) + 0.45 * np.cos(2 * th + 0.6)
            - 0.8 * np.cos(th))


def spline(x, xs, ys):
    """Smooth (C1) Hermite curve through the control points."""
    xs, ys = np.array(xs, float), np.array(ys, float)
    m = np.gradient(ys, xs)
    i = np.clip(np.searchsorted(xs, x) - 1, 0, len(xs) - 2)
    h = xs[i + 1] - xs[i]
    t = np.clip((x - xs[i]) / h, 0, 1)
    t2, t3 = t * t, t * t * t
    return ((2 * t3 - 3 * t2 + 1) * ys[i] + (t3 - 2 * t2 + t) * h * m[i]
            + (-2 * t3 + 3 * t2) * ys[i + 1] + (t3 - t2) * h * m[i + 1])


def profile(th, s):
    """(radius, v) of the sheet; s = 0 under the cap brim, 1 at the hem."""
    v = BRIM_V + (hem(th) - BRIM_V) * s
    r = spline(v, PROFILE_V, PROFILE_R)
    r = r + drape_folds(th, v, 15.5, 37.0, lobes=LOBES)
    r = r - 1.3 * np.clip((s - 0.84) / 0.16, 0, 1) ** 2            # rounded, tucked-in edge
    return r, v


def surface(th, s):
    th, s = np.asarray(th, float), np.asarray(s, float)
    r, v = profile(th, s)
    for side in (-1, 1):                                   # little mitten hands, drooping softly
        da = np.angle(np.exp(1j * (th - side * 1.42)))
        droop = v - HAND_V - 0.5 * np.clip(r - 11, 0, None)
        d2 = (da * R / 2.9) ** 2 + (droop / 2.2) ** 2
        r = r + HAND_OUT * np.exp(-d2)
    drift = DRIFT * smoothstep((v - 24) / 18) ** 1.5       # the sheet floats: hem trails behind
    y = (BOTTOM - v) * S + LIFT
    return np.stack([-r * np.sin(th) * S, y, (-r * np.cos(th) + drift) * S], -1)


def surface_normal(th, s):
    th, s = np.asarray(th, float), np.asarray(s, float)
    e = 1e-4
    n = np.cross(surface(th, s + e) - surface(th, s - e), surface(th + e, s) - surface(th - e, s))
    return n / np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-12)


def build_body(meshes):
    ths = np.linspace(-np.pi, np.pi, N_TH + 1)
    n_col = N_TH
    ts = np.r_[np.linspace(0, 0.8, 18), np.linspace(0.8, 1, 7)[1:]]
    sheet = [meshes.setdefault(k, Mesh()) for k in SHEET]
    m, veil = sheet[0], sheet[-1]
    TH, T = np.meshgrid(ths, ts, indexing="ij")
    TS = np.clip(veil_rows(TH, T, lobes=LOBES), 0, 1)
    P, N = surface(TH, TS), surface_normal(TH, TS)
    ids = [[m.vert(P[i, j], N[i, j]) for j in range(len(ts))] for i in range(len(ths))]
    for i in range(n_col):
        for j in range(len(ts) - 1):
            a, b, c, d = ids[i][j], ids[i + 1][j], ids[i + 1][j + 1], ids[i][j + 1]
            # each veil part gets its own Mesh but copies the shared positions and normals
            part = veil_part((ts[j] + ts[j + 1]) / 2)
            dest = sheet[part]
            for tri in ((a, b, c), (a, c, d)):
                dest.tri(*(tri if dest is m else [dest.vert(m.v[q], m.n[q]) for q in tri]))

    # underside: the hem turns inwards into a shallow hollow (same mesh, same colour)
    rim = surface(ths[:-1], np.ones(n_col))
    centre = rim.mean(0)
    rings = []
    for k in (0.0, 0.3, 0.65, 1.0):
        ring = centre + (rim - centre) * (1 - k * 0.999)
        ring[:, 1] = rim[:, 1] * (1 - smoothstep(k)) + (rim[:, 1].min() - 0.06) * smoothstep(k)
        rings.append(ring)
    loft(veil, np.array(rings), lambda k, p: np.array([0, -1.0, 0]))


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
    pts = [(u, v, r if r else BRIM_R + 0.25) for u, v, r in SPINE]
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
    major = (BRIM_R + 0.2) * S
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
            f.write(f"newmtl {name}\nKd {rgb}\nKa 0 0 0\nKs 0 0 0\nillum 1\n"
                    f"d {1 - TRANSPARENCY.get(name, 0)}\n\n")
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
    see = ", ".join(f"{k} = {t}" for k, t in TRANSPARENCY.items())
    with open(os.path.join(out, "set_appearance.lua"), "w") as f:
        f.write(f"""-- Generated by build_nebosuke_mesh.py.
-- Studio: import Nebosuke.obj with the 3D Importer, select the imported Model, run this in the Command Bar.
local model = game:GetService("Selection"):Get()[1]
assert(model and model:IsA("Model"), "Select the imported Nebosuke model first")
local look = {{
{rows}
}}
local see = {{ {see} }}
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
\t\tpart.Transparency = see[part.Name] or 0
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
-- soft pale rim around the whole ghost (Roblox shows at most 31 Highlights at once)
local rim = Instance.new("Highlight")
rim.Name = "SoftRim"
rim.FillColor, rim.FillTransparency = Color3.fromRGB(225, 250, 255), 0.92
rim.OutlineColor, rim.OutlineTransparency = Color3.fromRGB(235, 252, 255), 0.55
rim.DepthMode = Enum.HighlightDepthMode.Occluded
rim.Parent = model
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
