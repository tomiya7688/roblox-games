local lib = require("./lib")
local Persistence = require("../src/shared/Persistence")
local Catalog = require("../src/shared/Catalog")
local Config = require("../src/shared/Config")

local test, eq = lib.test, lib.eq

local now = 1000
local function clock(): number
	return now
end

local def = Catalog.get("tomoshibi") :: any
local rare = Catalog.get("hotarubi") :: any

local function deepCopy(v: any): any
	if type(v) ~= "table" then
		return v
	end
	local t = {}
	for k, x in v do
		t[k] = deepCopy(x)
	end
	return t
end

-- メモリ表の偽 DataStore。値は出し入れのたびにコピーする（本物は直列化する）。
-- failNext: 次の UpdateAsync を失敗させる。failKey: そのキーだけ失敗させる。
-- conflict: 次の UpdateAsync で変換関数を2回呼ぶ（書き込みの競合による再実行）。
local function fakeStore()
	local db = { data = {} :: { [string]: any }, failNext = false, failKey = nil :: string?, conflict = nil :: (() -> ())? }
	function db.UpdateAsync(self: any, key: string, transform: (any) -> any): any
		if self.failNext or self.failKey == key then
			self.failNext = false
			error("datastore down")
		end
		local value = transform(deepCopy(self.data[key]))
		if self.conflict then
			local other = self.conflict
			self.conflict = nil
			other()
			value = transform(deepCopy(self.data[key]))
		end
		if value == nil then
			return nil
		end
		self.data[key] = deepCopy(value)
		return value
	end
	return db
end

local function countOwned(p): number
	local n = 0
	for _ in p.owned do
		n += 1
	end
	return n
end

test("save failure after stock decrement keeps the ghost", function()
	local db = fakeStore()
	local p = Persistence.new(db, "A", clock)
	local prof = p:load(1)
	p:allocate(def)
	db.failKey = "profile:1"
	local q, r = p:commitCapture(1, prof, def)
	eq(r, "pendingSave")
	eq(countOwned(q), 1)
	db.failKey = nil
	eq(p:save(1, q), true)
	p:unlock(1)
	eq(countOwned(p:load(1)), 1)
end)

test("second server cannot load or overwrite", function()
	local db = fakeStore()
	local a = Persistence.new(db, "A", clock)
	local b = Persistence.new(db, "B", clock)
	local prof = a:load(1)
	eq(b:load(1), nil)
	eq(b:save(1, prof), false)
	now += 61
	eq(b:load(1) ~= nil, true)
	eq(a:save(1, prof), false)
end)

test("save refreshes the lock", function()
	local db = fakeStore()
	local a = Persistence.new(db, "A", clock)
	local b = Persistence.new(db, "B", clock)
	local prof = a:load(1)
	now += 30
	eq(a:save(1, prof), true)
	now += 59
	eq(b:load(1), nil)
end)

test("unlock only removes own lock", function()
	local db = fakeStore()
	local a = Persistence.new(db, "A", clock)
	local b = Persistence.new(db, "B", clock)
	local prof = a:load(1)
	b:unlock(1)
	eq(b:load(1), nil)
	a:unlock(1)
	eq(a:save(1, prof), false)
	eq(b:load(1) ~= nil, true)
end)

test("no stock, no ghost", function()
	local a = Persistence.new(fakeStore(), "A", clock)
	local prof = a:load(1)
	local q, r = a:commitCapture(1, prof, def)
	eq(r, "noStock")
	eq(countOwned(q), 0)
end)

test("commit ok saves the ghost", function()
	local db = fakeStore()
	local a = Persistence.new(db, "A", clock)
	local prof = a:load(1)
	eq(a:allocate(def), def.perServer)
	local q, r = a:commitCapture(1, prof, def)
	eq(r, "ok")
	eq(countOwned(q), 1)
	eq(countOwned(db.data["profile:1"].data), 1)
end)

