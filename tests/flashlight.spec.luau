local lib = require("./lib")
local Flashlight = require("../src/shared/Flashlight")

local test, eq = lib.test, lib.eq

local function dot(a, b)
	return a.x * b.x + a.y * b.y + a.z * b.z
end

local function len(a)
	return math.sqrt(dot(a, a))
end

local function assertFinite(v)
	for _, k in { "x", "y", "z" } do
		local n = v[k]
		if n ~= n or n == math.huge or n == -math.huge then
			error("non-finite component " .. k .. ": " .. tostring(n), 2)
		end
	end
end

local X = { x = 1, y = 0, z = 0 }
local Z = { x = 0, y = 0, z = 1 }

test("step: aim changed 90 degrees, dt=0.016 stays close to current", function()
	local out = Flashlight.step(X, Z, 0.016)
	if dot(out, X) <= dot(out, Z) then
		error("expected result closer to current direction than to aim", 1)
	end
	if dot(out, X) < 0.98 then
		error("expected dot with current > 0.98, got " .. tostring(dot(out, X)), 1)
	end
end)

test("step: dt=1 converges to aim (dot > 0.99)", function()
	local out = Flashlight.step(X, Z, 1)
	if dot(out, Z) <= 0.99 then
		error("expected dot with aim > 0.99, got " .. tostring(dot(out, Z)), 1)
	end
end)

test("step: dt=0 leaves direction unchanged", function()
	local out = Flashlight.step(X, Z, 0)
	eq(out.x, 1)
	eq(out.y, 0)
	eq(out.z, 0)
end)

test("step: output is a unit vector", function()
	local out = Flashlight.step(X, Z, 0.05)
	eq(math.abs(len(out) - 1) < 1e-9, true)
end)

test("step: opposite direction gives finite unit vector (no NaN)", function()
	local out = Flashlight.step(X, { x = -1, y = 0, z = 0 }, 0.05)
	assertFinite(out)
	eq(math.abs(len(out) - 1) < 1e-9, true)
end)

test("step: opposite direction at halfway blend still finite", function()
	-- alpha=0.5 のとき正反対の中間ベクトルは0になる。その経路でも NaN にならないこと
	local dt = 0.15 * math.log(2)
	local out = Flashlight.step(X, { x = -1, y = 0, z = 0 }, dt)
	assertFinite(out)
	eq(math.abs(len(out) - 1) < 1e-9, true)
end)

test("origin: camera left-bottom offset (x=-1.5, y=-1)", function()
	local o = Flashlight.origin(
		{ x = 0, y = 0, z = 0 },
		{ x = 1, y = 0, z = 0 },
		{ x = 0, y = 1, z = 0 }
	)
	eq(o.x, -1.5)
	eq(o.y, -1)
end)

test("origin: follows camera position", function()
	local o = Flashlight.origin(
		{ x = 10, y = 20, z = 30 },
		{ x = 1, y = 0, z = 0 },
		{ x = 0, y = 1, z = 0 }
	)
	eq(o.x, 8.5)
	eq(o.y, 19)
end)
