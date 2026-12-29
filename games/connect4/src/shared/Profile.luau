-- connect4 のプレイヤーデータ（所持品・通貨・編成デッキ・戦績）。
-- すべて新しい値を返し、入力は変更しない。
local Config = require("./Config")
local Deck = require("./Deck")

export type Record = {
	wins: number,
	losses: number,
	draws: number,
}

export type ProfileData = {
	version: number,
	currency: number,
	owned: { [string]: number }, -- itemId -> 所持枚数（上限 maxCopies）
	deck: { string },
	stats: {
		pvp: Record,
		cpu: Record,
	},
	session: string?,
}

local Profile = {}

local function cloneOwned(owned: { [string]: number }): { [string]: number }
	local out = {}
	for k, v in owned do
		out[k] = v
	end
	return out
end

local function copy(p: ProfileData): ProfileData
	return {
		version = p.version,
		currency = p.currency,
		owned = cloneOwned(p.owned),
		deck = table.clone(p.deck),
		stats = {
			pvp = { wins = p.stats.pvp.wins, losses = p.stats.pvp.losses, draws = p.stats.pvp.draws },
			cpu = { wins = p.stats.cpu.wins, losses = p.stats.cpu.losses, draws = p.stats.cpu.draws },
		},
		session = p.session,
	}
end

-- 初期デッキを持たせた新規プロフィールを作る。
function Profile.new(starterDeck: { string }, startCurrency: number?): ProfileData
	local owned: { [string]: number } = {}
	for _, id in starterDeck do
		owned[id] = math.min(Config.maxCopies, (owned[id] or 0) + 1)
	end
	return {
		version = 1,
		currency = startCurrency or 0,
		owned = owned,
		deck = table.clone(starterDeck),
		stats = {
			pvp = { wins = 0, losses = 0, draws = 0 },
			cpu = { wins = 0, losses = 0, draws = 0 },
		},
		session = nil,
	}
end

-- デッキがルール上使えて、かつ所持枚数を超えていないか検査する。
function Profile.checkDeck(p: ProfileData, set: any, ids: { string }): (boolean, string?)
	local ok, reason = Deck.check(set, ids)
	if not ok then
		return false, reason
	end
	local needed: { [string]: number } = {}
	for _, id in ids do
		needed[id] = (needed[id] or 0) + 1
		if needed[id] > (p.owned[id] or 0) then
			return false, "notOwned"
		end
	end
	return true
end

function Profile.setDeck(p: ProfileData, set: any, ids: { string }): (ProfileData, boolean, string?)
	local ok, reason = Profile.checkDeck(p, set, ids)
	if not ok then
		return p, false, reason
	end
	local q = copy(p)
	q.deck = table.clone(ids)
	return q, true
end

-- 対局結果を記録する。outcome は "win" / "loss" / "draw"。
function Profile.recordMatch(
	p: ProfileData,
	mode: "pvp" | "cpu",
	outcome: "win" | "loss" | "draw",
	rewardCurrency: number?
): ProfileData
	local q = copy(p)
	local rec = if mode == "pvp" then q.stats.pvp else q.stats.cpu
	if outcome == "win" then
		rec.wins += 1
	elseif outcome == "loss" then
		rec.losses += 1
	else
		rec.draws += 1
	end
	if rewardCurrency and rewardCurrency > 0 then
		q.currency += rewardCurrency
	end
	return q
end

-- 通貨と所持品を更新して返す（Gacha の結果を反映する用途）。
function Profile.withEconomy(p: ProfileData, currency: number, owned: { [string]: number }): ProfileData
	local q = copy(p)
	q.currency = currency
	q.owned = cloneOwned(owned)
	return q
end

return Profile