test("capped does not consume stock", function()
	local db = fakeStore()
	local a = Persistence.new(db, "A", clock)
	local prof = a:load(1)
	a:allocate(rare)
	local q = a:commitCapture(1, prof, rare)
	a:allocate(rare)
	local q2, r = a:commitCapture(1, q, rare)
	eq(r, "capped")
	eq(countOwned(q2), 1)
	eq(db.data["stock:hotarubi"].alloc.A.count, 1)
end)

test("stock state is persisted when capture fails", function()
	local db = fakeStore()
	local a = Persistence.new(db, "A", clock)
	a:allocate(def)
	now += Config.ALLOC_TTL
	eq(a:capture(def), false)
	eq(db.data["stock:tomoshibi"].alloc.A, nil)
	eq(db.data["stock:tomoshibi"].available, def.quota)
end)

test("store failure returns false or 0 or nil", function()
	local db = fakeStore()
	local a = Persistence.new(db, "A", clock)
	local prof = a:load(1)
	a:allocate(def)
	for _, call in {
		function() eq(a:allocate(def), 0) end,
		function() eq(a:capture(def), false) end,
		function() eq(a:release(def), false) end,
		function() eq(a:load(2), nil) end,
		function() eq(a:save(1, prof), false) end,
		function() a:unlock(1) end,
		function() a:returnAll() end,
	} do
		db.failNext = true
		call()
	end
end)

test("release and returnAll give stock back", function()
	local db = fakeStore()
	local a = Persistence.new(db, "A", clock)
	a:allocate(def)
	a:allocate(rare)
	eq(a:capture(def), true)
	eq(a:release(def), true)
	a:returnAll()
	eq(db.data["stock:tomoshibi"].available, def.quota)
	eq(db.data["stock:hotarubi"].available, rare.quota)
	eq(db.data["stock:tomoshibi"].alloc.A, nil)
end)

test("retried transform does not reuse the first result", function()
	local db = fakeStore()
	local a = Persistence.new(db, "A", clock)
	local b = Persistence.new(db, "B", clock)
	db.conflict = function()
		b:load(1)
	end
	eq(a:load(1), nil)
	a:allocate(def)
	db.conflict = function()
		a:returnAll()
	end
	eq(a:capture(def), false)
end)

local Profile = require("../src/shared/Profile")

test("lost lock gives the ghost back and returns the original profile", function()
	local db = fakeStore()
	local a = Persistence.new(db, "A", clock)
	local b = Persistence.new(db, "B", clock)
	local prof = a:load(1)
	a:allocate(def)
	now += 61
	b:load(1)
	local q, r = a:commitCapture(1, prof, def)
	eq(r, "lostLock")
	eq(q, prof)
	eq(countOwned(q), 0)
	local s = db.data["stock:tomoshibi"]
	eq(s.available + s.alloc.A.count, def.quota)
end)

test("stale profile cannot be saved after the player returns", function()
	local db = fakeStore()
	local a = Persistence.new(db, "A", clock)
	local old = a:load(1)
	a:unlock(1)
	local new = Profile.add(a:load(1), def)
	eq(a:save(1, new), true)
	-- Profile の操作を通しても古い読み込みのものだと分かる。
	eq(a:save(1, (Profile.add(old, rare))), false)
	eq(a:save(1, old), false)
	eq(countOwned(db.data["profile:1"].data), 1)
	eq(a:save(1, new), true)
end)

test("same serverId instances do not share a lock (Studio)", function()
	local db = fakeStore()
	local a = Persistence.new(db, "", clock)
	local b = Persistence.new(db, "", clock)
	local prof = a:load(1)
	local other = b:load(1)
	eq(a:save(1, prof), false)
	a:unlock(1)
	eq(b:save(1, other), true)
end)

test("save tells a lost lock from a store error", function()
	local db = fakeStore()
	local a = Persistence.new(db, "A", clock)
	local b = Persistence.new(db, "B", clock)
	local prof = a:load(1)

	local ok, status = a:save(1, prof)
	eq(ok, true)
	eq(status, "saved")

	db.failNext = true
	ok, status = a:save(1, prof)
	eq(ok, false)
	eq(status, "error")

	now += 61
	b:load(1)
	ok, status = a:save(1, prof)
	eq(ok, false)
	eq(status, "lost")
end)
