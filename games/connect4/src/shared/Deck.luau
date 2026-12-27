-- デッキの検査と、自動対戦用のランダムなデッキ作り。
local Config = require("./Config")
local Rng = require("./Rng")

local Deck = {}

function Deck.cost(set: any, ids: { string }): number
	local total = 0
	for _, id in ids do
		total += set.defs[set.byId[id]].cost
	end
	return total
end

-- 使えるデッキなら true。だめなら false と理由（size / unknown / copies / cost）。
function Deck.check(set: any, ids: { string }): (boolean, string?)
	if #ids ~= Config.deckSize then
		return false, "size"
	end
	local counts = {}
	for _, id in ids do
		if not set.byId[id] then
			return false, "unknown"
		end
		counts[id] = (counts[id] or 0) + 1
		if counts[id] > Config.maxCopies then
			return false, "copies"
		end
	end
	if Deck.cost(set, ids) > Config.maxDeckCost then
		return false, "cost"
	end
	return true
end

-- 種から無作為に、必ず使えるデッキを作る。
--   minCost: 合計の下限（既定85。弱すぎるデッキを避ける）。届かなければ一番近かったものを返す
--   must:    必ず入れるアイテムid（強さを測るとき用）
function Deck.random(set: any, seed: number, minCost: number?, must: { string }?): { string }
	local x = Rng.seed(seed)
	local goal = minCost or 85
	local cheap = {} -- 安い順の、残り枚数を埋めるための目安
	for _, def in set.defs do
		for _ = 1, Config.maxCopies do
			table.insert(cheap, def.cost)
		end
	end
	table.sort(cheap)

	local best, bestCost = nil, -1
	for _ = 1, 60 do
		local deck, counts = table.clone(must or {}), {}
		for _, id in deck do
			counts[id] = (counts[id] or 0) + 1
		end
		local total = Deck.cost(set, deck)
		while #deck < Config.deckSize do
			local reserve = 0
			for i = 1, Config.deckSize - #deck - 1 do
				reserve += cheap[i] or 0
			end
			local options = {}
			for _, def in set.defs do
				if (counts[def.id] or 0) < Config.maxCopies and total + def.cost + reserve <= Config.maxDeckCost then
					table.insert(options, def)
				end
			end
			if #options == 0 then
				break
			end
			x = Rng.next(x)
			local def = options[x % #options + 1]
			table.insert(deck, def.id)
			counts[def.id] = (counts[def.id] or 0) + 1
			total += def.cost
		end
		if #deck == Config.deckSize and total > bestCost and Deck.check(set, deck) then
			best, bestCost = deck, total
			if total >= goal then
				break
			end
		end
	end
	return best or error("no legal deck can be built from this item set", 2)
end

return Deck
