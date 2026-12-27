--!native
--!optimize 2
-- 効果の部品。アイテムは { op = "部品名", 引数... } を並べたデータで、ここで実行用の関数に変える。
--
-- 部品 = {
--   doc     1行の説明
--   params  { 引数名 = { type=..., ... } }。type: int / bool / enum / side / slotcol / slotrow / region / marks / card
--           better="up"|"down": 大きい(true)方が使う側に得/損（上位互換の検査用）。default がなければ必須
--   gain    (p) -> 1 使う側に得 / -1 使う側の代償 / 0 場面による
--   risky   (p) -> true なら実行が「使えない(-1)」を返すことがある
--   sure    (p, ctx) -> true なら、対象が合法なら必ず盤か状態が変わる（試し打ちを省ける）
--   build   (p, ctx) -> run(s, me, t1, t2): 1 変化した / 0 変化なし / -1 このアイテムは使えない
-- }
-- ctx.kinds[i] = 対象iの種類（"cell" "column" "row" "side" "hand" "used"）
local Board = require("./Board")
local Moves = require("./Moves")
local Rng = require("./Rng")

local band, bor, bnot = bit32.band, bit32.bor, bit32.bnot
local lshift, rshift, btest, countrz = bit32.lshift, bit32.rshift, bit32.btest, bit32.countrz
local COL, ROW, FIELD, NEAR = Board.COL, Board.ROW, Board.FIELD, Board.NEAR
local settle, clear, permute, hasLine, popcount = Board.settle, Board.clear, Board.permute, Board.hasLine, Board.popcount
local drop, openCols, freeCols, winningCols, restrict =
	Moves.drop, Moves.openCols, Moves.freeCols, Moves.winningCols, Moves.restrict

local Effects = {}
local ops: { [string]: any } = {}
Effects.ops = ops

----------------------------------------------------------------
-- 共通の道具

local WHO = { "piece", "mine", "enemy", "stone", "wild", "colored", "empty", "notMine", "notEnemy" }
local KINDS = { me = 1, enemy = 2, stone = 3, wild = 4 }
local MARKS = { guard = 1, fix = 2, drill = 4, under = 8 }
Effects.WHO = WHO

-- who に当たるマス。mine/enemy はにじを含まない。
local function whoMask(s: any, me: number, who: string): number
	local own, foe = s.a, s.b
	if me == 2 then
		own, foe = foe, own
	end
	if who == "piece" then
		return bor(own, foe, s.stone)
	elseif who == "enemy" then
		return band(foe, bnot(own))
	elseif who == "mine" then
		return band(own, bnot(foe))
	elseif who == "stone" then
		return s.stone
	elseif who == "empty" then
		return band(FIELD, bnot(bor(own, foe, s.stone)))
	elseif who == "wild" then
		return band(own, foe)
	elseif who == "colored" then
		return bor(own, foe)
	elseif who == "notMine" then
		return bor(band(foe, bnot(own)), s.stone)
	end
	return bor(band(own, bnot(foe)), s.stone)
end
Effects.whoMask = whoMask

-- mask から n 個だけ無作為に残す。
local function pickRandom(s: any, mask: number, n: number): number
	local left, out = popcount(mask), 0
	if left <= n then
		return mask
	end
	local x = s.rng
	for _ = 1, n do
		x = Rng.next(x)
		local m = mask
		for _ = 1, x % left do
			m = band(m, m - 1)
		end
		local bit = band(m, bnot(m) + 1)
		out = bor(out, bit)
		mask = band(mask, bnot(bit))
		left -= 1
	end
	s.rng = x
	return out
end

-- 対象に頼らない範囲
local STATIC = {
	all = FIELD,
	corners = bor(1, lshift(1, 4), lshift(1, 24), lshift(1, 28)),
	center = lshift(1, 14),
	centerBox = NEAR.box[15],
	edge = band(FIELD, bnot(NEAR.box[15])),
	bottomRow = ROW[1],
	topRow = ROW[5],
	middleCol = COL[3],
	sideCols = bor(COL[1], COL[5]),
	diagonals = bor(NEAR.xshape[15], 1, lshift(1, 4), lshift(1, 24), lshift(1, 28)),
}

