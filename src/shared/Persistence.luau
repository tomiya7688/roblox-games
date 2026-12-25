-- 在庫とプロフィールの保存層。store は DataStore 互換（UpdateAsync のみ使う）。
-- 失敗は pcall で受けて false / 0 / nil を返す。
-- 変換関数は競合時に何度も呼ばれ得るので、結果は呼ばれるたびに入れ直す。
local Profile = require("./Profile")
local Stock = require("./Stock")
local Types = require("./Types")

type GhostDef = Types.GhostDef
type ProfileData = Profile.ProfileData

export type Store = { UpdateAsync: (any, string, (any) -> any) -> any }

local LOCK_TTL = 60

local Persistence = {}
Persistence.__index = Persistence

function Persistence.new(store: Store, serverId: string, clock: () -> number)
	return setmetatable({
		store = store,
		serverId = serverId,
		clock = clock,
		defs = {} :: { [string]: GhostDef }, -- このサーバーが割り当てを持ち得るおばけ
		sessions = {} :: { [number]: string }, -- userId ごとの最後に読み込んだ印
	}, Persistence)
end

export type Persistence = typeof(Persistence.new(nil :: any, "", os.time))

-- transform が nil を返すと書き込まない。戻り値は保存が失敗しなかったか。
local function update(self: Persistence, key: string, transform: (any) -> any): boolean
	local ok, err = pcall(function()
		self.store:UpdateAsync(key, transform)
	end)
	if not ok then
		warn(`[Persistence] {key}: {err}`)
	end
	return ok
end

local function updateStock(self: Persistence, def: GhostDef, change: (Stock.StockState, number) -> Stock.StockState): boolean
	return update(self, "stock:" .. def.id, function(state)
		local now = self.clock()
		return change(state or Stock.new(def, now), now)
	end)
end

-- このサーバーの保持数を返す。失敗は 0。
function Persistence.allocate(self: Persistence, def: GhostDef): number
	-- 失敗扱いでも書き込まれていることがあるので、先に覚えておく。
	self.defs[def.id] = def
	local held = 0
	local ok = updateStock(self, def, function(state, now)
		local s, n = Stock.allocate(state, def, self.serverId, now)
		held = n
		return s
	end)
	return if ok then held else 0
end

function Persistence.capture(self: Persistence, def: GhostDef): boolean
	local captured = false
	-- 捕れなくても期限切れの回収と補充は保存する。
	local ok = updateStock(self, def, function(state, now)
		local s, got = Stock.capture(state, def, self.serverId, now)
		captured = got
		return s
	end)
	return ok and captured
end

function Persistence.release(self: Persistence, def: GhostDef): boolean
	return updateStock(self, def, function(state)
		return Stock.release(state, def)
	end)
end

-- このサーバーの割り当てを全部返す。失敗した分は期限切れで回収される。
function Persistence.returnAll(self: Persistence)
	for _, def in self.defs do
		updateStock(self, def, function(state)
			return Stock.returnServer(state, self.serverId)
		end)
	end
end

local function profileKey(userId: number): string
	return "profile:" .. tostring(userId)
end

-- 保存の形: { data = ProfileData, lock = { serverId, session, expiresAt }? }
-- session は読み込みごとに変わる。同じサーバーでも、前の読み込みの古いデータは書けない。
local function lockFor(self: Persistence, session: string?)
	return { serverId = self.serverId, session = session, expiresAt = self.clock() + LOCK_TTL }
end

local function ownsLock(self: Persistence, record: any, session: string?): boolean
	local lock = record and record.lock
	return lock ~= nil and lock.serverId == self.serverId and session ~= nil and lock.session == session
end

-- ロックを取って読み込む。他サーバーの有効なロックがあるか、失敗したら nil。
function Persistence.load(self: Persistence, userId: number): ProfileData?
	local data: ProfileData? = nil
	local session = `{self.serverId}:{self.clock()}:{math.random(1, 2147483647)}`
	local ok = update(self, profileKey(userId), function(record)
		data = nil
		local lock = record and record.lock
		if lock and lock.serverId ~= self.serverId and self.clock() < lock.expiresAt then
			return nil
		end
		local loaded = record and record.data or Profile.new()
		loaded.session = session
		data = loaded
		return { data = loaded, lock = lockFor(self, session) }
	end)
	if not ok or data == nil then
		return nil
	end
	self.sessions[userId] = session
	return data
end

export type SaveStatus = "saved" | "lost" | "error"

-- "lost" はロックが自分のものでない（やり直しても成功しない）。"error" はやり直せる。
local function trySave(self: Persistence, userId: number, p: ProfileData): SaveStatus
	local owned = false
	local ok = update(self, profileKey(userId), function(record)
		owned = ownsLock(self, record, p.session)
		if not owned then
			return nil
		end
		return { data = p, lock = lockFor(self, p.session) }
	end)
	if not ok then
		return "error"
	end
	return if owned then "saved" else "lost"
end

-- 自分のロックがあるときだけ保存し、ロックを延長する。
-- 2つ目の戻り値で「ロックを失った」("lost") と「保存先の失敗」("error") を区別できる。
function Persistence.save(self: Persistence, userId: number, p: ProfileData): (boolean, SaveStatus)
	local status = trySave(self, userId, p)
	return status == "saved", status
end

function Persistence.unlock(self: Persistence, userId: number)
	update(self, profileKey(userId), function(record)
		if not ownsLock(self, record, self.sessions[userId]) then
			return nil
		end
		return { data = record.data }
	end)
end

-- 在庫を1匹減らしてから所持に加える。保存に失敗しても加えた値を返すので、
-- 呼び出し側はそれを持ち続けて save をやり直す（"pendingSave"）。
-- ロックを失っていたら在庫に戻し、元の p を返す（"lostLock"）。
function Persistence.commitCapture(
	self: Persistence,
	userId: number,
	p: ProfileData,
	def: GhostDef
): (ProfileData, "ok" | "noStock" | "capped" | "pendingSave" | "lostLock")
	if not Profile.canCapture(p, def) then
		return p, "capped"
	end
	if not self:capture(def) then
		return p, "noStock"
	end
	local q = Profile.add(p, def)
	local result = trySave(self, userId, q)
	if result == "lost" then
		self:release(def)
		return p, "lostLock"
	elseif result == "error" then
		return q, "pendingSave"
	end
	return q, "ok"
end

return Persistence
