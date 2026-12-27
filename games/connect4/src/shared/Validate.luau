-- アイテム定義の検査。Validate.run(defs) -> { { level="error"|"warn", id, code, msg } }
-- 上位互換は2通りで調べる。
--   behaviour: 実際の盤面で「できること」を全部比べ、同じかそれ以下のコストで全部含むもの
--   structure: 同じ効果の並びで、数や範囲が勝り、得なおまけが付き、代償が少ないもの
local Config = require("./Config")
local Deck = require("./Deck")
local Effects = require("./Effects")
local Engine = require("./Engine")
local ItemSet = require("./ItemSet")
local Rng = require("./Rng")

local Validate = {}

local ITEM_KEYS = {
	id = true, name = true, desc = true, cost = true, rarity = true, free = true,
	targets = true, rel = true, effects = true, when = true,
}

local function isInt(v: any, min: number, max: number): boolean
	return type(v) == "number" and v % 1 == 0 and v >= min and v <= max
end

----------------------------------------------------------------
-- 書き方

local function checkWhen(when: any, fail: (string, string) -> ())
	if when == nil then
		return
	end
	if type(when) ~= "table" or not Effects.conds[when.cond] then
		fail("when", "unknown condition")
	elseif when.n ~= nil and not isInt(when.n, 0, Config.maxTurns) then
		fail("when", "n must be an integer")
	end
	for k in if type(when) == "table" then when else {} do
		if k ~= "cond" and k ~= "n" and k ~= "no" then
			fail("when", `unknown key "{k}"`)
		end
	end
end

local function checkEffect(def: any, effect: any, kinds: { string }, used: { [number]: boolean }, fail: (string, string) -> ())
	local op = Effects.ops[effect.op]
	if not op then
		fail("op", `unknown op "{effect.op}"`)
		return
	end
	local function slot(v: any, kind: string): boolean
		local i = if v == "t1" then 1 elseif v == "t2" then 2 else nil
		if i and kinds[i] == kind then
			used[i] = true
			return true
		end
		return false
	end
	for k in effect do
		if k ~= "op" and k ~= "when" and not op.params[k] then
			fail("param", `{effect.op}: unknown param "{k}"`)
		end
	end
	checkWhen(effect.when, fail)
	for name, spec in op.params do
		local v = effect[name]
		local ok = true
		if v == nil then
			ok = spec.default ~= nil
		elseif v == false and spec.default == false then
			ok = true
		elseif spec.type == "int" then
			ok = isInt(v, spec.min, spec.max)
		elseif spec.type == "bool" then
			ok = type(v) == "boolean"
		elseif spec.type == "enum" then
			ok = table.find(spec.values, v) ~= nil
		elseif spec.type == "marks" then
			ok = type(v) == "table"
			for _, m in if ok then v else {} do
				ok = ok and table.find(spec.values, m) ~= nil
			end
		elseif spec.type == "slotcol" then
			if v == "both" and spec.extra then
				ok = slot("t1", "column") and slot("t2", "column")
			else
				ok = isInt(v, 1, 5) or slot(v, "column") or (spec.extra ~= nil and table.find(spec.extra, v) ~= nil)
			end
		elseif spec.type == "slotrow" then
			ok = isInt(v, 1, 5) or slot(v, "row")
		elseif spec.type == "side" then
			ok = v == "left" or v == "right" or slot(v, "side")
		elseif spec.type == "card" then
			ok = slot(v, spec.kind)
		elseif spec.type == "region" then
			ok = type(v) == "string" and Effects.region(v, kinds) ~= nil
			if ok then
				used[1] = used[1] or v == "both" or string.sub(v, 1, 2) == "t1"
				used[2] = used[2] or v == "both" or string.sub(v, 1, 2) == "t2"
			end
		end
		if not ok then
			fail("param", `{effect.op}: bad value for "{name}": {tostring(v)}`)
		end
	end
	for i, kind in op.needs or {} do
		if kinds[i] ~= kind then
			fail("targets", `{effect.op} needs target {i} to be a {kind}`)
		end
		used[i] = true
	end
	if effect.op == "empower" and not def.free then
		fail("free", "empower only works on free items")
	end
	if effect.boom and op.params.timer and not effect.timer then
		fail("param", `{effect.op}: boom needs timer`)
	end
	if effect.op == "discard" and effect.card and effect.who ~= "me" then
		fail("param", 'discard: card needs who = "me"')
	end