-- 範囲の名前 → fn(s, t1, t2) -> マスク。知らない名前なら nil。
--   対象に頼らないもの: STATIC の名前、"row1".."row5"、"col1".."col5"、"tops"（各列の一番上のコマ）
--   対象がマス: "t1" と "t1.cross" など（NEAR の名前）
--   対象が列:   "t1"（列全体）"t1.bottom" "t1.top"   対象が段: "t1"
--   "both" = t1 と t2 のマス
function Effects.region(name: string, kinds: { string }): ((any, number, number) -> number)?
	if STATIC[name] then
		local m = STATIC[name]
		return function()
			return m
		end
	end
	local axis, num = string.match(name, "^(%l%l%l)([1-5])$")
	if axis == "row" or axis == "col" then
		local m = (if axis == "row" then ROW else COL)[tonumber(num) :: number]
		return function()
			return m
		end
	end
	if name == "tops" then
		return function(s)
			local occ, m = bor(s.a, s.b, s.stone), 0
			for c = 1, 5 do
				local col = band(occ, COL[c])
				if col ~= 0 then
					m = bor(m, lshift(1, 31 - bit32.countlz(col)))
				end
			end
			return m
		end
	end
	if name == "both" and kinds[1] == "cell" and kinds[2] == "cell" then
		return function(_, t1, t2)
			return bor(lshift(1, t1), lshift(1, t2))
		end
	end
	local which, shape = string.match(name, "^t([12])%.?(%a*)$")
	if not which then
		return nil
	end
	local second = which == "2"
	local kind = kinds[if second then 2 else 1]
	if kind == "cell" then
		local list = NEAR[if shape == "" then "self" else shape]
		if not list then
			return nil
		end
		if second then
			return function(_, _, t2)
				return list[t2 + 1]
			end
		end
		return function(_, t1)
			return list[t1 + 1]
		end
	elseif kind == "column" or kind == "row" then
		local list = if kind == "column" then COL else ROW
		if shape == "" then
			return function(_, t1, t2)
				return list[if second then t2 else t1]
			end
		elseif kind == "column" and shape == "bottom" then
			return function(_, t1, t2)
				return lshift(1, ((if second then t2 else t1) - 1) * 6)
			end
		elseif kind == "column" and shape == "top" then
			return function(s, t1, t2)
				local col = band(bor(s.a, s.b, s.stone), COL[if second then t2 else t1])
				return if col == 0 then 0 else lshift(1, 31 - bit32.countlz(col))
			end
		end
	end
	return nil
end

-- "t1" / "t2" / 数 を値に変える関数
local function value(v: any): (number, number) -> number
	if v == "t1" then
		return function(t1)
			return t1
		end
	elseif v == "t2" then
		return function(_, t2)
			return t2
		end
	end
	return function()
		return v
	end
end

local function side(v: any): (number, number) -> number
	return value(if v == "left" then 1 elseif v == "right" then 2 else v)
end

local function marksOf(p: any): number
	local m = 0
	for _, name in p.marks or {} do
		m += MARKS[name]
	end
	if p.boom then
		m += 16
	end
	return m
end

local function other(p: number): number
	return 3 - p
end

-- 手札と山（配列は共有しているので、変えるときは必ず複製する）
local HAND, DECK, DN, USED, REV = { "hand1", "hand2" }, { "deck1", "deck2" }, { "dn1", "dn2" }, { "used1", "used2" }, { "rev1", "rev2" }
local STATUS, TRAP, WARD = { "st1", "st2" }, { "tr1", "tr2" }, { "w1", "w2" }

local function push(s: any, key: string, card: number)
	local list = table.clone(s[key])
	table.insert(list, card)
	s[key] = list
end

-- 手札の i 番目を抜く。相手に知られていた記録からも消す。
local function takeAt(s: any, p: number, i: number): number
	local hand = table.clone(s[HAND[p]])
	local card = table.remove(hand, i) :: number
	s[HAND[p]] = hand
	local at = table.find(s[REV[p]], card)
	if at then
		local rev = table.clone(s[REV[p]])
		table.remove(rev, at)
		s[REV[p]] = rev
	end
	return card
end

local function randomIndex(s: any, n: number): number
	s.rng = Rng.next(s.rng)
	return s.rng % n + 1
end

local function drawCards(s: any, p: number, n: number): number
	local dn = s[DN[p]]
	n = math.min(n, dn)
	if n <= 0 then
		return 0
	end
	local hand, deck = table.clone(s[HAND[p]]), s[DECK[p]]
	for i = 0, n - 1 do
		table.insert(hand, deck[dn - i])
	end
	s[HAND[p]] = hand
	s[DN[p]] = dn - n
	return 1
end

-- Engine も使う
Effects.push, Effects.takeAt, Effects.drawCards = push, takeAt, drawCards

local function whoIs(p: any, me: number): number
	return if p.who == "me" then me else other(me)
end

----------------------------------------------------------------
-- 引数の型の略記

local REGION = { type = "region", better = "up" }
local CELLS = { type = "enum", values = WHO, default = "piece" }
local RANDOM = { type = "int", min = 1, max = 5, default = false, better = "up" }
local PIERCE = { type = "bool", default = false, better = "up" }
local PLAYER = { type = "enum", values = { "me", "enemy" }, default = "enemy" }
local TURNS = { type = "int", min = 1, max = 3, default = 1, better = "up" }
local function count(max: number)
	return { type = "int", min = 1, max = max, default = 1, better = "up" }
end
local COLUMN = { type = "slotcol" }
local LINE = { type = "slotrow" }
local SIDE = { type = "side" }

local function gainByOwner(p: any): number
	return if p.who == "enemy" then 1 elseif p.who == "mine" then -1 else 0
end
local function gainHarm(p: any): number
	return if p.who == "enemy" then 1 else -1
end
local function gainHelp(p: any): number
	return if p.who == "me" then 1 else -1
