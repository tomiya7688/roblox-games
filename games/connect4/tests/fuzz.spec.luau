-- 全部品を混ぜたデッキで無作為に対局し、壊れてはいけない条件を毎手確かめる。
local Board = require("../src/shared/Board")
local Deck = require("../src/shared/Deck")
local Effects = require("../src/shared/Effects")
local Engine = require("../src/shared/Engine")
local ItemSet = require("../src/shared/ItemSet")
local Rng = require("../src/shared/Rng")
local kit = require("./kit")
local lib = require("./lib")
local test, eq = lib.test, lib.eq
local item = kit.item
local band, bor, bnot = bit32.band, bit32.bor, bit32.bnot

local open, piece, hand = { { kind = "column" } }, { { kind = "cell", who = "piece" } }, { { kind = "hand" } }
local cols = { { kind = "column", who = "nonEmpty" }, { kind = "column", who = "any" } }
local defs = {
	item("a1", { { op = "place", col = "t1", timer = 2, boom = true, marks = { "under" } } }, { targets = open }),
	item("a2", { { op = "place", col = "t1", as = "wild", marks = { "guard", "drill" } } }, { targets = open }),
	item("a3", { { op = "rain", n = 3, noWin = true } }),
	item("a4", { { op = "float", guard = true } }, { targets = { { kind = "cell", who = "empty" } } }),
	item("a5", { { op = "empower", marks = { "fix", "drill" }, boom = true } }, { free = true }),
	item("b1", { { op = "remove", at = "t1.box", who = "enemy", random = 2 } }, { targets = piece }),
	item("b2", { { op = "recolor", at = "t1.sides", to = "swap" } }, { targets = piece }),
	item("b3", { { op = "mark", at = "tops", mark = "fix" }, { op = "remove", at = "bottomRow" } }),
	item("b4", { { op = "unmark", at = "all" }, { op = "ward" } }),
	item("b5", { { op = "fuse", at = "t1", turns = 3, boom = true } }, { targets = piece, free = true }),
	item("c1", { { op = "shiftRow", row = "t1", side = "t2", wrap = false } }, { targets = { { kind = "row" }, { kind = "side" } } }),
	item("c2", { { op = "rotate", side = "t1" } }, { targets = { { kind = "side" } } }),
	item("c3", { { op = "mirror" }, { op = "upsideDown" } }),
	item("c4", { { op = "swapColumns", a = "t1", b = "t2" }, { op = "swapRows", a = 1, b = 2 } }, { targets = cols }),
	item("c5", { { op = "swapCells" } }, { targets = { piece[1], piece[1] }, rel = "adjacentCells" }),
	item("d1", { { op = "cycleColumn", col = "t1", dir = "up" }, { op = "reverseColumn", col = 3 } }, { targets = open }),
	item("d2", { { op = "shuffle", at = "all" } }),
	item("d3", { { op = "moveTop", from = "t1", to = "t2" } }, { targets = cols }),
	item("d4", { { op = "block", cols = "edges", turns = 3 }, { op = "banItem" } }, { free = true }),
	item("d5", { { op = "skip" }, { op = "banWin", who = "me" }, { op = "banDraw" } }),
	item("e1", { { op = "petrify" }, { op = "trap", col = "t1", kind = "steal" } }, { targets = open }),
	item("e2", { { op = "cleanse" }, { op = "skip", who = "me" } }),
	item("e3", { { op = "draw", n = 2 }, { op = "discard", who = "me" } }, { free = true }),
	item("e4", { { op = "steal" }, { op = "putBack", n = 2 } }),
	item("e5", { { op = "recover" } }, { free = true }),
	item("f1", { { op = "copy", card = "t1" } }, { targets = hand, free = true }),
	item("f2", { { op = "mulligan", bonus = 1 }, { op = "reveal" } }),
	item("f3", { { op = "swapHands" } }),
	item("f4", { { op = "discard", who = "enemy", when = { cond = "handLess" } }, { op = "trap", col = 1, kind = "vanish" } }),
}

test("fuzz: the item list uses every primitive", function()
	local used = {}
	for _, def in defs do
		for _, e in def.effects do
			used[e.op] = true
		end
	end
	for op in Effects.ops do
		if not used[op] then
			error(`"{op}" is not covered`)
		end
	end
end)

local function invariants(s: any)
	local color = bor(s.a, s.b)
	local occ = bor(color, s.stone)
	eq(band(color, s.stone), 0)
	eq(band(occ, bnot(Board.FIELD)), 0)
	eq(band(bor(s.guard, s.fix, s.t0, s.t1), bnot(occ)), 0)
	eq(band(s.boom, bnot(bor(s.t0, s.t1))), 0)
	local t = table.clone(s)
	Board.settle(t)
	eq(t.a, s.a) -- 浮いたコマが残っていない
	eq(t.b, s.b)
	for p = 1, 2 do
		local left = table.clone(s["hand" .. p])
		for _, card in s["rev" .. p] do
			table.remove(left, assert(table.find(left, card), "rev not in hand"))
		end
	end
end

test("fuzz: 1500 games with every primitive keep the rules intact", function()
	local set, x = ItemSet.build(defs), Rng.seed(11)
	for g = 1, 1500 do
		local s: any = Engine.new(set, Deck.random(set, g * 2, 0), Deck.random(set, g * 2 + 1, 0), g)
		local steps = 0
		while s.over == 0 do
			local acts = Engine.legal(s)
			assert(#acts > 0, "no legal action")
			x = Rng.next(x)
			local before = if g % 10 == 0 then table.clone(s) else nil
			local action = acts[x % #acts + 1]
			if before then
				-- 出てきた行動はどれも実行でき、元の状態を変えない
				for _, other in acts do
					invariants(Engine.next(s, other))
				end
				for k, v in before do
					eq(s[k], v)
				end
			end
			s = Engine.next(s, action)
			invariants(s)
			steps += 1
			assert(steps < 400, "game does not end")
		end
	end
end)

return true
