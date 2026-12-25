#!/usr/bin/env python3
"""Procedural tube sheet-ghost 'hotarubi' -> Hotarubi.obj + .mtl + set_appearance.lua.

usage: build_hotarubi_mesh.py [out_dir]
Layout is in art pixels of dots/hotarubi/hotarubi.png (48x48 grid): u = image right,
v = image down. Model space: studs, Y up, front faces -Z (so image right = -X).
Same approach as build_ghost_mesh.py / build_nebosuke_mesh.py (helpers reused).
The sheet is one smooth cloth surface in ONE colour (cloth_lib drape folds); it is split into
Body + Veil1..3 only so the hem can fade out (shared vertices and normals, no seam).
"""
import os
import sys

sys.dont_write_bytecode = True
import numpy as np

from build_ghost_mesh import Mesh, smoothstep
from build_nebosuke_mesh import loft, spline
from cloth_lib import drape_folds, veil_part, veil_rows

S, LIFT = 0.13, 0.8
CU, BOTTOM = 24.0, 41.5
TOP, DOME_CY, R = 6.0, 18.0, 12.0
DOME_P = 2.15
HEM, WAVE, LOBES = 40.0, 1.4, 5
DOME_S = 0.36
HAND_V, HAND_OUT = 27.2, 2.2
DRIFT = 2.0                    # how far the hem trails backwards (art px)
N_TH = 48

# soft silhouette below the dome: (v, radius) puffy head, gentle tuck, billowing skirt
# (first two points are symmetric about DOME_CY so the sides meet the dome without a crease)
PROFILE_V = [14.0, 18.0, 22.0, 26.0, 29.5, 33.0, 36.0, 38.5, 41.5, 44.0]
PROFILE_R = [11.6, 12.0, 11.45, 10.25, 10.2, 11.3, 12.6, 13.25, 13.3, 13.3]

# (centre u, centre v, height, half-width, tip lean, depth z in art px; negative = front)
WISPS = [(7.5, 19.0, 8.5, 2.7, -1.0, -2.0),
         (40.3, 11.0, 7.5, 2.5, 0.9, 3.5),
         (42.0, 32.0, 6.5, 2.3, 0.7, -5.5)]

COLOURS = {
    "Body":  ((255, 238, 204), "Fabric"),
    "Lids":  ((74, 52, 58), "SmoothPlastic"),
    "Mouth": ((168, 108, 112), "SmoothPlastic"),
}
SHEET = ("Body",) + tuple(f"Veil{i}" for i in range(1, 4))
COLOURS.update({k: COLOURS["Body"] for k in SHEET[1:]})
TRANSPARENCY = {k: round(0.022 * i, 3) for i, k in enumerate(SHEET) if i}   # hem melts into the air
for i in range(1, len(WISPS) + 1):
    COLOURS[f"Flame{i}"] = ((255, 184, 70), "Neon")
    COLOURS[f"FlameCore{i}"] = ((255, 240, 172), "Neon")
FLAME_TRANSPARENCY = 0.25


def hem(th):
    """Lower edge: uneven soft scallops, a little longer at the back."""
    return HEM + WAVE * np.cos(LOBES * th) + 0.4 * np.cos(2 * th + 0.6) - 0.7 * np.cos(th)


def profile(th, s):
    """(radius, v) of the sheet; s = 0 at the crown, 1 at the hem."""
    phi = np.clip(s / DOME_S, 0, 1) * np.pi / 2
    k = np.clip((s - DOME_S) / (1 - DOME_S), 0, 1)
    dome_v = DOME_CY - (DOME_CY - TOP) * np.clip(np.cos(phi), 0, 1) ** (2 / DOME_P)
    v = np.where(s < DOME_S, dome_v, DOME_CY + (hem(th) - DOME_CY) * k)
    r = np.where(s < DOME_S, R * np.sin(phi) ** (2 / DOME_P), spline(v, PROFILE_V, PROFILE_R))
    r = r + drape_folds(th, v, 11.0, 35.5, lobes=LOBES, hem_depth=1.0, pleats=8,
                        pleat_depth=1.7, face_calm=0.85)
    # soft slanting creases on the sides and back, so the outline wavers like gathered gauze
    calm = 1 - 0.9 * np.clip(np.cos(th), 0, 1)
    r = r + 0.5 * calm * smoothstep((v - 9) / 10) * np.cos(6 * th + 0.32 * v)
    r = r - 1.3 * np.clip((s - 0.86) / 0.14, 0, 1) ** 2            # rounded, tucked-in edge
    return r, v


