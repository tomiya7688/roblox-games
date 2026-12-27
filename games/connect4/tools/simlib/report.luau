-- 対局の記録をまとめて、統計の表（data）と日本語の報告（markdown）を作る。
local Config = require("../../src/shared/Config")
local Stats = require("./stats")

local Report = {}
local Z = Stats.Z

Report.threshold = 0.03 -- コストに見合う強さからのずれが、これ以上なら指摘
Report.precision = 0.03 -- 1アイテムの95%区間の半幅の目標

local function score(over: number, seat: number): number
	return if over == 3 then 0.5 elseif over == seat then 1 else 0
end

local function median(list: { number }): number
	local t = table.clone(list)
	table.sort(t)
	return if #t == 0 then 0 else t[math.ceil(#t / 2)]
end

-- games = Game.decode の配列。decks/starterDecks = 対局に使ったのと同じもの。
function Report.build(set: any, games: { any }, decks: { { string } }, starterDecks: { { string } }, starter: { string }, meta: any): any
	local n = #set.defs
	-- 組ごとにまとめる
	local pairsR, order, pairsS = {}, {}, {}
	local total = { games = 0, ties = 0, turns = 0, plies = 0, illegal = 0, errors = 0 }
	local why, turnList = {}, {}
	for _, g in games do
		if g.kind == "R" then
			if not pairsR[g.pair] then
				pairsR[g.pair] = {}
				table.insert(order, g.pair)
			end
			pairsR[g.pair][g.leg] = g
			total.games += 1
			total.ties += if g.over == 3 then 1 else 0
			total.turns += g.turns
			total.plies += g.plies
			why[g.why] = (why[g.why] or 0) + 1
			table.insert(turnList, g.turns)
		else
			pairsS[g.pair] = pairsS[g.pair] or {}
			pairsS[g.pair][g.leg] = g
		end
		total.illegal += g.illegal
		total.errors += g.errors
	end
	table.sort(order)

	local items = {}
	for i = 1, n do
		items[i] = {
			raw = { s = {}, c = {} }, played = { s = {}, c = {} },
			included = 0, drawn = 0, used = 0, uses = 0,
		}
	end
	local rows, firstS, firstC, costSum = {}, {}, {}, 0
	local pairIndex = 0

	for _, k in order do
		local p = pairsR[k]
		if not (p[1] and p[2]) then
			continue
		end
		pairIndex += 1
		-- ratio は配列を順に数えるので、アイテムごとの表は全部の組の分を0で埋める
		for i = 1, n do
			local it = items[i]
			it.raw.s[pairIndex], it.raw.c[pairIndex] = 0, 0
			it.played.s[pairIndex], it.played.c[pairIndex] = 0, 0
		end
		local d = { decks[2 * k - 1], decks[2 * k] }
		local counts, cost = { {}, {} }, { 0, 0 }
		for side = 1, 2 do
			for _, id in d[side] do
				local i = set.byId[id]
				counts[side][i] = (counts[side][i] or 0) + 1
				cost[side] += set.defs[i].cost
			end
		end
		firstS[pairIndex], firstC[pairIndex] = score(p[1].over, 1) + score(p[2].over, 1), 2

		-- デッキA は1局目で先手、2局目で後手
		local y = (score(p[1].over, 1) + score(p[2].over, 2)) / 2 - 0.5
		local idx, val = {}, {}
		for i = 1, n do
			local diff = (counts[1][i] or 0) - (counts[2][i] or 0)
			if diff ~= 0 then
				table.insert(idx, i)
				table.insert(val, diff)
			end
		end
		table.insert(rows, { idx = idx, val = val, y = y })
		costSum += cost[1] + cost[2]

		for leg = 1, 2 do
			local g = p[leg]
			for side = 1, 2 do
				local seat = if leg == 1 then side else 3 - side
				local s = score(g.over, seat)
				for i in counts[side] do
					local it = items[i]
					it.included += 1
					if table.find(g.seen[seat], i) then
						it.drawn += 1
					end
					local uses = 0
					for _, card in g.used[seat] do
						if card == i then
							uses += 1
						end
					end
					if uses > 0 then
						it.used += 1
						it.uses += uses
						it.played.s[pairIndex] += s
						it.played.c[pairIndex] += 1
					end
					if not counts[3 - side][i] then
						it.raw.s[pairIndex] += s
						it.raw.c[pairIndex] += 1
					end
				end
			end
		end
	end

	if pairIndex == 0 then
		error("no complete pairs", 0)
	end

	local data: any = { meta = meta, items = {}, flagged = {}, notes = {} }
	data.meta.pairs = pairIndex
	data.meta.games = pairIndex * 2

	local first, firstSe = Stats.ratio(firstS, firstC)
	local dlo, dhi = Stats.wilson(total.ties, total.games)
	table.sort(turnList)
	data.overall = {
		firstScore = first,
		firstScoreCi = { first - Z * firstSe, first + Z * firstSe },
		drawRate = total.ties / total.games,
		drawRateCi = { dlo, dhi },
		turnsMean = total.turns / total.games,
		turnsMedian = median(turnList),
		turnsP90 = turnList[math.ceil(#turnList * 0.9)] or 0,
		actionsMean = total.plies / total.games,
		endReasons = why,
		illegalActions = total.illegal,
		aiErrors = total.errors,
	}

	local beta, se = Stats.regress(rows, n)
	local costs = {}
	for i = 1, n do
		costs[i] = set.defs[i].cost
	end
	local price = Stats.pricing(costs, beta, se, { minCost = Config.minCost, maxCost = Config.maxCost })
	local medianSe = median(se)
	-- 回帰は組の数がアイテム数より十分多くないと当てにならない
	local enough = pairIndex >= n * 10

	data.balance = {
		sampleSufficient = enough,
		winPerCostPoint = price.slope,
		winPerCostPointFitted = price.fitted,
		meanDeckCost = costSum / (pairIndex * 2),
		medianSe = medianSe,
		gamesForMedianItem = math.ceil(data.meta.games * (Z * medianSe / Report.precision) ^ 2),
		gamesForThreshold80 = math.ceil(data.meta.games * (2.8 * medianSe / Report.threshold) ^ 2),
	}

	for i, def in set.defs do
		local it = items[i]
		local raw, rawSe, rawN = Stats.ratio(it.raw.s, it.raw.c)
		local wp, wpSe, wpN = Stats.ratio(it.played.s, it.played.c)
		local res = price.residual[i]
		local status = "ok"
		if math.abs(res) >= Report.threshold then
			local sure = enough and math.abs(res) - Z * se[i] > 0
			status = (if res > 0 then "over" else "under") .. (if sure then "" else "?")
		end
		if it.included == 0 then
			status = "nodata"
		end
		local change = if enough and it.included > 0 then price.delta[i] else 0
		local row = {
			id = def.id, name = def.name, cost = def.cost, rarity = def.rarity, free = def.free == true,
			includedSides = it.included,
			winDelta = if rawN > 0 then raw - 0.5 else nil,
			winDeltaCi = if rawN > 1 then { raw - 0.5 - Z * rawSe, raw - 0.5 + Z * rawSe } else nil,
			strength = beta[i],
			strengthCi = { beta[i] - Z * se[i], beta[i] + Z * se[i] },
			costGap = res,
			costGapCi = { res - Z * se[i], res + Z * se[i] },
			drawnRate = if it.included > 0 then it.drawn / it.included else nil,
			playedRate = if it.included > 0 then it.used / it.included else nil,
			playsPerInclusion = if it.included > 0 then it.uses / it.included else nil,
			winWhenPlayed = if wpN > 0 then wp else nil,
			winWhenPlayedCi = if wpN > 1 then { wp - Z * wpSe, wp + Z * wpSe } else nil,
			status = status,
			costChange = change,
			suggestedCost = def.cost + change,
		}
		data.items[i] = row
		if status ~= "ok" and status ~= "nodata" then
			table.insert(data.flagged, row)
		end
	end
	table.sort(data.flagged, function(a, b)
		return math.abs(a.costGap) > math.abs(b.costGap)
	end)

	-- 初期デッキ
	local sS, sC, k = {}, {}, 0
	for _, p in pairsS do
		if p[1] and p[2] then
			k += 1
			sS[k], sC[k] = score(p[1].over, 1) + score(p[2].over, 2), 2
		end
	end
	if k > 0 then
		local w, wse = Stats.ratio(sS, sC)
		data.starter = { games = k * 2, winRate = w, ci = { w - Z * wse, w + Z * wse }, deck = starter }
	end

	if not enough then
		table.insert(data.notes, `対局が足りないのでコスト変更は提案しない（組数 {pairIndex}、最低 {n * 10}）`)
	end
	if price.fitted < 0.003 then
		table.insert(data.notes, "今のコストと強さの関係が弱い（傾きを下限の0.3%/コストに固定して計算）")
	end
	if total.illegal > 0 or total.errors > 0 then
		table.insert(data.notes, `AIの反則手 {total.illegal} 回、エラー {total.errors} 回（無作為な手に差し替えた）`)
	end
	if string.find(meta.ai, "random-legal", 1, true) then
		table.insert(data.notes, "無作為な手どうしの対局。バランスの判断には使えない")
	end
	return data
end

----------------------------------------------------------------
-- 出力

local function quote(s: string): string
	return '"' .. string.gsub(s, '[%c\\"]', function(c)
		return if c == '"' then '\\"' elseif c == "\\" then "\\\\" else string.format("\\u%04x", string.byte(c))
	end) .. '"'
end

function Report.json(v: any): string
	local t = type(v)
	if t == "number" then
		if v ~= v or v == math.huge or v == -math.huge then
			return "null"
		end
		return if v % 1 == 0 then string.format("%d", v) else string.format("%.6f", v)
	elseif t == "string" then
		return (quote(v))
	elseif t == "boolean" then
		return tostring(v)
	elseif t ~= "table" then
		return "null"
	end
	local out = {}
	if #v > 0 or next(v) == nil then
		for i, x in v do
			out[i] = Report.json(x)
		end
		return "[" .. table.concat(out, ",") .. "]"
	end
	local keys = {}
	for k in v do
		table.insert(keys, k)
	end
	table.sort(keys)
	for _, k in keys do
		table.insert(out, quote(tostring(k)) .. ":" .. Report.json(v[k]))
	end
	return "{" .. table.concat(out, ",") .. "}"
end

local function pct(v: number?): string
	return if v and math.abs(v) < 1e6 then string.format("%.1f", v * 100) else "-"
end
local function signed(v: number?): string
	return if v and math.abs(v) < 1e6 then string.format("%+.1f", v * 100) else "-"
end
local function span(ci: { number }?, f: (number?) -> string): string
	return if ci then `{f(ci[1])}〜{f(ci[2])}` else "-"
end

local LABEL = { over = "強すぎ", under = "弱すぎ", ["over?"] = "強すぎ?", ["under?"] = "弱すぎ?", ok = "", nodata = "データなし" }

function Report.markdown(data: any): string
	local out = {}
	local function w(line: string)
		table.insert(out, line)
	end
	local o, b, m = data.overall, data.balance, data.meta
	w("# 4目並べ バランス報告")
	w("")
	w(`- 打ち手: **{m.ai}**`)
	w(`- 対局: {m.games}局（{m.pairs}組 × 席を入れ替えて2局）、種 {m.seed}、アイテム {#data.items}種`)
	for _, note in data.notes do
		w(`- **注意**: {note}`)
	end
	w("")
	w("## 全体")
	w(`- 先手の勝率（引き分けは0.5勝）: {pct(o.firstScore)}%（95%区間 {span(o.firstScoreCi, pct)}）`)
	w(`- 引き分け率: {pct(o.drawRate)}%（{span(o.drawRateCi, pct)}）`)
	w(string.format("- 長さ: 平均 %.1f 手番（中央値 %d、90%%点 %d）、平均 %.1f 行動", o.turnsMean, o.turnsMedian, o.turnsP90, o.actionsMean))
	local names = { line = "4目", tiebreak = "盤が埋まった", limit = "手番上限" }
	local reasons = {}
	for k, v in o.endReasons do
		table.insert(reasons, `{(names :: any)[k] or k} {v}`)
	end
	table.sort(reasons)
	w(`- 終わり方: {table.concat(reasons, " / ")}`)
	if data.starter then
		w(`- 初期デッキの勝率（無作為デッキ相手、{data.starter.games}局）: {pct(data.starter.winRate)}%（{span(data.starter.ci, pct)}）。目標は45%以上`)
	end
	w("")
	w("## コストの見直し候補")
	w("「ずれ」= そのコストに見合う強さとの差（1枚あたりの勝率ポイント）。`?` はまだ誤差の範囲内。")
	w("")
	if #data.flagged == 0 then
		w("該当なし。")
	else
		w("| アイテム | id | コスト | 判定 | ずれ（95%区間） | 提案コスト |")
		w("|---|---|---|---|---|---|")
		for _, r in data.flagged do
			w(`| {r.name} | {r.id} | {r.cost} | {LABEL[r.status]} | {signed(r.costGap)}（{span(r.costGapCi, signed)}） | {r.suggestedCost}（{string.format("%+d", r.costChange)}） |`)
		end
	end
	w("")
	w("## 全アイテム（コストの割に強い順）")
	w("- 勝率差: このアイテム入りデッキ（相手に無い場合）の勝率 − 50%。どのデッキでも約50%が目標。")
	w("- 強さ: 一緒に入るカードの影響を除いた、平均的なカードと1枚入れ替えたときの勝率の差。高コストほど高いのが正常。")
	w("- 引いた/使った: 入れた側のうち、手札に来た割合 / 1回以上使った割合。使用時勝率は長い対局ほど高く出やすいので参考値。")
	w("")
	w("| アイテム | コスト | 勝率差 | 強さ | ずれ | 引いた% | 使った% | 使用時勝率% | 判定 |")
	w("|---|---|---|---|---|---|---|---|---|")
	local sorted = table.clone(data.items)
	table.sort(sorted, function(x, y)
		return x.costGap > y.costGap
	end)
	for _, r in sorted do
		w(`| {r.name} | {r.cost} | {signed(r.winDelta)}（{span(r.winDeltaCi, signed)}） | {signed(r.strength)} | {signed(r.costGap)} | {pct(r.drawnRate)} | {pct(r.playedRate)} | {pct(r.winWhenPlayed)}（{span(r.winWhenPlayedCi, pct)}） | {LABEL[r.status]} |`)
	end
	w("")
	w("## 信頼性と必要な対局数")
	w(string.format("- コスト1あたりの勝率の価値: %.2f%%（あてはめ値 %.2f%%）", b.winPerCostPoint * 100, b.winPerCostPointFitted * 100))
	w(string.format("- 対局に使ったデッキの合計コスト: 平均 %.1f", b.meanDeckCost))
	w(string.format("- 今の標準誤差（中央値）: ±%.2f ポイント（95%%区間は約1.96倍）", b.medianSe * 100))
	w(`- 95%区間の半幅を{pct(Report.precision)}ポイントにするには約 {b.gamesForMedianItem} 局`)
	w(`- {pct(Report.threshold)}ポイントのずれを8割の確率で見つけるには約 {b.gamesForThreshold80} 局`)
	w("- アイテムを全部まとめて調べるので、何も問題がなくても数個は区間が0を外れる。変更は一度に±6まで。変えたら `tools/validate.luau`（上位互換の検査）と再測定をする。")
	w("")
	return table.concat(out, "\n")
end

return Report