end
local function good(): number
	return 1
end
local function mixed(): number
	return 0
end

-- p.at / p.who / p.random / p.pierce から選ぶマス。守られたマスは pierce でなければ外す。
-- can(s, me) は効果で変化するマス。無作為に選ぶときはこの中から選ぶ（変化の有無が目によって変わらないように）。
local function selector(p: any, ctx: any, protect: boolean, can: ((any, number) -> number)?): (any, number, number, number) -> number
	local region = Effects.region(p.at, ctx.kinds) :: any
	local who, random = p.who, p.random
	local spare = protect and not p.pierce
	return function(s, me, t1, t2)
		local m = band(region(s, t1, t2), whoMask(s, me, who))
		if spare then
			m = band(m, bnot(s.guard))
		end
		if random and can then
			m = band(m, can(s, me))
		end
		if random and m ~= 0 then
			m = pickRandom(s, m, random)
		end
		return m
	end
end

-- 対象1つだけを狙い、その対象の条件が who より狭い/同じなら、必ず当たる
local function hitsTarget(p: any, ctx: any): boolean
	return p.at == "t1" and ctx.kinds[1] == "cell" and (p.who == ctx.targets[1].who or p.who == "piece" and ctx.targets[1].who ~= "empty")
end

----------------------------------------------------------------
-- コマを置く

ops.place = {
	doc = "列にコマや石を落とす",
	params = {
		col = COLUMN,
		as = { type = "enum", values = { "me", "enemy", "stone", "wild" }, default = "me" },
		marks = { type = "marks", values = { "guard", "fix", "drill", "under" }, default = false },
		timer = { type = "int", min = 1, max = 3, default = false },
		boom = { type = "bool", default = false },
		noWin = { type = "bool", default = false, better = "down" },
	},
	gain = function(p)
		return if p.as == "enemy" then -1 elseif p.as == "stone" or p.timer then 0 else 1
	end,
	risky = function()
		return true
	end,
	sure = function(p, ctx)
		return p.col == "t1" and ctx.first and ctx.targets[1].who == "open" and not p.noWin
	end,
	build = function(p)
		local col, kind, marks, timer, noWin = value(p.col), KINDS[p.as], marksOf(p), p.timer or 0, p.noWin
		return function(s, me, t1, t2)
			local c = col(t1, t2)
			if not btest(openCols(s, me), lshift(1, c - 1)) or not drop(s, me, c, kind, marks, timer) then
				return -1
			end
			if noWin and hasLine(if me == 1 then s.a else s.b) then
				return -1
			end
			return 1
		end
	end,
}

ops.rain = {
	doc = "無作為に選んだ別々の n 列に、コマや石を1個ずつ落とす（空きが少なければその分だけ）",
	params = {
		n = { type = "int", min = 1, max = 5, better = "up" },
		as = ops.place.params.as,
		marks = ops.place.params.marks,
		timer = ops.place.params.timer,
		boom = ops.place.params.boom,
		noWin = ops.place.params.noWin,
	},
	gain = ops.place.gain,
	build = function(p)
		local n, kind, marks, timer, noWin = p.n, KINDS[p.as], marksOf(p), p.timer or 0, p.noWin
		return function(s, me)
			local left, done = openCols(s, me), 0
			for _ = 1, n do
				local cols = left
				if noWin then
					cols = band(cols, bnot(winningCols(s, me, cols)))
				end
				if cols == 0 then
					break
				end
				local bit = pickRandom(s, cols, 1)
				left = band(left, bnot(bit))
				drop(s, me, countrz(bit) + 1, kind, marks, timer)
				done = 1
			end
			return done
		end
	end,
}

ops.float = {
	doc = "空いたマス t1 に、落ちずに浮いたままのコマや石を置く（わなや封鎖は関係ない）",
	params = {
		as = ops.place.params.as,
		guard = { type = "bool", default = false, better = "up" },
		noWin = ops.place.params.noWin,
	},
	gain = ops.place.gain,
	risky = function(p)
		return p.noWin
	end,
	needs = { "cell" },
	build = function(p)
		local as, guard, noWin = p.as, p.guard, p.noWin
		return function(s, me, t1)
			local bit = lshift(1, t1)
			if btest(bor(s.a, s.b, s.stone), bit) then
				return 0
			end
			if as == "stone" then
				s.stone = bor(s.stone, bit)
			else
				if as == "wild" or (as == "me") == (me == 1) then
					s.a = bor(s.a, bit)
				end
				if as == "wild" or (as == "me") ~= (me == 1) then
					s.b = bor(s.b, bit)
				end
			end
			s.fix = bor(s.fix, bit)
			if guard then
				s.guard = bor(s.guard, bit)
			end
			return if noWin and hasLine(if me == 1 then s.a else s.b) then -1 else 1
		end
	end,
}

