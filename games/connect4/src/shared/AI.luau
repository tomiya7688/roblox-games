--!native
--!optimize 2
-- 考えるCPU。受け取るのは View だけ（相手の手札や山の順番は View.guess で推測する）。
--   AI.choose(view, rng, opts?) -> 行動
-- rng は整数の種。同じ view・rng・opts なら同じ行動を返す。
--
-- 考え方:
--   1. 全部の行動を1手だけ試して点を付け、有望なもの（置く・引くは必ず）を残す
--   2. 残した行動を αβ で opts.depth 手番先まで読み、opts.samples 個の推測の平均で選ぶ
-- アイテムは名前や部品を見ず、試した結果の盤面・手札だけで評価するので、足しても直さなくてよい。
-- 1手番の中の「消費しないアイテム → 本行動」は、手番が終わるまで同じ深さで読む。
local Board = require("./Board")
local Engine = require("./Engine")
local Moves = require("./Moves")
local Rng = require("./Rng")
local View = require("./View")

local band, bor, bnot = bit32.band, bit32.bor, bit32.bnot
local lshift, rshift, btest = bit32.lshift, bit32.rshift, bit32.btest
local winCells, popcount, countThrees, landing = Board.winCells, Board.popcount, Board.countThrees, Board.landing
local legal, apply, copyInto = Engine.legal, Engine.apply, Engine.copyInto
local engineWinningCols = Engine.winningCols

local AI = {}

export type Options = {
	depth: number?, -- 読む手番数。1=自分の手番だけ 2=相手の返しまで 3=その次の自分まで
	samples: number?, -- 相手の手札・山の並び・乱数を何通り推測して平均するか
	chance: number?, -- 乱数や引く札で結果が変わるアイテムは、最低この通り数で平均する
	beam: number?, -- 深く読むアイテムの使い方の数
	replyItems: boolean?, -- 相手の返しでアイテムも読む。推測した手札を恐れすぎて、実測では弱くなる
	itemCap: number?, -- 根以外の局面で読むアイテムの使い方の上限
	keep: number?, -- 手札1枚を持っておく価値
	reserve: number?, -- 手札の最初の2枚に足す価値（手札が尽きかけたら引く）
	noise: number?, -- 同点を崩す揺らぎ
	decks: { { string } }?, -- 相手が使いそうなデッキ（View.guess へ渡す）
}

AI.defaults = table.freeze({
	depth = 3, -- 2は約1.5倍速く少し弱い。4は約4倍遅く少し強い
	samples = 1,
	chance = 4,
	beam = 5,
	replyItems = false,
	itemCap = 10,
	keep = 5,
	reserve = 15,
	noise = 0.5,
})

local WIN = 10000
AI.WIN = WIN

----------------------------------------------------------------
-- 盤の評価

local WINDOWS: { number } = {}
for _, d in { { 1, 0 }, { 0, 1 }, { 1, 1 }, { 1, -1 } } do
	for c = 1, 5 do
		for r = 1, 5 do
			local c4, r4 = c + d[1] * 3, r + d[2] * 3
			if c4 <= 5 and r4 >= 1 and r4 <= 5 then
				local m = 0
				for i = 0, 3 do
					m = bor(m, lshift(1, Board.cell(c + d[1] * i, r + d[2] * i)))
				end
				table.insert(WINDOWS, m)
			end
		end
	end
end

local CENTER = Board.NEAR.box[15]
local FIELD = Board.FIELD
-- 4マスの並びに自分のコマが n 個（相手も石もない）ときの点
local LINE_SCORE = { 2, 12, 30, 30 }
local THREAT, THREAT_NOW, DOUBLE_THREAT, TEMPO = 18, 30, 500, 6
-- 手番の制限の10ビット×3手番のうち、アイテム禁止と引き禁止
local BAN_ITEM = bor(Moves.NO_ITEM, lshift(Moves.NO_ITEM, 10), lshift(Moves.NO_ITEM, 20))
local BAN_DRAW = bor(Moves.NO_DRAW, lshift(Moves.NO_DRAW, 10), lshift(Moves.NO_DRAW, 20))

local function lineScore(m: number, blocked: number): number
	local total = 0
	for i = 1, #WINDOWS do
		local w = WINDOWS[i]
		if band(w, blocked) == 0 then
			local x = band(w, m)
			if x ~= 0 then
				local n = 1
				x = band(x, x - 1)
				while x ~= 0 do
					n += 1
					x = band(x, x - 1)
				end
				total += LINE_SCORE[n]
			end
		end
	end
	return total
end

