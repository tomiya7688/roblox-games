-- バランス用シミュレータの部品: デッキ作りと統計。
local Deck = require("../src/shared/Deck")
local Engine = require("../src/shared/Engine")
local ItemSet = require("../src/shared/ItemSet")
local Items = require("../src/shared/Items")
local Rng = require("../src/shared/Rng")
local Decks = require("../tools/simlib/decks")
local Game = require("../tools/simlib/game")
local Report = require("../tools/simlib/report")
local Stats = require("../tools/simlib/stats")
local lib = require("./lib")

local function near(a: number, b: number, eps: number)
	assert(math.abs(a - b) <= eps, `expected {b}, got {a}`)
end

-- コストが 1〜40 に散らばる100種の、デッキ作り用の定義
local function fakeSet(): any
	local defs, byId = {}, {}
	for i = 1, 100 do
		local cost = if i <= 60 then 1 + i % 12 elseif i <= 90 then 12 + i % 14 else 26 + i % 15
		defs[i] = { id = "i" .. i, cost = cost }
		byId["i" .. i] = i
	end
	return { defs = defs, byId = byId }
end

lib.test("sim decks: legal, budget used, every item appears often, deterministic", function()
	local set = fakeSet()
	local decks = Decks.generate(set, 1000, 3)
	local usage = table.create(100, 0)
	local costSum = 0
	for _, d in decks do
		assert(Deck.check(set, d))
		local c = Deck.cost(set, d)
		assert(c >= Decks.floor, `cost {c}`)
		costSum += c
		for _, id in d do
			usage[set.byId[id]] += 1
		end
	end
	assert(costSum / #decks >= 97, "budget")
	for i = 1, 100 do
		assert(usage[i] >= 30, `item {i} used only {usage[i]}`)
	end
	local again = Decks.generate(set, 1000, 3)
	for i, d in again do
		lib.eq(table.concat(d, ","), table.concat(decks[i], ","))
	end
end)

lib.test("sim decks: works with the real items", function()
	local set = ItemSet.build(Items.defs)
	for _, d in Decks.generate(set, 50, 9) do
		assert(Deck.check(set, d))
	end
end)

lib.test("stats: wilson and clustered ratio", function()
	local lo, hi = Stats.wilson(50, 100)
	near(lo, 0.4038, 1e-4)
	near(hi, 0.5962, 1e-4)
	local p, se, n = Stats.ratio({ 2, 0, 1 }, { 2, 2, 2 })
	near(p, 0.5, 1e-12)
	lib.eq(n, 6)
	near(se, math.sqrt(2 * 3 / 2) / 6, 1e-12)
end)

lib.test("stats: inverse and line", function()
	local inv = Stats.inverse({ { 4, 1 }, { 1, 3 } })
	near(inv[1][1], 3 / 11, 1e-12)
	near(inv[1][2], -1 / 11, 1e-12)
	local a, b = Stats.line({ 1, 2, 3 }, { 3, 5, 7 })
	near(a, 1, 1e-12)
	near(b, 2, 1e-12)
end)

lib.test("stats: regression recovers per-item strength", function()
	local truth = { 0.06, 0.02, 0, 0, -0.03, -0.05 }
	local x, rows = Rng.seed(5), {}
	local function r(): number
		x = Rng.next(x)
		return (x % 100000) / 100000
	end
	for i = 1, 8000 do
		local diff = table.create(6, 0)
		for _ = 1, 3 do
			x = Rng.next(x)
			diff[x % 6 + 1] += 1
			x = Rng.next(x)
			diff[x % 6 + 1] -= 1
		end
		local idx, val, p = {}, {}, 0.5
		for k = 1, 6 do
			if diff[k] ~= 0 then
				table.insert(idx, k)
				table.insert(val, diff[k])
				p += diff[k] * truth[k]
			end
		end
		rows[i] = { idx = idx, val = val, y = (if r() < p then 1 else 0) - 0.5 }
	end
	local beta, se = Stats.regress(rows, 6)
	for k = 1, 6 do
		near(beta[k], truth[k], 4 * se[k] + 1e-3)
		assert(se[k] > 0 and se[k] < 0.01)
	end
end)

lib.test("stats: pricing raises strong items and cuts weak ones", function()
	local costs = { 5, 10, 15, 20, 10, 10 }
	local beta, se = {}, {}
	for i, c in costs do
		beta[i] = (c - 11) * 0.005
		se[i] = 0.002
	end
	beta[5] += 0.03 -- コスト10で16相当
	beta[6] -= 0.03 -- コスト10で4相当
	local price = Stats.pricing(costs, beta, se)
	near(price.slope, 0.005, 1e-3)
	assert(price.delta[5] >= 4 and price.delta[6] <= -4, "direction")
	for i = 1, 4 do
		assert(math.abs(price.delta[i]) <= 1)
	end
end)

lib.test("stats: pricing never leaves the cost range or the step limit", function()
	local price = Stats.pricing({ 1, 50, 10 }, { -0.3, 0.6, 0 }, { 0.001, 0.001, 0.001 }, { minCost = 1, maxCost = 50 })
	for i, c in { 1, 50, 10 } do
		assert(math.abs(price.delta[i]) <= 6 and c + price.delta[i] >= 1 and c + price.delta[i] <= 50)
	end
end)

lib.test("sim game: mirrored seats, record round trip, report builds", function()
	local set = ItemSet.build(Items.defs)
	local decks = Decks.generate(set, 8, 1)
	local games = {}
	for k = 1, 4 do
		local a = Engine.new(set, decks[2 * k - 1], decks[2 * k], k, 1)
		local b = Engine.new(set, decks[2 * k - 1], decks[2 * k], k, 1)
		Game.swapSeats(b)
		lib.eq(table.concat(a.hand1, ","), table.concat(b.hand2, ","))
		lib.eq(table.concat(a.deck2, ","), table.concat(b.deck1, ","))
		for leg, s in { a, b } do
			local result = Game.play(s, k, nil)
			local line = Game.encode("R", k, leg, result)
			local g = Game.decode(line)
			lib.eq(Game.encode(g.kind, g.pair, g.leg, g), line)
			table.insert(games, g)
		end
	end
	local data = Report.build(set, games, decks, {}, Items.starter, { ai = "random-legal", seed = 1 })
	lib.eq(data.meta.games, 8)
	lib.eq(data.balance.sampleSufficient, false)
	assert(string.find(Report.json(data), '"overall"'))
	assert(string.find(Report.markdown(data), "バランス報告"))
end)

return true
