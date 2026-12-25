local lib = require("./lib")
local WorldLayout = require("../src/shared/WorldLayout")
local Catalog = require("../src/shared/Catalog")

local test, eq = lib.test, lib.eq

local function roomById(id: string)
	for _, r in WorldLayout.rooms do
		if r.id == id then
			return r
		end
	end
	return nil
end

-- start から links をたどって届く部屋の集合を返す（徒歩で行ける範囲）。
local function reachableFrom(start: string): { [string]: boolean }
	local seen = { [start] = true }
	local queue = { start }
	local head = 1
	while head <= #queue do
		local cur = queue[head]
		head += 1
		for _, l in WorldLayout.links do
			local nxt = nil
			if l.a == cur then
				nxt = l.b
			elseif l.b == cur then
				nxt = l.a
			end
			if nxt and not seen[nxt] then
				seen[nxt] = true
				table.insert(queue, nxt)
			end
		end
	end
	return seen
end

test("world has at least 12 rooms", function()
	eq(#WorldLayout.rooms >= 12, true)
end)

test("rooms span 4 floors", function()
	local floors = {}
	local count = 0
	for _, r in WorldLayout.rooms do
		if not floors[r.floor] then
			floors[r.floor] = true
			count += 1
		end
	end
	eq(count, 4)
end)

test("room ids are unique and each box is a valid floor band", function()
	local seen = {}
	for _, r in WorldLayout.rooms do
		eq(seen[r.id], nil)
		seen[r.id] = true
		eq(r.min.x < r.max.x, true)
		eq(r.min.z < r.max.z, true)
		eq(r.min.y, (r.floor - 1) * WorldLayout.FLOOR_HEIGHT)
		eq(r.max.y, r.min.y + WorldLayout.FLOOR_HEIGHT)
	end
end)

test("room boxes do not overlap in 3D", function()
	local rooms = WorldLayout.rooms
	for i = 1, #rooms do
		for j = i + 1, #rooms do
			local a, b = rooms[i], rooms[j]
			local hit = a.min.x < b.max.x and b.min.x < a.max.x
				and a.min.y < b.max.y and b.min.y < a.max.y
				and a.min.z < b.max.z and b.min.z < a.max.z
			if hit then
				error(`{a.id} overlaps {b.id}`)
			end
		end
	end
end)

test("every ghost in the catalog appears in some room", function()
	local appears = {}
	for _, r in WorldLayout.rooms do
		for _, id in r.spawns do
			appears[id] = true
		end
	end
	for _, g in Catalog.list do
		if not appears[g.id] then
			error(`{g.id} has no room`)
		end
	end
end)

test("every spawn id is a catalog id", function()
	for _, r in WorldLayout.rooms do
		for _, id in r.spawns do
			if Catalog.get(id) == nil then
				error(`{r.id} spawns unknown {id}`)
			end
		end
	end
end)

test("has both bright and dark rooms", function()
	local bright, dark = false, false
	for _, r in WorldLayout.rooms do
		if r.bright then
			bright = true
		else
			dark = true
		end
	end
	eq(bright and dark, true)
end)

test("every link names two existing rooms", function()
	for _, l in WorldLayout.links do
		eq(roomById(l.a) ~= nil, true)
		eq(roomById(l.b) ~= nil, true)
	end
end)

test("every room is reachable on foot from the start room", function()
	local seen = reachableFrom(WorldLayout.START_ROOM)
	for _, r in WorldLayout.rooms do
		if not seen[r.id] then
			error(`{r.id} is unreachable from {WorldLayout.START_ROOM}`)
		end
	end
end)

test("door links share a wall at least one door wide on the same floor", function()
	for _, l in WorldLayout.links do
		if l.kind == "door" then
			local a, b = roomById(l.a), roomById(l.b)
			local wall = WorldLayout.sharedWall(a, b)
			if not wall then
				error(`door {l.a}-{l.b} has no shared wall`)
			end
			if wall.to - wall.from < WorldLayout.DOOR_WIDTH then
				error(`door {l.a}-{l.b} wall too short`)
			end
		end
	end
end)

test("stairs link adjacent floors and their opening lies inside both rooms", function()
	local stairs = 0
	for _, l in WorldLayout.links do
		if l.kind == "stairs" then
			stairs += 1
			local a, b = roomById(l.a), roomById(l.b)
			eq(math.abs(a.floor - b.floor), 1)
			local rect = WorldLayout.stairRect(l)
			if not rect then
				error(`stairs {l.a}-{l.b} has no footprint`)
			end
			for _, r in { a, b } do
				eq(rect.x0 >= r.min.x and rect.x1 <= r.max.x, true)
				eq(rect.z0 >= r.min.z and rect.z1 <= r.max.z, true)
			end
			-- 上の階の床は登り切った先で足場が要る
			local upper = a.floor > b.floor and a or b
			eq(rect.z1 < upper.max.z, true)
		end
	end
	eq(stairs >= 3, true)
end)

local function rectsIntersect(a, b): boolean
	return a.x0 < b.x1 and b.x0 < a.x1 and a.z0 < b.z1 and b.z0 < a.z1
end

test("stairs keep a 4-stud clearance from every doorway approach on both floors", function()
	local C = WorldLayout.CLEARANCE
	local doors = 0
	for _, s in WorldLayout.links do
		if s.kind == "stairs" then
			local sa, sb = roomById(s.a), roomById(s.b)
			local lowerFloor = math.min(sa.floor, sb.floor)
			local upperFloor = math.max(sa.floor, sb.floor)
			local zone = WorldLayout.expand(WorldLayout.stairRect(s), C)
			for _, d in WorldLayout.links do
				if d.kind == "door" then
					local da = roomById(d.a)
					if da.floor == lowerFloor or da.floor == upperFloor then
						doors += 1
						local approach = WorldLayout.doorApproach(d)
						if rectsIntersect(zone, approach) then
							error(`stairs {s.a}-{s.b} clip doorway {d.a}-{d.b}`)
						end
					end
				end
			end
		end
	end
	eq(doors > 0, true)
end)

test("stairs leave at least LANDING studs of floor at the top", function()
	for _, s in WorldLayout.links do
		if s.kind == "stairs" then
			local a, b = roomById(s.a), roomById(s.b)
			local upper = if a.floor > b.floor then a else b
			local rect = WorldLayout.stairRect(s)
			eq(upper.max.z - rect.z1 >= WorldLayout.LANDING, true)
		end
	end
end)

test("garden is outdoor, bright and is the start room", function()
	local g = roomById(WorldLayout.START_ROOM)
	eq(g ~= nil, true)
	eq(g.outdoor, true)
	eq(g.bright, true)
end)

test("every edge of the garden is a house wall or a fence", function()
	local g = roomById("garden")
	local spans = {}
	for _, s in WorldLayout.openSides(g) do
		table.insert(spans, `{s.axis}{s.at}:{s.from}-{s.to}`)
	end
	table.sort(spans)
	-- 西側は温室・居間と接する z0-32 を除き、z32-48 だけ柵が要る
	eq(table.concat(spans, " "), "x120:0-48 x72:32-48 z0:72-120 z48:72-120")
end)