-- 対局中の局面の、プレイヤー me から見た点。
local function evaluate(s: any, me: number, keep: number, reserve: number): number
	local p = s.p
	local flags = if p == 1 then s.st1 else s.st2
	-- 手番の人がすぐ勝てる
	if not btest(flags, 128) and engineWinningCols(s, p) ~= 0 then
		return if p == me then WIN * 0.9 else -WIN * 0.9
	end

	local a, b, stone = s.a, s.b, s.stone
	local occ = bor(a, b, stone)
	local empty = band(FIELD, bnot(occ))
	-- もうすぐ消えるコマは数えない
	local lasting = bnot(bor(s.t0, s.t1))
	local am, bm = band(a, lasting), band(b, lasting)

	local land = 0
	for c = 1, 5 do
		land = bor(land, landing(occ, c))
	end

	local va = lineScore(am, bor(stone, band(b, bnot(a))))
	local vb = lineScore(bm, bor(stone, band(a, bnot(b))))

	local ta, tb = band(winCells(am), empty), band(winCells(bm), empty)
	local nowA, nowB = popcount(band(ta, land)), popcount(band(tb, land))
	va += popcount(ta) * THREAT + nowA * THREAT_NOW
	vb += popcount(tb) * THREAT + nowB * THREAT_NOW
	-- 手番でない側のすぐ打てるリーチが2つ: 置くだけでは防げない
	if p == 1 and nowB >= 2 then
		vb += DOUBLE_THREAT
	elseif p == 2 and nowA >= 2 then
		va += DOUBLE_THREAT
	end

	va += popcount(band(am, CENTER)) * 2 + popcount(band(am, s.guard)) * 3
	vb += popcount(band(bm, CENTER)) * 2 + popcount(band(bm, s.guard)) * 3

	-- 盤が埋まるほど、3の数（引き分け判定）が効く
	local fill = popcount(occ) / 25
	if fill > 0.4 then
		local f = fill * fill * fill * fill * 250
		va += countThrees(a) * f
		vb += countThrees(b) * f
	end

	-- 手札・備え・わな
	local n1, n2 = #s.hand1, #s.hand2
	va += keep * n1 + reserve * math.min(n1, 2)
	vb += keep * n2 + reserve * math.min(n2, 2)
	-- 相手のアイテム・引きを封じている（持っている枚数が多いほど効く）
	if btest(s.st2, BAN_ITEM) then
		va += 4 * math.min(n2, 3)
	end
	if btest(s.st1, BAN_ITEM) then
		vb += 4 * math.min(n1, 3)
	end
	if btest(s.st2, BAN_DRAW) then
		va += 3
	end
	if btest(s.st1, BAN_DRAW) then
		vb += 3
	end
	if s.w1 ~= 0 then
		va += 12
	end
	if s.w2 ~= 0 then
		vb += 12
	end
	-- tr は、その人が踏むと発動するわな
	if s.tr1 ~= 0 then
		vb += popcount(s.tr1) * 10
	end
	if s.tr2 ~= 0 then
		va += popcount(s.tr2) * 10
	end

	local v = if me == 1 then va - vb else vb - va
	-- 手番を持っている側は少し得
	return v + (if p == me then TEMPO else -TEMPO)
end
AI.evaluate = evaluate

----------------------------------------------------------------
-- 先読み

type Context = {
	me: number,
	keep: number,
	reserve: number,
	rootTurn: number,
	replyItems: boolean,
	itemCap: number,
	rng: number,
}

local buffers: { any } = {}

local function child(s: any, ply: number, action: number): any
	local n = buffers[ply]
	if n then
		copyInto(n, s)
	else
		n = table.clone(s)
		buffers[ply] = n
	end
	apply(n, action)
	return n
end

local function terminal(s: any, me: number, ply: number): number
	if s.over == 3 then
		return 0
	end
	return if s.over == me then WIN - ply else ply - WIN
end

-- 読む順: 置く（中央から）→ アイテム → 引く
local ORDER = { [3] = 1, [2] = 2, [4] = 3, [1] = 4, [5] = 5 }

