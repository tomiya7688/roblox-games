#!/usr/bin/env python3
"""Procedural sheet-ghost 'honyomi' -> Honyomi.obj + .mtl + set_appearance.lua.

usage: build_honyomi_mesh.py [out_dir]
Layout is in art pixels of dots/honyomi/honyomi.png (48x48 grid): u = image right,
v = image down. Model space: studs, Y up, front faces -Z (so image right = -X).
One opaque cloth surface in one colour (no veil bands, so no horizontal steps).
"""
import os
import sys

sys.dont_write_bytecode = True
import numpy as np

from build_ghost_mesh import Mesh, blob, smoothstep
from build_nebosuke_mesh import loft
from cloth_lib import drape_folds

S, LIFT = 0.13, 0.8
CU, BOTTOM = 24.0, 41.5
TOP, DOME_CY, R = 5.0, 16.5, 11.45
DOME_P = 2.1
HEM, LOBES = 39.6, 5
DOME_S = 0.36
DRIFT = 2.8
N_TH = 50

COLOURS = {
    "Body":   ((160, 180, 205), "Fabric"),
    "Frames": ((34, 38, 60), "SmoothPlastic"),
    "Eyes":   ((30, 34, 54), "SmoothPlastic"),
    "Mouth":  ((38, 40, 62), "SmoothPlastic"),
    "Cover":  ((72, 82, 116), "Fabric"),
    "Pages":  ((242, 236, 216), "SmoothPlastic"),
    "Spine":  ((200, 188, 166), "SmoothPlastic"),
    "Text":   ((138, 128, 140), "SmoothPlastic"),
}


def hem(th):
    """Lower edge: soft uneven scallops, longer at the back."""
    return HEM + 1.45 * np.cos(LOBES * th) + 0.5 * np.cos(2 * th + 0.6) - 0.5 * np.cos(th)


def side_radius(v):
    """Below the dome the sides only ever widen (no waist): a sheet full of air."""
    return R + 3.0 * np.clip((v - DOME_CY) / 23.0, 0, 1.15) ** 1.7


def profile(th, s):
    """(radius, v); s = 0 at the crown, 1 at the hem."""
    phi = np.clip(s / DOME_S, 0, 1) * np.pi / 2
    k = np.clip((s - DOME_S) / (1 - DOME_S), 0, 1)
    dome_v = DOME_CY - (DOME_CY - TOP) * np.clip(np.cos(phi), 0, 1) ** (2 / DOME_P)
    v = np.where(s < DOME_S, dome_v, DOME_CY + (hem(th) - DOME_CY) * k)
    r = np.where(s < DOME_S, R * np.sin(phi) ** (2 / DOME_P), side_radius(v))
    # shallow folds that only open near the hem
    r = r + drape_folds(th, v, 19.0, 38.0, lobes=LOBES, hem_depth=1.1, pleats=7,
                        pleat_depth=1.75, face_calm=0.9)
    # fluff: a soft uneven billow on the sides and back, never dipping inwards
    calm = 1 - 0.95 * np.clip(np.cos(th), 0, 1) ** 0.5
    billow = np.exp(-((v - 27 - 3 * np.sin(2 * th + 0.5)) / 7.0) ** 2)
    r = r + calm * billow * (1.3 + 0.35 * np.sin(3 * th + 1))
    # soft upright puffs from the crown down, like air under the cloth (never horizontal)
    r = r + 0.85 * calm * smoothstep((v - 7) / 10) * np.cos(5 * th + 0.7 * np.sin(2 * th))
    # the sheet swells forward where the hands hold the book
    for side in (-1, 1):
        da = np.angle(np.exp(1j * (th - side * 0.82)))
        r = r + 3.0 * np.exp(-(da / 0.3) ** 2 - ((v - 33.0) / 3.0) ** 2)
    # the two loose cloth corners of the pixel art, swept a little backwards
    for side in (-1, 1):
        da = np.angle(np.exp(1j * (th - side * 1.72)))
        r = r + 2.3 * np.exp(-(da / 0.4) ** 2 - ((v - 35.5) / 3.6) ** 2)
    r = r - 1.2 * np.clip((s - 0.89) / 0.11, 0, 1) ** 2            # rounded, tucked-in edge
    return r, v


def surface(th, s):
    th, s = np.asarray(th, float), np.asarray(s, float)
    r, v = profile(th, s)
    low = smoothstep((v - 20) / 22)
    drift = DRIFT * low ** 1.5                                     # the hem trails behind
    r_z = r * (1 - 0.04 * np.cos(th) ** 2)
    y = (BOTTOM - v) * S + LIFT
    return np.stack([-r * np.sin(th) * S, y, (-r_z * np.cos(th) + drift) * S], -1)


