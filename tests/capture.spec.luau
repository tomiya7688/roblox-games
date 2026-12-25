-- CaptureSession（誰が引っ張り合いに参加し、狙いが合っているか）と通信の頻度制限のテスト。
local lib = require("./lib")
local CaptureSession = require("../src/shared/CaptureSession")

local test, eq = lib.test, lib.eq

local GHOST = { x = 0, y = 0, z = -10 }

local function player(override)
	local p = {
		userId = 1,
		origin = { x = 0, y = 0, z = 0 },
		dir = { x = 0, y = 0, z = -1 },
		sucking = true,
		visible = true,
		canCapture = true,
		alive = true,
	}
	for k, v in override or {} do
		p[k] = v
	end
	return p
end

local function aimOf(override)
	return CaptureSession.aiming(GHOST, { player(override) })[1]
end

test("capture: facing the ghost is on target", function()
	eq(aimOf(), true)
end)

test("capture: facing away is off target", function()
	eq(aimOf({ dir = { x = 0, y = 0, z = 1 } }), false)
end)

test("capture: behind a wall is off target", function()
	eq(aimOf({ visible = false }), false)
end)

test("capture: out of range is off target", function()
	eq(aimOf({ origin = { x = 0, y = 0, z = 1000 } }), false)
end)

test("capture: dead, idle or capped players are not listed", function()
	eq(aimOf({ alive = false }), nil)
	eq(aimOf({ sucking = false }), nil)
	eq(aimOf({ canCapture = false }), nil)
end)

test("capture: rate limit allows a burst, then refills over time", function()
	local bucket = {}
	eq(CaptureSession.allow(bucket, 0, 1, 2), true)
	eq(CaptureSession.allow(bucket, 0, 1, 2), true)
	eq(CaptureSession.allow(bucket, 0, 1, 2), false)
	eq(CaptureSession.allow(bucket, 0.5, 1, 2), false)
	eq(CaptureSession.allow(bucket, 1.5, 1, 2), true)
end)
