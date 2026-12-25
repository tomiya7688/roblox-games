-- 全サーバー共有の在庫ルール。Roblox に依存しない純粋な関数だけを置く。
-- どの関数も入力を書き換えず、新しい状態を返す（UpdateAsync の中でそのまま使える）。
local Config = require("./Config")
local Types = require("./Types")

type GhostDef = Types.GhostDef

export type Alloc = { count: number, expiresAt: number }
export type StockState = {
	available: number, -- どのサーバーにも割り当てていない数
	lastRefill: number, -- 直近の補充期間が始まった時刻
	alloc: { [string]: Alloc }, -- サーバーIDごとの割り当て
}

local Stock = {}

local function copy(state: StockState): StockState
	local alloc = {}
	for serverId, a in state.alloc do
		alloc[serverId] = { count = a.count, expiresAt = a.expiresAt }
	end
	return { available = state.available, lastRefill = state.lastRefill, alloc = alloc }
end

function Stock.new(def: GhostDef, now: number): StockState
	return { available = def.quota, lastRefill = now, alloc = {} }
end

-- 期限切れの割り当てを戻してから、期間が過ぎていれば補充する。
function Stock.sync(state: StockState, def: GhostDef, now: number): StockState
	local s = copy(state)
	local allocated = 0
	for serverId, a in s.alloc do
		if now >= a.expiresAt then
			s.available += a.count
			s.alloc[serverId] = nil
		else
			allocated += a.count
		end
	end

	local periods = math.floor((now - s.lastRefill) / def.periodSec)
	if periods >= 1 then
		-- 呼ぶのが遅れても補充の区切りはずらさない。
		s.lastRefill += periods * def.periodSec
		local limitedOut = def.availability ~= "always" and def.quota == 0
		if not limitedOut then
			-- 返却で quota を超えた分は削らない。
			s.available = math.max(s.available, def.quota - allocated)
		end
	end
	return s
end

-- このサーバーの保持が perServer になるまで在庫から移し、期限を延ばす。戻り値の数は保持数。
function Stock.allocate(state: StockState, def: GhostDef, serverId: string, now: number): (StockState, number)
	local s = Stock.sync(state, def, now)
	local held = if s.alloc[serverId] then s.alloc[serverId].count else 0
	local moved = math.max(0, math.min(def.perServer - held, s.available))
	s.available -= moved
	held += moved
	if held > 0 then
		s.alloc[serverId] = { count = held, expiresAt = now + Config.ALLOC_TTL }
	end
	return s, held
end

-- 自分の割り当てを1匹減らす。期限切れはここで回収するので捕れない。
function Stock.capture(state: StockState, def: GhostDef, serverId: string, now: number): (StockState, boolean)
	local s = Stock.sync(state, def, now)
	local a = s.alloc[serverId]
	if not a or a.count < 1 then
		return s, false
	end
	a.count -= 1
	if a.count == 0 then
		s.alloc[serverId] = nil
	end
	return s, true
end

-- 逃がした1匹を在庫に戻す。quota を超えてもよい。
function Stock.release(state: StockState, _def: GhostDef): StockState
	local s = copy(state)
	s.available += 1
	return s
end

-- サーバー終了時などに、そのサーバーの割り当てを全部戻す。
function Stock.returnServer(state: StockState, serverId: string): StockState
	local s = copy(state)
	local a = s.alloc[serverId]
	if a then
		s.available += a.count
		s.alloc[serverId] = nil
	end
	return s
end

return Stock
