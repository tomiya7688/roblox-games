local lib = require("./lib")
local Flee = require("../src/shared/Flee")
local Follow = require("../src/shared/Follow")
local Config = require("../src/shared/Config")

local test, eq = lib.test, lib.eq

local BIG_MIN = { x = -100, y = -100, z = -100 }
local BIG_MAX = { x = 100, y = 100, z = 100 }

local function dist(a, b)
	local dx, dy, dz = a.x - b.x, a.y - b.y, a.z - b.z
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function inBox(p, min, max)
	return p.x >= min.x and p.x <= max.x
		and p.y >= min.y and p.y <= max.y
		and p.z >= min.z and p.z <= max.z
end

test("flee: moves away from a threat", function()
	local pos = { x = 0, y = 0, z = 0 }
	local threat = { x = -5, y = 0, z = 0 }
	local before = dist(pos, threat)
	local after = Flee.step(pos, { threat }, BIG_MIN, BIG_MAX, 10, 0.1, 0)
	if dist(after, threat) <= before then
		error(`expected distance to grow from {before}, got {dist(after, threat)}`)
	end
end)

test("flee: a threat above pushes the ghost down (y is included)", function()
	local pos = { x = 0, y = 0, z = 0 }
	local threat = { x = 0, y = 5, z = 0 }
	local after = Flee.step(pos, { threat }, BIG_MIN, BIG_MAX, 10, 0.1, 0)
	if not (after.y < pos.y) then
		error(`expected y to decrease, got {after.y}`)
	end
end)

test("flee: stays inside the box when cornered at the max corner", function()
	local min = { x = -10, y = -10, z = -10 }
	local max = { x = 10, y = 10, z = 10 }
	local pos = { x = 10, y = 10, z = 10 }
	local threat = { x = 9, y = 9, z = 9 }
	for i = 1, 50 do
		pos = Flee.step(pos, { threat }, min, max, 10, 0.1, i * 0.1)
		eq(inBox(pos, min, max), true)
	end
end)

test("flee: stays inside the box when cornered at the min corner", function()
	local min = { x = -10, y = -10, z = -10 }
	local max = { x = 10, y = 10, z = 10 }
	local pos = { x = -10, y = -10, z = -10 }
	local threat = { x = -9, y = -9, z = -9 }
	for i = 1, 50 do
		pos = Flee.step(pos, { threat }, min, max, 10, 0.1, i * 0.1)
		eq(inBox(pos, min, max), true)
	end
end)

test("flee: head-on into a wall slides along it instead of freezing", function()
	local min = { x = -10, y = -10, z = -10 }
	local max = { x = 10, y = 10, z = 10 }
	-- 壁 x=10 に立ち、threat は反対側（真後ろ）にいる。押し付けられる向き。
	local pos = { x = 10, y = 0, z = 0 }
	local threat = { x = 0, y = 0, z = 0 }
	for i = 1, 30 do
		local nxt = Flee.step(pos, { threat }, min, max, 10, 0.1, i * 0.1)
		eq(inBox(nxt, min, max), true)
		local moved = dist(pos, nxt)
		if not (moved > 1e-6) then
			error(`frozen at step {i} at ({pos.x},{pos.y},{pos.z})`)
		end
		if not (moved <= 10 * 0.1 + 1e-9) then
			error(`exceeded speed at step {i}: {moved}`)
		end
		pos = nxt
	end
end)

test("flee: pushed against a wall from the side slides along the wall", function()
	local min = { x = -10, y = -10, z = -10 }
	local max = { x = 10, y = 10, z = 10 }
	-- 壁 x=10 に立ち、threat は斜め後ろ（y が下）。y 方向へ滑るはず。
	local pos = { x = 10, y = 0, z = 0 }
	local threat = { x = 9, y = -1, z = 0 }
	local nxt = Flee.step(pos, { threat }, min, max, 10, 0.1, 0)
	eq(nxt.x, 10)
	if not (nxt.y > pos.y) then
		error(`expected slide to +y along the wall, got y={nxt.y}`)
	end
	eq(inBox(nxt, min, max), true)
end)

