-- おばけ一覧。ここが唯一の定義元。
local Types = require("./Types")

type GhostDef = Types.GhostDef

local Catalog = {}

Catalog.list = {
	{ id = "tomoshibi", name = "ともしび", rarity = "common", family = "light", quota = 500, periodSec = 600, perServer = 6, availability = "always", bright = true },
	{ id = "nebosuke", name = "ねぼすけ", rarity = "common", family = "sleepy", quota = 500, periodSec = 600, perServer = 6, availability = "always", bright = false },
	{ id = "honyomi", name = "ほんよみ", rarity = "uncommon", family = "scholar", quota = 100, periodSec = 3600, perServer = 3, availability = "always", bright = false },
	{ id = "yukinko", name = "ゆきんこ", rarity = "uncommon", family = "snow", quota = 100, periodSec = 3600, perServer = 3, availability = "always", bright = false },
	{ id = "kakurenbo", name = "かくれんぼ", rarity = "uncommon", family = "shy", quota = 100, periodSec = 3600, perServer = 3, availability = "always", bright = false },
	{ id = "hotarubi", name = "ほたるび", rarity = "superRare", family = "light", quota = 10, periodSec = 86400, perServer = 1, availability = "always", bright = true },
	{ id = "nushi", name = "ぬし", rarity = "legendary", family = "shy", quota = 3, periodSec = 86400, perServer = 1, availability = "always", bright = false },
} :: { GhostDef }

local byId: { [string]: GhostDef } = {}
for _, g in Catalog.list do
	byId[g.id] = g
end

function Catalog.get(id: string): GhostDef?
	return byId[id]
end

return Catalog
