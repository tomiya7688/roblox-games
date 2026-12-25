-- ワールド1「夜の洋館と庭」のレイアウト。純粋なデータと幾何の計算だけを持つ（Roblox の型は使わない）。
-- 座標はスタッド単位。階は floor で示す: 0=地下, 1=1階（庭も同じ高さ）, 2=2階, 3=屋根裏。
-- 各階の y は (floor - 1) * FLOOR_HEIGHT から始まる。
local Types = require("./Types")

type V3 = Types.V3

export type Room = {
	id: string,
	min: V3,
	max: V3,
	floor: number,
	bright: boolean,
	spawns: { string },
	outdoor: boolean,
}

export type Link = {
	a: string,
	b: string,
	kind: string, -- "door" か "stairs"
	side: string?, -- stairs のみ: 階段の位置。"west" か "east"（overlap の西寄り/東寄り）
	center: number?, -- door のみ: 壁に沿った戸口の中心座標（省略時は共有壁の中央）
}

export type Rect = { x0: number, z0: number, x1: number, z1: number }

export type Wall = { axis: string, at: number, from: number, to: number }

local WorldLayout = {}

WorldLayout.FLOOR_HEIGHT = 12
WorldLayout.DOOR_WIDTH = 6
WorldLayout.STAIR_WIDTH = 8
-- 斜路は奥行き方向に RUN、登り始めは重なりの手前端から START_OFFSET 内側。
-- 登り切りの先に床が LANDING 以上残るよう、RUN は 重なりの奥行き − START_OFFSET − LANDING。
WorldLayout.STAIR_RUN = 11
WorldLayout.STAIR_START_OFFSET = 1
WorldLayout.LANDING = 4
-- 階段の周りに空けるスタッド数。階段（拡張した範囲）と戸口の手前（CLEARANCE 拡張）は重ならない。
WorldLayout.CLEARANCE = 4
WorldLayout.START_ROOM = "garden"

-- XZ の矩形から部屋を作る。y は階から決まる。
local function room(id: string, floor: number, x0: number, z0: number, x1: number, z1: number, bright: boolean, spawns: { string }, outdoor: boolean?): Room
	local y0 = (floor - 1) * WorldLayout.FLOOR_HEIGHT
	return {
		id = id,
		min = { x = x0, y = y0, z = z0 },
		max = { x = x1, y = y0 + WorldLayout.FLOOR_HEIGHT, z = z1 },
		floor = floor,
		bright = bright,
		spawns = spawns,
		outdoor = outdoor == true,
	}
end

-- 間取りは 24 スタッド四方のマス目で組む（x: 0/24/48/72、z: 0/16/32/48）。
WorldLayout.rooms = {
	-- 地下
	room("cellar", 0, 0, 0, 24, 16, false, { "nebosuke" }),
	room("wine_cellar", 0, 24, 0, 48, 16, false, { "kakurenbo" }),
	room("boiler", 0, 0, 16, 24, 32, false, {}),
	room("crypt", 0, 24, 16, 48, 32, false, { "nushi" }),

	-- 1階
	room("dining", 1, 0, 0, 24, 16, false, {}),
	room("entrance", 1, 24, 0, 48, 16, true, {}),
	room("greenhouse", 1, 48, 0, 72, 16, false, { "hotarubi" }),
	room("kitchen", 1, 0, 16, 24, 32, false, {}),
	room("library", 1, 24, 16, 48, 32, false, { "honyomi" }),
	room("parlor", 1, 48, 16, 72, 32, false, { "yukinko" }),
	room("garden", 1, 72, 0, 120, 48, true, { "tomoshibi" }, true),

	-- 2階
	room("master_bedroom", 2, 0, 0, 24, 16, false, { "nebosuke" }),
	room("nursery", 2, 24, 0, 48, 16, false, {}),
	room("bathroom", 2, 48, 0, 72, 16, false, {}),
	room("hallway", 2, 0, 16, 24, 32, false, {}),
	room("gallery", 2, 24, 16, 48, 32, false, { "honyomi" }),
	room("study", 2, 48, 16, 72, 32, false, {}),

	-- 屋根裏
	room("attic", 3, 24, 16, 48, 32, false, { "yukinko" }),
	room("attic_storage", 3, 0, 16, 24, 32, false, { "kakurenbo" }),
	room("attic_loft", 3, 24, 0, 48, 16, false, {}),
}