end

local function checkDef(def: any, seen: { [string]: boolean }, add: (string, string, string, string) -> ())
	local id = tostring(def.id)
	local bad = false
	local function fail(code: string, msg: string)
		bad = true
		add("error", id, code, msg)
	end
	if type(def.id) ~= "string" or not string.match(def.id, "^%l[%w]*$") then
		fail("id", "id must be lowerCamelCase letters and digits")
	end
	if seen[id] then
		fail("id", "duplicate id")
	end
	seen[id] = true
	for k in def do
		if not ITEM_KEYS[k] then
			fail("key", `unknown key "{k}"`)
		end
	end
	if type(def.name) ~= "string" or def.name == "" or type(def.desc) ~= "string" or def.desc == "" then
		fail("text", "name and desc are required")
	elseif (utf8.len(def.desc) or 0) > 60 then
		add("warn", id, "text", "desc is longer than 60 characters")
	end
	if not isInt(def.cost, Config.minCost, Config.maxCost) then
		fail("cost", `cost must be an integer {Config.minCost}-{Config.maxCost}`)
	end
	if not table.find(Config.rarities, def.rarity) then
		fail("rarity", `unknown rarity "{tostring(def.rarity)}"`)
	end
	if def.free ~= nil and type(def.free) ~= "boolean" then
		fail("free", "free must be a boolean")
	end

	local targets, kinds = def.targets or {}, {}
	if #targets > 2 then
		fail("targets", "at most 2 targets")
	end
	for i, t in targets do
		local whos = (ItemSet.targetWho :: any)[t.kind]
		if not whos then
			fail("targets", `unknown target kind "{tostring(t.kind)}"`)
		elseif t.who and not table.find(whos, t.who) then
			fail("targets", `{t.kind}: unknown who "{t.who}"`)
		end
		for k in t do
			if k ~= "kind" and k ~= "who" and not (t.kind == "cell" and (k == "top" or k == "unguarded")) then
				fail("targets", `{tostring(t.kind)}: unknown key "{k}"`)
			end
		end
		kinds[i] = t.kind
	end
	if def.rel and (not (ItemSet.rels :: any)[def.rel] or #targets ~= 2) then
		fail("rel", "rel must be a known name and needs 2 targets")
	end
	checkWhen(def.when, fail)

	local used = {}
	if type(def.effects) ~= "table" or #def.effects == 0 then
		fail("effects", "at least one effect is required")
	else
		for _, effect in def.effects do
			checkEffect(def, effect, kinds, used, fail)
		end
		for i in targets do
			if not used[i] and not bad then
				fail("targets", `target {i} is never used`)
			end
		end
	end
	return not bad
end

----------------------------------------------------------------
-- 上位互換: 効果の並び

local function same(a: any, b: any): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for k, v in a do
		if not same(v, b[k]) then
			return false
		end
	end
	for k in b do
		if a[k] == nil then
			return false
		end
	end
	return true
end

-- 範囲 a が b をいつも含むか
local function covers(a: string, b: string, kinds: { string }): boolean
	if a == "tops" or b == "tops" or string.find(a, "%.top$") or string.find(b, "%.top$") then
		return a == b -- 盤によって変わるので比べない
	end
	local fa, fb = Effects.region(a, kinds) :: any, Effects.region(b, kinds) :: any
	local function values(kind: string?): { number }
		local list = {}
		if kind == "cell" then
			for c = 0, 4 do
				for r = 0, 4 do
					table.insert(list, c * 6 + r)
				end
			end
		else
			list = { 1, 2, 3, 4, 5 }
		end
		return list
	end
	for _, t1 in values(kinds[1]) do
		for _, t2 in values(kinds[2]) do
			if bit32.band(fb({}, t1, t2), bit32.bnot(fa({}, t1, t2))) ~= 0 then
				return false
			end
		end
	end
	return true
end

-- 効果 a は効果 b と同じか、使う側にとって上か
local function effectAtLeast(a: any, b: any, kinds: { string }): boolean
	if a.op ~= b.op or (a.when and not same(a.when, b.when)) then
		return false
	end
	local op = Effects.ops[a.op]
	local pa, pb = ItemSet.withDefaults(a), ItemSet.withDefaults(b)
	local sign = op.gain(pb)
	if op.gain(pa) ~= sign then
		return false
	end
	for name, spec in op.params do
		local va, vb = pa[name], pb[name]
		if same(va, vb) then
			continue
		end
		if spec.better == "down" then
			-- 制約（true が損）
			if va then
				return false
			end
		elseif spec.type == "marks" then
			-- お守りだけが余分に付いているなら上
			local extra = table.clone(va or {})
			for _, m in vb or {} do
				local at = table.find(extra, m)
				if not at then
					return false
				end
				table.remove(extra, at)
			end
			if #extra ~= 1 or extra[1] ~= "guard" then
				return false
			end
		elseif spec.better == "up" and sign ~= 0 then
			local more, less = va, vb
			if sign < 0 then
				more, less = vb, va
			end
			if spec.type == "region" then
				if not covers(more, less, kinds) then
					return false
				end
			elseif spec.type == "bool" then
				if not more then
					return false
				end
			else
				-- random のように false=全部 のもの
				if more ~= false and (less == false or more < less) then
					return false
				end
			end
		else
			return false
		end
	end
	return true
end

local function structureAtLeast(a: any, b: any): boolean
	if not same(a.targets or {}, b.targets or {}) or (a.rel or "any") ~= (b.rel or "any") then
		return false
	end
	if a.when and not same(a.when, b.when) then
		return false
	end
	local kinds = {}
	for i, t in a.targets or {} do
		kinds[i] = t.kind
	end
	-- a の余りは得なものだけ、b の余りは代償だけなら、a が上。並べ方を全部試す
	local ea, eb = a.effects, b.effects
	local function match(i: number, j: number): boolean
		if i > #ea and j > #eb then
			return true
		end
		if i <= #ea and j <= #eb and effectAtLeast(ea[i], eb[j], kinds) and match(i + 1, j + 1) then
			return true
		end
		if i <= #ea and Effects.ops[ea[i].op].gain(ItemSet.withDefaults(ea[i])) > 0 and match(i + 1, j) then
			return true
		end
		return j <= #eb and Effects.ops[eb[j].op].gain(ItemSet.withDefaults(eb[j])) < 0 and match(i, j + 1)
	end
	return match(1, 1)
end

----------------------------------------------------------------
-- 上位互換: 実際にできること

local function sorted(list: { number }): string
	local copy = table.clone(list)
	table.sort(copy)
	return table.concat(copy, ",")
end

local function signature(s: any): string
	return table.concat({
		s.a, s.b, s.stone, s.guard, s.fix, s.t0, s.t1, s.boom, s.buff,
		s.st1, s.st2, s.tr1, s.tr2, s.w1, s.w2, s.dn1, s.dn2,
		sorted(s.hand1), sorted(s.hand2), sorted(s.used1), sorted(s.used2), #s.rev1, #s.rev2,
	}, "|")
end

-- いろいろな場面を、無作為な対局から集める。
function Validate.sampleStates(set: any, count: number, seed: number): { any }
	local states, x = {}, Rng.seed(seed)
	for game = 1, count * 20 do
		if #states >= count then
			break
		end
		local s = Engine.new(set, Deck.random(set, seed + game * 2, 0), Deck.random(set, seed + game * 2 + 1, 0), seed + game)
		x = Rng.next(x)
		local stop = 3 + x % 22
		while s.over == 0 and not (s.turn >= stop and s.free == 0 and s.buff == 0) do
			local acts = Engine.legal(s)
			x = Rng.next(x)
			Engine.apply(s, acts[x % #acts + 1])
		end
		if s.over == 0 then
			table.insert(states, s)
		end
	end
	return states
end

-- outcomes[アイテム番号][場面番号] = 結果の集合 または nil（使えない）
local function outcomes(set: any, states: { any }): ({ any }, { number }, { number })
	local all, legalCount, most = {}, {}, {}
	for i, item in set.items do
		all[i], legalCount[i], most[i] = {}, 0, 0
		for j, s in states do
			local me = s.p
			if item.when and not item.when(s, me) then
				continue
			end
			local holding = Engine.clone(s)
			Effects.push(holding, "hand" .. me, i)
			local results, n = {}, 0
			ItemSet.eachTarget(holding, me, item, function(t1, t2)
				local probe = Engine.clone(s)
				if ItemSet.exec(item, probe, me, t1, t2) == 1 then
					results[signature(probe)] = true
					n += 1
				end
			end)
			if n > 0 then
				all[i][j] = results
				legalCount[i] += 1
				most[i] = math.max(most[i], n)
			end
		end
	end
	return all, legalCount, most
end

local function behaviourAtLeast(a: any, b: any, states: number): boolean
	for j = 1, states do
		if b[j] then
			if not a[j] then
				return false
			end
			for sig in b[j] do
				if not a[j][sig] then
					return false
				end
			end
		end
	end
	return true
end

----------------------------------------------------------------

-- options = { samples = 場面の数（既定150、0なら場面を使う検査を省く）, seed = 数 }
function Validate.run(defs: { any }, options: any?): { any }
	local opt = options or {}
	local issues = {}
	local function add(level: string, id: string, code: string, msg: string)
		table.insert(issues, { level = level, id = id, code = code, msg = msg })
	end

	local seen, allOk = {}, true
	for _, def in defs do
		allOk = checkDef(def, seen, add) and allOk
	end
	if #defs > 255 then
		add("error", "*", "count", "at most 255 items (action encoding)")
		allOk = false
	end
	if not allOk then
		return issues -- 書き方が直るまで、これ以上は調べられない
	end

	local set = ItemSet.build(defs)
	local count = opt.samples or 150
	local states = if count > 0 then Validate.sampleStates(set, count, opt.seed or 1) else {}
	local results, legalCount, most = outcomes(set, states)

	for i, a in defs do
		if #states > 0 then
			if legalCount[i] < 5 then
				add("warn", a.id, "rare", `usable in only {legalCount[i]} of {#states} sampled states`)
			end
			if most[i] > 60 then
				add("warn", a.id, "wide", `up to {most[i]} choices at once; too many to search or explain`)
			end
		end
		for j, b in defs do
			if i == j or a.cost > b.cost or (b.free and not a.free) then
				continue
			end
			local how = if structureAtLeast(a, b)
				then "structure"
				elseif legalCount[j] >= 5 and behaviourAtLeast(results[i], results[j], #states) then "behaviour"
				else nil
			if how then
				add("error", a.id, "better", `at least as good as "{b.id}" in every way ({how}), cost {a.cost} <= {b.cost}`)
			end
		end
	end

	-- レア度が高いほど、平均コストは高いはず
	local last, lastName = 0, ""
	for _, rarity in Config.rarities do
		local sum, n = 0, 0
		for _, def in defs do
			if def.rarity == rarity then
				sum += def.cost
				n += 1
			end
		end
		if n > 0 then
			if sum / n < last then
				add("warn", "*", "rarity", `average cost of {rarity} is below {lastName}`)
			end
			last, lastName = sum / n, rarity
		end
	end
	return issues
end

function Validate.errors(issues: { any }): number
	local n = 0
	for _, issue in issues do
		if issue.level == "error" then
			n += 1
		end
	end
	return n
end

return Validate
