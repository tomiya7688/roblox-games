-- 仲間（連れ歩きのおばけ）の位置と、そわそわ判定。純粋な計算のみ（Roblox 非依存）。
local Follow = {}

-- 持ち主からの距離（扇形の半径）。隣の枠との間隔が2以上になる値。
local RADIUS = 6
-- 枠どうしの角度の間隔（度）。index 3 が真後ろ、1 と 5 が両端。
local STEP_DEG = 25
-- 持ち主の頭上からの高さ。
local HEIGHT = 2

-- index 番目（1..5）の仲間の居場所。持ち主の後ろに扇形に並ぶ。
-- ownerLook は向き（水平方向のみ使う）。
function Follow.slot(index: number, ownerPos, ownerLook)
	local lx, lz = ownerLook.x, ownerLook.z
	local len = math.sqrt(lx * lx + lz * lz)
	if len < 1e-9 then
		lx, lz, len = 0, 1, 1
	end
	lx, lz = lx / len, lz / len

	-- 向きに直交する水平ベクトル。
	local px, pz = -lz, lx
	local a = math.rad((index - 3) * STEP_DEG)
	-- 後ろ（-look）に cos、横に sin で扇形に広げる。
	local ox = (-lx * math.cos(a) + px * math.sin(a)) * RADIUS
	local oz = (-lz * math.cos(a) + pz * math.sin(a)) * RADIUS

	return {
		x = ownerPos.x + ox,
		y = ownerPos.y + HEIGHT,
		z = ownerPos.z + oz,
	}
end

-- 同じ family の野生おばけが radius 以内にいれば、仲間はそわそわする。
function Follow.isFidgeting(followerFamily: string, followerPos, wild, radius: number): boolean
	local r2 = radius * radius
	for _, w in wild do
		if w.family == followerFamily then
			local dx, dy, dz = w.pos.x - followerPos.x, w.pos.y - followerPos.y, w.pos.z - followerPos.z
			if dx * dx + dy * dy + dz * dz <= r2 then
				return true
			end
		end
	end
	return false
end

return Follow
