-- 合法手は隠れた乱数に左右されない（左右されると、AIに乱数の中身が漏れる）。
local Deck = require("../src/shared/Deck")
local Engine = require("../src/shared/Engine")
local ItemSet = require("../src/shared/ItemSet")
local Items = require("../src/shared/Items")
local Rng = require("../src/shared/Rng")
local kit = require("./kit")
local lib = require("./lib")
local test, eq = lib.test, lib.eq
local item = kit.item

local SEEDS = 24

local function same(s: any)
	local want
	for seed = 1, SEEDS do
		local t = table.clone(s)
		t.rng = Rng.seed(seed)
		local got = table.concat(Engine.legal(t), ",")
		want = want or got
		eq(got, want)
	end
end

-- 実戦の局面で、全アイテムを手札に入れて、4目禁止の有無それぞれで比べる
local function check(defs: { any }, games: number)
	local set, x = ItemSet.build(defs), Rng.seed(5)
	local all = {}
	for i = 1, #defs do
		all[i] = i
	end
	for g = 1, games do
		local s: any = Engine.new(set, Deck.random(set, g * 2, 0), Deck.random(set, g * 2 + 1, 0), g)
		while s.over == 0 do
			x = Rng.next(x)
			if x % 3 == 0 then
				local t = table.clone(s)
				t.hand1, t.hand2, t.turn, t.free, t.buff = all, all, math.max(t.turn, 3), 0, 0
				same(t)
				t.st1, t.st2 = bit32.bor(t.st1, 128), bit32.bor(t.st2, 128)
				same(t)
			end
			local acts = Engine.legal(s)
			x = Rng.next(x)
			s = Engine.next(s, acts[x % #acts + 1])
		end
	end
end

test("legality: hidden rng never changes the legal list (all items)", function()
	check(Items.defs, 40)
end)

test("legality: hidden rng never changes the legal list (random primitives)", function()
	local defs = {
		item("rain", { { op = "rain", n = 2 } }),
		item("remove", { { op = "remove", at = "all", random = 2 } }),
		item("recolor", { { op = "recolor", at = "all", to = "me", random = 1 } }),
		item("swap", { { op = "recolor", at = "all", to = "swap", random = 2 } }),
		item("mark", { { op = "mark", at = "all", mark = "fix", random = 1 } }),
		item("fuse", { { op = "fuse", at = "all", turns = 3, random = 1 } }),
		item("shuffle", { { op = "shuffle", at = "all" } }),
		item("then", { { op = "rain", n = 1 }, { op = "moveTop", from = 1, to = 2 } }),
	}
	check(defs, 40)
end)

test("legality: a random item cannot be used while banned from completing four", function()
	local s = kit.state({ board = ".....\n.....\n.....\n.....\n111..", hand1 = { "plYuki" } })
	assert(kit.count(s, "plYuki") > 0)
	s.st1 = 128
	eq(kit.count(s, "plYuki"), 0)
end)

return true
