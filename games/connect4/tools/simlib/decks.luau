-- シミュレーション用のランダムなデッキ。全アイテムが均等に近く出て、予算(100)を使い切るように作る。
-- 同じ set・枚数・種なら必ず同じ並び（集計側が作り直せる）。
local Config = require("../../src/shared/Config")
local Deck = require("../../src/shared/Deck")
local Rng = require("../../src/shared/Rng")

local Decks = {}

-- 予算の使い残しを直す目標。届かないアイテム構成では、届くところまで。
Decks.floor = 95

function Decks.generate(set: any, n: number, seed: number): { { string } }
	local defs, size, budget, copies = set.defs, Config.deckSize, Config.maxDeckCost, Config.maxCopies
	local m = #defs
	local x = Rng.seed(seed)
	local function rand(): number
		x = Rng.next(x)
		return (x % 1000003) / 1000003
	end

	-- cheapest[k] = 残り k 枠を埋める最小コスト
	local cheap = {}
	for _, d in defs do
		for _ = 1, copies do
			table.insert(cheap, d.cost)
		end
	end
	table.sort(cheap)
	assert(#cheap >= size, "not enough items for a deck")
	local cheapest = { [0] = 0 }
	for k = 1, size do
		cheapest[k] = cheapest[k - 1] + cheap[k]
	end
	assert(cheapest[size] <= budget, "no legal deck can be built from this item set")

	local usage = table.create(m, 0)
	local out = table.create(n)
	while #out < n do
		-- 1枚目は一番出番の少ないアイテム（全部が必ず出るように）
		local anchor, best = 0, math.huge
		for i = 1, m do
			if defs[i].cost + cheapest[size - 1] <= budget then
				local key = usage[i] + rand() * 0.5
				if key < best then
					anchor, best = i, key
				end
			end
		end
		local picks, count, total = { anchor }, { [anchor] = 1 }, defs[anchor].cost

		local low, sum = math.huge, 0
		for i = 1, m do
			low = math.min(low, usage[i])
			sum += usage[i]
		end
		local scale = math.max(1, sum / m * 0.1)

		while #picks < size do
			local left = size - #picks
			local aim = (budget - total) / left
			local width = math.max(3, aim * 0.6)
			local weights, acc = {}, 0
			for i = 1, m do
				local c = defs[i].cost
				-- cheapest は同じ札の重複を数え直さない近似。詰まったら下でやり直す
				if (count[i] or 0) < copies and total + c + cheapest[left - 1] <= budget then
					local z = (c - aim) / width
					local w = (math.exp(-z * z / 2) + 0.02) * math.exp(-math.min(30, (usage[i] - low) / scale))
					acc += w
					weights[i] = w
				end
			end
			if acc == 0 then
				break
			end
			local r, chosen = rand() * acc, 0
			for i = 1, m do
				local w = weights[i]
				if w then
					chosen = i
					r -= w
					if r <= 0 then
						break
					end
				end
			end
			table.insert(picks, chosen)
			count[chosen] = (count[chosen] or 0) + 1
			total += defs[chosen].cost
		end

		-- 使い残しがあれば、1枚ずつ高いものに入れ替える
		local tries = 0
		while #picks == size and total < Decks.floor and tries < 40 do
			tries += 1
			local slot = 2 + math.floor(rand() * (size - 1))
			local old = picks[slot]
			local choice, key = 0, math.huge
			for i = 1, m do
				local gain = defs[i].cost - defs[old].cost
				if gain > 0 and total + gain <= budget and (count[i] or 0) < copies then
					local k = usage[i] + rand() * scale * 3
					if k < key then
						choice, key = i, k
					end
				end
			end
			if choice ~= 0 then
				count[old] -= 1
				count[choice] = (count[choice] or 0) + 1
				picks[slot] = choice
				total += defs[choice].cost - defs[old].cost
			end
		end

		local ids
		if #picks == size then
			ids = table.create(size)
			for k, i in picks do
				ids[k] = defs[i].id
			end
		else
			ids = Deck.random(set, x % 1000000, Decks.floor)
		end
		assert(Deck.check(set, ids))
		for _, id in ids do
			usage[set.byId[id]] += 1
		end
		table.insert(out, ids)
	end
	return out
end

return Decks
