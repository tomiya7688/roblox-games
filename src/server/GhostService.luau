-- おばけの割り当て・出現・逃走・引っ張り合い。プレイヤーの状態と保存は Main が持ち、deps で受け取る。
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Shared = game:GetService("ReplicatedStorage").Shared

local Aim = require(Shared.Aim)
local CaptureSession = require(Shared.CaptureSession)
local Catalog = require(Shared.Catalog)
local Config = require(Shared.Config)
local Flee = require(Shared.Flee)
local GhostVisual = require(Shared.GhostVisual)
local Profile = require(Shared.Profile)
local Tug = require(Shared.Tug)
local WorldLayout = require(Shared.WorldLayout)

local ALLOCATE_INTERVAL = 60
local FLEE_SPEED = 7
local FLEE_RANGE = 20 -- これより遠いプレイヤーからは逃げない（吸っている人は別）
local FLEE_HEIGHT = 10 -- 上下の階の人は脅威にしない
local ROOM_MARGIN = 2
local GAUGE_INTERVAL = 0.1
local MAX_DT = 0.25

export type PlayerState = {
	userId: number,
	head: Vector3,
	root: Vector3,
	dir: { x: number, y: number, z: number },
	sucking: boolean,
	alive: boolean,
	profile: any,
}

export type Deps = {
	persistence: any,
	players: () -> { PlayerState },
	-- "gone" は勝者が居なくなった場合。おばけは残る。
	capture: (userId: number, def: any) -> string,
	gauge: (userId: number, ghostUid: string, progress: number) -> (),
	alreadyOwned: (userId: number, def: any) -> (),
}

-- これらの結果ではおばけを消す（"lostLock" は在庫に戻っているので、次の割り当てで出直す）。
local REMOVES_GHOST = { ok = true, pendingSave = true, noStock = true, lostLock = true }

local GhostService = {}

local deps: Deps
local folder: Folder
local ghosts: { [string]: any } = {}
local stockLocks: { [string]: boolean } = {}
local nextUid = 0
local closing = false
local gaugeShown: { [number]: string } = {} -- userId -> ゲージを出しているおばけの uid
local gaugeAt = 0
local heartbeat: RBXScriptConnection?

-- 同じ key の処理を1つずつ順に実行する（DataStore の呼び出しは yield するため）。
function GhostService.withLock(locks: { [any]: boolean }, key: any, fn: () -> ()): boolean
	while locks[key] do
		task.wait()
	end
	locks[key] = true
	local ok, err = xpcall(fn, debug.traceback)
	locks[key] = nil
	if not ok then
		warn(err)
	end
	return ok
end

local function toV3(v: Vector3)
	return { x = v.X, y = v.Y, z = v.Z }
end

local function toVector3(v): Vector3
	return Vector3.new(v.x, v.y, v.z)
end

-- おばけが動ける箱（部屋の内側）。
local function roomBox(room)
	local m = ROOM_MARGIN
	return { x = room.min.x + m, y = room.min.y + m, z = room.min.z + m },
		{ x = room.max.x - m, y = room.max.y - m, z = room.max.z - m }
end

local function roomsFor(ghostId: string)
	local rooms = {}
	for _, room in WorldLayout.rooms do
		if table.find(room.spawns, ghostId) then
			table.insert(rooms, room)
		end
	end
	return rooms
end

local function spawnGhost(def, room)
	nextUid += 1
	local uid = tostring(nextUid)
	local min, max = roomBox(room)
	local pos = {
		x = min.x + math.random() * (max.x - min.x),
		y = min.y + math.random() * (max.y - min.y),
		z = min.z + math.random() * (max.z - min.z),
	}

	local model = GhostVisual.create(def.id)
	model.Name = uid
	model:SetAttribute("GhostId", def.id)
	-- 動きはサーバーが PivotTo で決めるので、物理は使わない。
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
		end
	end
	model:PivotTo(CFrame.new(toVector3(pos)))
	model.Parent = folder

	ghosts[uid] = {
		uid = uid,
		def = def,
		model = model,
		room = room,
		pos = pos,
		tug = Tug.new(),
		capturing = false,
		phase = math.random() * 10, -- 漂う向きをおばけごとにずらす
	}
end

