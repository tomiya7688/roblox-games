--!native
--!optimize 2
-- 1つのデッキを固定の相手たちと戦わせる（1プロセス分）。普通は tools/optimize_deck.sh から使う。
--   tools/luau.sh tools/optimize_deck.luau -a deck=id,..(10個) gauntlet=デッキ;デッキ.. seed= from= to= depth=
-- 組 k (from..to-1): 相手は gauntlet[k % 相手数 + 1]。同じ種で席を入れ替えて2局（1局目=先手、2局目=後手）。
-- 種は k だけで決まるので、別のデッキも同じ条件（共通乱数）になる。打ち手は両者とも同じ AI。
-- 出力: P k 相手番号 1局目の点 2局目の点 / U アイテムid 使った局数 そのうち得点 引いた局数
local AI = require("../src/shared/AI")
local Deck = require("../src/shared/Deck")
local Engine = require("../src/shared/Engine")
local ItemSet = require("../src/shared/ItemSet")
local Items = require("../src/shared/Items")
local Game = require("./simlib/game")

local arg = {}
for _, a in { ... } do
	local k, v = string.match(a, "^(%w+)=(.*)$")
	assert(k, `bad argument "{a}"`)
	arg[k] = v
end
local set = ItemSet.build(Items.defs)
local function parse(text: string): { string }
	local ids = string.split(text, ",")
	local ok, why = Deck.check(set, ids)
	assert(ok, `illegal deck ({why}): {text}`)
	return ids
end
local deck = parse(arg.deck)
local gauntlet = {}
for _, text in string.split(arg.gauntlet, ";") do
	table.insert(gauntlet, parse(text))
end
local seed = tonumber(arg.seed) or 1
local opts = table.clone(AI.defaults)
opts.depth = tonumber(arg.depth) or opts.depth
local function choose(view, rng)
	return AI.choose(view, rng, opts)
end

local used, usedScore, seen = {}, {}, {}
for k = tonumber(arg.from) or 0, (tonumber(arg.to) or 10) - 1 do
	local o = k % #gauntlet + 1
	local gameSeed = seed * 1000003 + k
	local scores = {}
	for leg = 1, 2 do
		local s = Engine.new(set, deck, gauntlet[o], gameSeed, 1)
		if leg == 2 then
			Game.swapSeats(s)
		end
		local r = Game.play(s, gameSeed, choose)
		assert(r.errors == 0 and r.illegal == 0, r.message or "illegal move")
		local me = leg
		local v = if r.over == 3 then 0.5 elseif r.over == me then 1 else 0
		scores[leg] = v
		local once = {}
		for _, card in r.used[me] do
			if not once[card] then
				once[card] = true
				used[card] = (used[card] or 0) + 1
				usedScore[card] = (usedScore[card] or 0) + v
			end
		end
		for _, card in r.seen[me] do
			seen[card] = (seen[card] or 0) + 1
		end
	end
	print(`P {k} {o} {scores[1]} {scores[2]}`)
end
for card, n in seen do
	print(`U {set.defs[card].id} {used[card] or 0} {usedScore[card] or 0} {n}`)
end
