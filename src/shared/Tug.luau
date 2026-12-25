-- 引っ張り合い。吸引中の人ごとに進捗(0..1)を持ち、1に達した人が勝ち。
-- 狙いが合っている間は増え、外れると減る。aiming に無い人は吸引をやめた扱いで削除する。
local Config = require("./Config")

export type TugState = {
	progress: { [number]: number },
}

local Tug = {}

local EPS = 1e-9

function Tug.new(): TugState
	return { progress = {} }
end

-- 勝者が出たら引っ張り合いは終わるので、状態は空に戻して返す。
-- 同じ step で複数が1に達したら超過量（進捗-1）が大きい方、同量なら userId が小さい方。
function Tug.step(state: TugState, dt: number, aiming: { [number]: boolean }): (TugState, number?)
	if dt ~= dt or dt < 0 then
		dt = 0
	end

	local nextProgress: { [number]: number } = {}
	local bestId: number? = nil
	local bestOver = 0

	for userId, isAiming in aiming do
		local p = state.progress[userId] or 0
		if isAiming then
			local raw = p + Config.FILL_PER_SEC * dt
			if raw >= 1 - EPS then
				local over = raw - 1
				if bestId == nil or over > bestOver + EPS
					or (math.abs(over - bestOver) <= EPS and userId < bestId) then
					bestId = userId
					bestOver = over
				end
			end
			nextProgress[userId] = math.min(raw, 1)
		else
			nextProgress[userId] = math.max(0, p - Config.DECAY_PER_SEC * dt)
		end
	end

	if bestId ~= nil then
		return Tug.new(), bestId
	end
	return { progress = nextProgress }, nil
end

function Tug.progress(state: TugState, userId: number): number
	return state.progress[userId] or 0
end

return Tug
