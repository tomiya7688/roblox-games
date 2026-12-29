local lib = require("./lib")
local Tables = require("../src/shared/Tables")

lib.test("tables: two players seating starts pvp and clears table", function()
	local ts = Tables.new(2, 10)
	local ok, reason, pair = Tables.join(ts, 1, 100, 0)
	lib.eq(ok, true)
	lib.eq(reason, nil)
	lib.eq(pair, nil)

	local dupOk, dupReason = Tables.join(ts, 1, 100, 1)
	lib.eq(dupOk, false)
	lib.eq(dupReason, "alreadySeated")

	ok, reason, pair = Tables.join(ts, 1, 200, 2)
	lib.eq(ok, true)
	lib.eq(reason, nil)
	lib.eq(pair ~= nil and pair[1] == 100 and pair[2] == 200, true)
	lib.eq(ts.playerToTable[100], nil)
	lib.eq(ts.playerToTable[200], nil)
	lib.eq(#ts.tables[1].seats, 0)
end)

lib.test("tables: cpu option unlocks after wait seconds", function()
	local ts = Tables.new(2, 10)
	lib.eq(Tables.join(ts, 2, 300, 50), true)

	local ok, reason = Tables.startCpu(ts, 300, 59)
	lib.eq(ok, false)
	lib.eq(reason, "waiting")

	ok, reason = Tables.startCpu(ts, 300, 60)
	lib.eq(ok, true)
	lib.eq(reason, nil)
	lib.eq(ts.playerToTable[300], nil)
end)

lib.test("tables: switching tables leaves previous seat", function()
	local ts = Tables.new(2, 10)
	lib.eq(Tables.join(ts, 1, 10, 0), true)
	lib.eq(Tables.join(ts, 2, 10, 1), true)
	lib.eq(#ts.tables[1].seats, 0)
	lib.eq(#ts.tables[2].seats, 1)
	lib.eq(ts.playerToTable[10], 2)
	lib.eq(Tables.leave(ts, 10), true)
	lib.eq(#ts.tables[2].seats, 0)
end)

return true
