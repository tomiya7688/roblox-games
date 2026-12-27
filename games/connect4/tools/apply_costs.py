#!/usr/bin/env python3
"""対戦結果(result.json)の提案コストをアイテム定義へ反映する。使い方: tools/apply_costs.py result.json [最大変化量=6]"""
import json, pathlib, re, subprocess, sys

result = json.load(open(sys.argv[1]))
cap = int(sys.argv[2]) if len(sys.argv) > 2 else 6
files = sorted(pathlib.Path(__file__).resolve().parent.parent.glob("src/shared/items/*.luau"))
text = {f: f.read_text() for f in files}
changed = 0
for item in result["flagged"]:
    if item["status"] not in ("over", "under"):  # "?" は誤差の範囲内なので触らない
        continue
    delta = max(-cap, min(cap, item["costChange"]))
    new = max(1, min(50, item["cost"] + delta))
    pattern = re.compile(r'(\bid = "%s",.*?\bcost = )(\d+)' % re.escape(item["id"]), re.S)
    for f in files:
        text[f], n = pattern.subn(lambda m: m.group(1) + str(new), text[f], count=1)
        if n:
            changed += 1
            break
    else:
        print("見つからない:", item["id"])
for f in files:
    f.write_text(text[f])
print("変更", changed, "件")

# 上位互換が出たら、強い方を弱い方より1だけ高くする
root = pathlib.Path(__file__).resolve().parent.parent
def bump(item, cost):
    pattern = re.compile(r'(\bid = "%s",.*?\bcost = )(\d+)' % re.escape(item), re.S)
    for f in files:
        t, n = pattern.subn(lambda m: m.group(1) + str(cost), f.read_text(), count=1)
        if n:
            f.write_text(t)
            return
for _ in range(10):
    out = subprocess.run([str(root / "tools/luau.sh"), "tools/validate.luau"], cwd=root, capture_output=True, text=True).stdout
    bad = re.findall(r'^error\t(\w+)\tbetter\t.*?cost (\d+) <= (\d+)', out, re.M)
    if not bad:
        break
    for item, _a, other in bad:
        bump(item, int(other) + 1)
        print("上位互換を解消:", item, "->", int(other) + 1)
