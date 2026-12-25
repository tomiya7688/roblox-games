#!/usr/bin/env python3
"""Procedural sheet-ghost 'yukinko' (snow ghost) -> Yukinko.obj + .mtl + set_appearance.lua.

usage: build_yukinko_mesh.py [out_dir]
Layout is in art pixels of dots/yukinko/yukinko.png (48x48 grid): u = image right,
v = image down. Model space: studs, Y up, front faces -Z (so image right = -X).
The sheet is one surface from crown to hem; the hem is split into Veil parts (same
vertices and normals) that get rising Part.Transparency. The scarf lies on the sheet.
"""
import os
import sys

sys.dont_write_bytecode = True
import numpy as np

from build_ghost_mesh import Mesh, smoothstep
from build_nebosuke_mesh import loft
from cloth_lib import soft_pleats, veil_part, veil_rows

S, LIFT = 0.13, 0.8
CU, BOTTOM = 24.0, 42.0
TOP, DOME_CY, R = 4.0, 16.0, 11.1
DOME_S = 0.35
DRIFT = 2.8
N_TH = 56

# hem fade: twelve thin slices with tiny transparency steps, so it reads as one smooth gradient
VEILS = 12
VEIL_EDGES = tuple(np.linspace(0.78, 1.0, VEILS + 1)[:-1])
VEIL_ALPHA = {f"Veil{k}": round(0.012 * k, 3) for k in range(1, VEILS + 1)}

COLOURS = {
    "Body":      ((204, 222, 245), "Fabric"),
    **{name: ((204, 222, 245), "Fabric") for name in VEIL_ALPHA},
    "Scarf":     ((122, 170, 222), "Fabric"),
    "ScarfTail": ((100, 148, 206), "Fabric"),
    "Eyes":      ((34, 50, 82), "SmoothPlastic"),
    "Mouth":     ((40, 56, 88), "SmoothPlastic"),
    "Glint":     ((250, 253, 255), "Neon"),
    "Blush":     ((236, 184, 208), "SmoothPlastic"),
    "Snow":      ((148, 188, 238), "Neon"),
}


def hem(th):
    """Lower edge: eight broad round lobes (three show from the front), a bit uneven."""
    lobe = np.abs(np.cos(4 * th + 0.12 * np.sin(2 * th))) ** 0.65      # round bottoms
    return 37.8 + 3.5 * lobe + 0.45 * np.cos(2 * th + 0.6) * np.sin(th / 2) ** 2


def side_radius(v):
    """Below the dome the sides only ever widen (no waist, no belly-only bulge)."""
    return R + 3.1 * np.clip((v - DOME_CY) / 23.0, 0, 1.15) ** 1.35


def profile(th, s):
    """(radius, v); s = 0 at the crown, 1 at the hem."""
    phi = np.clip(s / DOME_S, 0, 1) * np.pi / 2
    k = np.clip((s - DOME_S) / (1 - DOME_S), 0, 1)
    dome_v = DOME_CY - (DOME_CY - TOP) * np.clip(np.cos(phi), 0, 1) ** (2 / 2.1)
    v = np.where(s < DOME_S, dome_v, DOME_CY + (hem(th) - DOME_CY) * k)
    r = np.where(s < DOME_S, R * np.sin(phi) ** (2 / 2.1), side_radius(v))
    # deep hanging folds plus finer creases between them
    r = r + soft_pleats(th, v, 11.0, 35.0, 8, 1.9, calm_v=26.0, calm=0.85)
    r = r + soft_pleats(th + 0.37, v, 18.0, 36.0, 13, 0.5, calm_v=28.0, calm=1.0)
    # air in the sheet: the sides and back swell out early and stay full (never narrowing again)
    front = np.clip(np.cos(th), 0, 1) ** 0.5
    back = np.clip(-np.cos(th), 0, 1)
    air = np.sin(np.clip((v - 15) / 17, 0, 1) * np.pi / 2) ** 1.6
    r = r + (1 - 0.85 * front) * air * (1.6 + 1.5 * back + 0.35 * np.sin(3 * th + 1))
    # two tiny soft hand nubs, part of the sheet itself
    for side in (-1, 1):
        da = np.angle(np.exp(1j * (th - side * 1.45)))
        r = r + 1.5 * np.exp(-(da / 0.22) ** 2 - ((v - 29.8) / 2.0) ** 2)
    r = r - 1.3 * np.clip((s - 0.9) / 0.1, 0, 1) ** 2               # rounded, soft edge
    return r, v


def surface(th, s):
    th, s = np.asarray(th, float), np.asarray(s, float)
    r, v = profile(th, s)
    drift = DRIFT * smoothstep((v - 20) / 22) ** 1.5                # the hem trails behind
    r_z = r * (1 - 0.05 * np.cos(th) ** 2)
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
    return DOME_S + (1 - DOME_S) * (v - DOME_CY) / (hem(th) - DOME_CY)


def on_sheet(th, v, lift):
    """Point lift art px off the sheet, and the sheet normal there."""
    s = s_of(th, v)
    n = surface_normal(th, s)
    return surface(th, s) + n * lift * S, n


