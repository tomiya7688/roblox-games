-- 1局を最後まで進めて記録する。
local Engine = require("../../src/shared/Engine")
local Rng = require("../../src/shared/Rng")
local View = require("../../src/shared/View")

local Game = {}

-- 席を入れ替えた状態にする。それぞれのデッキの並び（引く順）はそのまま。
function Game.swapSeats(s: any)
	s.hand1, s.hand2 = s.hand2, s.hand1
	s.deck1, s.deck2 = s.deck2, s.deck1
	s.dn1, s.dn2 = s.dn2, s.dn1
end

-- choose(view, seed) -> 行動。nil なら無作為な合法手。
-- AI のエラーや反則手は、無作為な合法手に差し替えて数える。
function Game.play(s: any, seed: number, choose: ((any, number) -> number)?): any
	local x = Rng.seed(seed + 77)
	local seen, used = { {}, {} }, { {}, {} }
	local plies, illegal, errors, message = 0, 0, 0, nil
	local function look()
		for _, card in s.hand1 do
			seen[1][card] = true
		end
		for _, card in s.hand2 do
			seen[2][card] = true
		end
	end
	look()
	while s.over == 0 do
		local p = s.p
		local acts = Engine.legal(s)
		x = Rng.next(x)
		local action = acts[x % #acts + 1]
		if choose then
			local ok, got = pcall(choose, View.of(s, p), seed * 1009 + plies)
			if not ok then
				errors += 1
				message = message or tostring(got)
			elseif table.find(acts, got) then
				action = got
			else
				illegal += 1
			end
		end
		if action >= 65536 then
			table.insert(used[p], action // 65536)
		end
		Engine.apply(s, action)
		plies += 1
		look()
	end
	local seenList = { {}, {} }
	for p = 1, 2 do
		for card in seen[p] do
			table.insert(seenList[p], card)
		end
		table.sort(seenList[p])
	end
	return {
		over = s.over, why = s.why, turns = s.turn, plies = plies,
		illegal = illegal, errors = errors, message = message,
		seen = seenList, used = used,
	}
end

local function list(t: { number }): string
	return if #t == 0 then "-" else table.concat(t, ",")
end

local function unlist(text: string): { number }
	local out = {}
	for n in string.gmatch(text, "%d+") do
		table.insert(out, tonumber(n) :: number)
	end
	return out
end

-- 1局 = 1行。kind: R=無作為どうし S=初期デッキ対無作為
function Game.encode(kind: string, pair: number, leg: number, r: any): string
	return table.concat({
		"G", kind, pair, leg, r.over, r.why, r.turns, r.plies, r.illegal, r.errors,
		list(r.seen[1]), list(r.used[1]), list(r.seen[2]), list(r.used[2]),
	}, " ")
end

function Game.decode(line: string): any?
	local f = string.split(line, " ")
	if f[1] ~= "G" or #f ~= 14 then
		return nil
	end
	return {
		kind = f[2], pair = tonumber(f[3]), leg = tonumber(f[4]), over = tonumber(f[5]), why = f[6],
		turns = tonumber(f[7]), plies = tonumber(f[8]), illegal = tonumber(f[9]), errors = tonumber(f[10]),
		seen = { unlist(f[11]), unlist(f[13]) }, used = { unlist(f[12]), unlist(f[14]) },
	}
end

return Game
