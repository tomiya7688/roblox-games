local lib = require("./lib")
local Profile = require("../src/shared/Profile")

local test, eq = lib.test, lib.eq

local rare = { id = "rare", name = "rare", rarity = "superRare", family = "f", quota = 1, periodSec = 1, perServer = 1, availability = "always", bright = false }
local com = { id = "com", name = "com", rarity = "common", family = "f", quota = 1, periodSec = 1, perServer = 1, availability = "always", bright = false }

test("rare capped at one, common not", function()
	local p = Profile.add(Profile.new(), rare)
	eq(Profile.canCapture(p, rare), false)
	eq(select(2, Profile.add(p, rare)), nil)
	eq(Profile.canCapture(Profile.add(p, com), com), true)
end)

test("release keeps dex, removes follower", function()
	local p, uid = Profile.add(Profile.new(), com)
	local q, id = Profile.release(p, uid)
	eq(id, com.id)
	eq(q.dex[com.id], true)
	eq(#q.followers, 0)
	eq(q.owned[uid], nil)
	eq(select(2, Profile.release(q, uid)), nil)
end)

test("followers max 5", function()
	local p, ids = Profile.new(), {}
	for i = 1, 6 do
		p, ids[i] = Profile.add(p, com)
	end
	eq(#p.followers, 5)
	eq(select(2, Profile.setFollowers(p, ids)), false)
	eq(select(2, Profile.setFollowers(p, { ids[1], ids[1] })), false)
end)

test("add does not mutate input", function()
	local p = Profile.new()
	local q, uid = Profile.add(p, com)
	eq(#p.followers, 0)
	eq(p.owned[uid], nil)
	eq(p.dex[com.id], nil)
	eq(q.owned[uid], com.id)
end)

test("add auto-follows only while followers under 5", function()
	local p, ids = Profile.new(), {}
	for i = 1, 6 do
		p, ids[i] = Profile.add(p, com)
	end
	eq(#p.followers, 5)
	eq(p.followers[1], ids[1])
	eq(p.followers[5], ids[5])
	local found = false
	for _, f in p.followers do
		if f == ids[6] then
			found = true
		end
	end
	eq(found, false)
end)

test("release of a follower removes it from followers only", function()
	local p, a = Profile.add(Profile.new(), com)
	local b
	p, b = Profile.add(p, com)
	local q = Profile.release(p, a)
	eq(#q.followers, 1)
	eq(q.followers[1], b)
	eq(q.owned[b] ~= nil, true)
end)

test("release does not mutate input", function()
	local p, uid = Profile.add(Profile.new(), com)
	Profile.release(p, uid)
	eq(p.owned[uid], com.id)
	eq(#p.followers, 1)
	eq(p.dex[com.id], true)
end)

test("released rare can be captured again", function()
	local p, uid = Profile.add(Profile.new(), rare)
	eq(Profile.canCapture(p, rare), false)
	local q = Profile.release(p, uid)
	eq(Profile.canCapture(q, rare), true)
	eq(select(2, Profile.add(q, rare)) ~= nil, true)
	eq(q.dex[rare.id], true)
end)

test("setFollowers accepts owned unique list up to 5", function()
	local p, ids = Profile.new(), {}
	for i = 1, 3 do
		p, ids[i] = Profile.add(p, com)
	end
	local q, ok = Profile.setFollowers(p, { ids[3], ids[1] })
	eq(ok, true)
	eq(#q.followers, 2)
	eq(q.followers[1], ids[3])
	eq(q.followers[2], ids[1])
	eq(#p.followers, 3)
end)

test("setFollowers rejects string-keyed table with 7 entries", function()
	local p, uid = Profile.add(Profile.new(), com)
	local bad = { a = uid, b = uid, c = uid, d = uid, e = uid, f = uid, g = uid }
	local q, ok = Profile.setFollowers(p, bad :: any)
	eq(ok, false)
	eq(#q.followers, 1)
	eq(q.followers[1], uid)
end)

test("setFollowers rejects string-keyed table with valid-looking uid", function()
	local p, uid = Profile.add(Profile.new(), com)
	local q, ok = Profile.setFollowers(p, { a = uid } :: any)
	eq(ok, false)
	eq(#q.followers, 1)
end)

test("setFollowers rejects mixed integer and string keys", function()
	local p, a = Profile.add(Profile.new(), com)
	local b
	p, b = Profile.add(p, com)
	local _, ok = Profile.setFollowers(p, { a, x = b } :: any)
	eq(ok, false)
end)

test("setFollowers rejects holes in integer keys", function()
	local p, a = Profile.add(Profile.new(), com)
	local b
	p, b = Profile.add(p, com)
	local _, ok = Profile.setFollowers(p, { [1] = a, [3] = b } :: any)
	eq(ok, false)
end)

test("setFollowers rejects non-string entries", function()
	local p, uid = Profile.add(Profile.new(), com)
	local _, ok = Profile.setFollowers(p, { 1 } :: any)
	eq(ok, false)
	local _, ok2 = Profile.setFollowers(p, { uid, {} } :: any)
	eq(ok2, false)
end)

test("setFollowers rejects non-table input", function()
	local p = Profile.new()
	local q, ok = Profile.setFollowers(p, "1" :: any)
	eq(ok, false)
	eq(q, p)
	local _, ok2 = Profile.setFollowers(p, nil :: any)
	eq(ok2, false)
end)

test("setFollowers accepts empty list", function()
	local p, uid = Profile.add(Profile.new(), com)
	local q, ok = Profile.setFollowers(p, {})
	eq(ok, true)
	eq(#q.followers, 0)
	eq(#p.followers, 1)
	eq(p.followers[1], uid)
end)

test("setFollowers rejects unowned uid without change", function()
	local p, uid = Profile.add(Profile.new(), com)
	local q, ok = Profile.setFollowers(p, { uid, "999" })
	eq(ok, false)
	eq(#q.followers, 1)
	eq(q.followers[1], uid)
end)
