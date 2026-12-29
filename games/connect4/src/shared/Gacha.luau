-- ガチャ・確率表示・重複返金・地域別直買い（純粋な Luau）。
-- 確率表示は Roblox の規約上必須。有料ランダムアイテム禁止地域では buyDirect を使う。
local Config = require("./Config")
local Rng = require("./Rng")

export type GachaConfig = {
	pullCost: number,
	rarityWeights: { [string]: number }, -- レア度ごとの合計重み
	refundByRarity: { [string]: number }, -- 3枚目以降の重複返金額
	directPriceByRarity: { [string]: number }, -- 直買い価格（期待値より割高）
}

export type OddsEntry = {
	id: string,
	rarity: string,
	probability: number,
}

export type PullResult = {
	itemId: string,
	rarity: string,
	isDuplicate: boolean,
	refund: number,
}

local Gacha = {}

Gacha.defaults = table.freeze({
	pullCost = 100,
	rarityWeights = table.freeze({
		common = 55,
		uncommon = 30,
		superRare = 12,
		legendary = 3,
	}),
	refundByRarity = table.freeze({
		common = 20,
		uncommon = 40,
		superRare = 120,
		legendary = 300,
	}),
	directPriceByRarity = table.freeze({
		common = 250,
		uncommon = 500,
		superRare = 1400,
		legendary = 4500,
	}),
})

local function cloneOwned(owned: { [string]: number }): { [string]: number }
	local out = {}
	for k, v in owned do
		out[k] = v
	end
	return out
end

local function buildPool(set: any, cfg: GachaConfig): ({ any }, { number }, number)
	local byRarity: { [string]: { any } } = {}
	for _, def in set.defs do
		local r = def.rarity
		if (cfg.rarityWeights[r] or 0) > 0 then
			if not byRarity[r] then
				byRarity[r] = {}
			end
			table.insert(byRarity[r], def)
		end
	end

	local defs = {}
	local weights = {}
	local total = 0
	for _, rarity in Config.rarities do
		local list = byRarity[rarity]
		local rWeight = cfg.rarityWeights[rarity] or 0
		if list and #list > 0 and rWeight > 0 then
			local perItem = rWeight / #list
			for _, def in list do
				table.insert(defs, def)
				table.insert(weights, perItem)
				total += perItem
			end
		end
	end
	return defs, weights, total
end

-- 全排出対象アイテムの正確な確率（合計 1.0）を返す。UI の確率表示に使う。
function Gacha.odds(set: any, config: GachaConfig?): { OddsEntry }
	local cfg = config or Gacha.defaults
	local defs, weights, total = buildPool(set, cfg)
	local out = table.create(#defs)
	if total <= 0 then
		return out
	end
	for i, def in defs do
		out[i] = {
			id = def.id,
			rarity = def.rarity,
			probability = weights[i] / total,
		}
	end
	return out
end

-- 直買い価格を返す。
function Gacha.directPrice(def: any, config: GachaConfig?): number
	local cfg = config or Gacha.defaults
	return cfg.directPriceByRarity[def.rarity] or cfg.pullCost * 5
end

-- 1回抽選して所持数と返金を更新した新しい owned を返す（通貨は減らさない）。
function Gacha.roll(
	set: any,
	owned: { [string]: number },
	rngState: number,
	config: GachaConfig?
): (PullResult, { [string]: number }, number)
	local cfg = config or Gacha.defaults
	local defs, weights, total = buildPool(set, cfg)
	if #defs == 0 or total <= 0 then
		error("gacha pool is empty", 2)
	end

	local rng = Rng.next(rngState)
	local pick = (rng / 4294967296) * total
	local acc = 0
	local chosen = defs[#defs]
	for i, w in weights do
		acc += w
		if pick < acc then
			chosen = defs[i]
			break
		end
	end

	local nextOwned = cloneOwned(owned)
	local count = nextOwned[chosen.id] or 0
	local isDup = count >= Config.maxCopies
	local refund = 0
	if isDup then
		refund = cfg.refundByRarity[chosen.rarity] or 0
	else
		nextOwned[chosen.id] = count + 1
	end

	return {
		itemId = chosen.id,
		rarity = chosen.rarity,
		isDuplicate = isDup,
		refund = refund,
	}, nextOwned, rng
end

-- 通貨を消費して count 回（既定 1 回）ガチャを引く。
function Gacha.pull(
	set: any,
	wallet: number,
	owned: { [string]: number },
	rngState: number,
	count: number?,
	config: GachaConfig?
)
	local cfg = config or Gacha.defaults
	local n = count or 1
	if n < 1 or n % 1 ~= 0 then
		return { ok = false, reason = "count", wallet = wallet, owned = owned, results = {}, rng = rngState }
	end
	local cost = cfg.pullCost * n
	if wallet < cost then
		return { ok = false, reason = "funds", wallet = wallet, owned = owned, results = {}, rng = rngState }
	end

	local nextWallet = wallet - cost
	local nextOwned = owned
	local rng = rngState
	local results = table.create(n)
	for i = 1, n do
		local r
		r, nextOwned, rng = Gacha.roll(set, nextOwned, rng, cfg)
		results[i] = r
		nextWallet += r.refund
	end

	return {
		ok = true,
		wallet = nextWallet,
		owned = nextOwned,
		results = results,
		rng = rng,
	}
end

-- 有料ランダムアイテム禁止地域用の指定購入。上限所持・残高不足・不明アイテムを拒否する。
function Gacha.buyDirect(
	set: any,
	wallet: number,
	owned: { [string]: number },
	itemId: string,
	config: GachaConfig?
)
	local cfg = config or Gacha.defaults
	local idx = set.byId[itemId]
	if not idx then
		return { ok = false, reason = "unknown", wallet = wallet, owned = owned }
	end
	local def = set.defs[idx]
	local current = owned[itemId] or 0
	if current >= Config.maxCopies then
		return { ok = false, reason = "maxCopies", wallet = wallet, owned = owned }
	end
	local price = Gacha.directPrice(def, cfg)
	if wallet < price then
		return { ok = false, reason = "funds", wallet = wallet, owned = owned }
	end

	local nextOwned = cloneOwned(owned)
	nextOwned[itemId] = current + 1
	return {
		ok = true,
		wallet = wallet - price,
		owned = nextOwned,
		price = price,
		itemId = itemId,
	}
end

return Gacha
