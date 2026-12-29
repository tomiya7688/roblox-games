-- ロビーのテーブル待機・席管理（純粋な Luau）。
-- 2人そろうと対人戦開始、1人で cpuWaitSeconds 秒待てば CPU 戦を選べる。
export type TableSeat = {
	playerId: number,
	joinedAt: number,
}

export type TableState = {
	id: number,
	seats: { TableSeat },
}

export type TablesState = {
	tables: { TableState },
	playerToTable: { [number]: number },
	cpuWaitSeconds: number,
}

local Tables = {}

Tables.DEFAULT_CPU_WAIT = 10

function Tables.new(count: number, cpuWaitSeconds: number?): TablesState
	local list = table.create(count)
	for i = 1, count do
		list[i] = { id = i, seats = {} }
	end
	return {
		tables = list,
		playerToTable = {},
		cpuWaitSeconds = cpuWaitSeconds or Tables.DEFAULT_CPU_WAIT,
	}
end

local function removeFromTable(state: TablesState, playerId: number): boolean
	local tid = state.playerToTable[playerId]
	if tid == nil then
		return false
	end
	state.playerToTable[playerId] = nil
	local t = state.tables[tid]
	if t then
		for i, seat in t.seats do
			if seat.playerId == playerId then
				table.remove(t.seats, i)
				break
			end
		end
	end
	return true
end

function Tables.leave(state: TablesState, playerId: number): boolean
	return removeFromTable(state, playerId)
end

-- 戻り値: (ok, reason?, startedPair?)
-- 2人目が座ると席を空けて startedPair = { p1, p2 } を返す。
function Tables.join(state: TablesState, tableId: number, playerId: number, now: number): (boolean, string?, { number }?)
	local t = state.tables[tableId]
	if not t then
		return false, "noTable"
	end
	if state.playerToTable[playerId] == tableId then
		return false, "alreadySeated"
	end
	if #t.seats >= 2 then
		return false, "full"
	end

	removeFromTable(state, playerId)
	table.insert(t.seats, { playerId = playerId, joinedAt = now })
	state.playerToTable[playerId] = tableId

	if #t.seats == 2 then
		local p1 = t.seats[1].playerId
		local p2 = t.seats[2].playerId
		t.seats = {}
		state.playerToTable[p1] = nil
		state.playerToTable[p2] = nil
		return true, nil, { p1, p2 }
	end
	return true
end

-- 1人で一定時間待ったか判定する。
function Tables.canStartCpu(state: TablesState, playerId: number, now: number): (boolean, string?)
	local tid = state.playerToTable[playerId]
	if tid == nil then
		return false, "notSeated"
	end
	local t = state.tables[tid]
	if not t or #t.seats ~= 1 or t.seats[1].playerId ~= playerId then
		return false, "notAlone"
	end
	if now - t.seats[1].joinedAt < state.cpuWaitSeconds then
		return false, "waiting"
	end
	return true
end

-- CPU戦を開始できるなら席を空けて true を返す。
function Tables.startCpu(state: TablesState, playerId: number, now: number): (boolean, string?)
	local ok, reason = Tables.canStartCpu(state, playerId, now)
	if not ok then
		return false, reason
	end
	removeFromTable(state, playerId)
	return true
end

-- クライアント送信用の公開スナップショット。
function Tables.snapshot(state: TablesState, now: number)
	local out = table.create(#state.tables)
	for i, t in state.tables do
		local waitSec = 0
		if #t.seats == 1 then
			waitSec = math.max(0, now - t.seats[1].joinedAt)
		end
		out[i] = {
			id = t.id,
			count = #t.seats,
			playerIds = if #t.seats == 1 then { t.seats[1].playerId } else {},
			waitSec = waitSec,
			canStartCpu = #t.seats == 1 and waitSec >= state.cpuWaitSeconds,
		}
	end
	return out
end

return Tables