def surface_normal(th, s):
    th, s = np.asarray(th, float), np.asarray(s, float)
    sc = np.clip(s, 0.002, 1.0)
    e = 1e-4
    n = np.cross(surface(th, sc + e) - surface(th, sc - e), surface(th + e, sc) - surface(th - e, sc))
    n = n / np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-12)
    return np.where((s < 0.002)[..., None], [0.0, 1.0, 0.0], n)


def build_body(meshes):
    m = meshes.setdefault("Body", Mesh())
    ths = np.linspace(-np.pi, np.pi, N_TH + 1)
    ts = np.r_[np.linspace(0, DOME_S, 10), np.linspace(DOME_S, 1, 18)[1:]]
    TH, T = np.meshgrid(ths, ts, indexing="ij")
    P, N = surface(TH, T), surface_normal(TH, T)
    ids = [[m.vert(P[i, j], N[i, j]) for j in range(len(ts))] for i in range(len(ths))]
    for i in range(N_TH):
        for j in range(len(ts) - 1):
            a, b, c, d = ids[i][j], ids[i + 1][j], ids[i + 1][j + 1], ids[i][j + 1]
            if j:                                          # zero-area triangle at the crown
                m.tri(a, b, c)
            m.tri(a, c, d)
    rim = surface(ths[:-1], np.ones(N_TH))                 # hollow underside
    centre = rim.mean(0)
    rings = []
    for k in (0.0, 0.35, 0.7, 1.0):
        ring = centre + (rim - centre) * (1 - k * 0.999)
        ring[:, 1] = rim[:, 1] * (1 - smoothstep(k)) + (centre[1] + 0.7) * smoothstep(k)
        rings.append(ring)
    loft(m, np.array(rings), lambda k, p: np.array([0, -1.0, 0]))


def front_point(u, v, lift):
    th = np.arcsin(np.clip((u - CU) / side_radius(v), -0.985, 0.985))
    s = DOME_S + (1 - DOME_S) * (v - DOME_CY) / (hem(th) - DOME_CY)
    n = surface_normal(th, s)
    return surface(th, s) + n * lift, n


def world(u, v, z):
    return np.array([-(u - CU) * S, (BOTTOM - v) * S + LIFT, z * S])


def tube(mesh, path, radius, seg):
    """Round tube along 3D points (a closed loop if first == last)."""
    path = np.array(path)
    closed = np.allclose(path[0], path[-1])
    grid = []
    for i, p in enumerate(path):
        a = path[i - 1] if i else path[-2 if closed else 0]
        b = path[i + 1] if i < len(path) - 1 else path[1 if closed else -1]
        t = (b - a) / np.linalg.norm(b - a)
        x = np.cross(t, [0.0, 0.0, -1.0] if abs(t[2]) < 0.9 else [0.0, 1.0, 0.0])
        x /= np.linalg.norm(x)
        y = np.cross(t, x)
        ang = np.linspace(0, 2 * np.pi, seg, endpoint=False)
        grid.append(p + radius * S * (np.cos(ang)[:, None] * x + np.sin(ang)[:, None] * y))
    grid = np.array(grid)
    loft(mesh, grid, lambda k, p: p - path[k])


def face_frame(u, v, lift):
    p, n = front_point(u, v, lift * S)
    x = np.cross([0, 1.0, 0], n)
    x /= np.linalg.norm(x)
    if x[0] > 0:                                           # x = image right = -X
        x = -x
    y = np.cross(n, x)
    if y[1] < 0:
        y = -y
    return p, x, y, n


def flat_disc(mesh, c, x, y, n, rx, ry, seg, dome=0.0):
    hub = mesh.vert(c + n * dome * S, n)
    ring = [mesh.vert(c + (x * rx * np.cos(a) + y * ry * np.sin(a)) * S, n)
            for a in np.linspace(0, 2 * np.pi, seg, endpoint=False)]
    for i in range(seg):
        a, b = ring[i], ring[(i + 1) % seg]
        tri = (hub, a, b)
        p = [mesh.v[q] for q in tri]
        mesh.tri(*(tri if np.cross(p[1] - p[0], p[2] - p[0]) @ n > 0 else (hub, b, a)))


