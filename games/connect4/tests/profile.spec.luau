local lib = require("./lib")
local Gacha = require("../src/shared/Gacha")
local ItemSet = require("../src/shared/ItemSet")
local Items = require("../src/shared/Items")
local Profile = require("../src/shared/Profile")
local Rng = require("../src/shared/Rng")

local set = ItemSet.build(Items.defs)

lib.test("profile: new grants starter deck copies and validates ownership", function()
	local p = Profile.new(Items.starter, 300)
	lib.eq(p.currency, 300)
	local ok, reason = Profile.checkDeck(p, set, Items.starter)
	lib.eq(ok, true)
	lib.eq(reason, nil)

	-- 持っていないカードを入れたデッキは拒否
	local unownedId = nil
	for _, def in set.defs do
		if p.owned[def.id] == nil then
			unownedId = def.id
			break
		end
	end
	lib.eq(unownedId ~= nil, true)
	local badDeck = table.clone(Items.starter)
	badDeck[1] = unownedId
	local p2, setOk, setReason = Profile.setDeck(p, set, badDeck)
	lib.eq(setOk, false)
	lib.eq(setReason, "notOwned")
	lib.eq(p2, p)
end)

lib.test("profile: recordMatch tracks pvp and cpu separately and is immutable", function()
	local p = Profile.new(Items.starter, 0)
	local p1 = Profile.recordMatch(p, "pvp", "win", 50)
	local p2 = Profile.recordMatch(p1, "cpu", "loss", 10)
	local p3 = Profile.recordMatch(p2, "pvp", "draw", 20)

	lib.eq(p.currency, 0)
	lib.eq(p.stats.pvp.wins, 0)
	lib.eq(p3.currency, 80)
	lib.eq(p3.stats.pvp.wins, 1)
	lib.eq(p3.stats.pvp.draws, 1)
	lib.eq(p3.stats.cpu.losses, 1)
end)

lib.test("profile: integrates with gacha results", function()
	local p = Profile.new(Items.starter, 500)
	local res = Gacha.pull(set, p.currency, p.owned, Rng.seed(2026), 2)
	lib.eq(res.ok, true)
	local updated = Profile.withEconomy(p, res.wallet, res.owned)
	lib.eq(updated.currency, res.wallet)
	lib.eq(p.currency, 500)
end)

return true
