# tools/optimize_deck.sh の中身（探索の進め方）。対戦そのものは tools/optimize_deck.luau。
import json, math, os, random, re, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor

ROOT, MODE = sys.argv[1], sys.argv[2]
OUT = ROOT + "/build/opt"
JOBS = os.cpu_count() or 4
pool = ThreadPoolExecutor(JOBS)

def run(args):
    r = subprocess.run([ROOT + "/tools/luau.sh"] + args, capture_output=True, text=True, cwd=ROOT)
    if r.returncode:
        raise RuntimeError(r.stdout[-2000:] + r.stderr[-2000:])
    return r.stdout

# アイテムの id・コスト・名前
os.makedirs(OUT, exist_ok=True)
with open(OUT + "/list.luau", "w") as f:
    f.write('local I = require("../../src/shared/Items")\nfor _, d in I.defs do print(d.id, d.cost, d.name) end\n'
            'print("STARTER", table.concat(I.starter, ","))\nreturn 0\n')
COST, NAME = {}, {}
for line in run(["build/opt/list.luau"]).splitlines():
    p = line.split()
    if p[0] == "STARTER":
        STARTER = p[1].split(",")
    else:
        COST[p[0]], NAME[p[0]] = int(p[1]), " ".join(p[2:])
IDS = list(COST)

def cost(d): return sum(COST[i] for i in d)
def legal(d): return len(d) == 10 and cost(d) <= 100 and max(d.count(i) for i in d) <= 2
def key(d): return ",".join(sorted(d))

# 事前の目安: 全アイテム調査の「強さ」（勝率ポイント）
value = {i: 0.0 for i in IDS}
try:
    rep = open(ROOT + "/build/sim/final/report.md").read().split("## 全アイテム")[1]
    byname = {v: k for k, v in NAME.items()}
    for line in rep.splitlines():
        c = [x.strip() for x in line.split("|")]
        if len(c) > 5 and c[1] in byname:
            value[byname[c[1]]] = float(c[4])
except (OSError, IndexError):
    print("報告がないので目安なしで探す")

def evaluate(decks, gauntlet, seed, lo, hi, depth=3, stats=False):
    """各デッキの組 lo..hi-1 の点（組ごとの平均）を返す。"""
    g = ";".join(",".join(d) for d in gauntlet)
    parts = max(1, math.ceil(JOBS * 3 / len(decks)))
    jobs = []
    for n, d in enumerate(decks):
        step = max(1, math.ceil((hi - lo) / parts))
        for a in range(lo, hi, step):
            jobs.append((n, ["tools/optimize_deck.luau", "-a", "deck=" + ",".join(d), "gauntlet=" + g,
                             f"seed={seed}", f"from={a}", f"to={min(hi, a + step)}", f"depth={depth}"]))
    res = [{"pairs": {}, "used": {}} for _ in decks]
    for (n, _), text in zip(jobs, pool.map(lambda j: run(j[1]), jobs)):
        for line in text.splitlines():
            p = line.split()
            if p[0] == "P":
                res[n]["pairs"][int(p[1])] = (int(p[2]), float(p[3]), float(p[4]))
            elif p[0] == "U":
                u = res[n]["used"].setdefault(p[1], [0, 0.0, 0])
                u[0] += int(p[2]); u[1] += float(p[3]); u[2] += int(p[4])
    return res

def mean(res): return sum((a + b) / 2 for _, a, b in res["pairs"].values()) / len(res["pairs"])

def summary(res):
    v = list(res["pairs"].values())
    n = len(v)
    xs = [(a + b) / 2 for _, a, b in v]
    m = sum(xs) / n
    se = math.sqrt(sum((x - m) ** 2 for x in xs) / (n - 1) / n)
    opp = {}
    for o, a, b in v:
        opp.setdefault(o, []).append((a + b) / 2)
    return {"games": 2 * n, "win": m, "ci": [m - 1.96 * se, m + 1.96 * se],
            "first": sum(a for _, a, b in v) / n, "second": sum(b for _, a, b in v) / n,
            "byOpponent": {o: sum(x) / len(x) for o, x in sorted(opp.items())}}


