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

-- pos から1ステップ動いた位置を返す。
-- threats: 脅威の位置の配列（空なら漂う）。min/max: 移動可能な箱。
-- speed: 毎秒の速さ。dt: 経過秒。t: 時刻（向きの変化に使う）。
function Flee.step(pos, threats, min, max, speed, dt, t)
	local dx, dy, dz, step
	if #threats == 0 then
		dx, dy, dz = driftDirection(t)
		step = speed * dt * DRIFT_RATIO
	else
		dx, dy, dz = awayDirection(pos, threats, t)
		step = speed * dt
	end

	return {
		x = math.clamp(pos.x + dx * step, min.x, max.x),
		y = math.clamp(pos.y + dy * step, min.y, max.y),
		z = math.clamp(pos.z + dz * step, min.z, max.z),
	}
end

return Flee
