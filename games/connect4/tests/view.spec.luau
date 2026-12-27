local Engine = require("../src/shared/Engine")
local ItemSet = require("../src/shared/ItemSet")
local Items = require("../src/shared/Items")
local View = require("../src/shared/View")
local lib = require("./lib")
local test, eq = lib.test, lib.eq

local set = ItemSet.build(Items.defs)
local function sorted(l: { number }): string
	local c = table.clone(l)
	table.sort(c)
	return table.concat(c, ",")
end

local function middle(): any
	local s = Engine.new(set, Items.starter, Items.starter, 5, 1)
	for _, a in { 1, 6, 2 } do
		s = Engine.next(s, a)
	end
	return s
end

test("view: holds no enemy cards, deck order or rng", function()
	local s = middle()
	local v = View.of(s, 1)
	for _, k in { "hand1", "hand2", "deck1", "deck2", "dn1", "dn2", "rev1", "rev2", "rng" } do
		eq(v.public[k], nil)
	end
	eq(v.enemyHandCount, 6)
	eq(v.enemyDeckCount, 4)
	eq(#v.enemyKnown, 0)
	eq(table.concat(v.deck, ","), sorted(v.deck))
end)

test("view: does not depend on what is hidden", function()
	local s = middle()
	local t = table.clone(s)
	t.hand2, t.deck2 = { 1, 1, 2, 2, 3, 3 }, { 4, 4, 5, 5 }
	t.rng = 99
	local a, b = View.guess(View.of(s, 1), 8), View.guess(View.of(t, 1), 8)
	eq(sorted(a.hand2), sorted(b.hand2))
	eq(a.rng, b.rng)
end)

test("view: guess is consistent and playable", function()
	local s = middle()
	s.rev2 = { s.hand2[2] }
	for seed = 1, 50 do
		local g = View.guess(View.of(s, 1), seed, { Items.starter })
		eq(sorted(g.hand1), sorted(s.hand1))
		eq(#g.hand2, #s.hand2)
		eq(g.dn2, s.dn2)
		eq(table.find(g.hand2, s.rev2[1]) ~= nil, true)
		-- 候補どおりなら、手札+山はデッキそのもの
		local all = table.move(g.deck2, 1, g.dn2, #g.hand2 + 1, table.clone(g.hand2))
		local want = {}
		for i, id in Items.starter do
			want[i] = set.byId[id]
		end
		eq(sorted(all), sorted(want))
		while g.over == 0 do
			local acts = Engine.legal(g)
			Engine.apply(g, acts[(seed * 7 + g.turn) % #acts + 1])
		end
	end
end)

return true