def surface(th, s):
    th, s = np.asarray(th, float), np.asarray(s, float)
    r, v = profile(th, s)
    for side in (-1, 1):                                   # little mitten hands, drooping softly
        da = np.angle(np.exp(1j * (th - side * 1.45)))
        droop = v - HAND_V - 0.5 * np.clip(r - 10.3, 0, None)
        d2 = (da * R / 2.9) ** 2 + (droop / 2.2) ** 2
        r = r + HAND_OUT * np.exp(-d2)
    drift = DRIFT * smoothstep((v - 24) / 18) ** 1.5       # it floats: the hem trails behind
    return np.stack([-r * np.sin(th) * S, (BOTTOM - v) * S + LIFT,
                     (-r * np.cos(th) + drift) * S], -1)


def surface_normal(th, s):
    th, s = np.asarray(th, float), np.asarray(s, float)
    sc = np.clip(s, 0.002, 1.0)
    e = 1e-4
    n = np.cross(surface(th, sc + e) - surface(th, sc - e), surface(th + e, sc) - surface(th - e, sc))
    n = n / np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-12)
    return np.where((s < 0.002)[..., None], [0.0, 1.0, 0.0], n)


def build_body(meshes):
    ths = np.linspace(-np.pi, np.pi, N_TH + 1)
    n_col = N_TH
    ts = np.r_[np.linspace(0, DOME_S, 10), np.linspace(DOME_S, 0.82, 12)[1:],
               np.linspace(0.82, 1, 6)[1:]]
    sheet = [meshes.setdefault(k, Mesh()) for k in SHEET]
    m, veil = sheet[0], sheet[-1]
    TH, T = np.meshgrid(ths, ts, indexing="ij")
    TS = np.clip(veil_rows(TH, T, lobes=LOBES), 0, 1)
    P, N = surface(TH, TS), surface_normal(TH, TS)
    ids = [[m.vert(P[i, j], N[i, j]) for j in range(len(ts))] for i in range(len(ths))]
    for i in range(n_col):
        for j in range(len(ts) - 1):
            a, b, c, d = ids[i][j], ids[i + 1][j], ids[i + 1][j + 1], ids[i][j + 1]
            dest = sheet[veil_part((ts[j] + ts[j + 1]) / 2, edges=(0.84, 0.9, 0.95))]
            for tri in ((a, b, c), (a, c, d)):
                if j == 0 and tri == (a, b, c):            # zero-area triangle at the crown
                    continue
                dest.tri(*(tri if dest is m else [dest.vert(m.v[q], m.n[q]) for q in tri]))

    # underside: the hem turns inwards into a shallow hollow (same colour)
    rim = surface(ths[:-1], np.ones(n_col))
    centre = rim.mean(0)
    rings = []
    for k in (0.0, 0.35, 0.7, 1.0):
        ring = centre + (rim - centre) * (1 - k * 0.999)
        ring[:, 1] = rim[:, 1] * (1 - smoothstep(k)) + (centre[1] + 0.7) * smoothstep(k)
        rings.append(ring)
    loft(veil, np.array(rings), lambda k, p: np.array([0, -1.0, 0]))


def front_point(u, v, lift):
    """Point on the front of the sheet above art pixel (u, v), lifted along the normal."""
    th = np.arcsin(np.clip((u - CU) / spline(max(v, DOME_CY), PROFILE_V, PROFILE_R), -0.985, 0.985))
    s = DOME_S + (1 - DOME_S) * (v - DOME_CY) / (hem(th) - DOME_CY)
    n = surface_normal(th, s)
    return surface(th, s) + n * lift, n


def patch(mesh, grid):
    ids = [[mesh.vert(*front_point(u, v, lift)) for u, v, lift in row] for row in grid]
    for a, b in zip(ids, ids[1:]):
        for i in range(len(a) - 1):
            mesh.tri(a[i], a[i + 1], b[i + 1])
            mesh.tri(a[i], b[i + 1], b[i])


def disc(mesh, cu, cv, hw, hh, lift, seg, rings):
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
        disc(mesh, *path[i], half, half, lift, seg=8, rings=1)


def build_face(meshes):
    lids = meshes.setdefault("Lids", Mesh())
    x = np.linspace(-1, 1, 9)
    for cu in (19.3, 28.7):                               # calm closed eyes
        stroke(lids, np.stack([cu + 1.9 * x, 21.6 + 1.05 * (1 - x * x)], -1), 0.43, 0.014)
    disc(meshes.setdefault("Mouth", Mesh()), 24.0, 27.2, 0.95, 0.6, 0.014, 14, 2)