-- アイテムを cap 個まで無作為に残し、読む順に並べる。
local function ordered(ctx: Context, acts: { number }, first: number, cap: number): { number }
	local places, items, draw = {}, {}, nil
	for _, a in acts do
		if a >= 65536 then
			table.insert(items, a)
		elseif a == 6 then
			draw = a
		else
			table.insert(places, a)
		end
	end
	table.sort(places, function(x, y)
		return (ORDER[x] or 9) < (ORDER[y] or 9)
	end)
	if first ~= 0 then
		local i = table.find(places, first)
		if i then
			table.remove(places, i)
			table.insert(places, 1, first)
		end
	end
	local n = #items
	if n > cap then
		local x = ctx.rng
		for i = 1, cap do
			x = Rng.next(x)
			local j = i + x % (n - i + 1)
			items[i], items[j] = items[j], items[i]
		end
		ctx.rng = x
		n = cap
	end
	table.move(items, 1, n, #places + 1, places)
	if draw then
		table.insert(places, draw)
	end
	return places
end

-- s を、あと depth 手番読んだ ctx.me から見た点。ply は使い回すバッファの番号。
local function search(ctx: Context, s: any, depth: number, ply: number, alpha: number, beta: number): number
	local me = ctx.me
	if s.over ~= 0 then
		return terminal(s, me, ply)
	end
	if depth <= 0 then
		return evaluate(s, me, ctx.keep, ctx.reserve)
	end
	local p, turn = s.p, s.turn
	local maxing = p == me
	-- 置くだけで勝てるなら読むまでもない
	if not btest(if p == 1 then s.st1 else s.st2, 128) and engineWinningCols(s, p) ~= 0 then
		return if maxing then WIN - ply - 1 else ply + 1 - WIN
	end

	local useItems = turn == ctx.rootTurn or (ctx.replyItems and turn == ctx.rootTurn + 1)
	local block = engineWinningCols(s, 3 - p)
	local first = 0
	if block ~= 0 then
		first = bit32.countrz(block) + 1
	end
	local acts = ordered(ctx, legal(s, not useItems), first, ctx.itemCap)

	local best = if maxing then -math.huge else math.huge
	for _, a in acts do
		local n = child(s, ply, a)
		local v
		if n.over == 0 and n.turn == turn then
			-- 消費しないアイテムの後。同じ手番を続けて読む
			v = search(ctx, n, depth, ply + 1, alpha, beta)
		else
			v = search(ctx, n, depth - 1, ply + 1, alpha, beta)
		end
		if maxing then
			if v > best then
				best = v
				if v > alpha then
					alpha = v
				end
			end
		elseif v < best then
			best = v
			if v < beta then
				beta = v
			end
		end
		if alpha >= beta then
			break
		end
	end
	return best
end

-- 1手だけ試した点（消費しないアイテムは、続けて置くところまで）。
-- 2つ目の戻り値は、乱数や引く札で結果が変わりうるかどうか。
local function quick(ctx: Context, s: any, action: number): (number, boolean)
	local turn = s.turn
	local n = child(s, 1, action)
	local chancy = n.rng ~= s.rng or n.dn1 ~= s.dn1 or n.dn2 ~= s.dn2
	if n.over ~= 0 then
		return terminal(n, ctx.me, 1), chancy
	end
	if n.turn ~= turn then
		return evaluate(n, ctx.me, ctx.keep, ctx.reserve), chancy
	end
	local best = -math.huge
	for _, a in legal(n, true) do
		local m = child(n, 2, a)
		local v = if m.over ~= 0 then terminal(m, ctx.me, 2) else evaluate(m, ctx.me, ctx.keep, ctx.reserve)
		if v > best then
			best = v
		end
	end
	return best, chancy
end

function AI.choose(view: any, rng: number, opts: Options?): number
	local o: any = opts or AI.defaults
	local d: any = AI.defaults
	local depth = o.depth or d.depth
	local samples = o.samples or d.samples
	local chance = math.max(o.chance or d.chance, samples)
	local beam = o.beam or d.beam
	local noise = o.noise or d.noise
	local me = view.me

	local seed = Rng.seed(rng + view.public.turn * 7919 + view.public.free * 131 + me)
	local guesses = { View.guess(view, seed, o.decks) }
	local s = guesses[1]
	local acts = legal(s)
	if #acts == 1 then
		return acts[1]
	end

	local ctx: Context = {
		me = me,
		keep = o.keep or d.keep,
		reserve = o.reserve or d.reserve,
		rootTurn = s.turn,
		replyItems = if o.replyItems == nil then d.replyItems else o.replyItems,
		itemCap = o.itemCap or d.itemCap,
		rng = seed,
	}
	local function guess(i: number): any
		while #guesses < i do
			seed = Rng.next(seed)
			table.insert(guesses, View.guess(view, seed, o.decks))
		end
		return guesses[i]
	end

	-- 1. ふるい分け: 置く・引くは全部、アイテムは1手試した点の上位だけ
	local candidates, chancy, scored = {}, {}, {}
	local x = seed
	for _, a in acts do
		if a < 65536 then
			table.insert(candidates, a)
		else
			local v, c = quick(ctx, s, a)
			if c then
				-- 運の良い結果を当てにしないように平均する
				chancy[a] = true
				for i = 2, chance do
					v += (quick(ctx, guess(i), a))
				end
				v /= chance
			end
			x = Rng.next(x)
			table.insert(scored, { a, v + x % 1000 / 1000 * noise })
		end
	end
	table.sort(scored, function(p, q)
		return p[2] > q[2]
	end)
	for i = 1, math.min(beam, #scored) do
		table.insert(candidates, scored[i][1])
	end

	-- 2. 深読み
	local turn = s.turn
	local best, bestValue = candidates[1], -math.huge
	for _, a in candidates do
		local count = if chancy[a] then chance else samples
		local total = 0
		for i = 1, count do
			-- 根の局面は buffers を使わず、その場で複製する
			local n = Engine.next(guess(i), a)
			local left = if n.over == 0 and n.turn == turn then depth else depth - 1
			-- 推測が1つなら、今の最善に届かない手は途中で打ち切れる
			local alpha = if count == 1 then bestValue - noise else -math.huge
			total += search(ctx, n, left, 1, alpha, math.huge)
		end
		x = Rng.next(x)
		local v = total / count + x % 1000 / 1000 * noise
		if v > bestValue then
			best, bestValue = a, v
		end
	end
	return best
end

return AI
