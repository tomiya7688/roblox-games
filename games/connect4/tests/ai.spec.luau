local AI = require("../src/shared/AI")
local Deck = require("../src/shared/Deck")
local Engine = require("../src/shared/Engine")
local ItemSet = require("../src/shared/ItemSet")
local Items = require("../src/shared/Items")
local View = require("../src/shared/View")
local kit = require("./kit")
local lib = require("./lib")

local function choose(s: any, seed: number?, opts: any?): number
	return AI.choose(View.of(s, s.p), seed or 1, opts)
end

lib.test("ai: すぐ勝てる手を打つ", function()
	local s = kit.state({ board = ".....\n.....\n.....\n.2.2.\n.111." })
	s.b = 0
	for seed = 1, 5 do
		local n = Engine.next(s, choose(s, seed))
		lib.eq(n.over, 1)
	end
end)

lib.test("ai: 相手の勝ちを防ぐ", function()
	local s = kit.state({ board = ".....\n1....\n1....\n1....\n2..2.", p = 2 })
	for seed = 1, 5 do
		lib.eq(choose(s, seed), 1)
	end
end)

lib.test("ai: 相手に勝ちを与える列を避ける", function()
	-- 列4に置くと、その上が相手の4目のマスになる
	local s = kit.state({ board = ".....\n.....\n.....\n222..\n112.." })
	for seed = 1, 5 do
		lib.eq(choose(s, seed) ~= 4, true)
	end
end)

lib.test("ai: アイテムでしか勝てないときは使う", function()
	local s = kit.state({ board = ".....\n.....\n.....\n.....\n11121", hand1 = { "betray" } })
	local n = Engine.next(s, choose(s))
	lib.eq(n.over, 1)
end)

lib.test("ai: アイテムで相手の勝ちを防ぐ", function()
	-- 列1の上に置いても2か所のリーチは防げない。爆弾などでの解消が必要
	local s = kit.state({ board = ".....\n.....\n.....\n.....\n.222.", hand1 = { "bomb" } })
	local a = choose(s)
	lib.eq(a >= 65536, true)
end)

lib.test("ai: 相手の手札や山の順番で手が変わらない", function()
	local set = ItemSet.build(Items.defs)
	local d1, d2 = Deck.random(set, 1), Deck.random(set, 2)
	for seed = 1, 20 do
		local s = Engine.new(set, d1, d2, seed, 1)
		for _ = 1, 4 do
			if s.over == 0 then
				Engine.apply(s, choose(s, seed))
			end
		end
		if s.over ~= 0 then
			continue
		end
		local t = Engine.clone(s)
		local foe = 3 - s.p
		local hand, deck = table.clone((t :: any)["hand" .. foe]), table.clone((t :: any)["deck" .. foe])
		if (t :: any)["dn" .. foe] > 0 and #hand > 0 then
			hand[1], deck[1] = deck[1], hand[1]
		end
		(t :: any)["hand" .. foe], (t :: any)["deck" .. foe] = hand, deck
		t.rng = 12345
		if #(t :: any)["rev" .. foe] == 0 then
			lib.eq(choose(t, seed), choose(s, seed))
		end
	end
end)

lib.test("ai: 必ず合法手を返して対局が終わる", function()
	local set = ItemSet.build(Items.defs)
	for g = 1, 30 do
		local s = Engine.new(set, Deck.random(set, g), Deck.random(set, g + 100), g)
		local n = 0
		while s.over == 0 do
			local a = choose(s, g * 1000 + n)
			lib.eq(Engine.isLegal(s, a), true)
			Engine.apply(s, a)
			n += 1
		end
	end
end)

return nil