def small_eye(mesh, u, v):
    """Small upright black rounded rectangle lying on the cloth."""
    hub = mesh.vert(*front_point(u, v, 0.3 * S))
    ring = []
    for a in np.linspace(0, 2 * np.pi, 16, endpoint=False):
        du, dv = (np.sign(f) * abs(f) ** 0.6 for f in (np.cos(a), np.sin(a)))
        ring.append(mesh.vert(*front_point(u + 0.6 * du, v + 1.05 * dv, 0.22 * S)))
    for i in range(len(ring)):
        a, b = ring[i], ring[(i + 1) % len(ring)]
        p, q, r = (mesh.v[k] for k in (hub, a, b))
        mesh.tri(*((hub, a, b) if np.cross(q - p, r - p) @ mesh.n[hub] > 0 else (hub, b, a)))


def build_face(meshes):
    """Thin empty round frames (no lens fill) with small separate eyes inside."""
    frames = meshes.setdefault("Frames", Mesh())
    lens_r, lenses = 3.45, []
    for cu, sgn in ((19.3, -1), (28.7, 1)):
        c, x, y, n = face_frame(cu, 20.0, 0.6)
        lenses.append((c, x))
        ang = np.linspace(0, 2 * np.pi, 25)
        tube(frames, [c + (x * np.cos(a) + y * np.sin(a)) * lens_r * S for a in ang], 0.25, 5)
        small_eye(meshes.setdefault("Eyes", Mesh()), cu, 20.2)
        # short temple arm lying on the cloth, its end tucked under the surface
        th0 = np.arcsin((cu + sgn * lens_r - CU) / side_radius(20.0))
        arm = [c + x * sgn * lens_r * S]
        for k, th in enumerate(np.linspace(th0, sgn * 1.2, 9)[1:], 1):
            s = DOME_S + (1 - DOME_S) * (19.8 - DOME_CY) / (hem(th) - DOME_CY)
            lift = np.interp(k, [1, 5, 8], [0.3, 0.12, -0.35])
            arm.append(surface(th, s) + surface_normal(th, s) * lift * S)
        tube(frames, arm, 0.22, 5)
    (ca, xa), (cb, xb) = lenses                            # bridge
    tube(frames, [ca + xa * lens_r * S, front_point(CU, 19.2, 1.7 * S)[0], cb - xb * lens_r * S],
         0.25, 5)
    x = np.linspace(-1, 1, 9)
    smile = [front_point(CU + 2.4 * k, 25.0 + 0.95 * (1 - k * k), 0.25 * S)[0] for k in x]
    tube(meshes.setdefault("Mouth", Mesh()), smile, 0.42, 6)


def slab(mesh, front, back):
    """Closed thick sheet from two (rows, cols, 3) grids; flat sides, smooth faces."""
    def quad(pts, out, normals=None):
        n = np.cross(pts[1] - pts[0], pts[2] - pts[0]) + np.cross(pts[2] - pts[0], pts[3] - pts[0])
        if n @ out < 0:
            pts = pts[::-1]
            normals = normals[::-1] if normals is not None else None
            n = -n
        n = n / np.linalg.norm(n)
        q = [mesh.vert(p, n if normals is None else normals[i]) for i, p in enumerate(pts)]
        mesh.tri(q[0], q[1], q[2])
        mesh.tri(q[0], q[2], q[3])

    rows, cols = front.shape[:2]
    for grid, out in ((front, np.array([0, 0, -1.0])), (back, np.array([0, 0, 1.0]))):
        nrm = np.zeros_like(grid)
        for i in range(rows):
            for j in range(cols):
                da = grid[i, min(j + 1, cols - 1)] - grid[i, max(j - 1, 0)]
                db = grid[min(i + 1, rows - 1), j] - grid[max(i - 1, 0), j]
                n = np.cross(da, db)
                n /= np.linalg.norm(n)
                nrm[i, j] = n if n @ out > 0 else -n
        for i in range(rows - 1):
            for j in range(cols - 1):
                ix = ([i, i, i + 1, i + 1], [j, j + 1, j + 1, j])
                quad(grid[ix], out, nrm[ix])
    centre = (front.mean((0, 1)) + back.mean((0, 1))) / 2
    for f, b in ((front[0], back[0]), (front[-1], back[-1]),
                 (front[:, 0], back[:, 0]), (front[:, -1], back[:, -1])):
        for i in range(len(f) - 1):
            pts = np.array([f[i], f[i + 1], b[i + 1], b[i]])
            quad(pts, pts.mean(0) - centre)


BOOK_TOP, BOOK_BOT, HALF = 28.0, 36.4, 8.0
BOOK_Z = -13.1                                             # page depth at the spine (art px)


