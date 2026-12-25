-- ワールド1を Part で組み立てる。寸法とつながりは WorldLayout が持つ。
-- 床は部屋ごとに下端の1スタッド下に張り、階段の上り口だけ穴を開ける。
-- 天井は上に部屋が無い所だけ張る（屋外の庭は張らない）。
-- 壁は同じ階で隣り合う部屋の境に1枚ずつ。door の所だけ戸口を開ける。
local WorldLayout = require(game:GetService("ReplicatedStorage").Shared.WorldLayout)

type V3 = { x: number, y: number, z: number }
type Rect = { x0: number, z0: number, x1: number, z1: number }

local WorldBuilder = {}

local FLOOR_COLOR = Color3.fromRGB(96, 74, 52)
local WALL_COLOR = Color3.fromRGB(150, 140, 128)
local CEILING_COLOR = Color3.fromRGB(70, 62, 58)
local STAIR_COLOR = Color3.fromRGB(110, 86, 60)
local GRASS_COLOR = Color3.fromRGB(70, 115, 62)
local LIGHT_COLOR = Color3.fromRGB(255, 226, 170)
local FENCE_COLOR = Color3.fromRGB(62, 48, 40)
local FENCE_HEIGHT = 10 -- ジャンプ（約7.2スタッド）で越えられない高さ

local WALL_THICK = 1
local SLAB_THICK = 1
local LINTEL_BOTTOM = 8 -- 戸口の上の梁は階の高さの 8 スタッドから上

