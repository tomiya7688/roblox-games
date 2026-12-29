-- 全アイテムの定義と初期デッキ。items/ にファイルを足したら、files に1行足す。
local files = {
	require("./itemDefs/Base"),
	require("./itemDefs/Place"),
	require("./itemDefs/Control"),
	require("./itemDefs/Cards"),
	require("./itemDefs/Motion"),
}

local Items = {}

Items.defs = {}
for _, list in files do
	for _, def in list do
		table.insert(Items.defs, def)
	end
end

Items.starter = {
	"mvKururi", "mvKururi", "mvHanten", "mvHanten", "plKugiuchi", "plKugiuchi", "charm", "charm", "plMamoriShirushi", "cdDiscardDraw",
}

return Items
