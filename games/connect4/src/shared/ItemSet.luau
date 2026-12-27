--!native
--!optimize 2
-- アイテム定義（データ）を実行できる形にまとめ、対象の候補を数え上げる。
-- set = { items = {[番号]=実行用}, byId = {[id]=番号}, defs = 元の定義の配列 }
local Board = require("./Board")
local Effects = require("./Effects")
local Moves = require("./Moves")

local band, bor, bnot = bit32.band, bit32.bor, bit32.bnot
local lshift, rshift, btest, countrz = bit32.lshift, bit32.rshift, bit32.btest, bit32.countrz

local ItemSet = {}

-- 対象の種類ごとに使える who の一覧。1つ目が既定値。
ItemSet.targetWho = table.freeze({
	cell = Effects.WHO,
	column = { "open", "enemyOpen", "nonEmpty", "hasMine", "hasEnemy", "any" },
	row = { "nonEmpty", "any" },
	side = { "any" },
	hand = { "any", "free", "turn" },
	used = { "any" },
})

-- 対象2つの組み合わせの条件。
local function colOf(v: number): number
	return v // 6
end
ItemSet.rels = table.freeze({
	any = function()
		return true
	end,
	distinct = function(a: number, b: number)
		return a ~= b
	end,
	-- 順番に意味がない組を1回だけ出す（atMost は同じものも可）
	unordered = function(a: number, b: number)
		return a < b
	end,
	atMost = function(a: number, b: number)
		return a <= b
	end,
	-- マス同士: 上下左右で隣（順番なし）
	adjacentCells = function(a: number, b: number)
		return b == a + 1 and colOf(a) == colOf(b) or b == a + 6
	end,
	-- 列同士・段同士: 隣（順番なし / あり）
	neighbors = function(a: number, b: number)
		return b == a + 1
	end,
	adjacent = function(a: number, b: number)
		return b == a + 1 or b == a - 1
	end,
	sameRow = function(a: number, b: number)
		return a < b and a % 6 == b % 6
	end,
	sameColumn = function(a: number, b: number)
		return a < b and colOf(a) == colOf(b)
	end,
})

local function withDefaults(effect: any): any
	local op = Effects.ops[effect.op]
	assert(op, `unknown op "{effect.op}"`)
	local p = table.clone(effect)
	for name, spec in op.params do
		if p[name] == nil then
			assert(spec.default ~= nil, `{effect.op}: missing param "{name}"`)
			p[name] = spec.default
		end
	end
	return p
end
ItemSet.withDefaults = withDefaults

local function compile(def: any, index: number): any
	local targets, kinds = {}, {}
	for i, t in def.targets or {} do
		local whos = (ItemSet.targetWho :: any)[t.kind]
		assert(whos, `unknown target kind "{t.kind}"`)
		targets[i] = { kind = t.kind, who = t.who or whos[1], top = t.top == true, unguarded = t.unguarded == true }
		kinds[i] = t.kind
	end

	local runs, whens, trial, sure, loops = {}, {}, false, false, false
	local random = false -- 盤の変わり方が乱数で決まるか
	for i, effect in def.effects do
		local op = Effects.ops[effect.op]
		local p = withDefaults(effect)
		local ctx = { kinds = kinds, targets = targets, first = i == 1 }
		runs[i] = op.build(p, ctx)
		whens[i] = if effect.when then Effects.condition(effect.when) else false
		loops = loops or op.loops == true
		random = random or effect.op == "rain" or effect.op == "shuffle" or (op.params.random ~= nil and p.random ~= false)
		-- 狙ったマスを直接消す/変えるなら、守られたマスは対象に出さない
		if op.params.pierce and not p.pierce and (p.at == "t1" or p.at == "t2") then
			local t = targets[if p.at == "t1" then 1 else 2]
			if t.kind == "cell" then
				t.unguarded = true
			end
		end
		local isSure = not effect.when and op.sure ~= nil and i == 1 and op.sure(p, ctx)
		sure = sure or isSure
		if not isSure and op.risky and op.risky(p) then
			trial = true
		end
	end

	return {
		index = index,
		id = def.id,
		def = def,
		free = def.free == true,
		targets = targets,
		n = #targets,
		rel = (ItemSet.rels :: any)[def.rel or "any"],
		when = if def.when then Effects.condition(def.when) else nil,
		runs = runs,
		whens = whens,
		trial = trial or not sure, -- 使えるかどうかを試し打ちで確かめるか
		loops = loops,
		random = random,
	}