-- 出入口（door: 同じ階の隣り合う部屋の壁）と階段（stairs: 隣り合う階の重なった床）。
WorldLayout.links = {
	-- 地下
	{ a = "cellar", b = "wine_cellar", kind = "door" },
	{ a = "cellar", b = "boiler", kind = "door", center = 20 },
	{ a = "wine_cellar", b = "crypt", kind = "door" },

	-- 1階
	{ a = "dining", b = "entrance", kind = "door" },
	{ a = "entrance", b = "greenhouse", kind = "door" },
	{ a = "dining", b = "kitchen", kind = "door", center = 20 },
	{ a = "entrance", b = "library", kind = "door", center = 27 },
	{ a = "greenhouse", b = "parlor", kind = "door" },
	{ a = "kitchen", b = "library", kind = "door" },
	{ a = "parlor", b = "garden", kind = "door" },

	-- 2階
	{ a = "master_bedroom", b = "nursery", kind = "door" },
	{ a = "nursery", b = "bathroom", kind = "door" },
	{ a = "master_bedroom", b = "hallway", kind = "door", center = 20 },
	{ a = "nursery", b = "gallery", kind = "door", center = 27 },
	{ a = "bathroom", b = "study", kind = "door" },
	{ a = "hallway", b = "gallery", kind = "door" },

	-- 屋根裏
	{ a = "attic", b = "attic_storage", kind = "door" },
	{ a = "attic", b = "attic_loft", kind = "door" },

	-- 階段（同じ床の上に複数の階段の穴・斜路が重ならないよう、階ごとに位置を選ぶ）
	{ a = "boiler", b = "kitchen", kind = "stairs", side = "west" },
	{ a = "library", b = "gallery", kind = "stairs", side = "east" },
	{ a = "hallway", b = "attic_storage", kind = "stairs", side = "west" },
}

local byId: { [string]: Room } = {}
for _, r in WorldLayout.rooms do
	byId[r.id] = r
end

function WorldLayout.getRoom(id: string): Room?
	return byId[id]
end

-- 2つの部屋の XZ 重なり。面積が無ければ nil。
function WorldLayout.overlap(a: Room, b: Room): Rect?
	local x0 = math.max(a.min.x, b.min.x)
	local z0 = math.max(a.min.z, b.min.z)
	local x1 = math.min(a.max.x, b.max.x)
	local z1 = math.min(a.max.z, b.max.z)
	if x1 <= x0 or z1 <= z0 then
		return nil
	end
	return { x0 = x0, z0 = z0, x1 = x1, z1 = z1 }
end

-- 同じ階で壁を共有している2部屋の、共有壁の情報。共有していなければ nil。
-- axis "x" は x = at の壁（z が from〜to）、"z" は z = at の壁（x が from〜to）。
function WorldLayout.sharedWall(a: Room, b: Room): Wall?
	if a.floor ~= b.floor then
		return nil
	end
	if a.max.x == b.min.x or b.max.x == a.min.x then
		local at = if a.max.x == b.min.x then a.max.x else b.max.x
		local from = math.max(a.min.z, b.min.z)
		local to = math.min(a.max.z, b.max.z)
		if to > from then
			return { axis = "x", at = at, from = from, to = to }
		end
	end
	if a.max.z == b.min.z or b.max.z == a.min.z then
		local at = if a.max.z == b.min.z then a.max.z else b.max.z
		local from = math.max(a.min.x, b.min.x)
		local to = math.min(a.max.x, b.max.x)
		if to > from then
			return { axis = "z", at = at, from = from, to = to }
		end
	end
	return nil