def randomDeck(rng, choices, floor=93):
    while True:
        d = []
        while len(d) < 10:
            room = 100 - cost(d)
            aim = room / (10 - len(d))
            c = [i for i in choices if d.count(i) < 2 and COST[i] <= aim * 1.8]
            if not c:
                break
            d.append(rng.choices(c, [math.exp(-((COST[i] - aim) / 6) ** 2) + 0.05 for i in c])[0])
        if legal(d) and cost(d) >= floor:
            return d

def neighbor(cur, rng):
    while True:
        d = list(cur)
        k = rng.choices([1, 2, 3], [5, 4, 1])[0]
        slots = []
        while len(slots) < k:
            s = rng.choices(range(10), [math.exp(-value[d[i]] / 4) for i in range(10)])[0]
            if s not in slots:
                slots.append(s)
        for s in slots:
            room = 100 - cost(d) + COST[d[s]]
            if k > 1 and s == slots[0]:
                room += 8  # 後の入れ替えで安くして合わせる
            c = [i for i in IDS if i != d[s] and COST[i] <= room]
            if not c:
                break
            w = [math.exp(value[i] / 2.0) + 0.15 for i in c]
            if k > 1 and s != slots[0]:
                w = [x * (1 + 2 * (d[slots[0]] == i)) for x, i in zip(w, c)]
            d[s] = rng.choices(c, w)[0]
        if legal(d) and cost(d) >= 85 and key(d) != key(cur):
            return d

def gauntletBase(rng):
    top = sorted(IDS, key=lambda i: -value[i])[:35]
    return [STARTER] + [randomDeck(rng, top) for _ in range(8)] + [randomDeck(rng, IDS) for _ in range(3)]

def seeds(rng):
    """目安と組み合わせの考えから作る出発点。"""
    hand = [
        # 盤をずらす・回す札を固めたもの
        "mvHanten,mvHanten,mvTatekae,mvTatekae,plKugiuchi,plKugiuchi,cdPickpocket,cdPickpocket,charm,ctUbai",
        # くぎうちで土台を固め、盤を崩して自分だけ残す
        "mvHanten,mvTatekae,mvDankae,plKugiuchi,plKugiuchi,cdPickpocket,ctUbai,ctUbai,plUkiIshi,charm",
        # 速攻: コマを増やす
        "plAme,plGyakuten,plKugiuchi,plKugiuchi,cdPickpocket,cdPickpocket,ctUbai,charm,plKotei,mvTatekae",
        # 消耗戦: 手札を奪う
        "cdPickpocket,cdPickpocket,cdBigThief,cdMinusOne,mvIrekae,plAme,plKugiuchi,plKugiuchi,seal,ctHikitome",
        # 軽い札で手数
        "cdPickpocket,cdPickpocket,plKugiuchi,plKugiuchi,ctUbai,ctUbai,mvHanten,mvHanten,plIshikae,charm",
        # 高い札
        "plAme,mvIrekae,plGyakuten,plKugiuchi,plKugiuchi,cdPickpocket,cdPickpocket,charm,plNiji,ctFuusaOnly",
    ]
    out = [h.split(",") for h in hand]
    out = [d for d in out if legal(d)] + [STARTER]
    top = sorted(IDS, key=lambda i: -value[i])[:25]
    out += [randomDeck(rng, top) for _ in range(30 - len(out))]
    return out

def show(d): return f"[{cost(d)}] " + " ".join(f"{NAME[i]}×{d.count(i)}" if d.count(i) > 1 else NAME[i] for i in dict.fromkeys(d))

