"""model.json loader / validator shared by build_rbxmx.py and render_preview.py.

Coordinates are Roblox studs: Y up, a character's front faces -Z.
"rotation" is Part.Orientation in degrees (applied Z, then X, then Y).
Shapes: Block, Ball (uniform), Cylinder (axis = local X), Wedge,
        Ellipsoid (Block Part + SpecialMesh Sphere, stretched to size).
"""
import json
import math

SHAPES = {"Block", "Ball", "Cylinder", "Wedge", "Ellipsoid"}
MATERIALS = {"Plastic": 256, "SmoothPlastic": 272, "Neon": 288, "Wood": 512,
             "Metal": 1088, "Glass": 1568, "ForceField": 1584}


def rotation_matrix(deg):
    """CFrame.fromOrientation: R = Ry * Rx * Rz (row-major 3x3 list)."""
    x, y, z = (math.radians(a) for a in deg)
    cx, sx, cy, sy, cz, sz = (math.cos(x), math.sin(x), math.cos(y),
                              math.sin(y), math.cos(z), math.sin(z))
    return [
        [cy * cz + sy * sx * sz, -cy * sz + sy * sx * cz, sy * cx],
        [cx * sz, cx * cz, -sx],
        [-sy * cz + cy * sx * sz, sy * sz + cy * sx * cz, cy * cx],
    ]


def load(path):
    with open(path, encoding="utf-8") as f:
        model = json.load(f)
    names = set()
    for p in model["parts"]:
        n = p["name"]
        if n in names:
            raise ValueError(f"duplicate part name: {n}")
        names.add(n)
        if p["shape"] not in SHAPES:
            raise ValueError(f"{n}: unknown shape {p['shape']}")
        p.setdefault("rotation", [0, 0, 0])
        p.setdefault("material", "SmoothPlastic")
        p.setdefault("transparency", 0)
        if p["material"] not in MATERIALS:
            raise ValueError(f"{n}: unknown material {p['material']}")
        if not all(0.05 <= s <= 2048 for s in p["size"]):  # smaller sizes are clamped by Studio
            raise ValueError(f"{n}: size out of range {p['size']}")
        s = p["size"]
        if p["shape"] == "Ball" and len(set(s)) != 1:
            raise ValueError(f"{n}: Ball must have equal X/Y/Z (use Ellipsoid)")
        if p["shape"] == "Cylinder" and s[1] != s[2]:
            raise ValueError(f"{n}: Cylinder needs Y == Z (axis is X)")
    if model.get("primaryPart") not in names:
        raise ValueError("primaryPart must name an existing part")
    return model
