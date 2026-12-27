--!native
--!optimize 2
-- バランス調整用の自動対戦（1プロセス分）。普通は tools/sim.sh から使う。
-- 引数（key=value）: pairs=組数 starter=初期デッキの組数 seed= shard=0始まり shards= ai=auto|random depth= samples= beam=
-- 1組 = 同じ2つのデッキで席を入れ替えた2局。結果は1局1行で表示する。
local Items = require("../src/shared/Items")
local ItemSet = require("../src/shared/ItemSet")
local Engine = require("../src/shared/Engine")
local Decks = require("./simlib/decks")
local Game = require("./simlib/game")

local arg = {}
for _, a in { ... } do
	local k, v = string.match(a, "^(%w+)=(.*)$")
	assert(k, `bad argument "{a}"`)
	arg[k] = v
end
local pairCount = tonumber(arg.pairs) or 100
local starterCount = tonumber(arg.starter) or 0
local seed = tonumber(arg.seed) or 1
local shard, shards = tonumber(arg.shard) or 0, tonumber(arg.shards) or 1

local set = ItemSet.build(Items.defs)

local choose = nil
local label = "random-legal (AIなし・指定)"
if arg.ai ~= "random" then
	local ok, AI: any = pcall(function()
		return require("../src/shared/AI")
	end)
	if ok then
		local opts: any = table.clone(AI.defaults or {})
		for _, key in { "depth", "samples", "beam" } do
			opts[key] = tonumber(arg[key]) or opts[key]
		end
		choose = function(view, rng)
			return AI.choose(view, rng, opts)
		end
		label = `AI depth={opts.depth} samples={opts.samples} beam={opts.beam}`
	else
		label = "random-legal (AIを読み込めない: " .. (string.gsub(tostring(AI), "%s+", " ")) .. ")"
	end
end
print("H " .. label)

local decks = Decks.generate(set, pairCount * 2, seed)
local starterDecks = Decks.generate(set, starterCount, seed + 500000)

local function playPair(kind: string, k: number, a: { string }, b: { string })
	local gameSeed = seed * 1000003 + (if kind == "S" then 5000000 else 0) + k
	for leg = 1, 2 do
		local s = Engine.new(set, a, b, gameSeed, 1)
		if leg == 2 then
			Game.swapSeats(s)
		end
		local r = Game.play(s, gameSeed, choose)
		if r.message then
			print("E " .. (string.gsub(r.message, "%s+", " ")))
		end
		print(Game.encode(kind, k, leg, r))
	end
end

for k = shard + 1, pairCount, shards do
	playPair("R", k, decks[2 * k - 1], decks[2 * k])
end
for k = shard + 1, starterCount, shards do
	playPair("S", k, Items.starter, starterDecks[k])
end
