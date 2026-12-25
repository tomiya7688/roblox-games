#!/usr/bin/env python3
"""Convert model.json to a Roblox .rbxmx Model.

usage: build_rbxmx.py model.json [-o out.rbxmx] [--welded]
  default   every part Anchored (move with Model:PivotTo)
  --welded  only PrimaryPart Anchored; the others are welded to it
"""
import argparse
import os
import xml.etree.ElementTree as ET

import model_lib


def prop(parent, tag, name, text=None):
    e = ET.SubElement(parent, tag, name=name)
    if text is not None:
        e.text = str(text).lower() if isinstance(text, bool) else str(text)
    return e


def vec(e, keys, values):
    for k, v in zip(keys, values):
        ET.SubElement(e, k).text = f"{v:.6g}"


def cframe(parent, name, pos, rot):
    e = prop(parent, "CoordinateFrame", name)
    vec(e, ["X", "Y", "Z"], pos)
    vec(e, [f"R{i}{j}" for i in range(3) for j in range(3)], [v for r in rot for v in r])


class Builder:
    def __init__(self):
        self.n = 0

    def item(self, parent, cls, name):
        e = ET.SubElement(parent, "Item", {"class": cls, "referent": f"RBX{self.n}"})
        self.n += 1
        props = ET.SubElement(e, "Properties")
        prop(props, "string", "Name", name)
        return e, props


def relative(a, b):
    """CFrame a^-1 * b, each given as (pos, rot)."""
    (pa, ra), (pb, rb) = a, b
    d = [pb[i] - pa[i] for i in range(3)]
    pos = [sum(ra[k][i] * d[k] for k in range(3)) for i in range(3)]
    rot = [[sum(ra[k][i] * rb[k][j] for k in range(3)) for j in range(3)] for i in range(3)]
    return pos, rot


def build(model, welded=False):
    b = Builder()
    root = ET.Element("roblox", version="4")
    mdl, mprops = b.item(root, "Model", model["name"])
    primary = prop(mprops, "Ref", "PrimaryPart")
    parts = {}
    for p in model["parts"]:
        shape = p["shape"]
        cls = "WedgePart" if shape == "Wedge" else "Part"
        item, props = b.item(mdl, cls, p["name"])
        rot = model_lib.rotation_matrix(p["rotation"])
        parts[p["name"]] = (item, p["position"], rot)
        is_primary = p["name"] == model["primaryPart"]
        if is_primary:
            primary.text = item.get("referent")
        if cls == "Part":
            prop(props, "token", "shape", {"Ball": 0, "Cylinder": 2}.get(shape, 1))
        vec(prop(props, "Vector3", "size"), ["X", "Y", "Z"], p["size"])
        cframe(props, "CFrame", p["position"], rot)
        r, g, bl = p["color"]
        prop(props, "Color3uint8", "Color3uint8", (255 << 24) | (r << 16) | (g << 8) | bl)
        prop(props, "token", "Material", model_lib.MATERIALS[p["material"]])
        prop(props, "float", "Transparency", p["transparency"])
        prop(props, "bool", "Anchored", is_primary or not welded)
        prop(props, "bool", "CanCollide", False)
        prop(props, "bool", "CanTouch", False)
        prop(props, "bool", "Massless", not is_primary)
        prop(props, "bool", "CastShadow", p.get("castShadow", False))
        prop(props, "token", "TopSurface", 0)
        prop(props, "token", "BottomSurface", 0)
        if shape == "Ellipsoid":
            _, sm = b.item(item, "SpecialMesh", "Mesh")
            prop(sm, "token", "MeshType", 3)  # Enum.MeshType.Sphere
        if "light" in p:
            light = p["light"]
            _, lp = b.item(item, "PointLight", "Glow")
            c = prop(lp, "Color3", "Color")
            vec(c, ["R", "G", "B"], [v / 255 for v in light["color"]])
            prop(lp, "float", "Range", light["range"])
            prop(lp, "float", "Brightness", light["brightness"])
            prop(lp, "bool", "Shadows", light.get("shadows", False))
    if welded:
        pitem, ppos, prot = parts[model["primaryPart"]]
        for name, (item, pos, rot) in parts.items():
            if name == model["primaryPart"]:
                continue
            _, wp = b.item(item, "Weld", "Weld")
            prop(wp, "Ref", "Part0", pitem.get("referent"))
            prop(wp, "Ref", "Part1", item.get("referent"))
            cframe(wp, "C0", *relative((ppos, prot), (pos, rot)))
            cframe(wp, "C1", [0, 0, 0], [[1, 0, 0], [0, 1, 0], [0, 0, 1]])
    return ET.ElementTree(root)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("model")
    ap.add_argument("-o", "--out")
    ap.add_argument("--welded", action="store_true")
    a = ap.parse_args()
    model = model_lib.load(a.model)
    out = a.out or os.path.join(os.path.dirname(os.path.abspath(a.model)), model["name"] + ".rbxmx")
    tree = build(model, a.welded)
    ET.indent(tree)
    tree.write(out, encoding="utf-8")
    ET.parse(out)  # well-formedness check
    print(f"wrote {out} ({len(model['parts'])} parts, {'welded' if a.welded else 'anchored'})")


if __name__ == "__main__":
    main()