if MODE == "search":
    minutes = float(sys.argv[3]) if len(sys.argv) > 3 else 18
    seed = int(sys.argv[4]) if len(sys.argv) > 4 else 1
    rng = random.Random(seed)
    start = time.time()
    gauntlet = gauntletBase(rng)
    archive = {}  # key -> (deck, 世代, 基準との差, 勝率)
    s = seeds(rng)
    r = evaluate(s, gauntlet, seed * 100, 0, 120)
    order = sorted(range(len(s)), key=lambda i: -mean(r[i]))[:6]
    r2 = evaluate([s[i] for i in order], gauntlet, seed * 100 + 1, 0, 480)
    best = max(range(6), key=lambda i: mean(r2[i]))
    cur = s[order[best]]
    hall = [s[order[i]] for i in sorted(range(6), key=lambda i: -mean(r2[i]))[:3]]
    print(f"出発点 {mean(r2[best]):.3f} {show(cur)}", flush=True)
    tried, gen = {key(cur)}, 0
    while time.time() - start < minutes * 60:
        gen += 1
        # 相手: 固定の12個 + これまでに強かったデッキ（世代が進むと入れ替わる）
        gaunt = gauntlet + hall[-4:]
        gs = seed * 1000 + gen
        cands = []
        while len(cands) < 72:
            d = neighbor(cur, rng)
            if key(d) not in tried:
                tried.add(key(d)); cands.append(d)
        everyone = [cur] + cands
        a = evaluate(everyone, gaunt, gs, 0, 64)
        base = mean(a[0])
        # 入れた札・抜いた札の目安を更新する
        deltas = [mean(x) - base for x in a[1:]]
        avg = sum(deltas) / len(deltas)
        for d, dv in zip(cands, deltas):
            for i in set(d) - set(cur):
                value[i] += 0.12 * ((dv - avg) * 100)
            for i in set(cur) - set(d):
                value[i] -= 0.04 * ((dv - avg) * 100)
        for i in value:
            value[i] = max(-6, min(9, value[i]))
        order = sorted(range(1, len(everyone)), key=lambda i: -mean(a[i]))[:14]
        ids = [0] + order
        b = evaluate([everyone[i] for i in ids], gaunt, gs, 64, 320)
        for i, x in zip(ids, b):
            x["pairs"].update(a[i]["pairs"])
        rank = sorted(range(1, len(ids)), key=lambda j: -mean(b[j]))[:4]
        fin = [0] + rank
        c = evaluate([everyone[ids[j]] for j in fin], gaunt, gs, 320, 900)
        for j, x in zip(fin, c):
            x["pairs"].update(b[j]["pairs"])
        base = mean(c[0])
        for j, x in zip(fin, c):
            d = everyone[ids[j]]
            archive[key(d)] = (d, gen, mean(x) - base, mean(x))
        top = max(range(1, len(fin)), key=lambda t: mean(c[t]))
        # 選抜で上振れするので、別の種で確かめてから入れ替える
        cand = everyone[ids[fin[top]]]
        v = evaluate([cur, cand], gaunt, gs + 500, 0, 900)
        diff = mean(v[1]) - mean(v[0])
        both = (diff * 900 + (mean(c[top]) - base) * 900) / 1800
        ok = diff > 0 and both > 0.004
        if ok:
            cur = cand
            if gen % 2 == 0 or both > 0.02:
                hall.append(cur)
        print(f"世代{gen} {time.time()-start:.0f}秒 現{mean(v[0]):.3f} 候補差{diff:+.3f} {'採用' if ok else '見送り'} {show(cur)}", flush=True)
        json.dump({"current": cur, "hall": hall, "gauntlet": gauntlet,
                   "archive": sorted(archive.values(), key=lambda x: (x[1], x[3]))},
                  open(OUT + f"/search{seed}.json", "w"), ensure_ascii=False)

elif MODE == "sweep":
    # 今の一番の「1枚だけ入れ替え」を全部試す
    base_ = json.load(open(OUT + "/search1.json"))
    cur, gauntlet = base_["current"], base_["gauntlet"]
    gaunt = gauntlet + base_["hall"][-4:]
    cands = {}
    for i in dict.fromkeys(cur):
        for x in IDS:
            d = list(cur); d[d.index(i)] = x
            if x != i and legal(d):
                cands[key(d)] = d
    cands = [cur] + list(cands.values())
    print(f"1枚入れ替え {len(cands)-1}通り", flush=True)
    a = evaluate(cands, gaunt, 5001, 0, 40)
    order = [0] + sorted(range(1, len(cands)), key=lambda i: -mean(a[i]))[:30]
    b = evaluate([cands[i] for i in order], gaunt, 5002, 0, 500)
    rank = sorted(range(len(order)), key=lambda j: -mean(b[j]))
    for j in rank[:6] + [0]:
        print(f"{mean(b[j]):.3f} {show(cands[order[j]])}", flush=True)
    best = [cands[order[j]] for j in rank[:6]]
    arc = [[d, 1, mean(b[j]) - mean(b[0]), mean(b[j])] for j, d in zip(rank[:6], best)]
    json.dump({"current": best[0], "hall": [cur, best[1], best[0]], "gauntlet": gauntlet, "archive": arc},
              open(OUT + "/search2.json", "w"), ensure_ascii=False)