test("flee: cornered at max corner keeps moving, never leaves box or exceeds speed", function()
	local min = { x = -10, y = -10, z = -10 }
	local max = { x = 10, y = 10, z = 10 }
	local pos = { x = 10, y = 10, z = 10 }
	local threat = { x = 9, y = 9, z = 9 }
	for i = 1, 50 do
		local nxt = Flee.step(pos, { threat }, min, max, 10, 0.1, i * 0.1)
		eq(inBox(nxt, min, max), true)
		local moved = dist(pos, nxt)
		if not (moved > 1e-6) then
			error(`frozen at corner, step {i}`)
		end
		if not (moved <= 10 * 0.1 + 1e-9) then
			error(`exceeded speed at step {i}: {moved}`)
		end
		pos = nxt
	end
end)

test("flee: stays inside the box with no threats (drifts)", function()
	local min = { x = -3, y = -3, z = -3 }
	local max = { x = 3, y = 3, z = 3 }
	local pos = { x = 0, y = 0, z = 0 }
	for i = 1, 100 do
		local nxt = Flee.step(pos, {}, min, max, 10, 0.1, i * 0.37)
		eq(inBox(nxt, min, max), true)
		pos = nxt
	end
end)

test("flee: with no threats it drifts only a little per step", function()
	local pos = { x = 0, y = 0, z = 0 }
	local after = Flee.step(pos, {}, BIG_MIN, BIG_MAX, 10, 0.1, 1.0)
	local moved = dist(pos, after)
	if not (moved > 0 and moved <= 10 * 0.1) then
		error(`expected small drift in (0, 1], got {moved}`)
	end
end)

test("fidget: same family within radius (29 < 30) is true", function()
	local pos = { x = 0, y = 0, z = 0 }
	local wild = { { family = "ghostA", pos = { x = 29, y = 0, z = 0 } } }
	eq(Follow.isFidgeting("ghostA", pos, wild, Config.FIDGET_RADIUS), true)
end)

test("fidget: same family outside radius (31 > 30) is false", function()
	local pos = { x = 0, y = 0, z = 0 }
	local wild = { { family = "ghostA", pos = { x = 31, y = 0, z = 0 } } }
	eq(Follow.isFidgeting("ghostA", pos, wild, Config.FIDGET_RADIUS), false)
end)

test("fidget: different family is false even when close", function()
	local pos = { x = 0, y = 0, z = 0 }
	local wild = { { family = "ghostB", pos = { x = 1, y = 0, z = 0 } } }
	eq(Follow.isFidgeting("ghostA", pos, wild, Config.FIDGET_RADIUS), false)
end)

test("fidget: no wild ghosts is false", function()
	eq(Follow.isFidgeting("ghostA", { x = 0, y = 0, z = 0 }, {}, Config.FIDGET_RADIUS), false)
end)

test("fidget: counts distance in 3D (y included)", function()
	local pos = { x = 0, y = 0, z = 0 }
	local wild = { { family = "ghostA", pos = { x = 0, y = 31, z = 0 } } }
	eq(Follow.isFidgeting("ghostA", pos, wild, Config.FIDGET_RADIUS), false)
end)

test("slots: five slots are at least 2 apart from each other", function()
	local owner = { x = 0, y = 0, z = 0 }
	local look = { x = 0, y = 0, z = 1 }
	local slots = {}
	for i = 1, 5 do
		slots[i] = Follow.slot(i, owner, look)
	end
	for i = 1, 5 do
		for j = i + 1, 5 do
			local d = dist(slots[i], slots[j])
			if d < 2 then
				error(`slots {i} and {j} too close: {d}`)
			end
		end
	end
end)

test("slots: all five are behind the owner (dot(slot - owner, look) < 0)", function()
	local owner = { x = 3, y = 1, z = -2 }
	local looks = {
		{ x = 0, y = 0, z = 1 },
		{ x = 1, y = 0, z = 0 },
		{ x = -0.6, y = 0, z = 0.8 },
	}
	for _, look in looks do
		for i = 1, 5 do
			local s = Follow.slot(i, owner, look)
			local dot = (s.x - owner.x) * look.x + (s.y - owner.y) * look.y + (s.z - owner.z) * look.z
			if not (dot < 0) then
				error(`slot {i} not behind owner for look ({look.x},{look.z}): dot {dot}`)
			end
		end
	end
end)

test("slots: sit 2 studs above the owner", function()
	local owner = { x = 0, y = 5, z = 0 }
	local s = Follow.slot(3, owner, { x = 0, y = 0, z = 1 })
	eq(s.y - owner.y, 2)
end)