def front_point(u, v, lift):
    th = np.arcsin(np.clip((u - CU) / side_radius(v), -0.985, 0.985))
    return on_sheet(th, v, lift)


def build_body(meshes):
    ths = np.linspace(-np.pi, np.pi, N_TH + 1)
    ts = np.r_[np.linspace(0, DOME_S, 10), np.linspace(DOME_S, 0.70, 8)[1:],
               0.74, VEIL_EDGES, 1.0]
    TH, T = np.meshgrid(ths, ts, indexing="ij")
    W = veil_rows(TH, T, 0.035, 8)                           # veil borders wave with the lobes
    W[:, -1] = 1.0
    P, N = surface(TH, W), surface_normal(TH, W)
    parts = ["Body", *VEIL_ALPHA]
    for i in range(N_TH):
        for j in range(len(ts) - 1):
            m = meshes.setdefault(parts[veil_part((ts[j] + ts[j + 1]) / 2, VEIL_EDGES)], Mesh())
            a, b, c, d = (m.vert(P[x, y], N[x, y])
                          for x, y in ((i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)))
            if j:                                          # zero-area triangle at the crown
                m.tri(a, b, c)
            m.tri(a, c, d)
    edge = surface(ths[:-1], s_of(ths[:-1], 34.0))         # inner floor, above the see-through hem
    centre = edge.mean(0)
    rings = []
    for k in (0.0, 0.5, 1.0):
        ring = centre + (edge - centre) * (1 - k * 0.999)
        ring[:, 1] += 0.5 * k
        rings.append(ring)
    loft(meshes["Body"], np.array(rings), lambda k, p: np.array([0, -1.0, 0]))


def build_scarf(meshes):
    """Short soft scarf: a U-shaped drape under the face that thins out before the back."""
    ths = np.linspace(-2.0, 2.0, 41)
    end = np.abs(ths) / 2.0
    fade = 1 - smoothstep((end - 0.45) / 0.55)               # full in front, gone behind
    top = 19.9 + 2.5 * np.clip(np.cos(ths), 0, 1) ** 1.5 - 0.35 * np.sin(ths)
    width = 0.25 + fade * (3.0 + 1.0 * np.clip(np.cos(ths), 0, 1) + 0.35 * np.sin(5 * ths + 0.8))
    profile_q = ((0, -0.2), (0.14, 0.75), (0.34, 1.05), (0.52, 0.45), (0.7, 1.15),
                 (0.88, 0.8), (1.0, -0.2))
    grid = np.array([[on_sheet(th, t + w * q + 0.25 * np.sin(4 * th) * q * f,
                               (0.7 + (lift - 0.7) * f if 0 < q < 1 else lift) * f - 0.8 * (1 - f))[0]
                      for th, t, w, f in zip(ths, top, width, fade)]
                     for q, lift in profile_q])
    normals = np.array([on_sheet(th, t + 2, 0)[1] for th, t in zip(ths, top)])
    open_strip(meshes.setdefault("Scarf", Mesh()), grid, normals)

    # loose end: a broad flat strip slipping out from under the wrap and streaming softly downward
    q = np.linspace(0, 1, 12)
    across = np.linspace(-1, 1, 7)
    v0, th0 = 23.2, 0.48
    grid, normals = [], []
    for qk in q:
        v = v0 + 9.6 * qk
        th = th0 + 0.30 * qk ** 1.6 + 0.05 * np.sin(2 * np.pi * qk)
        half = 0.13 + 0.07 * qk                              # radians
        lift = 0.3 + 1.0 * float(smoothstep(qk * 2.2)) + 0.8 * qk ** 1.5
        row = [on_sheet(th + half * a, v + 0.5 * a * qk, lift + 0.35 * np.sin(2.6 * a + 5 * qk) * qk)[0]
               for a in across]
        grid.append(row)
        normals.append(on_sheet(th, v, 0)[1])
    grid, normals = np.array(grid), np.array(normals)
    tail = meshes.setdefault("ScarfTail", Mesh())
    open_strip(tail, grid, np.repeat(normals[:, None], len(across), 1))
    open_strip(tail, grid - 0.12 * S * normals[:, None], np.repeat(-normals[:, None], len(across), 1))


def open_strip(mesh, grid, normals):
    """Smooth open sheet through grid[row][column]; normals (per column or per point) pick the outer side."""
    n = np.cross(np.gradient(grid, axis=1), np.gradient(grid, axis=0))
    n /= np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-12)
    n *= np.where((n * normals).sum(-1) < 0, -1, 1)[..., None]
    ids = [[mesh.vert(p, m) for p, m in zip(row, row_n)] for row, row_n in zip(grid, n)]
    for k in range(len(ids) - 1):
        for i in range(len(ids[0]) - 1):
            mesh.tri(ids[k][i], ids[k][i + 1], ids[k + 1][i + 1])
            mesh.tri(ids[k][i], ids[k + 1][i + 1], ids[k + 1][i])


