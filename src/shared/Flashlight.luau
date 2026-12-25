-- 左手ライトの向きと位置。純粋計算のみ（Roblox 非依存）。
local Types = require("./Types")
local Config = require("./Config")

type V3 = Types.V3

local EPS = 1e-9

local function dot(a: V3, b: V3): number
	return a.x * b.x + a.y * b.y + a.z * b.z
end

local function cross(a: V3, b: V3): V3
	return {
		x = a.y * b.z - a.z * b.y,
		y = a.z * b.x - a.x * b.z,
		z = a.x * b.y - a.y * b.x,
	}
end

local function add(a: V3, b: V3): V3
	return { x = a.x + b.x, y = a.y + b.y, z = a.z + b.z }
end

local function scale(a: V3, k: number): V3
	return { x = a.x * k, y = a.y * k, z = a.z * k }
end

-- 長さ0なら nil を返す。
local function unit(v: V3): V3?
	local l = math.sqrt(dot(v, v))
	if l < EPS then
		return nil
	end
	return scale(v, 1 / l)
end

local X_AXIS: V3 = { x = 1, y = 0, z = 0 }
local Y_AXIS: V3 = { x = 0, y = 1, z = 0 }

-- 現在の向き current を aim へ、LIGHT_LAG_SEC の指数で追従させる。
-- 返り値は単位ベクトル。正反対で中間が0になる場合は current に直交する向きを返す。
local function step(current: V3, aim: V3, dt: number): V3
	local c = unit(current)
	local t = unit(aim)
	if not c then
		return t or { x = 0, y = 0, z = -1 }
	end
	if not t then
		t = c
	end

	local alpha = 1 - math.exp(-math.max(dt, 0) / Config.LIGHT_LAG_SEC)
	local blended = add(c, scale(add(t, scale(c, -1)), alpha))
	local u = unit(blended)
	if u then
		return u
	end

	-- 正反対で中間がちょうど0。c に直交する向きへ逃がして NaN を避ける。
	local perp
	if math.abs(c.x) < 0.9 then
		perp = cross(c, X_AXIS)
	else
		perp = cross(c, Y_AXIS)
	end
	return unit(perp) or c
end

-- ライトの発射位置。base（キャラクターの頭）に、カメラの向きを基準にした左下オフセット（Config.LIGHT_OFFSET）を適用する。
-- LIGHT_OFFSET.z は前方成分だが、引数に前方ベクトルがないため使わない。
local function origin(base: V3, camRight: V3, camUp: V3): V3
	local off = Config.LIGHT_OFFSET
	return add(add(base, scale(camRight, off.x)), scale(camUp, off.y))
end

return {
	step = step,
	origin = origin,
}
