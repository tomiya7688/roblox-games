local lib = require("./lib")
local Config = require("../src/shared/Config")
local Gacha = require("../src/shared/Gacha")
local ItemSet = require("../src/shared/ItemSet")
local Items = require("../src/shared/Items")
local Rng = require("../src/shared/Rng")

local set = ItemSet.build(Items.defs)

lib.test("gacha: odds sum to 1 and cover all rarities", function()
	local odds = Gacha.odds(set)
	lib.eq(#odds == #set.defs, true)
	local sum = 0
	for _, entry in odds do
		lib.eq(entry.probability > 0, true)
		sum += entry.probability
	end
	lib.eq(math.abs(sum - 1) < 1e-9, true)
end)

lib.test("gacha: pull is deterministic, deducts currency, and refunds duplicates", function()
	local rng0 = Rng.seed(12345)
	local owned = {}
	local r1 = Gacha.pull(set, 1000, owned, rng0, 5)
	local r2 = Gacha.pull(set, 1000, owned, rng0, 5)
	lib.eq(r1.ok, true)
	lib.eq(r2.ok, true)
	lib.eq(r1.wallet, r2.wallet)
	lib.eq(#r1.results, 5)
	for i = 1, 5 do
		lib.eq(r1.results[i].itemId, r2.results[i].itemId)
	end
	-- 元の owned は変更されていない
	lib.eq(next(owned), nil)

	-- 既に全部 maxCopies 持っていれば、必ず重複返金になる
	local full = {}
	for _, def in set.defs do
		full[def.id] = Config.maxCopies
	end
	local dup = Gacha.pull(set, 500, full, rng0, 1)
	lib.eq(dup.ok, true)
	lib.eq(dup.results[1].isDuplicate, true)
	lib.eq(dup.results[1].refund > 0, true)
	lib.eq(dup.wallet, 500 - Gacha.defaults.pullCost + dup.results[1].refund)
end)

lib.test("gacha: rejects insufficient funds and invalid pull count", function()
	local rng0 = Rng.seed(1)
	local badFunds = Gacha.pull(set, 50, {}, rng0, 1)
	lib.eq(badFunds.ok, false)
	lib.eq(badFunds.reason, "funds")

	local badCount = Gacha.pull(set, 500, {}, rng0, 0)
	lib.eq(badCount.ok, false)
	lib.eq(badCount.reason, "count")
end)

lib.test("gacha: buyDirect enforces unknown, maxCopies, and funds", function()
	local target = set.defs[1]
	local price = Gacha.directPrice(target)

	local badId = Gacha.buyDirect(set, 99999, {}, "noSuchItem")
	lib.eq(badId.ok, false)
	lib.eq(badId.reason, "unknown")

	local badFunds = Gacha.buyDirect(set, price - 1, {}, target.id)
	lib.eq(badFunds.ok, false)
	lib.eq(badFunds.reason, "funds")

	local ok1 = Gacha.buyDirect(set, price, {}, target.id)
	lib.eq(ok1.ok, true)
	lib.eq(ok1.wallet, 0)
	lib.eq(ok1.owned[target.id], 1)

	local maxed = Gacha.buyDirect(set, 99999, { [target.id] = Config.maxCopies }, target.id)
	lib.eq(maxed.ok, false)
	lib.eq(maxed.reason, "maxCopies")
end)

return true