-- lo〜hi の直方体の Part を作る。
local function part(parent: Instance, name: string, lo: V3, hi: V3, color: Color3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = Vector3.new(hi.x - lo.x, hi.y - lo.y, hi.z - lo.z)
	p.CFrame = CFrame.new((lo.x + hi.x) / 2, (lo.y + hi.y) / 2, (lo.z + hi.z) / 2)
	p.Color = color
	p.Parent = parent
	return p
end

-- XZ の矩形 box から holes を引いた残りの矩形一覧。holes は box の中にある前提。
local function subtractHoles(box: Rect, holes: { Rect }): { Rect }
	local pieces = { box }
	for _, h in holes do
		local nextPieces = {}
		for _, p in pieces do
			if h.x1 <= p.x0 or h.x0 >= p.x1 or h.z1 <= p.z0 or h.z0 >= p.z1 then
				table.insert(nextPieces, p)
			else
				if h.z0 > p.z0 then
					table.insert(nextPieces, { x0 = p.x0, z0 = p.z0, x1 = p.x1, z1 = h.z0 })
				end
				if h.z1 < p.z1 then
					table.insert(nextPieces, { x0 = p.x0, z0 = h.z1, x1 = p.x1, z1 = p.z1 })
				end
				local zl = math.max(h.z0, p.z0)
				local zh = math.min(h.z1, p.z1)
				if h.x0 > p.x0 then
					table.insert(nextPieces, { x0 = p.x0, z0 = zl, x1 = h.x0, z1 = zh })
				end
				if h.x1 < p.x1 then
					table.insert(nextPieces, { x0 = h.x1, z0 = zl, x1 = p.x1, z1 = zh })
				end
			end
		end
		pieces = nextPieces
	end
	return pieces
end

local function roomRect(r: WorldLayout.Room): Rect
	return { x0 = r.min.x, z0 = r.min.z, x1 = r.max.x, z1 = r.max.z }
end

-- 上の階の床に開ける穴（階段）の一覧。
local function stairHolesAbove(r: WorldLayout.Room): { Rect }
	local holes = {}
	for _, l in WorldLayout.links do
		if l.kind == "stairs" then
			local a = WorldLayout.getRoom(l.a)
			local b = WorldLayout.getRoom(l.b)
			local upper = if a.floor > b.floor then a else b
			if upper.id == r.id then
				table.insert(holes, WorldLayout.stairRect(l))
			end
		end
	end
	return holes
end

-- 2部屋をつなぐ door のリンク（無ければ nil）。
local function findDoor(aId: string, bId: string): WorldLayout.Link?
	for _, l in WorldLayout.links do
		if l.kind == "door" and ((l.a == aId and l.b == bId) or (l.a == bId and l.b == aId)) then
			return l
		end
	end
	return nil
end

local function hasRoomAbove(r: WorldLayout.Room): boolean
	for _, o in WorldLayout.rooms do
		if o.floor == r.floor + 1 and WorldLayout.overlap(r, o) then
			return true
		end
	end
	return false
end

-- 同じ階の隣の部屋があるか（side は "minX" "maxX" "minZ" "maxZ"）。
local function sideShared(r: WorldLayout.Room, side: string): boolean
	for _, o in WorldLayout.rooms do
		if o ~= r then
			local w = WorldLayout.sharedWall(r, o)
			if w then
				if (side == "minX" and w.axis == "x" and w.at == r.min.x)
					or (side == "maxX" and w.axis == "x" and w.at == r.max.x)
					or (side == "minZ" and w.axis == "z" and w.at == r.min.z)
					or (side == "maxZ" and w.axis == "z" and w.at == r.max.z) then
					return true
				end
			end
		end
	end
	return false
end

-- 共有壁1枚を作る。door なら戸口を開けて梁を載せる。
local function buildSharedWall(folder: Instance, a: WorldLayout.Room, b: WorldLayout.Room, w: WorldLayout.Wall)
	local y0, y1 = a.min.y, a.max.y
	local function seg(from: number, to: number, name: string)
		if to <= from then
			return
		end
		if w.axis == "x" then
			part(folder, name, { x = w.at - WALL_THICK / 2, y = y0, z = from }, { x = w.at + WALL_THICK / 2, y = y1, z = to }, WALL_COLOR)
		else
			part(folder, name, { x = from, y = y0, z = w.at - WALL_THICK / 2 }, { x = to, y = y1, z = w.at + WALL_THICK / 2 }, WALL_COLOR)
		end
	end
	local name = `Wall_{a.id}_{b.id}`
	local doorLink = findDoor(a.id, b.id)
	if not doorLink then
		seg(w.from, w.to, name)
		return
	end
	local center = WorldLayout.doorCenter(doorLink)
	local d0 = center - WorldLayout.DOOR_WIDTH / 2
	local d1 = center + WorldLayout.DOOR_WIDTH / 2
	seg(w.from, d0, name .. "_L")
	seg(d1, w.to, name .. "_R")
	-- 戸口の上の梁
	if w.axis == "x" then
		part(folder, name .. "_Lintel", { x = w.at - WALL_THICK / 2, y = y0 + LINTEL_BOTTOM, z = d0 }, { x = w.at + WALL_THICK / 2, y = y1, z = d1 }, WALL_COLOR)
	else
		part(folder, name .. "_Lintel", { x = d0, y = y0 + LINTEL_BOTTOM, z = w.at - WALL_THICK / 2 }, { x = d1, y = y1, z = w.at + WALL_THICK / 2 }, WALL_COLOR)
	end
end

-- 外周の壁（隣の部屋が無い側）。
local function buildExteriorWalls(folder: Instance, r: WorldLayout.Room)
	local y0, y1 = r.min.y, r.max.y
	local name = `Outer_{r.id}`
	if not sideShared(r, "minX") then
		part(folder, name .. "_W", { x = r.min.x - WALL_THICK / 2, y = y0, z = r.min.z }, { x = r.min.x + WALL_THICK / 2, y = y1, z = r.max.z }, WALL_COLOR)
	end
	if not sideShared(r, "maxX") then
		part(folder, name .. "_E", { x = r.max.x - WALL_THICK / 2, y = y0, z = r.min.z }, { x = r.max.x + WALL_THICK / 2, y = y1, z = r.max.z }, WALL_COLOR)
	end
	if not sideShared(r, "minZ") then
		part(folder, name .. "_N", { x = r.min.x, y = y0, z = r.min.z - WALL_THICK / 2 }, { x = r.max.x, y = y1, z = r.min.z + WALL_THICK / 2 }, WALL_COLOR)
	end
	if not sideShared(r, "maxZ") then
		part(folder, name .. "_S", { x = r.min.x, y = y0, z = r.max.z - WALL_THICK / 2 }, { x = r.max.x, y = y1, z = r.max.z + WALL_THICK / 2 }, WALL_COLOR)
	end
end

-- 屋外の部屋の外周の柵（建物の壁が無い区間）。
local function buildFence(folder: Instance, r: WorldLayout.Room)
	local y0, y1 = r.min.y, r.min.y + FENCE_HEIGHT
	for i, s in WorldLayout.openSides(r) do
		local lo, hi
		if s.axis == "x" then
			lo = { x = s.at - WALL_THICK / 2, y = y0, z = s.from }
			hi = { x = s.at + WALL_THICK / 2, y = y1, z = s.to }
		else
			lo = { x = s.from, y = y0, z = s.at - WALL_THICK / 2 }
			hi = { x = s.to, y = y1, z = s.at + WALL_THICK / 2 }
		end
		part(folder, `Fence_{r.id}_{i}`, lo, hi, FENCE_COLOR)
	end
end

-- 階段の斜路1本。下の階の床の高さから上の階の床の高さまで、登り切りを上の床に合わせる。
local function buildStairs(folder: Instance, l: WorldLayout.Link)
	local a = WorldLayout.getRoom(l.a)
	local b = WorldLayout.getRoom(l.b)
	local lower = if a.floor < b.floor then a else b
	local upper = if a.floor < b.floor then b else a
	local rect = WorldLayout.stairRect(l)
	local rise = upper.min.y - lower.min.y
	local run = rect.z1 - rect.z0
	local length = math.sqrt(rise * rise + run * run)
	local angle = math.atan2(rise, run)
	local midY = (lower.min.y + upper.min.y) / 2
	local midZ = (rect.z0 + rect.z1) / 2
	local midX = (rect.x0 + rect.x1) / 2

	local ramp = Instance.new("Part")
	ramp.Name = `Stairs_{l.a}_{l.b}`
	ramp.Anchored = true
	ramp.Size = Vector3.new(rect.x1 - rect.x0, SLAB_THICK, length)
	-- 斜路の上面が (z0, lower.min.y)〜(z1, upper.min.y) の線に来るように、中心を法線の逆へずらす
	local nY = math.cos(angle)
	local nZ = -math.sin(angle)
	ramp.CFrame = CFrame.new(midX, midY - nY * SLAB_THICK / 2, midZ - nZ * SLAB_THICK / 2) * CFrame.Angles(-angle, 0, 0)
	ramp.Color = STAIR_COLOR
	ramp.Parent = folder
end

-- 明るい部屋の照明（天井の小さな光る Part と PointLight）。
local function buildLight(folder: Instance, r: WorldLayout.Room)
	local cx = (r.min.x + r.max.x) / 2
	local cz = (r.min.z + r.max.z) / 2
	local y = r.max.y - 1
	local p = part(folder, `Light_{r.id}`, { x = cx - 1, y = y, z = cz - 1 }, { x = cx + 1, y = y + 0.5, z = cz + 1 }, LIGHT_COLOR)
	p.Material = Enum.Material.Neon
	p.CanCollide = false
	local light = Instance.new("PointLight")
	light.Range = 40
	light.Brightness = 1
	light.Color = LIGHT_COLOR
	light.Parent = p
end

-- 世界1の夜の明るさ。屋内の暗室はライトが要るが、壁や戸口は見分けられる程度にする。
function WorldBuilder.applyLighting(lighting: Lighting)
	lighting.ClockTime = 0
	lighting.Brightness = 1
	lighting.Ambient = Color3.fromRGB(28, 28, 40)
	lighting.OutdoorAmbient = Color3.fromRGB(70, 76, 108)
end

-- 世界1を parent の下に Folder "World" として作る。
function WorldBuilder.build(parent: Instance)
	local folder = Instance.new("Folder")
	folder.Name = "World"

	for _, r in WorldLayout.rooms do
		-- 床（下端の1スタッド下）。上の階の階段の穴を除く
		local color = if r.outdoor then GRASS_COLOR else FLOOR_COLOR
		for i, piece in subtractHoles(roomRect(r), stairHolesAbove(r)) do
			part(folder, `Floor_{r.id}_{i}`, { x = piece.x0, y = r.min.y - SLAB_THICK, z = piece.z0 }, { x = piece.x1, y = r.min.y, z = piece.z1 }, color)
		end

		-- 天井（上に部屋が無い屋内の部屋だけ）
		if not r.outdoor and not hasRoomAbove(r) then
			part(folder, `Roof_{r.id}`, { x = r.min.x, y = r.max.y, z = r.min.z }, { x = r.max.x, y = r.max.y + SLAB_THICK, z = r.max.z }, CEILING_COLOR)
		end

		if r.outdoor then
			buildFence(folder, r)
		else
			buildExteriorWalls(folder, r)
		end

		if r.bright then
			buildLight(folder, r)
		end
	end

	-- 同じ階の隣り合う部屋の境の壁（一度だけ作る）
	local rooms = WorldLayout.rooms
	for i = 1, #rooms do
		for j = i + 1, #rooms do
			local a, b = rooms[i], rooms[j]
			local w = WorldLayout.sharedWall(a, b)
			if w then
				buildSharedWall(folder, a, b, w)
			end
		end
	end

	for _, l in WorldLayout.links do
		if l.kind == "stairs" then
			buildStairs(folder, l)
		end
	end

	folder.Parent = parent
end

return WorldBuilder
