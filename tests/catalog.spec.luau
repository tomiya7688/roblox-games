local lib = require("./lib")
local Catalog = require("../src/shared/Catalog")

local test, eq = lib.test, lib.eq

test("catalog has 7 unique ids and every rarity", function()
	local seen, rar = {}, {}
	for _, g in Catalog.list do
		eq(seen[g.id], nil)
		seen[g.id] = true
		rar[g.rarity] = true
	end
	eq(#Catalog.list, 7)
	eq(rar.common and rar.uncommon and rar.superRare and rar.legendary, true)
end)

test("unknown id is nil", function()
	eq(Catalog.get("x"), nil)
end)