end

-- 部屋の外周のうち、同じ階の隣の部屋と壁を共有していない区間の一覧（柵を立てる所）。
function WorldLayout.openSides(r: Room): { Wall }
	local sides = {
		{ axis = "x", at = r.min.x, from = r.min.z, to = r.max.z },
		{ axis = "x", at = r.max.x, from = r.min.z, to = r.max.z },
		{ axis = "z", at = r.min.z, from = r.min.x, to = r.max.x },
		{ axis = "z", at = r.max.z, from = r.min.x, to = r.max.x },
	}
	local open: { Wall } = {}
	for _, side in sides do
		local shared: { Wall } = {}
		for _, o in WorldLayout.rooms do
			local w = if o ~= r then WorldLayout.sharedWall(r, o) else nil
			if w and w.axis == side.axis and w.at == side.at then
				table.insert(shared, w)
			end
		end
		table.sort(shared, function(a, b)
			return a.from < b.from
		end)
		local from = side.from
		for _, w in shared do
			if w.from > from then
				table.insert(open, { axis = side.axis, at = side.at, from = from, to = w.from })
			end
			from = math.max(from, w.to)
		end
		if side.to > from then
			table.insert(open, { axis = side.axis, at = side.at, from = from, to = side.to })
		end
	end
	return open
end

-- 矩形を d スタッドずつ広げる。
function WorldLayout.expand(r: Rect, d: number): Rect
	return { x0 = r.x0 - d, z0 = r.z0 - d, x1 = r.x1 + d, z1 = r.z1 + d }
end

-- 戸口の中心座標（壁に沿った位置）。
function WorldLayout.doorCenter(link: Link): number?
	if link.center then
		return link.center
	end
	local a = byId[link.a]
	local b = byId[link.b]
	local w = if a and b then WorldLayout.sharedWall(a, b) else nil
	if not w then
		return nil
	end
	return (w.from + w.to) / 2
end

-- 戸口の手前の範囲: 戸口の開口（DOOR_WIDTH）を、両側の部屋へ CLEARANCE 広げたもの。
function WorldLayout.doorApproach(link: Link): Rect?
	local a = byId[link.a]
	local b = byId[link.b]
	local w = if a and b then WorldLayout.sharedWall(a, b) else nil
	local c = WorldLayout.doorCenter(link)
	if not w or not c then
		return nil
	end
	local h = WorldLayout.DOOR_WIDTH / 2
	local p = WorldLayout.CLEARANCE
	if w.axis == "x" then
		return { x0 = w.at - p, x1 = w.at + p, z0 = c - h, z1 = c + h }
	end
	return { x0 = c - h, x1 = c + h, z0 = w.at - p, z1 = w.at + p }
end

-- 階段の XZ 範囲。重なり領域の西寄り（west）か東寄り（east）に置く。
-- 上り始めは重なりの手前端から STAIR_START_OFFSET 内側、登り切りは STAIR_RUN 先。
-- 登り切った先の床が LANDING スタッド以上残るよう、重なりの奥端より手前で終わる。
function WorldLayout.stairRect(link: Link): Rect?
	local a = byId[link.a]
	local b = byId[link.b]
	if not a or not b then
		return nil
	end
	local o = WorldLayout.overlap(a, b)
	if not o then
		return nil
	end
	local z0 = o.z0 + WorldLayout.STAIR_START_OFFSET
	local x0, x1
	if link.side == "east" then
		x1 = o.x1 - 2
		x0 = x1 - WorldLayout.STAIR_WIDTH
	else
		x0 = o.x0 + 2
		x1 = x0 + WorldLayout.STAIR_WIDTH
	end
	return { x0 = x0, z0 = z0, x1 = x1, z1 = z0 + WorldLayout.STAIR_RUN }
end

return WorldLayout
