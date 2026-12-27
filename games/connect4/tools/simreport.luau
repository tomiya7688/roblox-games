-- 分けて動かした記録をまとめる。tools/sim.sh から使う（写した場所の中で実行される）。
-- 引数: pairs= starter= seed= missing= と、part=番号（../../parts/p番号.luau を読む）
-- 出力: "@@JSON" の次の行に JSON、"@@MD" の後に報告。
local Items = require("../src/shared/Items")
local ItemSet = require("../src/shared/ItemSet")
local Decks = require("./simlib/decks")
local Game = require("./simlib/game")
local Report = require("./simlib/report")

local arg, parts = {}, {}
for _, a in { ... } do
	local k, v = string.match(a, "^(%w+)=(.*)$")
	assert(k, `bad argument "{a}"`)
	if k == "part" then
		table.insert(parts, v)
	else
		arg[k] = tonumber(v)
	end
end

local games, labels, errorText = {}, {}, nil
for _, p in parts do
	local text = (require :: any)("../../parts/p" .. p)
	for line in string.gmatch(text, "[^\n]+") do
		local head = string.sub(line, 1, 2)
		if head == "G " then
			local g = assert(Game.decode(line), "bad record")
			table.insert(games, g)
		elseif head == "H " then
			labels[string.sub(line, 3)] = true
		elseif head == "E " then
			errorText = errorText or string.sub(line, 3)
		end
	end
end
local names = {}
for label in labels do
	table.insert(names, label)
end

local set = ItemSet.build(Items.defs)
local data = Report.build(
	set,
	games,
	Decks.generate(set, arg.pairs * 2, arg.seed),
	Decks.generate(set, arg.starter, arg.seed + 500000),
	Items.starter,
	{ ai = table.concat(names, " / "), seed = arg.seed, requestedPairs = arg.pairs }
)
if arg.missing and arg.missing > 0 then
	table.insert(data.notes, `{arg.missing} 個の分割が失敗して含まれていない`)
end
if errorText then
	table.insert(data.notes, `AIのエラー例: {errorText}`)
end
print("@@JSON")
print(Report.json(data))
print("@@MD")
print(Report.markdown(data))
