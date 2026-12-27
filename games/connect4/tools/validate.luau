-- 全アイテムを検査して問題を表示する（error があれば終了コード1）。
--   tools/luau.sh tools/validate.luau            検査（引数に数を渡すと、調べる場面の数。既定400）
--   tools/luau.sh tools/validate.luau -a ops     効果の部品と引数の一覧
local Effects = require("../src/shared/Effects")
local Items = require("../src/shared/Items")
local Validate = require("../src/shared/Validate")

local arg = (...)
if arg == "ops" then
	local names = {}
	for name in Effects.ops do
		table.insert(names, name)
	end
	table.sort(names)
	for _, name in names do
		local op = Effects.ops[name]
		local params = {}
		for key, p in op.params do
			local text = p.type
			if p.values then
				text = table.concat(p.values, "/")
			elseif p.type == "int" then
				text = `{p.min}-{p.max}`
			end
			if p.default ~= nil then
				text ..= ` ={tostring(p.default)}`
			end
			table.insert(params, `{key}: {text}`)
		end
		table.sort(params)
		print(`{name} — {op.doc}\n    {if #params > 0 then table.concat(params, "  |  ") else "(引数なし)"}`)
	end
	print(`{#names} primitives`)
	return
end

local start = os.clock()
local issues = Validate.run(Items.defs, { samples = tonumber(arg) or 400 })
for _, issue in issues do
	print(`{issue.level}\t{issue.id}\t{issue.code}\t{issue.msg}`)
end
local errors = Validate.errors(issues)
print(string.format("%d items, %d errors, %d warnings (%.1fs)", #Items.defs, errors, #issues - errors, os.clock() - start))
if errors > 0 then
	error("validation failed", 0)
end
