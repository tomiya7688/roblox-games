-- 効果の部品を1つずつ試す。
local Board = require("../src/shared/Board")
local Effects = require("../src/shared/Effects")
local Engine = require("../src/shared/Engine")
local kit = require("./kit")
local lib = require("./lib")
local test, eq = lib.test, lib.eq
local cell, run, board = Board.cell, kit.run, kit.board
local LOW = ".....\n.....\n.....\n.....\n"
local OPEN = { targets = { { kind = "column", who = "open" } } }
local PIECE = { targets = { { kind = "cell", who = "piece" } } }

local function bit(c: number, r: number): number
	return bit32.lshift(1, cell(c, r))
end

test("place: under pushes the column up", function()
	board(run(LOW .. "2....", { { op = "place", col = "t1", marks = { "under" } } }, OPEN, 1), "..... ..... ..... 2.... 1....")
end)

test("place: drill destroys the piece below, but not a guarded one", function()
	local fx = { { op = "place", col = "t1", marks = { "drill" } } }
	board(run("..... ..... ..... 2.... o....", fx, OPEN, 1), "..... ..... ..... 1.... o....")
	board(run(LOW .. "2....", fx, OPEN, 1, nil, function(s)
		s.guard = bit(1, 1)
	end), "..... ..... ..... 1.... 2....")
end)

test("place: wild counts for both colors", function()
	local s = run(LOW .. "111.2", { { op = "place", col = "t1", as = "wild" } }, OPEN, 4)
	eq(s.over, 1)
end)

test("place: a timed piece vanishes after the given turns", function()
	local s = run("", { { op = "place", col = "t1", timer = 3 } }, OPEN, 1) or error("not legal")
	s = kit.play(s, 5)
	board(s, LOW .. "1...2")
	board(kit.play(s, 4), LOW .. "...12")
end)

test("place: a timed bomb takes its neighbors, not guarded ones", function()
	local s = run("..... ..... ..... 2.... 21...", { { op = "place", col = "t1", as = "stone", timer = 1, boom = true } }, OPEN, 2, nil, function(s)
		s.guard = bit(2, 1)
	end)
	board(s, LOW .. "21...")
end)

test("rain: drops on n different columns; noWin avoids winning ones", function()
	local s = run("", { { op = "rain", n = 5, as = "stone" } })
	board(s, LOW .. "ooooo")
	s = run(LOW .. "111..", { { op = "rain", n = 5, noWin = true } })
	eq(s.over, 0)
	eq(Board.popcount(s.a), 7)
end)

test("float: stays in the air and columns stack on it", function()
	local s = run("", { { op = "float" } }, { targets = { { kind = "cell", who = "empty" } } }, cell(3, 3))
	board(s, "..... ..... ..1.. ..... .....")
	board(kit.play(s, 3), "..... ..2.. ..1.. ..... .....")
end)

test("empower: the piece placed next gets the marks", function()
	local s = run(LOW .. "2....", { { op = "empower", marks = { "fix" }, wild = true } }, { free = true })
	eq(s.p, 1)
	s = kit.play(s, 1)
	board(s, "..... ..... ..... *.... 2....")
	eq(s.fix, bit(1, 2))
	eq(s.buff, 0)
end)

test("remove: shapes, owners and random picks", function()
	local full = "..... ..... 111.. 222.. 1o1.."
	board(run(full, { { op = "remove", at = "t1.cross" } }, PIECE, cell(2, 2)), "..... ..... ..... 1.1.. 1.1..")
	board(run(full, { { op = "remove", at = "row1", who = "stone" } }), "..... ..... 1.1.. 212.. 121..")
	local s = run(full, { { op = "remove", at = "all", who = "enemy", random = 2 } })
	eq(Board.popcount(s.b), 1)
	eq(Board.popcount(s.a), 5)
end)

test("remove: tops takes the highest piece of each column", function()
	board(run("..... ..... 1.... 22... 1o1..", { { op = "remove", at = "tops" } }), "..... ..... ..... 2.... 1o...")
end)

test("remove: guard protects unless pierce", function()
	local function guard(s: any)
		s.guard = bit(1, 1)
	end
	eq(run(LOW .. "2....", { { op = "remove", at = "t1" } }, PIECE, cell(1, 1), nil, guard), nil)
	board(run(LOW .. "2....", { { op = "remove", at = "t1", pierce = true } }, PIECE, cell(1, 1), nil, guard), LOW .. ".....")
end)

test("recolor: to stone, wild, enemy and swap", function()
	local b = LOW .. "12o.."
	local function to(what: string)
		return run(b, { { op = "recolor", at = "all", to = what } })
	end
	board(to("stone"), LOW .. "ooo..")
	board(to("wild"), LOW .. "***..")
	board(to("enemy"), LOW .. "222..")
	board(to("me"), LOW .. "111..")
	board(to("swap"), LOW .. "21o..")
end)