end

function ItemSet.build(defs: { any }): any
	local set = { items = {}, byId = {}, defs = defs }
	for i, def in defs do
		local ok, item = pcall(compile, def, i)
		if not ok then
			error(`item "{def.id}": {item}`, 0)
		end
		assert(not set.byId[def.id], `duplicate item id "{def.id}"`)
		set.items[i] = item
		set.byId[def.id] = i
	end
	return set
end

-- 効果を順に実行する。1=変化した 0=何も起きない -1=使えない（s は途中まで変わっている）
function ItemSet.exec(item: any, s: any, me: number, t1: number, t2: number): number
	local result, whens = 0, item.whens
	for i, run in item.runs do
		local when = whens[i]
		if not when or when(s, me) then
			local r = run(s, me, t1, t2)
			if r == -1 then
				return -1
			elseif r == 1 then
				result = 1
			end
		end
	end
	return result
end

-- 対象の候補を out に入れて個数を返す。値: マス=マス番号 列・段=1〜5 side=1左/2右 hand・used=アイテム番号
local function candidates(s: any, me: number, item: any, t: any, out: { number }): number
	local kind, who, n = t.kind, t.who, 0
	if kind == "cell" then
		local m = Effects.whoMask(s, me, who)
		if t.unguarded then
			m = band(m, bnot(s.guard))
		end
		if t.top then
			-- すぐ上に何もないマスだけ
			m = band(m, bnot(rshift(bor(s.a, s.b, s.stone), 1)))
		end
		while m ~= 0 do
			n += 1
			out[n] = countrz(m)
			m = band(m, m - 1)
		end
	elseif kind == "column" then
		local m = 31
		if who == "open" then
			m = Moves.openCols(s, me)
		elseif who == "enemyOpen" then
			m = Moves.freeCols(s)
		end
		local cells = if who == "nonEmpty"
			then bor(s.a, s.b, s.stone)
			elseif who == "hasMine" then Effects.whoMask(s, me, "mine")
			elseif who == "hasEnemy" then Effects.whoMask(s, me, "enemy")
			else Board.FIELD
		for c = 1, 5 do
			if btest(m, lshift(1, c - 1)) and btest(cells, Board.COL[c]) then
				n += 1
				out[n] = c
			end
		end
	elseif kind == "row" then
		local cells = if who == "nonEmpty" then bor(s.a, s.b, s.stone) else Board.FIELD
		for r = 1, 5 do
			if btest(cells, Board.ROW[r]) then
				n += 1
				out[n] = r
			end
		end
	elseif kind == "side" then
		out[1], out[2] = 1, 2
		n = 2
	else
		local list, skipSelf
		if kind == "hand" then
			list, skipSelf = if me == 1 then s.hand1 else s.hand2, true
		else
			list, skipSelf = if me == 1 then s.used1 else s.used2, false
		end
		local items = s.set.items
		for _, card in list do
			if skipSelf and card == item.index then
				skipSelf = false -- 今使おうとしているこのカード自身は選べない
				continue
			end
			if kind == "used" and items[card].loops then
				continue
			end
			if who ~= "any" and items[card].free ~= (who == "free") then
				continue
			end
			local seen = false
			for i = 1, n do
				if out[i] == card then
					seen = true
					break
				end
			end
			if not seen then
				n += 1
				out[n] = card
			end
		end
	end
	return n
end

local buf1, buf2 = table.create(32, 0), table.create(32, 0)

-- 対象の組をすべて visit(t1, t2) に渡す。対象が足りなければ 0 を渡す。
function ItemSet.eachTarget(s: any, me: number, item: any, visit: (number, number) -> ())
	if item.n == 0 then
		visit(0, 0)
		return
	end
	local n1 = candidates(s, me, item, item.targets[1], buf1)
	if item.n == 1 then
		for i = 1, n1 do
			visit(buf1[i], 0)
		end
		return
	end
	local rel = item.rel
	local n2 = candidates(s, me, item, item.targets[2], buf2)
	for i = 1, n1 do
		local a = buf1[i]
		for j = 1, n2 do
			if rel(a, buf2[j]) then
				visit(a, buf2[j])
			end
		end
	end
end

return ItemSet