def flame(mesh, base, height, width, lean, seg, rings):
    """Teardrop flame: round bottom, tapering tip that curls gently sideways."""
    belly = 0.34
    t = np.r_[belly - belly * np.cos(np.linspace(0, np.pi / 2, rings // 2 + 1)),
              np.linspace(belly, 1, rings - rings // 2 + 1)[1:]]
    ang = np.linspace(-np.pi, np.pi, seg, endpoint=False)
    grid, mids = [], []
    for tt in t:
        k = max((tt - belly) / (1 - belly), 0)
        if tt < belly:
            r = width * np.sqrt(max(1 - ((belly - tt) / belly) ** 2, 0))
        else:
            r = width * (1 - k) * (1 + 0.85 * k - 0.45 * k * k)
        r = max(r, 0.02)
        # lean is in image pixels (+ = image right = -X); the S-curve makes it flicker
        dx = lean * (1.9 * k ** 2 - 0.35 * np.sin(np.pi * k))
        mid = base + np.array([-dx * S, tt * height * S, -0.6 * dx * S])   # curl shows from the side too
        mids.append(mid)
        grid.append(mid + r * S * np.stack([-np.sin(ang), 0 * ang, -np.cos(ang)], -1))
    mids = np.array(mids)

    def facing(k, p):
        if k == 0:
            return np.array([0, -1.0, 0])
        if k == len(t) - 1:
            return np.array([0, 1.0, 0])
        return p - mids[k]

    loft(mesh, np.array(grid), facing)


def build_wisps(meshes):
    for i, (u, v, h, w, lean, z) in enumerate(WISPS, 1):
        base = np.array([-(u - CU) * S, (BOTTOM - v - h / 2) * S + LIFT, z * S])
        flame(meshes.setdefault(f"Flame{i}", Mesh()), base, h, w, lean, 16, 12)
        flame(meshes.setdefault(f"FlameCore{i}", Mesh()), base + np.array([0, 0.11 * h * S, 0]),
              h * 0.55, w * 0.55, lean * 0.45, 10, 8)


def write(meshes, out):
    with open(os.path.join(out, "Hotarubi.mtl"), "w") as f:
        for name, (col, _) in COLOURS.items():
            rgb = " ".join(f"{c / 255:.4f}" for c in col)
            f.write(f"newmtl {name}\nKd {rgb}\nKa 0 0 0\nKs 0 0 0\nillum 1\n")
            if name.startswith("Flame") and "Core" not in name:
                f.write(f"d {1 - FLAME_TRANSPARENCY}\n")
            elif name in TRANSPARENCY:
                f.write(f"d {1 - TRANSPARENCY[name]}\n")
            f.write("\n")
    base = 1
    with open(os.path.join(out, "Hotarubi.obj"), "w") as f:
        f.write("# hotarubi ghost; units = studs; Y up; front = -Z\nmtllib Hotarubi.mtl\n")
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
        f.write(f"""-- Generated by build_hotarubi_mesh.py.
-- Studio: import Hotarubi.obj with the 3D Importer, select the imported Model, run this in the Command Bar.
local model = game:GetService("Selection"):Get()[1]
assert(model and model:IsA("Model"), "Select the imported Hotarubi model first")
local look = {{
{rows}
}}
local see = {{ {see} }}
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
\t\tpart.Transparency = part.Name:match("^Flame%d$") and {FLAME_TRANSPARENCY} or see[part.Name] or 0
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
model.Name = "Hotarubi"

local function light(parent, range, brightness, colour)
\tlocal l = Instance.new("PointLight")
\tl.Color, l.Range, l.Brightness, l.Shadows = colour, range, brightness, false
\tl.Parent = parent
end
-- the whole body glows warmly: soft lights all around it (a light inside the sheet would not light its outside)
for i, offset in {{ Vector3.new(0, 0.6, -2.8), Vector3.new(0, 0.6, 2.8), Vector3.new(-2.8, -0.4, 0),
\tVector3.new(2.8, -0.4, 0), Vector3.new(0, 3.2, -0.8) }} do
\tlocal at = Instance.new("Attachment")
\tat.Name = "GlowPoint" .. i
\tat.Parent = root
\tat.WorldPosition = model:GetBoundingBox().Position + root.CFrame:VectorToWorldSpace(offset)
\tlight(at, 8, 0.6, Color3.fromRGB(255, 205, 118))
end
for i = 1, {len(WISPS)} do
\tlocal core = model:FindFirstChild("FlameCore" .. i, true)
\tif core then
\t\tlight(core, 4, 0.8, Color3.fromRGB(255, 186, 80))
\tend
end
-- soft golden rim around the whole ghost (Roblox shows at most 31 Highlights at once)
local rim = Instance.new("Highlight")
rim.Name = "GoldenGlow"
rim.FillColor, rim.FillTransparency = Color3.fromRGB(255, 214, 130), 0.86
rim.OutlineColor, rim.OutlineTransparency = Color3.fromRGB(255, 214, 120), 0.45
rim.DepthMode = Enum.HighlightDepthMode.Occluded
rim.Parent = model
""")


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(
        os.path.dirname(os.path.abspath(__file__)), "..", "models", "hotarubi")
    meshes = {}
    build_body(meshes)
    build_face(meshes)
    build_wisps(meshes)
    write(meshes, out)
    for name in COLOURS:
        print(f"{name:12s} {len(meshes[name].f):5d} tris")
    print("total", sum(len(meshes[n].f) for n in COLOURS))


if __name__ == "__main__":
    main()
