local Board = require("../src/shared/Board")
local Deck = require("../src/shared/Deck")
local Engine = require("../src/shared/Engine")
local ItemSet = require("../src/shared/ItemSet")
local Items = require("../src/shared/Items")
local kit = require("./kit")
local lib = require("./lib")
local test, eq = lib.test, lib.eq

local set = ItemSet.build(Items.defs)
local E = "....."
local EMPTY = `{E}\n{E}\n{E}\n{E}\n`

test("engine: new game deals 5 cards each and is reproducible", function()
	local s = Engine.new(set, Items.starter, Items.starter, 42)
	local t = Engine.new(set, Items.starter, Items.starter, 42)
	eq(#s.hand1, 5)
	eq(#s.hand2, 5)
	eq(s.dn1, 5)
	eq(table.concat(s.hand1, ","), table.concat(t.hand1, ","))
	eq(s.p, t.p)
end)

test("engine: both players get to go first over many seeds", function()
	local first = 0
	for seed = 1, 1000 do
		if Engine.new(set, Items.starter, Items.starter, seed).p == 1 then
			first += 1
		end
	end
	eq(first > 420 and first < 580, true)
end)

test("engine: no cards on each player's first turn, but drawing is allowed", function()
	local s = Engine.new(set, Items.starter, Items.starter, 1, 1)
	eq(#Engine.legal(s), 6)
	s = kit.play(s, 6)
	eq(s.dn1, 4)
	eq(#s.hand1, 6)
	eq(s.p, 2)
	eq(#Engine.legal(s), 6)
	s = kit.play(s, 1)
	eq(#Engine.legal(s) > 6, true)
end)

test("engine: next does not change the old state", function()
	local s = Engine.new(set, Items.starter, Items.starter, 3, 1)
	s = Engine.next(Engine.next(s, 1), 1)
	local before = table.clone(s) :: any
	local hand = table.concat(s.hand1, ",")
	for _, action in Engine.legal(s) do
		Engine.next(s, action)
	end
	for k, v in before do
		eq((s :: any)[k], v)
	end
	eq(table.concat(s.hand1, ","), hand)
end)

test("engine: copyInto copies every field", function()
	local s: any = Engine.new(set, Items.starter, Items.starter, 3, 1)
	local from, to = {} :: any, {} :: any
	for k in s do
		from[k] = { k }
	end
	Engine.copyInto(to, from)
	for k in s do
		eq(to[k], from[k])
	end
end)

test("engine: four in a row wins", function()
	local s = kit.play(kit.state({ board = EMPTY .. "111.." }), 4)
	eq(s.over, 1)
	eq(s.why, "line")
	eq(#Engine.legal(s), 0)
end)

test("engine: a removal that lines up the enemy makes the enemy win", function()
	local s = kit.state({ board = `{E}\n{E}\n...2.\n222o.\n111o.`, hand1 = { "bomb" } })
	eq(kit.play(s, kit.use(s, "bomb", Board.cell(4, 2))).over, 2)
end)

test("engine: both colors lining up at once is a tie", function()
	local s = kit.state({ board = `{E}\n{E}\n...2.\n2221.\n111o.`, hand1 = { "pullout" } })
	s = kit.play(s, kit.use(s, "pullout", 4))
	eq(s.over, Engine.TIE)
	eq(s.why, "line")
end)

test("engine: full board counts exact threes", function()
	local s = kit.state({ board = ".2oo2\n1o2o1\n2o1o2\no2o2o\no111o" })
	s = kit.play(s, 1)
	eq(s.why, "tiebreak")
	eq(s.over, 1)
end)

test("engine: full board with equal threes is a tie", function()
	local s = kit.play(kit.state({ board = ".ooo2\n2o1o1\noo2oo\no1o2o\noo1oo" }), 1)
	eq(s.why, "tiebreak")
	eq(s.over, Engine.TIE)
end)

test("engine: one free item per turn, then the turn goes on", function()
	local s = kit.state({ hand1 = { "seal", "blockade", "bomb" }, board = EMPTY .. "2...." })
	s = kit.play(s, kit.use(s, "seal"))
	eq(s.p, 1)
	eq(kit.count(s, "blockade"), 0)
	eq(kit.count(s, "bomb"), 1)
	s = kit.play(s, 1)
	eq(s.p, 2)
	eq(s.free, 0)
end)

test("engine: drawing from an empty deck is not legal", function()
	eq(Engine.isLegal(kit.state({}), 6), false)
	eq(Engine.isLegal(kit.state({ deck1 = { "bomb" } }), 6), true)
end)

test("engine: a used card moves to the used pile", function()
	local s = kit.state({ hand1 = { "bomb", "bomb" }, board = EMPTY .. "2...." })
	eq(kit.count(s, "bomb"), 1)
	s = kit.play(s, kit.use(s, "bomb", Board.cell(1, 1)))
	eq(#s.hand1, 1)
	eq(#s.used1, 1)
end)

test("engine: with no open column, passing is legal", function()
	-- 4目完成禁止で、空いた唯一の列に置けない場面
	local s: any = kit.state({ board = ".o2oo\n1o1oo\n1o2oo\n1oo2o\n2o1oo" })
	s.st1 = 128
	eq(table.concat(Engine.legal(s), ","), "7")
	eq(kit.play(s, 7).p, 2)
end)

test("engine: decode is the inverse of useAction", function()
	local kind, item, t1, t2 = Engine.decode(Engine.useAction(200, 28, 5))
	eq(kind, "use")
	eq(item, 200)
	eq(t1, 28)
	eq(t2, 5)
	eq((Engine.decode(3)), "place")
	eq((Engine.decode(6)), "draw")
	eq((Engine.decode(7)), "pass")
end)

test("engine: the game stops at the turn limit", function()
	local s = kit.state({ turn = 120 })
	eq(kit.play(s, 1).why, "limit")
end)

test("deck: the starter deck is legal and uses the budget well", function()
	eq((Deck.check(set, Items.starter)), true)
	eq(Deck.cost(set, Items.starter) >= 90, true)
end)

test("deck: bad decks are refused with a reason", function()
	local function why(change: (any) -> ())
		local d = table.clone(Items.starter)
		change(d)
		return select(2, Deck.check(set, d))
	end
	eq(why(function(d)
		d[10] = nil
	end), "size")
	eq(why(function(d)
		d[10] = "nope"
	end), "unknown")
	eq(why(function(d)
		d[1], d[2], d[3] = "charm", "charm", "charm"
	end), "copies")
	eq(why(function(d)
		d[10] = "betray"
	end), "cost")
end)

test("deck: random decks are legal and contain the required card", function()
	for seed = 1, 100 do
		local d = Deck.random(set, seed, 85, { "betray", "betray" })
		eq((Deck.check(set, d)), true)
		eq(d[2], "betray")
	end
end)

return true