ops.empower = {
	doc = "この手番で続けて置くコマを特別にする（消費しないアイテム用。使ったら必ず置く）",
	params = {
		marks = { type = "marks", values = { "guard", "fix", "drill", "under" }, default = false },
		wild = { type = "bool", default = false },
		boom = { type = "bool", default = false },
	},
	gain = good,
	risky = function()
		return true
	end,
	build = function(p)
		local bits = marksOf(p) + (if p.wild then 32 else 0)
		return function(s)
			if freeCols(s) == 0 or band(s.buff, bits) == bits then
				return -1
			end
			s.buff = bor(s.buff, bits)
			return 1
		end
	end,
}

----------------------------------------------------------------
-- コマを変える

ops.remove = {
	doc = "範囲のコマや石を消し、上のコマを落とす（お守りつきは残る）",
	params = { at = REGION, who = CELLS, random = RANDOM, pierce = PIERCE },
	gain = gainByOwner,
	sure = hitsTarget,
	build = function(p, ctx)
		local pick = selector(p, ctx, true)
		return function(s, me, t1, t2)
			local m = pick(s, me, t1, t2)
			if m == 0 then
				return 0
			end
			clear(s, m)
			settle(s)
			return 1
		end
	end,
}

ops.recolor = {
	doc = "範囲のコマや石を別の色（me/enemy/stone/wild）に変える。swap は敵味方を入れ替える",
	params = {
		at = REGION,
		who = CELLS,
		to = { type = "enum", values = { "me", "enemy", "stone", "wild", "swap" } },
		random = RANDOM,
		pierce = PIERCE,
	},
	gain = function(p)
		if p.to == "me" then
			return if p.who == "mine" then 0 else 1
		elseif p.to == "enemy" then
			return -1
		end
		return if p.to == "swap" then 0 else gainByOwner(p)
	end,
	sure = function(p, ctx)
		return (p.to == "me" or p.to == "stone") and hitsTarget(p, ctx) and ctx.targets[1].who == "enemy"
	end,
	build = function(p, ctx)
		local to = p.to
		local pick = selector(p, ctx, true, function(s, me)
			local a, b, stone = s.a, s.b, s.stone
			if to == "swap" then
				return bit32.bxor(a, b)
			elseif to == "stone" then
				return bor(a, b)
			elseif to == "wild" then
				return bor(bit32.bxor(a, b), stone)
			end
			local own, foe = a, b
			if (to == "me") ~= (me == 1) then
				own, foe = b, a
			end
			return bor(stone, foe, band(own, foe))
		end)
		return function(s, me, t1, t2)
			local m = band(pick(s, me, t1, t2), bor(s.a, s.b, s.stone))
			if m == 0 then
				return 0
			end
			local a, b, stone, keep = s.a, s.b, s.stone, bnot(m)
			if to == "swap" then
				s.a, s.b = bor(band(a, keep), band(b, m)), bor(band(b, keep), band(a, m))
			else
				local toA = to == "wild" or to ~= "stone" and (to == "me") == (me == 1)
				local toB = to == "wild" or to ~= "stone" and (to == "me") ~= (me == 1)
				s.a = if toA then bor(a, m) else band(a, keep)
				s.b = if toB then bor(b, m) else band(b, keep)
				s.stone = if to == "stone" then bor(stone, m) else band(stone, keep)
			end
			return if s.a ~= a or s.b ~= b or s.stone ~= stone then 1 else 0
		end
	end,
}

ops.mark = {
	doc = "範囲のコマに印を付ける。guard=消去・色替えされない、fix=落ちない",
	params = {
		at = REGION,
		who = CELLS,
		mark = { type = "enum", values = { "guard", "fix" } },
		random = RANDOM,
	},
	gain = function(p)
		return if p.mark == "guard" then -gainByOwner(p) else 0
	end,
	build = function(p, ctx)
		local key = p.mark
		local pick = selector(p, ctx, false, function(s)
			return band(bor(s.a, s.b, s.stone), bnot(s[key]))
		end)
		return function(s, me, t1, t2)
			local m = band(pick(s, me, t1, t2), bor(s.a, s.b, s.stone))
			local new = bor(s[key], m)
			if new == s[key] then
				return 0
			end
			s[key] = new
			return 1
		end
	end,
}

ops.unmark = {
	doc = "範囲の印（guard/fix/timer/any）をはがす。支えを失ったコマは落ちる",
	params = {
		at = REGION,
		who = CELLS,
		mark = { type = "enum", values = { "guard", "fix", "timer", "any" }, default = "any" },
	},
	gain = function(p)
		return if p.mark == "guard" then gainByOwner(p) else 0
	end,
	build = function(p, ctx)
		local pick, mark = selector(p, ctx, false), p.mark
		return function(s, me, t1, t2)
			local keep = bnot(pick(s, me, t1, t2))
			local changed = 0
			if (mark == "guard" or mark == "any") and band(s.guard, keep) ~= s.guard then
				s.guard = band(s.guard, keep)
				changed = 1
			end
			if (mark == "timer" or mark == "any") and band(bor(s.t0, s.t1), bnot(keep)) ~= 0 then
				s.t0, s.t1, s.boom = band(s.t0, keep), band(s.t1, keep), band(s.boom, keep)
				changed = 1
			end
			if (mark == "fix" or mark == "any") and band(s.fix, keep) ~= s.fix then
				s.fix = band(s.fix, keep)
				settle(s)
				changed = 1
			end
			return changed
		end
	end,
}

