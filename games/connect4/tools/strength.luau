--!native
--!optimize 2
-- CPUの強さと速さを測る。両者の席（プレイヤー番号）と先手後手を均等に入れ替える。
--   tools/luau.sh tools/strength.luau -a [対局数] [組] [種] [base]
--     組: all（既定） random depth21 depth41 depth42 mirror noitem   base: 土台の10種だけで打つ
-- 速さは1プロセス（1コア）の値。noitem は山札なしで、先読みそのものの正しさを見る（最初の2手は無作為）。
-- 同じ組の2局は、同じ種・同じデッキの組で左右を入れ替える。
local AI = require("../src/shared/AI")
local Deck = require("../src/shared/Deck")
local Engine = require("../src/shared/Engine")
local ItemSet = require("../src/shared/ItemSet")
local Items = require("../src/shared/Items")
local Rng = require("../src/shared/Rng")
local View = require("../src/shared/View")

local argGames, argMatch, argSeed, argSet = ...
local games = tonumber(argGames) or 200
local match = argMatch or "all"
local baseSeed = tonumber(argSeed) or 1
local defs = if argSet == "base" then require("../src/shared/itemDefs/Base") else Items.defs
local set = ItemSet.build(defs)

local pool = {}
for i = 1, 64 do
	pool[i] = Deck.random(set, i * 31 + baseSeed)
end

local x = Rng.seed(baseSeed)
local function random(s: any): number
	local acts = Engine.legal(s)
	x = Rng.next(x)
	return acts[x % #acts + 1]
end

local function ai(opts: any): (any, number) -> number
	return function(s, seed)
		return AI.choose(View.of(s, s.p), seed, opts)
	end
end

local d = AI.defaults
local function at(depth: number): any
	local o = table.clone(d)
	o.depth = depth
	return o
end

local matches = {
	{ "random", "AI(既定) vs 無作為", ai(d), random },
	{ "depth21", "深さ2 vs 深さ1", ai(at(2)), ai(at(1)) },
	{ "depth41", "深さ4 vs 深さ1", ai(at(4)), ai(at(1)) },
	{ "depth42", "深さ4 vs 深さ2", ai(at(4)), ai(at(2)) },
	{ "mirror", "AI(既定) 同士（速さの目安）", ai(d), ai(d) },
	{ "noitem", "札なし: 深さ6 vs 深さ2", ai(at(6)), ai(at(2)) },
}

for _, m in matches do
	if match ~= "all" and match ~= m[1] then
		continue
	end
	local wins, losses, ties = { 0, 0 }, 0, 0
	local firstWins, turns, actions, uses, draws = 0, 0, 0, 0, 0
	local start = os.clock()
	for g = 1, games do
		local pair = (g - 1) // 2
		local aSeat = (g - 1) % 2 + 1 -- 左のプレイヤーの番号
		local first = pair % 2 + 1
		local d1, d2 = pool[(pair * 2) % 64 + 1], pool[(pair * 2 + 1) % 64 + 1]
		local s = Engine.new(set, d1, d2, baseSeed * 100000 + pair, first)
		local n = 0
		if m[1] == "noitem" then
			s = Engine.new(set, {}, {}, baseSeed * 100000 + pair, first)
			local y = Rng.seed(baseSeed * 100000 + pair)
			for _ = 1, 2 do
				y = Rng.next(y)
				Engine.apply(s, y % 5 + 1)
			end
		end
		while s.over == 0 do
			local who = if s.p == aSeat then m[3] else m[4]
			local a = who(s, baseSeed * 1000003 + g * 1009 + n)
			if a >= 65536 then
				uses += 1
			elseif a == 6 then
				draws += 1
			end
			Engine.apply(s, a)
			n += 1
		end
		actions += n
		turns += s.turn
		if s.over == 3 then
			ties += 1
		else
			if s.over == aSeat then
				wins[aSeat] += 1
			else
				losses += 1
			end
			if s.over == first then
				firstWins += 1
			end
		end
	end
	local t = os.clock() - start
	local w = wins[1] + wins[2]
	print(string.format(
		"%-8s %s: 左の勝ち %.1f%% (席1:%d 席2:%d) 負け %.1f%% 分け %.1f%% | 先手勝ち %.1f%% | %.1f手番 アイテム%.1f 引く%.1f /局 | %.1f局/秒",
		m[1], m[2], w / games * 100, wins[1], wins[2], losses / games * 100, ties / games * 100,
		firstWins / games * 100, turns / games, uses / games, draws / games, games / t
	))
end
