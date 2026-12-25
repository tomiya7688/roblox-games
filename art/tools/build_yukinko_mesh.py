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
DRIFT = 2.2
N_TH = 56

VEIL_EDGES = (0.9, 0.933, 0.966)
VEIL_ALPHA = {"Veil1": 0.04, "Veil2": 0.09, "Veil3": 0.15}

COLOURS = {
    "Body":      ((204, 222, 245), "Fabric"),
    "Veil1":     ((204, 222, 245), "Fabric"),
    "Veil2":     ((204, 222, 245), "Fabric"),
    "Veil3":     ((204, 222, 245), "Fabric"),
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
    r = r + soft_pleats(th, v, 12.0, 37.0, 8, 1.25, calm_v=26.0, calm=0.85)
    # air in the sheet: soft uneven billow low on the sides and back
    calm = 1 - 0.8 * np.clip(np.cos(th), 0, 1) ** 0.5
    billow = smoothstep((v - 20) / 14)
    r = r + calm * billow * (0.55 + 0.35 * np.sin(3 * th + 1))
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
    ts = np.r_[np.linspace(0, DOME_S, 10), np.linspace(DOME_S, 0.70, 9)[1:],
               0.76, 0.83, VEIL_EDGES[0], VEIL_EDGES[1], VEIL_EDGES[2], 1.0]
    TH, T = np.meshgrid(ths, ts, indexing="ij")
    W = veil_rows(TH, T, 0.035, 8)                           # veil borders wave with the lobes
    W[:, -1] = 1.0
    P, N = surface(TH, W), surface_normal(TH, W)
    parts = ["Body", "Veil1", "Veil2", "Veil3"]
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
    """Flat soft wrap lying on the sheet, edges tucked under the surface (no squeeze, no ledge)."""
    ths = np.linspace(-np.pi, np.pi, N_TH, endpoint=False)
    top = 20.0 + 2.9 * np.cos(ths) - 0.5 * np.sin(ths) + 0.3 * np.sin(3 * ths)   # loose, dips in front
    width = 3.5 + 0.9 * np.cos(ths) + 0.35 * np.sin(3 * ths + 0.8)
    grid = np.array([[on_sheet(th, t + w * q, lift)[0] for th, t, w in zip(ths, top, width)]
                     for q, lift in ((0, -0.15), (0.13, 0.36), (0.38, 0.55), (0.6, 0.22),
                                     (0.8, 0.5), (1.0, -0.15))])
    normals = [on_sheet(th, t + 2, 0)[1] for th, t in zip(ths, top)]
    index = {tuple(np.round(p, 5)): i for row in grid for i, p in enumerate(row)}
    loft(meshes.setdefault("Scarf", Mesh()), grid, lambda k, p: normals[index[tuple(np.round(p, 5))]])

    # short loose end hanging on the image right, lying on the cloth
    vs = np.linspace(23.6, 32.8, 12)
    rings = []
    for k, v in enumerate(vs):
        q = k / (len(vs) - 1)
        half = (1.45 + 0.35 * q) * (np.sqrt(max(1 - ((q - 0.8) / 0.2) ** 2, 0.01)) if q > 0.8 else 1)
        cu = 30.6 + 0.7 * np.sin(q * 3.0)
        lift = 0.75 + 0.2 * np.sin(q * np.pi)
        ang = np.linspace(0, 2 * np.pi, 10, endpoint=False)
        rings.append([front_point(cu + half * np.cos(a), v, lift + 0.45 * np.sin(a))[0] for a in ang])
    rings = np.array(rings)
    centres = rings.mean(1)
    tail = meshes.setdefault("ScarfTail", Mesh())
    loft(tail, rings, lambda k, p: p - centres[k])
    n = front_point(31.0, 32.8, 0)[1]
    hub = centres[-1]
    for i in range(10):
        a, b = rings[-1][i], rings[-1][(i + 1) % 10]
        out = np.array([0, -1.0, 0])
        if np.cross(a - hub, b - hub) @ out < 0:
            a, b = b, a
        tail.tri(tail.vert(hub, out), tail.vert(a, n), tail.vert(b, n))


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
    for u in (18.6, 29.4):
        oval(meshes.setdefault("Eyes", Mesh()), u, 15.2, 0.68, 1.05, 0.22)
        oval(meshes.setdefault("Glint", Mesh()), u - 0.2, 14.6, 0.27, 0.3, 0.42, 8)
    oval(meshes.setdefault("Mouth", Mesh()), 24.0, 19.0, 1.05, 1.2, 0.22)
    for u in (15.4, 32.6):
        oval(meshes.setdefault("Blush", Mesh()), u, 18.4, 1.5, 0.7, 0.18)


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
