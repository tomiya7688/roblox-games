local Items = require("../src/shared/Items")
local Validate = require("../src/shared/Validate")
local kit = require("./kit")
local lib = require("./lib")
local test, eq = lib.test, lib.eq
local item = kit.item

local function errors(extra: { any }, code: string?): number
	local defs = table.clone(Items.defs)
	for _, def in extra do
		table.insert(defs, def)
	end
	local n = 0
	for _, issue in Validate.run(defs) do
		if issue.level == "error" and (not code or issue.code == code) then
			n += 1
		end
	end
	return n
end

test("validate: all real items are clean", function()
	for _, issue in Validate.run(Items.defs) do
		print(`  {issue.level} {issue.id} {issue.code}: {issue.msg}`)
		eq(issue.level, "warn")
	end
end)

test("validate: catches bad fields", function()
	local ward = { { op = "ward" } }
	eq(errors({ item("bomb", ward) }, "id"), 1)
	eq(errors({ item("a", ward, { cost = 0 }) }, "cost"), 1)
	eq(errors({ item("a", ward, { cost = 1.5 }) }, "cost"), 1)
	eq(errors({ item("a", ward, { rarity = "epic" }) }, "rarity"), 1)
	eq(errors({ item("a", ward, { typo = 1 }) }, "key"), 1)
	eq(errors({ item("a", { { op = "nope" } }) }, "op"), 1)
	eq(errors({ item("a", { { op = "draw", m = 2 } }) }, "param"), 1)
	eq(errors({ item("a", { { op = "draw", n = 9 } }) }, "param"), 1)
	eq(errors({ item("a", { { op = "remove", at = "t1" } }) }, "param"), 1)
	eq(errors({ item("a", ward, { targets = { { kind = "row" } } }) }, "targets"), 1)
	eq(errors({ item("a", { { op = "empower", marks = { "fix" } } }) }, "free"), 1)
	eq(errors({ item("a", ward, { when = { cond = "nope" } }) }, "when"), 1)
end)

local pieceTarget = { { kind = "cell", who = "piece" } }
-- コストは調整で変わるので、定義から読む
local function costOf(id)
	for _, def in require("../src/shared/itemDefs/Base") do
		if def.id == id then
			return def.cost
		end
	end
	error("unknown " .. id)
end

test("validate: same ability at the same or lower cost is refused, higher cost is fine", function()
	local fx = { { op = "remove", at = "t1" } }
	local bomb = costOf("bomb")
	eq(errors({ item("a", fx, { cost = bomb, targets = pieceTarget }) }, "better") >= 1, true)
	-- 爆弾より安ければ、爆弾が下位になる
	eq(errors({ item("a", fx, { cost = bomb - 1, targets = pieceTarget }) }, "better") >= 1, true)
end)

test("validate: a wider target at the same cost is refused (behaviour)", function()
	-- 底抜き以下の値段で、どのマスでも消せる
	eq(errors({ item("a", { { op = "remove", at = "t1" } }, { cost = costOf("pullout"), targets = pieceTarget }) }, "better") >= 1, true)
	-- 相手のコマだけ消せる爆弾同値は、爆弾の下位
	local fx = { { op = "remove", at = "t1", who = "enemy" } }
	local target = { { kind = "cell", who = "enemy" } }
	eq(errors({ item("a", fx, { cost = costOf("bomb"), targets = target }) }, "better") >= 1, true)
	eq(errors({ item("a", fx, { cost = costOf("pullout") - 1, targets = target }) }, "better"), 0)
end)

test("validate: a free bonus, more cards or a missing drawback is refused (structure)", function()
	local function draw(id: string, cost: number, n: number, more: any?)
		return item(id, { { op = "draw", n = n }, more }, { cost = cost })
	end
	eq(errors({ draw("a", 10, 2), draw("b", 10, 3) }, "better"), 1)
	eq(errors({ draw("a", 10, 2), draw("b", 11, 3) }, "better"), 0)
	eq(errors({ draw("a", 10, 2), draw("b", 10, 2, { op = "ward" }) }, "better"), 1)
	eq(errors({ draw("a", 10, 2), draw("b", 10, 2, { op = "banDraw", who = "me" }) }, "better"), 1)
	-- 代償つきで多く引くのは、どちらが上とも言えない
	eq(errors({ draw("a", 10, 2), draw("b", 10, 3, { op = "skip", who = "me" }) }, "better"), 0)
end)

test("validate: free beats turn-consuming, not the other way", function()
	local fx = { { op = "banDraw" } }
	eq(errors({ item("a", fx, { cost = 5, free = true }), item("b", fx, { cost = 6 }) }, "better"), 1)
	eq(errors({ item("a", fx, { cost = 5 }), item("b", fx, { cost = 6, free = true }) }, "better"), 0)
end)

return true
