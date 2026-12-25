-- 狙い判定。origin から dir 方向へ range 以内、halfAngleDeg 以内の角度に target がいるか。
-- dir の長さは問わない。長さ0や NaN を含む dir は false。
local Aim = {}

local function isFinite(n: number): boolean
	return n == n and n > -math.huge and n < math.huge
end

function Aim.isOnTarget(origin: { x: number, y: number, z: number }, dir: { x: number, y: number, z: number }, target: { x: number, y: number, z: number }, range: number, halfAngleDeg: number): boolean
	if not (isFinite(dir.x) and isFinite(dir.y) and isFinite(dir.z)) then
		return false
	end
	local dirLen = math.sqrt(dir.x * dir.x + dir.y * dir.y + dir.z * dir.z)
	if dirLen <= 0 then
		return false
	end

	local dx, dy, dz = target.x - origin.x, target.y - origin.y, target.z - origin.z
	local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
	if not isFinite(dist) or dist > range then
		return false
	end
	if dist == 0 then
		return true
	end

	local cos = (dir.x * dx + dir.y * dy + dir.z * dz) / (dirLen * dist)
	return cos >= math.cos(math.rad(halfAngleDeg))
end

return Aim