elif MODE == "final":
    runs = [json.load(open(OUT + "/" + f)) for f in sorted(os.listdir(OUT)) if re.match(r"search\d+\.json$", f)]
    gauntlet = runs[-1]["gauntlet"]
    pool_ = {}
    for run_ in runs:
        arc = run_["archive"]
        last = max(a[1] for a in arc)
        picks = [run_["current"]] + run_["hall"][-4:]
        picks += [a[0] for a in sorted([a for a in arc if a[1] > last - 4], key=lambda a: -a[2])[:8]]
        for d in picks:
            pool_[key(d)] = d
    cands = list(pool_.values())
    # 総当たり向けの相手: 固定の相手 + 探索で強かったデッキ
    gaunt = gauntlet + [r_["current"] for r_ in runs] + [r_["hall"][-2] for r_ in runs if len(r_["hall"]) > 1]
    print(f"候補{len(cands)} 相手{len(gaunt)}", flush=True)
    r = evaluate(cands, gaunt, 91001, 0, 500)
    order = sorted(range(len(cands)), key=lambda i: -mean(r[i]))[:7]
    r2 = evaluate([cands[i] for i in order], gaunt, 92001, 0, 1500)
    top = [cands[order[j]] for j in sorted(range(len(order)), key=lambda j: -mean(r2[j]))[:3]]
    print("上位3を新しい種で検証", flush=True)
    v = evaluate(top, gaunt, 93001, 0, 3000)
    win = max(range(3), key=lambda i: mean(v[i]))
    out = {"gauntlet": gaunt, "winner": win, "top": [{"deck": d, "cost": cost(d), **summary(x), "used": x["used"]} for d, x in zip(top, v)]}
    for i, t in enumerate(out["top"]):
        print(f"{i+1}: {t['win']:.4f} [{t['ci'][0]:.4f},{t['ci'][1]:.4f}] 先{t['first']:.3f} 後{t['second']:.3f} {show(t['deck'])}", flush=True)
    W = top[win]
    d4 = summary(evaluate([W], gaunt, 94001, 0, 2000, depth=4)[0])
    d3 = summary(evaluate([W], gaunt, 94001, 0, 2000)[0])
    out["depth4"], out["depth3SameSeeds"] = d4, d3
    print(f"深さ4: {d4['win']:.4f} {d4['ci']}  同じ種の深さ3: {d3['win']:.4f}", flush=True)
    # 無作為デッキ相手と、初期デッキだけが相手の勝率
    rng = random.Random(777)
    rnd = [randomDeck(rng, IDS) for _ in range(64)]
    out["vsRandom"] = summary(evaluate([W], rnd, 95001, 0, 2048)[0])
    out["vsStarter"] = summary(evaluate([W], [STARTER], 96001, 0, 2000)[0])
    out["starterOnGauntlet"] = summary(evaluate([STARTER], gaunt, 93001, 0, 3000)[0])
    # 1枚ずつ抜いて、平均的な札に入れ替えた場合（札ごとの貢献度）
    abl = []
    for i in dict.fromkeys(W):
        spare = [x for x in IDS if x not in W and COST[x] <= 100 - cost(W) + COST[i]]
        near = sorted(spare, key=lambda x: (abs(COST[x] - COST[i]), x))
        ds = []
        for x in rng.sample(near[:12], min(3, len(near))):
            d = list(W); d[d.index(i)] = x
            ds.append(d)
        base = evaluate([W], gaunt, 97001, 0, 500)[0]
        rs = evaluate(ds, gaunt, 97001, 0, 500)
        abl.append((i, mean(base) - sum(mean(x) for x in rs) / len(rs)))
    out["ablation"] = abl
    for k in ["vsRandom", "vsStarter", "starterOnGauntlet"]:
        print(k, f"{out[k]['win']:.4f}", out[k]["ci"])
    print("抜くと下がる量:", [(NAME[i], round(x, 3)) for i, x in abl])
    for g in gaunt:
        print("相手:", show(g))
    json.dump(out, open(OUT + "/final.json", "w"), ensure_ascii=False, indent=1)
