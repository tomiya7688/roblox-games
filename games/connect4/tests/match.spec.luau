local lib = require("./lib")
local Engine = require("../src/shared/Engine")
local ItemSet = require("../src/shared/ItemSet")
local Items = require("../src/shared/Items")
local Match = require("../src/shared/Match")

local set = ItemSet.build(Items.defs)
local deck = Items.starter

lib.test("match: rejects wrong seat, stale turn, and illegal actions", function()
	local m = Match.new(set, deck, deck, 42, { mode = "pvp", first = 1, now = 100 })
	local ok, reason = Match.submit(m, 2, 1, 101)
	lib.eq(ok, false)
	lib.eq(reason, "notYourTurn")

	ok, reason = Match.submit(m, 1, 1, 101, 99)
	lib.eq(ok, false)
	lib.eq(reason, "staleTurn")

	ok, reason = Match.submit(m, 1, 999999, 101)
	lib.eq(ok, false)
	lib.eq(reason, "illegal")

	ok = Match.submit(m, 1, 3, 105, 1)
	lib.eq(ok, true)
	lib.eq(m.state.p, 2)
	lib.eq(Match.remaining(m, 105), 30)
	lib.eq(Match.remaining(m, 120), 15)
end)

lib.test("match: timeout plays random non-item move and forfeits on 3rd consecutive", function()
	local m = Match.new(set, deck, deck, 7, { mode = "pvp", first = 1, now = 0 })
	local handBefore = #m.state.hand1

	-- 時間前は何もしない
	local acted, picked = Match.tick(m, 29)
	lib.eq(acted, false)
	lib.eq(picked, nil)

	-- 1回目: 席1時間切れ -> 手札は減らない
	acted, picked = Match.tick(m, 30)
	lib.eq(acted, true)
	lib.eq(picked ~= nil and picked < 65536, true)
	lib.eq(#m.state.hand1, handBefore)
	lib.eq(m.timeouts[1], 1)

	-- 席2は普通に置く
	lib.eq(Match.submit(m, 2, 1, 31), true)
	lib.eq(m.timeouts[2], 0)

	-- 2回目: 席1時間切れ
	acted = Match.tick(m, 61)
	lib.eq(acted, true)
	lib.eq(m.timeouts[1], 2)

	-- 席2は普通に置く
	lib.eq(Match.submit(m, 2, 2, 62), true)

	-- 3回目: 席1が連続3回時間切れ -> 席2の勝ち
	acted, picked = Match.tick(m, 92)
	lib.eq(acted, true)
	lib.eq(picked, nil)
	lib.eq(m.over, 2)
	lib.eq(m.why, "timeout")
	lib.eq(m.recorded, true)
	lib.eq(Match.isFinished(m), true)
end)

lib.test("match: leave forfeits in pvp and aborts unrecorded in cpu", function()
	local pvp = Match.new(set, deck, deck, 11, { mode = "pvp", first = 1, now = 0 })
	lib.eq(Match.leave(pvp, 1), true)
	lib.eq(pvp.over, 2)
	lib.eq(pvp.why, "forfeit")
	lib.eq(pvp.recorded, true)

	local cpu = Match.new(set, deck, deck, 11, { mode = "cpu", first = 1, now = 0 })
	lib.eq(Match.leave(cpu, 1), true)
	lib.eq(cpu.over, 0)
	lib.eq(cpu.why, "abort")
	lib.eq(cpu.recorded, false)
	lib.eq(Match.isFinished(cpu), true)
end)

lib.test("match: viewFor hides enemy hand and deck order", function()
	local m = Match.new(set, deck, deck, 99, { mode = "pvp", first = 1, now = 10 })
	local packet = Match.viewFor(m, 1, 15)
	lib.eq(packet.remaining, 25)
	lib.eq(packet.view.public.turn, 1)
	lib.eq(packet.view.enemyHandCount, 5)
	lib.eq(packet.view.public.hand2, nil)
	lib.eq(packet.view.public.deck2, nil)
	lib.eq(packet.view.public.rng, nil)
end)

lib.test("match: line victory marks result recorded", function()
	local m = Match.new(set, deck, deck, 3, { mode = "pvp", first = 1, now = 0 })
	-- 席1が列1に4つ並べる（席2は列2）
	for i = 1, 3 do
		lib.eq(Match.submit(m, 1, 1, i), true)
		lib.eq(Match.submit(m, 2, 2, i), true)
	end
	lib.eq(Match.submit(m, 1, 1, 4), true)
	local res = Match.result(m)
	lib.eq(res.over, 1)
	lib.eq(res.winner, 1)
	lib.eq(res.why, "line")
	lib.eq(res.recorded, true)
	lib.eq(Engine.DRAW, 6)
end)

return true