ops.fuse = {
	doc = "範囲のコマに時限を付ける。turns 手番（両者で数える）が終わると消える。boom なら上下左右も巻き込む",
	params = {
		at = REGION,
		who = CELLS,
		turns = { type = "int", min = 1, max = 3 },
		boom = { type = "bool", default = false },
		random = RANDOM,
	},
	gain = function(p)
		return if p.boom then 0 else gainByOwner(p)
	end,
	build = function(p, ctx)
		local turns, boom = p.turns, p.boom
		local pick = selector(p, ctx, true, function(s)
			return band(bor(s.a, s.b, s.stone), bnot(bor(s.t0, s.t1)))
		end)
		return function(s, me, t1, t2)
			-- すでに時限つきのコマは変えない
			local m = band(pick(s, me, t1, t2), bor(s.a, s.b, s.stone), bnot(bor(s.t0, s.t1)))
			if m == 0 then
				return 0
			end
			if btest(turns, 1) then
				s.t0 = bor(s.t0, m)
			end
			if btest(turns, 2) then
				s.t1 = bor(s.t1, m)
			end
			if boom then
				s.boom = bor(s.boom, m)
			end
			return 1
		end
	end,
}

----------------------------------------------------------------
-- 盤を動かす（印はコマと一緒に動く。動かした後に落とす）

local makePerm = Board.makePerm
local ROTATE = {
	makePerm(function(c, r) -- 左（反時計回り）
		return 6 - r, c
	end),
	makePerm(function(c, r) -- 右（時計回り）
		return r, 6 - c
	end),
}
local MIRROR = makePerm(function(c, r)
	return 6 - c, r
end)
local UPSIDE = makePerm(function(c, r)
	return c, 6 - r
end)
local SHIFT, PUSH, SWAPCOL, SWAPROW = { {}, {} }, { {}, {} }, {}, {}
for i = 1, 5 do
	for d = 1, 2 do
		local step = if d == 1 then -1 else 1
		SHIFT[d][i] = makePerm(function(c, r)
			return if r == i then (c - 1 + step) % 5 + 1 else c, r
		end)
		PUSH[d][i] = makePerm(function(c, r)
			if r ~= i then
				return c, r
			end
			local c2 = c + step
			return if c2 >= 1 and c2 <= 5 then c2 else nil, r
		end)
	end
	SWAPCOL[i], SWAPROW[i] = {}, {}
	for j = 1, 5 do
		SWAPCOL[i][j] = makePerm(function(c, r)
			return if c == i then j elseif c == j then i else c, r
		end)
		SWAPROW[i][j] = makePerm(function(c, r)
			return c, if r == i then j elseif r == j then i else r
		end)
	end
end

local function permOp(doc: string, params: any, perm: (any) -> (any, number, number) -> any, extra: any?)
	local def = {
		doc = doc,
		params = params,
		gain = mixed,
		build = function(p)
			local get = perm(p)
			return function(s, _, t1, t2)
				local t = get(s, t1, t2)
				return if not t then -1 elseif permute(s, t) then 1 else 0
			end
		end,
	}
	for k, v in extra or {} do
		def[k] = v
	end
	return def
end

ops.shiftRow = permOp(
	"1段を横に1マスずらす。wrap=false なら端のコマは盤から落ちて消える",
	{ row = LINE, side = SIDE, wrap = { type = "bool", default = true } },
	function(p)
		local row, dir, wrap = value(p.row), side(p.side), p.wrap
		return function(s, t1, t2)
			local r, d = row(t1, t2), dir(t1, t2)
			if wrap then
				return SHIFT[d][r]
			end
			-- お守りつきのコマは押し出せない
			local last = band(ROW[r], COL[if d == 1 then 1 else 5])
			return if btest(s.guard, last) then nil else PUSH[d][r]
		end
	end,
	{
		risky = function(p)
			return not p.wrap
		end,
	}
)
ops.rotate = permOp("盤を90度回して落とす", { side = SIDE }, function(p)
	local dir = side(p.side)
	return function(_, t1, t2)
		return ROTATE[dir(t1, t2)]
	end
end)
ops.mirror = permOp("盤を左右反対にする", {}, function()
	return function()
		return MIRROR
	end
end)
ops.upsideDown = permOp("盤を上下ひっくり返して落とす", {}, function()
	return function()
		return UPSIDE
	end
end)
ops.swapColumns = permOp("2つの列を入れ替える", { a = COLUMN, b = COLUMN }, function(p)
	local a, b = value(p.a), value(p.b)
	return function(_, t1, t2)
		return SWAPCOL[a(t1, t2)][b(t1, t2)]
	end
end)
ops.swapRows = permOp("2つの段を入れ替えて落とす", { a = LINE, b = LINE }, function(p)
	local a, b = value(p.a), value(p.b)
	return function(_, t1, t2)
		return SWAPROW[a(t1, t2)][b(t1, t2)]
	end
end)

