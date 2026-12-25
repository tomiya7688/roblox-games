-- 吸引の判定の下ごしらえ。純粋な計算だけ（Roblox 非依存）。
local Aim = require("./Aim")
local Config = require("./Config")
local Types = require("./Types")

type V3 = Types.V3

export type Aimer = {
	userId: number,
	origin: V3,
	dir: V3,
	sucking: boolean,
	visible: boolean, -- 射線が通っているか
	canCapture: boolean,
	alive: boolean,
}

export type Bucket = { tokens: number?, at: number? }

local CaptureSession = {}

-- Tug.step に渡す表を作る。参加していない人はキーを持たず、参加中は狙いが合っているかを値にする。
function CaptureSession.aiming(ghostPos: V3, players: { Aimer }): { [number]: boolean }
	local result = {}
	for _, p in players do
		if p.alive and p.sucking and p.canCapture then
			result[p.userId] = p.visible
				and Aim.isOnTarget(p.origin, p.dir, ghostPos, Config.RANGE, Config.HALF_ANGLE_DEG)
		end
	end
	return result
end

-- 通信の頻度制限（トークンバケット）。毎秒 rate 回、まとめては burst 回まで。
function CaptureSession.allow(bucket: Bucket, now: number, rate: number, burst: number): boolean
	local tokens = bucket.tokens or burst
	tokens = math.min(burst, tokens + math.max(0, now - (bucket.at or now)) * rate)
	bucket.at = now
	if tokens < 1 then
		bucket.tokens = tokens
		return false
	end
	bucket.tokens = tokens - 1
	return true
end

return CaptureSession