test("mark and unmark: dropping support makes pieces fall", function()
	local s = run("..... ..... ..... ..... 12...", { { op = "mark", at = "all", who = "mine", mark = "guard" } })
	eq(s.guard, bit(1, 1))
	s = run("..... ..... 1.... ..... .....", { { op = "unmark", at = "all", mark = "fix" } }, nil, nil, nil, function(s)
		s.fix = bit(1, 3)
	end)
	board(s, LOW .. "1....")
end)

test("fuse: removes the piece later", function()
	local s = run(LOW .. "2....", { { op = "fuse", at = "t1", turns = 2 } }, PIECE, cell(1, 1))
	board(s, LOW .. "2....")
	board(kit.play(s, 5), LOW .. "....2")
end)

test("shiftRow: without wrap the edge piece falls off, unless guarded", function()
	local fx, extra = { { op = "shiftRow", row = 1, side = "right", wrap = false } }, nil
	board(run(LOW .. "1...2", fx, extra), LOW .. ".1...")
	eq(run(LOW .. "1...2", fx, extra, nil, nil, function(s)
		s.guard = bit(5, 1)
	end), nil)
end)

test("mirror, upsideDown, swapColumns, swapRows, swapCells", function()
	local b = "..... ..... 1.... 2.... oo1.."
	board(run(b, { { op = "mirror" } }), "..... ..... ....1 ....2 ..1oo")
	board(run(b, { { op = "upsideDown" } }), "..... ..... o.... 2.... 1o1..")
	board(run(b, { { op = "swapColumns", a = 1, b = 3 } }), "..... ..... ..1.. ..2.. 1oo..")
	board(run(b, { { op = "swapRows", a = 1, b = 2 } }), "..... ..... 1.... o.... 2o1..")
	board(
		run(b, { { op = "swapCells" } }, { targets = { { kind = "cell" }, { kind = "cell" } }, rel = "adjacentCells" }, cell(1, 1), cell(1, 2)),
		"..... ..... 1.... o.... 2o1.."
	)
end)

test("cycleColumn, reverseColumn, moveTop", function()
	local b = "..... ..... 1.... 2.... o...."
	board(run(b, { { op = "cycleColumn", col = 1, dir = "up" } }), "..... ..... o.... 1.... 2....")
	board(run(b, { { op = "cycleColumn", col = 1, dir = "down" } }), "..... ..... 2.... o.... 1....")
	board(run(b, { { op = "reverseColumn", col = 1 } }), "..... ..... o.... 2.... 1....")
	board(run(b, { { op = "moveTop", from = 1, to = 2 } }), "..... ..... ..... 2.... o1...")
	eq(run(b, { { op = "moveTop", from = 1, to = 2, who = "enemy" } }), nil)
end)

test("shuffle: keeps the same pieces", function()
	local s = run("..... ..... 1.... 2.... o12..", { { op = "shuffle", at = "all" } })
	eq(Board.popcount(s.a), 2)
	eq(Board.popcount(s.b), 2)
	eq(Board.popcount(s.stone), 1)
end)