local function identity(): { number }
	local t = table.create(30, 0)
	for i = 1, 30 do
		t[i] = i - 1
	end
	return t
end

ops.swapCells = permOp("マス t1 と t2 の中身を入れ替えて落とす", {}, function()
	return function(_, t1, t2)
		local t = identity()
		t[t1 + 1], t[t2 + 1] = t2, t1
		return t
	end
end, { needs = { "cell", "cell" } })

ops.cycleColumn = permOp(
	"列の中身を回す。up=一番下のコマを一番上へ、down=一番上のコマを一番下へ",
	{ col = COLUMN, dir = { type = "enum", values = { "up", "down" } } },
	function(p)
		local col, up = value(p.col), p.dir == "up"
		return function(s, t1, t2)
			local c = col(t1, t2)
			local base = (c - 1) * 6
			local inCol = band(rshift(bor(s.a, s.b, s.stone), base), 31)
			local h = 32 - bit32.countlz(inCol) -- 積まれた高さ
			local t = identity()
			for i = 0, h - 1 do
				t[base + i + 1] = base + (i + (if up then h - 1 else 1)) % h
			end
			return t
		end
	end
)

ops.reverseColumn = permOp("列の積まれた順を上下逆にする", { col = COLUMN }, function(p)
	local col = value(p.col)
	return function(s, t1, t2)
		local base = (col(t1, t2) - 1) * 6
		local h = 32 - bit32.countlz(band(rshift(bor(s.a, s.b, s.stone), base), 31))
		local t = identity()
		for i = 0, h - 1 do
			t[base + i + 1] = base + h - 1 - i
		end
		return t
	end
end)

ops.shuffle = {
	doc = "範囲のコマと石の位置を、無作為に入れ替える",
	params = { at = { type = "region" }, who = CELLS },
	gain = mixed,
	build = function(p, ctx)
		local pick = selector(p, ctx, false)
		return function(s, me, t1, t2)
			local m = band(pick(s, me, t1, t2), bor(s.a, s.b, s.stone))
			local cells = {}
			while m ~= 0 do
				table.insert(cells, countrz(m))
				m = band(m, m - 1)
			end
			if #cells < 2 then
				return 0
			end
			local to = table.clone(cells)
			s.rng = Rng.shuffle(to, s.rng)
			local t = identity()
			for i, c in cells do
				t[c + 1] = to[i]
			end
			permute(s, t)
			return 1 -- 偶然同じ形になっても「使えた」とみなす（結果を事前に漏らさない）
		end
	end,
}

ops.moveTop = {
	doc = "列 from の一番上のコマを、列 to の上へ移す（印も一緒に動く。落ちない印は外れる）",
	params = { from = COLUMN, to = COLUMN, who = CELLS },
	gain = mixed,
	risky = function()
		return true
	end,
	build = function(p)
		local from, to, who = value(p.from), value(p.to), p.who
		return function(s, me, t1, t2)
			local occ = bor(s.a, s.b, s.stone)
			local col, dest = band(occ, COL[from(t1, t2)]), to(t1, t2)
			if col == 0 or from(t1, t2) == dest then
				return -1
			end
			local src = 31 - bit32.countlz(col)
			local land = Board.landing(occ, dest)
			if land == 0 or not btest(whoMask(s, me, who), lshift(1, src)) then
				return -1
			end
			s.fix = band(s.fix, bnot(lshift(1, src)))
			local t = identity()
			t[src + 1] = countrz(land)
			permute(s, t)
			return 1
		end
	end,
}

----------------------------------------------------------------
-- 手番の制限。相手には次の手番から、自分には次の自分の手番から（now=true なら今の手番から）効く

local function restrictOp(doc: string, flag: number)
	return {
		doc = doc,
		params = { who = PLAYER, turns = TURNS, now = { type = "bool", default = false } },
		gain = gainHarm,
		build = function(p)
			local first = if p.who == "me" and not p.now then 1 else 0
			return function(s, me)
				local who, changed = whoIs(p, me), 0
				for i = first, math.min(2, first + p.turns - 1) do
					if restrict(s, who, flag, i) then
						changed = 1
					end
				end
				return changed
			end
		end,
	}
end

ops.banItem = restrictOp("アイテムを使えなくする", Moves.NO_ITEM)
ops.banDraw = restrictOp("山から引く行動をできなくする", Moves.NO_DRAW)
ops.banWin = restrictOp("自分の4目を完成させる行動をできなくする", Moves.NO_WIN)
ops.skip = restrictOp("手番を休みにする", Moves.SKIP)
ops.petrify = restrictOp("置くコマが石になる（お守りつきは無事）", Moves.PETRIFY)