def page_point(side, k, t, lift=0.0, wide=HALF):
    """k: 0 spine -> 1 outer edge; t: 0 top -> 1 bottom. side = -1 image left, +1 right."""
    u = CU + side * wide * k
    v = BOOK_TOP + (BOOK_BOT - BOOK_TOP) * t - 0.75 * np.sin(np.pi * min(k, 1) * 0.9) - 0.35 * k
    z = BOOK_Z - 0.9 * k - 0.75 * np.sin(np.pi * min(k, 1)) - 1.0 * (1 - t) - lift
    return world(u, v, z)


def build_book(meshes):
    cover, pages = meshes.setdefault("Cover", Mesh()), meshes.setdefault("Pages", Mesh())
    ks = np.linspace(0, 1, 6)
    for side in (-1, 1):
        def grid(ts_, lift, wide=HALF):
            return np.array([[page_point(side, k, t, lift, wide) for k in ks] for t in ts_])
        slab(cover, grid((-0.09, 0.5, 1.09), -0.25, HALF + 0.9),
             grid((-0.09, 0.5, 1.09), -0.95, HALF + 0.9))
        slab(pages, grid((0, 0.5, 1), 0.45), grid((0, 0.5, 1), -0.3))
        for t, end in ((0.27, 0.84), (0.49, 0.84), (0.71, 0.56)):
            tube(meshes.setdefault("Text", Mesh()),
                 [page_point(side, k, t, 0.5) for k in np.linspace(0.23, end, 4)], 0.3, 4)
    tube(meshes.setdefault("Spine", Mesh()),
         [page_point(1, 0, t, 0.35) for t in (0.01, 0.5, 0.99)], 0.55, 6)


def build_hands(meshes):
    """Tiny stubby mittens of the sheet, resting on the lower outer corners of the book."""
    body = meshes["Body"]
    for side in (-1, 1):
        c = page_point(side, 0.99, 0.72, 0.35, HALF + 0.9)
        x = np.array([-side * 0.93, 0.12, -0.35])          # points in over the page
        x /= np.linalg.norm(x)
        y = np.cross([0, 0, 1.0], x)
        y /= np.linalg.norm(y)
        z = np.cross(x, y)
        blob(body, c + np.array([side * 0.7 * S, 0, 0.7 * S]),
             np.stack([x, y, z]), np.array([2.4, 1.65, 1.7]) * S, 12, 8)


def write(meshes, out):
    with open(os.path.join(out, "Honyomi.mtl"), "w") as f:
        for name, (col, _) in COLOURS.items():
            rgb = " ".join(f"{c / 255:.4f}" for c in col)
            f.write(f"newmtl {name}\nKd {rgb}\nKa 0 0 0\nKs 0 0 0\nillum 1\nd 1\n\n")
    base = 1
    with open(os.path.join(out, "Honyomi.obj"), "w") as f:
        f.write("# honyomi ghost; units = studs; Y up; front = -Z\nmtllib Honyomi.mtl\n")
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
        f.write(f"""-- Generated by build_honyomi_mesh.py.
-- Studio: import Honyomi.obj with the 3D Importer, select the imported Model, run this in the Command Bar.
local model = game:GetService("Selection"):Get()[1]
assert(model and model:IsA("Model"), "Select the imported Honyomi model first")
local look = {{
{rows}
}}
local root = model:FindFirstChild("Body", true)
assert(root, "Body mesh not found: check the mesh names after import")
for _, part in model:GetDescendants() do
\tif part:IsA("MeshPart") then
\t\tlocal entry = look[part.Name]
\t\tif entry then
\t\t\tpart.Color, part.Material = entry[1], entry[2]
\t\telse
\t\t\twarn("no appearance for", part.Name)
\t\tend
\t\tpart.TextureID = ""
\t\tpart.Transparency = 0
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
model.Name = "Honyomi"
-- soft pale rim around the whole ghost (Roblox shows at most 31 Highlights at once)
local rim = Instance.new("Highlight")
rim.Name = "SoftRim"
rim.FillColor, rim.FillTransparency = Color3.fromRGB(200, 222, 250), 0.92
rim.OutlineColor, rim.OutlineTransparency = Color3.fromRGB(214, 232, 255), 0.55
rim.DepthMode = Enum.HighlightDepthMode.Occluded
rim.Parent = model
""")


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "models", "honyomi")
    os.makedirs(out, exist_ok=True)
    meshes = {}
    build_body(meshes)
    build_face(meshes)
    build_book(meshes)
    build_hands(meshes)
    write(meshes, out)
    for name in COLOURS:
        print(f"{name:8s} {len(meshes[name].f):5d} tris")
    print("total", sum(len(meshes[n].f) for n in COLOURS))


if __name__ == "__main__":
    main()