def oval(mesh, u, v, ru, rv, lift, seg=14):
    """Soft oval lying on the face."""
    def vert(du, dv, l):
        return mesh.vert(*front_point(u + du, v + dv, l))

    hub = vert(0, 0, lift + 0.12)
    ring = [vert(ru * np.cos(a), rv * np.sin(a), lift)
            for a in np.linspace(0, 2 * np.pi, seg, endpoint=False)]
    for i in range(seg):
        a, b = ring[i], ring[(i + 1) % seg]
        p, q, r = (mesh.v[k] for k in (hub, a, b))
        mesh.tri(*((hub, a, b) if np.cross(q - p, r - p) @ mesh.n[hub] > 0 else (hub, b, a)))


def build_face(meshes):
    for u in (20.4, 27.6):                                   # one compact, centred face
        oval(meshes.setdefault("Eyes", Mesh()), u, 16.2, 0.9, 1.25, 0.22)
        oval(meshes.setdefault("Glint", Mesh()), u - 0.25, 15.55, 0.3, 0.34, 0.43, 8)
    oval(meshes.setdefault("Mouth", Mesh()), 24.0, 19.4, 0.95, 1.1, 0.22)
    for u in (17.8, 30.2):
        oval(meshes.setdefault("Blush", Mesh()), u, 18.7, 1.35, 0.68, 0.18)


def flake(mesh, u, v, radius, z=9.0):
    """Small floating six-point snow crystal: one plump star, two-sided."""
    yaw = np.radians(-38)                                  # turned so no view shows it edge-on
    turn = np.array([[np.cos(yaw), 0, np.sin(yaw)], [0, 1, 0], [-np.sin(yaw), 0, np.cos(yaw)]])
    c = np.array([-(u - CU), BOTTOM - v, z]) * S + [0, LIFT, 0]

    def p(x, y, dz):
        return c + turn @ (np.array([-x, -y, dz]) * S)

    ang = np.linspace(0, 2 * np.pi, 12, endpoint=False) + np.pi / 2
    rad = [radius if i % 2 == 0 else radius * 0.45 for i in range(12)]
    ring = [p(r * np.cos(a), r * np.sin(a), 0) for a, r in zip(ang, rad)]
    for depth in (-0.6, 0.6):
        hub = p(0, 0, depth)
        out = turn @ [0, 0, np.sign(depth)]
        for i in range(12):
            a, b = ring[i], ring[(i + 1) % 12]
            n = np.cross(a - hub, b - hub)
            if n @ out < 0:
                a, b, n = b, a, -n
            n = n / np.linalg.norm(n)
            mesh.tri(mesh.vert(hub, n), mesh.vert(a, n), mesh.vert(b, n))


def write(meshes, out):
    with open(os.path.join(out, "Yukinko.mtl"), "w") as f:
        for name, (col, _) in COLOURS.items():
            rgb = " ".join(f"{c / 255:.4f}" for c in col)
            d = 1 - VEIL_ALPHA.get(name, 0)
            f.write(f"newmtl {name}\nKd {rgb}\nKa 0 0 0\nKs 0 0 0\nillum 1\nd {d:.2f}\n\n")
    base = 1
    with open(os.path.join(out, "Yukinko.obj"), "w") as f:
        f.write("# yukinko ghost; units = studs; Y up; front = -Z\nmtllib Yukinko.mtl\n")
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
                     f'{VEIL_ALPHA.get(n, 0)}}},' for n, (c, mat) in COLOURS.items())
    with open(os.path.join(out, "set_appearance.lua"), "w") as f:
        f.write(f"""-- Generated by build_yukinko_mesh.py.
-- Studio: import Yukinko.obj with the 3D Importer, select the imported Model, run this in the Command Bar.
local model = game:GetService("Selection"):Get()[1]
assert(model and model:IsA("Model"), "Select the imported Yukinko model first")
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
model.Name = "Yukinko"
-- soft icy rim around the whole ghost (Roblox shows at most 31 Highlights at once)
local rim = Instance.new("Highlight")
rim.Name = "SoftRim"
rim.FillColor, rim.FillTransparency = Color3.fromRGB(210, 232, 255), 0.95
rim.OutlineColor, rim.OutlineTransparency = Color3.fromRGB(226, 242, 255), 0.45
rim.DepthMode = Enum.HighlightDepthMode.Occluded
rim.Parent = model
""")


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "models", "yukinko")
    os.makedirs(out, exist_ok=True)
    meshes = {}
    build_body(meshes)
    build_scarf(meshes)
    build_face(meshes)
    snow = meshes.setdefault("Snow", Mesh())
    flake(snow, 6.0, 9.0, 2.4)
    flake(snow, 9.8, 5.8, 1.1)
    flake(snow, 40.8, 31.0, 1.9)
    write(meshes, out)
    for name in COLOURS:
        print(f"{name:9s} {len(meshes[name].f):5d} tris")
    print("total", sum(len(meshes[n].f) for n in COLOURS))


if __name__ == "__main__":
    main()