ops.block = {
	doc = "列に置けなくする。only=true ならその列以外すべて。置ける列が0になる手番には効かない",
	params = {
		who = PLAYER,
		cols = { type = "slotcol", extra = { "both", "edges", "middle" } },
		only = { type = "bool", default = false },
		turns = TURNS,
	},
	gain = gainHarm,
	build = function(p)
		local first = if p.who == "me" then 1 else 0
		local col = value(p.cols)
		return function(s, me, t1, t2)
			local mask
			if p.cols == "both" then
				mask = bor(lshift(1, t1 - 1), lshift(1, t2 - 1))
			elseif p.cols == "edges" then
				mask = 17
			elseif p.cols == "middle" then
				mask = 4
			else
				mask = lshift(1, col(t1, t2) - 1)
			end
			if p.only then
				mask = 31 - mask
			end
			local who, changed = whoIs(p, me), 0
			for i = first, math.min(2, first + p.turns - 1) do
				if restrict(s, who, mask, i) then
					changed = 1
				end
			end
			return changed
		end
	end,
}

ops.trap = {
	doc = "列にわなを置く（両者に見える）。相手が次にその列へコマを置くと、石になる/消える/こちらの色になる",
	params = {
		col = COLUMN,
		kind = { type = "enum", values = { "stone", "vanish", "steal" } },
		who = PLAYER,
	},
	gain = gainHarm,
	build = function(p)
		local col = value(p.col)
		local base = if p.kind == "stone" then 0 elseif p.kind == "vanish" then 5 else 10
		return function(s, me, t1, t2)
			local key = TRAP[whoIs(p, me)]
			local c = col(t1, t2) - 1
			-- 1列に1つ。新しいわなで上書きする
			local new = bor(band(s[key], bnot(lshift(0x421, c))), lshift(1, base + c))
			if new == s[key] then
				return 0
			end
			s[key] = new
			return 1
		end
	end,
}

ops.ward = {
	doc = "次に相手が使うアイテムを1回だけ無効にする（カードはなくなる。重ねがけはできない）",
	params = {},
	gain = good,
	build = function()
		return function(s, me)
			local key = WARD[me]
			if s[key] ~= 0 then
				return 0
			end
			s[key] = 1
			return 1
		end
	end,
}

ops.cleanse = {
	doc = "自分にかかった制限とわなをすべて消す",
	params = {},
	gain = good,
	build = function()
		return function(s, me)
			local st, tr = STATUS[me], TRAP[me]
			if s[st] == 0 and s[tr] == 0 then
				return 0
			end
			s[st], s[tr] = 0, 0
			return 1
		end
	end,
}

----------------------------------------------------------------
-- 手札と山

ops.draw = {
	doc = "山から n 枚引く。only=free/turn なら、手番を消費しない/するアイテムを探して引く",
	params = {
		who = { type = "enum", values = { "me", "enemy" }, default = "me" },
		n = count(5),
		only = { type = "enum", values = { "free", "turn" }, default = false },
	},
	gain = gainHelp,
	build = function(p)
		local n, only = p.n, p.only
		return function(s, me)
			local who = whoIs(p, me)
			if not only then
				return drawCards(s, who, n)
			end
			local got = 0
			for _ = 1, n do
				local deck, dn = s[DECK[who]], s[DN[who]]
				for i = dn, 1, -1 do
					if s.set.items[deck[i]].free == (only == "free") then
						local rest = table.move(deck, 1, dn, 1, table.create(dn))
						push(s, HAND[who], table.remove(rest, i) :: number)
						s[DECK[who]], s[DN[who]] = rest, dn - 1
						got = 1
						break
					end
				end
			end
			return got
		end
	end,
}

