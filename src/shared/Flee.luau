-- おばけの逃げる動き。純粋な計算のみ（Roblox 非依存）。
-- 脅威が無ければ小さく漂い、あれば遠ざかる。結果は必ず min/max の箱の中に収める。
local Flee = {}

-- 漂うときの移動量は speed * dt に対するこの割合。
local DRIFT_RATIO = 0.5

-- 脅威から遠ざかる向き（距離の二乗で重み付けした合成ベクトル）を返す。
local function awayDirection(pos, threats, t)
	local sx, sy, sz = 0, 0, 0
	for _, th in threats do
		local ax, ay, az = pos.x - th.x, pos.y - th.y, pos.z - th.z
		local d2 = ax * ax + ay * ay + az * az
		if d2 < 1e-9 then
			-- 重なっているときは適当な向きに逃げる。
			ax, ay, az, d2 = 1, 0, 0, 1
		end
		sx += ax / d2
		sy += ay / d2
		sz += az / d2
	end
	local len = math.sqrt(sx * sx + sy * sy + sz * sz)
	if len < 1e-9 then
		-- 脅威が打ち消し合うときは時間で向きを変える。
		return math.cos(t), 0, math.sin(t)
	end
	return sx / len, sy / len, sz / len
end

-- 漂いの向き（脅威が無いとき）。時間で滑らかに変わる。
local function driftDirection(t)
	local dx = math.cos(t * 0.7)
	local dy = math.sin(t * 0.5) * 0.3
	local dz = math.sin(t * 0.9)
	local len = math.sqrt(dx * dx + dy * dy + dz * dz)
	return dx / len, dy / len, dz / len
end

-- 壁に押し付けられているとき、壁の外へ向かう成分を捨てて、壁に沿う向きにする。
-- 全ての成分が捨てられた（角で完全に詰まった）ときは、箱の中央側へ動ける軸を選ぶ。
-- これで止まらず、箱の外へも出ず、速さも超えない（向きは単位ベクトル）。
local function slideDirection(p, lo, hi, dir)
	local d = { dir[1], dir[2], dir[3] }
	local blocked = { false, false, false }
	for a = 1, 3 do
		if (p[a] >= hi[a] and d[a] > 0) or (p[a] <= lo[a] and d[a] < 0) then
			d[a] = 0
			blocked[a] = true
		end
	end

	local len = math.sqrt(d[1] * d[1] + d[2] * d[2] + d[3] * d[3])
	if len > 1e-9 then
		return { d[1] / len, d[2] / len, d[3] / len }
	end

	-- 詰まった: 動ける軸（幅のある軸）を選ぶ。壁に触れていない軸を優先する。
	local function pickAxis(onlyFree)
		local best, bestRoom = nil, 0
		for a = 1, 3 do
			local room = hi[a] - lo[a]
			if room > 0 and (not onlyFree or not blocked[a]) and room > bestRoom then
				best, bestRoom = a, room
			end
		end
		return best
	end
	local a = pickAxis(true) or pickAxis(false)
	local out = { 0, 0, 0 }
	if a == nil then
		return out
	end
	local centre = (lo[a] + hi[a]) / 2
	out[a] = (p[a] < centre) and 1 or ((p[a] > centre) and -1 or 1)
	return out
end

-- pos から1ステップ動いた位置を返す。
-- threats: 脅威の位置の配列（空なら漂う）。min/max: 移動可能な箱。
-- speed: 毎秒の速さ。dt: 経過秒。t: 時刻（向きの変化に使う）。
function Flee.step(pos, threats, min, max, speed, dt, t)
	local dir, step
	if #threats == 0 then
		local dx, dy, dz = driftDirection(t)
		dir = { dx, dy, dz }
		step = speed * dt * DRIFT_RATIO
	else
		local dx, dy, dz = awayDirection(pos, threats, t)
		dir = { dx, dy, dz }
		step = speed * dt
	end

	local p = { pos.x, pos.y, pos.z }
	local lo = { min.x, min.y, min.z }
	local hi = { max.x, max.y, max.z }
	local d = slideDirection(p, lo, hi, dir)

	return {
		x = math.clamp(pos.x + d[1] * step, min.x, max.x),
		y = math.clamp(pos.y + d[2] * step, min.y, max.y),
		z = math.clamp(pos.z + d[3] * step, min.z, max.z),
	}
end

return Flee
