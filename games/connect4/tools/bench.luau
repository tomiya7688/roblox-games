--!native
--!optimize 2
-- 無作為な合法手だけの対局の速さを測る。引数: 対局数（既定3000）
-- 実行: tools/luau.sh tools/bench.luau -a 3000   （または lune run tools/bench 3000）
local Deck = require("../src/shared/Deck")
local Engine = require("../src/shared/Engine")
local ItemSet = require("../src/shared/ItemSet")
local Items = require("../src/shared/Items")
local Rng = require("../src/shared/Rng")

local games = tonumber((...)) or 3000
local set = ItemSet.build(Items.defs)

local function play(label: string, deckOf: (number) -> { string })
	local x, plies, wins, why = Rng.seed(7), 0, { 0, 0, 0 }, {}
	local start = os.clock()
	for g = 1, games do
		local s = Engine.new(set, deckOf(g * 2), deckOf(g * 2 + 1), g, 1)
		while s.over == 0 do
			local acts = Engine.legal(s)
			x = Rng.next(x)
			Engine.apply(s, acts[x % #acts + 1])
			plies += 1
		end
		wins[s.over] += 1
		why[s.why] = (why[s.why] or 0) + 1
	end
	local t = os.clock() - start
	print(string.format(
		"%-8s %6.0f games/s  %7.0f actions/s  %.1f actions/game  first %d second %d tie %d  line %d tiebreak %d limit %d",
		label, games / t, plies / t, plies / games, wins[1], wins[2], wins[3], why.line or 0, why.tiebreak or 0, why.limit or 0
	))
end

play("starter", function()
	return Items.starter
end)
local pool = {}
for i = 1, 200 do
	pool[i] = Deck.random(set, i)
end
play("random", function(i)
	return pool[i % 200 + 1]
end)