ops.discard = {
	doc = "手札を捨てる。card=t1 なら選んだ自分の手札、省略なら無作為に n 枚",
	params = { who = PLAYER, n = count(5), card = { type = "card", kind = "hand", default = false } },
	gain = gainHarm,
	build = function(p)
		local n, card = p.n, p.card and value(p.card)
		return function(s, me, t1, t2)
			local who = whoIs(p, me)
			if card then
				local at = table.find(s[HAND[who]], card(t1, t2))
				if not at then
					return -1
				end
				push(s, USED[who], takeAt(s, who, at))
				return 1
			end
			local changed = 0
			for _ = 1, math.min(n, #s[HAND[who]]) do
				push(s, USED[who], takeAt(s, who, randomIndex(s, #s[HAND[who]])))
				changed = 1
			end
			return changed
		end
	end,
	risky = function(p)
		return p.card ~= false
	end,
}

ops.steal = {
	doc = "相手の手札を無作為に n 枚もらう",
	params = { n = count(3) },
	gain = good,
	build = function(p)
		return function(s, me)
			local foe, changed = other(me), 0
			for _ = 1, math.min(p.n, #s[HAND[foe]]) do
				local card = takeAt(s, foe, randomIndex(s, #s[HAND[foe]]))
				push(s, HAND[me], card)
				push(s, REV[me], card)
				changed = 1
			end
			return changed
		end
	end,
}

ops.putBack = {
	doc = "手札を無作為に n 枚、山の一番下に戻す",
	params = { who = PLAYER, n = count(5) },
	gain = gainHarm,
	build = function(p)
		return function(s, me)
			local who, changed = whoIs(p, me), 0
			for _ = 1, math.min(p.n, #s[HAND[who]]) do
				local card = takeAt(s, who, randomIndex(s, #s[HAND[who]]))
				local dn = s[DN[who]]
				local deck = table.move(s[DECK[who]], 1, dn, 2, table.create(dn + 1))
				deck[1] = card
				s[DECK[who]], s[DN[who]] = deck, dn + 1
				changed = 1
			end
			return changed
		end
	end,
}

ops.recover = {
	doc = "使い終わった自分のカードを手札に戻す。card=t1 なら選ぶ、省略なら最後の1枚（recover/copy は戻せない）",
	params = { card = { type = "card", kind = "used", default = false } },
	gain = good,
	loops = true,
	build = function(p)
		local card = p.card and value(p.card)
		return function(s, me, t1, t2)
			local used = s[USED[me]]
			for i = #used, 1, -1 do
				local c = used[i]
				if not s.set.items[c].loops and (not card or card(t1, t2) == c) then
					local rest = table.clone(used)
					table.remove(rest, i)
					s[USED[me]] = rest
					push(s, HAND[me], c)
					push(s, REV[me], c)
					return 1
				end
			end
			return 0
		end
	end,
}

ops.copy = {
	doc = "選んだ自分の手札（対象 hand）と同じカードを1枚増やす（recover/copy は増やせない）",
	params = { card = { type = "card", kind = "hand" } },
	gain = good,
	loops = true,
	build = function(p)
		local card = value(p.card)
		return function(s, me, t1, t2)
			local c = card(t1, t2)
			if s.set.items[c].loops or not table.find(s[HAND[me]], c) then
				return 0
			end
			push(s, HAND[me], c)
			return 1
		end
	end,
}

ops.mulligan = {
	doc = "手札を全部山に戻して切り、同じ枚数を引き直す（bonus 枚多く引く）",
	params = { who = { type = "enum", values = { "me", "enemy" }, default = "me" }, bonus = { type = "int", min = -3, max = 3, default = 0 } },
	gain = mixed,
	build = function(p)
		return function(s, me)
			local who = whoIs(p, me)
			local hand, dn = s[HAND[who]], s[DN[who]]
			if #hand == 0 or (dn == 0 and p.bonus >= 0) then
				return 0
			end
			local deck = table.move(s[DECK[who]], 1, dn, 1, table.create(dn + #hand))
			table.move(hand, 1, #hand, dn + 1, deck)
			s.rng = Rng.shuffle(deck, s.rng)
			s[DECK[who]], s[DN[who]] = deck, #deck
			s[HAND[who]], s[REV[who]] = {}, {}
			drawCards(s, who, #hand + p.bonus)
			return 1
		end
	end,
}

ops.reveal = {
	doc = "相手の今の手札を見る（見たカードは、使われるまで見えたまま）",
	params = {},
	gain = good,
	build = function()
		return function(s, me)
			local foe = other(me)
			if #s[REV[foe]] >= #s[HAND[foe]] then
				return 0
			end
			s[REV[foe]] = s[HAND[foe]]
			return 1
		end
	end,
}

ops.swapHands = {
	doc = "お互いの手札を丸ごと交換する",
	params = {},
	gain = mixed,
	build = function()
		return function(s)
			if #s.hand1 + #s.hand2 == 0 then
				return 0
			end
			s.hand1, s.hand2 = s.hand2, s.hand1
			s.rev1, s.rev2 = s.hand1, s.hand2
			return 1
		end
	end,
}

----------------------------------------------------------------
-- 条件。効果に when を付けると、満たすときだけ起きる。アイテムに付けると、満たすときだけ使える。
-- when = { cond = "名前", n = 数?, no = true? }（no は反対の条件）

local conds: { [string]: (any, number, number) -> boolean } = {
	-- 自分のコマの数が相手より n 個以上少ない（n省略=1）
	piecesLess = function(s, me, n)
		return popcount(whoMask(s, me, "enemy")) - popcount(whoMask(s, me, "mine")) >= n
	end,
	-- 自分の手札が相手より n 枚以上少ない
	handLess = function(s, me, n)
		return #s[HAND[other(me)]] - #s[HAND[me]] >= n
	end,
	-- 自分の手札が n 枚以下（使ったカードは数えない）
	handAtMost = function(s, me, n)
		return #s[HAND[me]] <= n
	end,
	-- 盤のコマと石が n 個以上
	boardAtLeast = function(s, _, n)
		return popcount(bor(s.a, s.b, s.stone)) >= n
	end,
	-- 相手が次に普通に置くだけで4目になる
	enemyThreat = function(s, me)
		local foe = other(me)
		return winningCols(s, foe, openCols(s, foe)) ~= 0
	end,
	-- 始まってから n 手番目以降（両者で数える）
	turnAtLeast = function(s, _, n)
		return s.turn >= n
	end,
}
Effects.conds = conds

function Effects.condition(when: any): (any, number) -> boolean
	local fn, n, want = conds[when.cond], when.n or 1, not when.no
	return function(s, me)
		return fn(s, me, n) == want
	end
end

return Effects