test("block: only, and lasting several turns", function()
	local s = run("", { { op = "block", cols = "t1", only = true, turns = 2 } }, { targets = { { kind = "column", who = "enemyOpen" } } }, 2)
	eq(table.concat(Engine.legal(s), ","), "2")
	s = kit.play(kit.play(s, 2), 1)
	eq(table.concat(Engine.legal(s), ","), "2")
	s = kit.play(kit.play(s, 2), 1)
	eq(#Engine.legal(s), 5)
end)

test("skip and banWin: an extra turn that cannot finish four", function()
	local s = run(LOW .. "111..", { { op = "skip" }, { op = "banWin", who = "me" } })
	eq(s.p, 1)
	eq(Engine.isLegal(s, 4), false)
	s = kit.play(s, 5)
	eq(s.p, 2)
	s = kit.play(s, 5)
	eq(Engine.isLegal(s, 4), true)
end)

test("banWin: items cannot finish four either", function()
	local s = kit.state({ board = LOW .. "1121o", hand1 = { "betray" } })
	s.st1 = 128
	eq(kit.count(s, "betray"), 0)
end)

test("banDraw and petrify last one turn", function()
	local s = run("", { { op = "banDraw" }, { op = "petrify" } }, nil, nil, nil, function(s)
		s.deck2, s.dn2 = { 1, 1 }, 2
	end)
	eq(Engine.isLegal(s, 6), false)
	s = kit.play(s, 1)
	board(s, LOW .. "o....")
	s = kit.play(kit.play(s, 2), 6)
	eq(#s.hand2, 1)
end)

test("trap: hits only the enemy's next piece in that column", function()
	for kind, want in { stone = "1o...", vanish = "1....", steal = "11..." } do
		local s = run("", { { op = "trap", col = 2, kind = kind } })
		s = kit.play(kit.play(s, 5), 1)
		s = kit.play(s, 2)
		board(s, LOW .. string.gsub(want, "%.$", "2"))
		eq(s.tr2, 0)
	end
end)

test("trap: a guarded piece sets it off unharmed", function()
	local s = kit.state({ hand1 = { "charm" } })
	s.tr1 = 1
	s = kit.play(kit.play(s, kit.use(s, "charm")), 1)
	board(s, LOW .. "1....")
	eq(s.tr1, 0)
end)

test("ward: cancels the enemy's next item, which is still spent", function()
	local s = run(LOW .. "1....", { { op = "ward" } })
	s.hand2 = { 1 }
	s = kit.play(s, kit.use(s, "x"))
	eq(s.w1, 0)
	eq(s.w2, 0)
	eq(#s.used2, 1)
	eq(s.p, 1)
end)

test("cleanse: clears traps and limits on me", function()
	local s = run("", { { op = "cleanse" } }, nil, nil, nil, function(s)
		s.tr1, s.st1 = 3, 4
	end)
	eq(s.tr1, 0)
	eq(s.st1, 0)
end)

local function cards(effects: { any }, extra: any?, t1: number?, setup: ((any) -> ())?): any
	local free = kit.item("free", { { op = "banItem" } }, { free = true })
	local turn = kit.item("turn", { { op = "mirror" } })
	local s = kit.state({
		defs = { kit.item("x", effects, extra), free, turn },
		hand1 = { "x", "free", "turn" }, hand2 = { "turn", "turn" },
		deck1 = { "free", "turn", "turn" }, deck2 = { "free" },
	})
	if setup then
		setup(s)
	end
	local action = kit.use(s, "x", t1)
	return if Engine.isLegal(s, action) then Engine.next(s, action) else nil
end

local function list(l: { number }): string
	return table.concat(l, ",")
end

test("draw: plain, by kind, and stops at an empty deck", function()
	local s = cards({ { op = "draw", n = 2 } })
	eq(list(s.hand1), "2,3,3,3")
	eq(s.dn1, 1)
	s = cards({ { op = "draw", only = "free" } })
	eq(list(s.hand1), "2,3,2")
	eq(s.dn1, 2)
	eq(s.deck1[2], 3)
	eq(#cards({ { op = "draw", n = 5 } }).hand1, 5)
end)

test("discard: chosen card of mine, or random cards of the enemy", function()
	local s = cards({ { op = "discard", who = "me", card = "t1" }, { op = "draw" } }, { targets = { { kind = "hand" } } }, 2)
	eq(list(s.hand1), "3,3")
	eq(list(s.used1), "2,1")
	s = cards({ { op = "discard", n = 5 } })
	eq(#s.hand2, 0)
	eq(#s.used2, 2)
end)

test("steal: moves a card and both sides know it", function()
	local s = cards({ { op = "steal" } })
	eq(#s.hand2, 1)
	eq(list(s.hand1), "2,3,3")
	eq(list(s.rev1), "3")
end)

test("putBack: goes to the bottom of the deck", function()
	local s = cards({ { op = "putBack" } })
	eq(list(s.hand2), "3")
	eq(s.dn2, 2)
	eq(s.deck2[1], 3)
end)

test("recover: takes back a used card, never itself", function()
	eq(cards({ { op = "recover" } }), nil)
	local s = cards({ { op = "recover", card = "t1" } }, { targets = { { kind = "used" } } }, 3, function(s)
		s.used1 = { 1, 3, 2 }
	end)
	eq(list(s.hand1), "2,3,3")
	eq(list(s.used1), "1,2,1")
end)

test("copy: duplicates a card in hand", function()
	eq(list(cards({ { op = "copy", card = "t1" } }, { targets = { { kind = "hand" } } }, 3).hand1), "2,3,3")
end)

test("mulligan: same number of cards from hand and deck", function()
	local s = cards({ { op = "mulligan", bonus = 1 } })
	eq(#s.hand1, 3)
	eq(s.dn1, 2)
end)

test("reveal and swapHands", function()
	eq(list(cards({ { op = "reveal" } }).rev2), "3,3")
	local s = cards({ { op = "swapHands" } })
	eq(list(s.hand1), "3,3")
	eq(list(s.hand2), "2,3")
	eq(list(s.rev1), "3,3")
end)

test("when: gates an item, or just one effect", function()
	local behind = { cond = "piecesLess", n = 2 }
	eq(run(LOW .. "2....", { { op = "ward" } }, { when = behind }), nil)
	eq(run(LOW .. "22...", { { op = "ward" } }, { when = behind }).w1, 1)
	local fx = { { op = "mirror" }, { op = "ward", when = behind } }
	eq(run(LOW .. "2....", fx).w1, 0)
	eq(run(LOW .. "22...", fx).w1, 1)
end)

test("when: enemyThreat, handAtMost, handLess, boardAtLeast, turnAtLeast, no", function()
	local s = kit.state({ board = LOW .. "222..", hand1 = { "bomb" }, hand2 = { "bomb", "bomb" } })
	local function is(cond: string, n: number?, no: boolean?): boolean
		return Effects.condition({ cond = cond, n = n, no = no })(s, 1)
	end
	eq(is("enemyThreat"), true)
	eq(is("enemyThreat", nil, true), false)
	eq(is("handAtMost", 1), true)
	eq(is("handAtMost", 0), false)
	eq(is("handLess"), true)
	eq(is("boardAtLeast", 3), true)
	eq(is("boardAtLeast", 4), false)
	eq(is("turnAtLeast", 4), false)
end)

return true
