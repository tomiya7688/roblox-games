"""Build a Roblox .rbxlx place file from a minimal Rojo default.project.json.

Usage:
    python tools/build_rbxlx.py <project.json> <output.rbxlx>
"""
from __future__ import annotations

import json
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

REF_COUNTER = 0


def next_ref() -> str:
    global REF_COUNTER
    REF_COUNTER += 1
    return f"RBX{REF_COUNTER:06d}"


def make_item(parent: ET.Element, class_name: str, name: str) -> ET.Element:
    item = ET.SubElement(parent, "Item", {"class": class_name, "referent": next_ref()})
    props = ET.SubElement(item, "Properties")
    n = ET.SubElement(props, "string", {"name": "Name"})
    n.text = name
    return item


def add_script(parent: ET.Element, path: Path) -> None:
    stem = path.name
    if stem.endswith(".server.luau"):
        class_name = "Script"
        name = stem[: -len(".server.luau")]
    elif stem.endswith(".client.luau"):
        class_name = "LocalScript"
        name = stem[: -len(".client.luau")]
    elif stem.endswith(".luau"):
        class_name = "ModuleScript"
        name = stem[: -len(".luau")]
    else:
        return

    item = make_item(parent, class_name, name)
    props = item.find("Properties")
    assert props is not None
    src = ET.SubElement(props, "ProtectedString", {"name": "Source"})
    src.text = path.read_text(encoding="utf-8")


def add_folder_tree(parent: ET.Element, folder_path: Path, name: str) -> None:
    folder = make_item(parent, "Folder", name)
    for entry in sorted(folder_path.iterdir(), key=lambda p: (p.is_file(), p.name.lower())):
        if entry.name.startswith("."):
            continue
        if entry.is_dir():
            add_folder_tree(folder, entry, entry.name)
        elif entry.is_file() and entry.suffix == ".luau":
            add_script(folder, entry)


def apply_properties(item: ET.Element, props_dict: dict) -> None:
    props = item.find("Properties")
    assert props is not None
    for k, v in props_dict.items():
        if isinstance(v, bool):
            el = ET.SubElement(props, "bool", {"name": k})
            el.text = "true" if v else "false"
        elif isinstance(v, str):
            el = ET.SubElement(props, "string", {"name": k})
            el.text = v


def build_node(parent: ET.Element, name: str, node: dict, base_dir: Path) -> None:
    if "$path" in node:
        target = (base_dir / node["$path"]).resolve()
        if target.is_dir():
            add_folder_tree(parent, target, name)
        elif target.is_file() and target.suffix == ".luau":
            add_script(parent, target)
        return

    class_name = node.get("$className", name)
    item = make_item(parent, class_name, name)
    if "$properties" in node and isinstance(node["$properties"], dict):
        apply_properties(item, node["$properties"])
    for child_name, child_node in node.items():
        if child_name.startswith("$"):
            continue
        if isinstance(child_node, dict):
            build_node(item, child_name, child_node, base_dir)


def main() -> int:
    if len(sys.argv) != 3:
        print("Usage: python tools/build_rbxlx.py <project.json> <output.rbxlx>", file=sys.stderr)
        return 2

    proj_path = Path(sys.argv[1]).resolve()
    out_path = Path(sys.argv[2]).resolve()
    data = json.loads(proj_path.read_text(encoding="utf-8"))
    base_dir = proj_path.parent

    root = ET.Element(
        "roblox",
        {
            "xmlns:xmime": "http://www.w3.org/2005/05/xmlmime",
            "xmlns:xsi": "http://www.w3.org/2001/XMLSchema-instance",
            "xsi:noNamespaceSchemaLocation": "http://www.roblox.com/roblox.xsd",
            "version": "4",
        },
    )

    tree = data.get("tree", {})
    for child_name, child_node in tree.items():
        if child_name.startswith("$"):
            continue
        if isinstance(child_node, dict):
            build_node(root, child_name, child_node, base_dir)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    xml_bytes = ET.tostring(root, encoding="utf-8", xml_declaration=False)
    out_path.write_bytes(xml_bytes)
    print(f"Wrote {out_path} ({len(xml_bytes)} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
