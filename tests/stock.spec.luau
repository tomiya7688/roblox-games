-- 全サーバー共有の在庫ルールのテスト。
local lib = require("./lib")
local Config = require("../src/shared/Config")
local Stock = require("../src/shared/Stock")

local test, eq = lib.test, lib.eq

local def = {
	id = "t",
	name = "t",
	rarity = "superRare" :: "superRare",
	family = "light",
	quota = 1,
	periodSec = 100,
	perServer = 1,
	availability = "always" :: "always",
	bright = false,
}

local many = table.clone(def)
many.quota = 10
many.perServer = 3

test("new stock starts at quota", function()
	local s = Stock.new(def, 5)
	eq(s.available, 1)
	eq(s.lastRefill, 5)
	eq(next(s.alloc), nil)
end)

test("last one goes to only one server", function()
	local s = Stock.new(def, 0)
	local s1, a = Stock.allocate(s, def, "A", 0)
	local s2, b = Stock.allocate(s1, def, "B", 0)
	eq(a, 1)
	eq(b, 0)
	local _, ok = Stock.capture(s2, def, "B", 1)
	eq(ok, false)
	local s3, ok2 = Stock.capture(s2, def, "A", 1)
	eq(ok2, true)
	local _, ok3 = Stock.capture(s3, def, "A", 1)
	eq(ok3, false)
end)

test("expired allocation is reclaimed", function()
	local s = Stock.allocate(Stock.new(def, 0), def, "A", 0)
	local _, ok = Stock.capture(s, def, "A", 601)
	eq(ok, false)
	local _, b = Stock.allocate(s, def, "B", 601)
	eq(b, 1)
end)

test("allocation expires exactly at ALLOC_TTL", function()
	local s = Stock.allocate(Stock.new(def, 0), def, "A", 0)
	local _, before = Stock.capture(s, def, "A", Config.ALLOC_TTL - 1)
	eq(before, true)
	local after, ok = Stock.capture(s, def, "A", Config.ALLOC_TTL)
	eq(ok, false)
	eq(after.alloc.A, nil)
	eq(after.available, 1)
end)

test("allocate tops up to perServer and extends expiry", function()
	local s, a = Stock.allocate(Stock.new(many, 0), many, "A", 0)
	eq(a, 3)
	eq(s.available, 7)
	s = Stock.capture(s, many, "A", 1)
	local s2, again = Stock.allocate(s, many, "A", 50)
	eq(again, 3)
	eq(s2.available, 6)
	eq(s2.alloc.A.expiresAt, 50 + Config.ALLOC_TTL)
end)

test("allocate takes only what is left", function()
	local s = Stock.new(many, 0)
	s.available = 2
	local s2, a = Stock.allocate(s, many, "A", 0)
	eq(a, 2)
	eq(s2.available, 0)
end)

test("refill after period, never above quota", function()
	local s = Stock.allocate(Stock.new(def, 0), def, "A", 0)
	s = Stock.capture(s, def, "A", 1)
	eq(Stock.sync(s, def, 99).available, 0)
	eq(Stock.sync(s, def, 100).available, 1)
	eq(Stock.sync(Stock.sync(s, def, 100), def, 200).available, 1)
end)

test("refill counts allocations against quota", function()
	local s = Stock.allocate(Stock.new(many, 0), many, "A", 0)
	s = Stock.sync(s, many, 100)
	eq(s.available, 7)
end)

test("late sync keeps the refill schedule", function()
	local s = Stock.sync(Stock.new(def, 0), def, 250)
	eq(s.lastRefill, 200)
end)

test("no refill for limited ghost with zero quota", function()
	local event = table.clone(def)
	event.availability = "event"
	event.quota = 0
	eq(Stock.sync(Stock.new(event, 0), event, 1000).available, 0)
end)

test("release returns to stock even above quota", function()
	local s = Stock.release(Stock.new(def, 0), def)
	eq(s.available, 2)
	eq(Stock.sync(s, def, 100).available, 2)
end)

test("returnServer gives back only that server's allocation", function()
	local s = Stock.allocate(Stock.new(many, 0), many, "A", 0)
	s = Stock.allocate(s, many, "B", 0)
	local r = Stock.returnServer(s, "A")
	eq(r.available, 7)
	eq(r.alloc.A, nil)
	eq(r.alloc.B.count, 3)
	eq(Stock.returnServer(r, "A").available, 7)
end)

test("stock functions never mutate the input", function()
	local s = Stock.allocate(Stock.new(many, 0), many, "A", 0)
	Stock.sync(s, many, 10000)
	Stock.allocate(s, many, "B", 1)
	Stock.allocate(s, many, "A", 5)
	Stock.capture(s, many, "A", 1)
	Stock.release(s, many)
	Stock.returnServer(s, "A")
	eq(s.available, 7)
	eq(s.lastRefill, 0)
	eq(s.alloc.A.count, 3)
	eq(s.alloc.A.expiresAt, Config.ALLOC_TTL)
	eq(s.alloc.B, nil)
end)

return nil