-- 割り当てを更新し、足りない分を出現させる。捕れなくなった分は捕獲時の noStock で消える。
local function refill(def)
	local rooms = roomsFor(def.id)
	if #rooms == 0 then
		return
	end
	GhostService.withLock(stockLocks, def.id, function()
		if closing then
			return
		end
		local held = deps.persistence:allocate(def)
		if closing then
			return
		end
		local alive = 0
		for _, g in ghosts do
			if g.def.id == def.id then
				alive += 1
			end
		end
		for i = alive + 1, held do
			spawnGhost(def, rooms[(i - 1) % #rooms + 1])
		end
	end)
end

-- ゲージは1人につき、一番たまっているおばけの分だけを送る。
-- クライアントは 0.5 秒更新が無いと消すので、値が同じでも毎回送る。
local function sendGauges(now: number)
	if now - gaugeAt < GAUGE_INTERVAL then
		return
	end
	gaugeAt = now

	local best: { [number]: { uid: string, value: number } } = {}
	for uid, g in ghosts do
		for userId, value in g.tug.progress do
			if value > 0 and (not best[userId] or value > best[userId].value) then
				best[userId] = { uid = uid, value = value }
			end
		end
	end

	-- 対象が変わった、または無くなったら、前のゲージを消す。
	for userId, uid in gaugeShown do
		if not best[userId] or best[userId].uid ~= uid then
			deps.gauge(userId, uid, 0)
			gaugeShown[userId] = nil
		end
	end
	for userId, b in best do
		deps.gauge(userId, b.uid, b.value)
		gaugeShown[userId] = b.uid
	end
end

local function finishCapture(g, winner: number)
	g.capturing = true
	g.tug = Tug.new()
	task.spawn(function()
		GhostService.withLock(stockLocks, g.def.id, function()
			if REMOVES_GHOST[deps.capture(winner, g.def)] then
				ghosts[g.uid] = nil
				g.model:Destroy()
			end
		end)
		g.capturing = false
	end)
end

-- 頭からおばけまで、壁などに遮られていないか。
local function visible(params: RaycastParams, from: Vector3, to: Vector3): boolean
	return workspace:Raycast(from, to - from, params) == nil
end

local function stepGhost(g, players: { PlayerState }, params: RaycastParams, dt: number, now: number)
	local threats = {}
	for _, p in players do
		if p.alive then
			local offset = p.root - toVector3(g.pos)
			local near = offset.Magnitude <= FLEE_RANGE and math.abs(offset.Y) < FLEE_HEIGHT
			if near or Tug.progress(g.tug, p.userId) > 0 then
				table.insert(threats, toV3(p.root))
			end
		end
	end

	local min, max = roomBox(g.room)
	local pos = Flee.step(g.pos, threats, min, max, FLEE_SPEED, dt, now + g.phase)
	local moved = Vector3.new(pos.x - g.pos.x, 0, pos.z - g.pos.z)
	g.pos = pos
	local at = toVector3(pos)
	if moved.Magnitude > 1e-3 then
		g.model:PivotTo(CFrame.lookAt(at, at + moved))
	else
		g.model:PivotTo(g.model:GetPivot().Rotation + at)
	end

	local aimers = {}
	for _, p in players do
		if p.sucking and p.alive then
			local origin = toV3(p.head)
			local canCapture = Profile.canCapture(p.profile, g.def)
			-- 射線の判定は狙いが合っている時だけ。
			local seen = Aim.isOnTarget(origin, p.dir, pos, Config.RANGE, Config.HALF_ANGLE_DEG)
				and visible(params, p.head, at)
			if seen and not canCapture then
				deps.alreadyOwned(p.userId, g.def)
			end
			table.insert(aimers, {
				userId = p.userId,
				origin = origin,
				dir = p.dir,
				sucking = true,
				visible = seen,
				canCapture = canCapture,
				alive = true,
			})
		end
	end

	local winner
	g.tug, winner = Tug.step(g.tug, dt, CaptureSession.aiming(pos, aimers))
	if winner then
		finishCapture(g, winner)
	end
end

local function onHeartbeat(dt: number)
	dt = math.min(dt, MAX_DT)
	local players = deps.players()

	local ignore: { Instance } = { folder }
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true

	local now = os.clock()
	for _, g in ghosts do
		if not g.capturing then
			stepGhost(g, players, params, dt, now)
		end
	end
	sendGauges(now)
end

function GhostService.start(d: Deps)
	deps = d
	folder = Instance.new("Folder")
	folder.Name = "Ghosts"
	folder.Parent = workspace
	heartbeat = RunService.Heartbeat:Connect(onHeartbeat)

	task.spawn(function()
		while not closing do
			for _, def in Catalog.list do
				task.spawn(refill, def)
			end
			task.wait(ALLOCATE_INTERVAL)
		end
	end)
end

-- サーバー終了時: 出現と判定を止め、実行中の在庫操作を待ってから割り当てを返す。
function GhostService.stop()
	closing = true
	if heartbeat then
		heartbeat:Disconnect()
		heartbeat = nil
	end
	for _, def in Catalog.list do
		GhostService.withLock(stockLocks, def.id, function() end)
	end
	deps.persistence:returnAll()
end

return GhostService
