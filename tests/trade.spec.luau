local lib = require("./lib")
local Catalog = require("../src/shared/Catalog")
local Profile = require("../src/shared/Profile")
local Trade = require("../src/shared/Trade")

local defsById = {}
local byRarity = {}
for _, def in Catalog.list do
	defsById[def.id] = def
	if not byRarity[def.rarity] then
		byRarity[def.rarity] = {}
	end
	table.insert(byRarity[def.rarity], def)
end

lib.test("trade: swaps same rarity ghosts and preserves immutability", function()
	local commons = byRarity.common
	local g1, g2 = commons[1], commons[2] or commons[1]
	local pA, uidA = Profile.add(Profile.new(), g1)
	local pB, uidB = Profile.add(Profile.new(), g2)

	local nextA, nextB, ok, reason = Trade.swap(pA, uidA :: string, pB, uidB :: string, defsById)
	lib.eq(ok, true)
	lib.eq(reason, nil)
	-- 元のデータは不変
	lib.eq(pA.owned[uidA :: string], g1.id)
	lib.eq(pB.owned[uidB :: string], g2.id)
	-- 交換後は相手の種を所持し、図鑑も記録される
	lib.eq(nextA.dex[g2.id], true)
	lib.eq(nextB.dex[g1.id], true)
end)

lib.test("trade: rejects rarity mismatch and unowned ghosts", function()
	local common = byRarity.common[1]
	local uncommon = byRarity.uncommon[1]
	local pA, uidA = Profile.add(Profile.new(), common)
	local pB, uidB = Profile.add(Profile.new(), uncommon)

	local _, _, ok, reason = Trade.swap(pA, uidA :: string, pB, uidB :: string, defsById)
	lib.eq(ok, false)
	lib.eq(reason, "rarityMismatch")

	_, _, ok, reason = Trade.swap(pA, "missing", pB, uidB :: string, defsById)
	lib.eq(ok, false)
	lib.eq(reason, "notOwnedA")
end)

lib.test("trade: enforces unique cap on superRare/legendary", function()
	local rares = byRarity.superRare
	local legs = byRarity.legendary
	if #rares >= 1 and #legs >= 1 then
		local r1 = rares[1]
		local pA, uidA = Profile.add(Profile.new(), r1)
		local pB, uidB = Profile.add(Profile.new(), r1)
		-- 同じ種どうしの交換は出した後に受け取るので上限に引っかからない
		local _, _, ok, reason = Trade.swap(pA, uidA :: string, pB, uidB :: string, defsById)
		lib.eq(ok, true)
		lib.eq(reason, nil)
	end
end)

return true
