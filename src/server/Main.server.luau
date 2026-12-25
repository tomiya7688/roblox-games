-- サーバーの入口。世界の生成、プロフィールの読込/保存、通信の検査、GhostService の起動。
-- クライアントの申告は信用せず、型と頻度を検査する。位置と射線はサーバー側の値だけを使う。
local Players = game:GetService("Players")
local Shared = game:GetService("ReplicatedStorage").Shared

local CaptureSession = require(Shared.CaptureSession)
local Catalog = require(Shared.Catalog)
local Profile = require(Shared.Profile)
local Remotes = require(Shared.Remotes)
local WorldLayout = require(Shared.WorldLayout)
local GhostService = require(script.Parent.GhostService)
local Stores = require(script.Parent.Stores)
local WorldBuilder = require(script.Parent.WorldBuilder)

local AUTOSAVE_SEC = 30 -- 60秒のロックを延長するため
local RETRY_SEC = 10 -- 保存に失敗した（pendingSave）ときの再保存
local LOAD_ATTEMPTS = 15 -- LOAD_RETRY_SEC と合わせて、ロックの期限より長く待つ
local LOAD_RETRY_SEC = 5
local LEAVE_ATTEMPTS = 6
local LEAVE_RETRY_SEC = 4
local SHUTDOWN_SEC = 28
local SUCK_TIMEOUT = 0.5 -- クライアントは 0.1 秒ごとに送る
local OWNED_NOTICE_SEC = 5
local MAX_UID_LENGTH = 20
local EMOTES = { jump = true, spin = true }

-- 通信ごとの { 毎秒の回数, まとめて受ける回数 }
local RATES = {
	Suck = { 20, 20 },
	Release = { 2, 5 },
	SetFollowers = { 2, 5 },
	Emote = { 1, 2 },
	RequestState = { 1, 3 },
}

local remotes = {}
for _, name in { "Suck", "Release", "SetFollowers", "Emote", "RequestState", "State", "Gauge", "Notice" } do
	remotes[name] = Remotes.get(name)
end

local function buildWorld()
	WorldBuilder.build(workspace)
	WorldBuilder.applyLighting(game:GetService("Lighting"))

	local room = WorldLayout.getRoom(WorldLayout.START_ROOM)
	local spawn = Instance.new("SpawnLocation")
	spawn.Anchored = true
	spawn.CanCollide = false
	spawn.CanQuery = false
	spawn.Transparency = 1
	spawn.Duration = 0
	spawn.Size = Vector3.new(6, 1, 6)
	spawn.CFrame = CFrame.new((room.min.x + room.max.x) / 2, room.min.y + 0.5, (room.min.z + room.max.z) / 2)
	spawn.Parent = workspace
end

buildWorld()

local persistence = Stores.real()
-- userId -> セッション。退出後の保存と unlock が終わるまで残し、同じサーバーへの再入室を待たせる。
local sessions: { [number]: any } = {}
local closing = false

local function notify(player: Player, text: string)
	if player.Parent then
		remotes.Notice:FireClient(player, text)
	end
end

local function sendState(session)
	if session.profile and session.player.Parent then
		-- 保存用の印（session）はクライアントに渡さない。
		local view = table.clone(session.profile)
		view.session = nil
		remotes.State:FireClient(session.player, view)
	end
end

-- プロフィールを差し替えて、属性と画面に反映する。
-- profile は load の値か、それに Profile の操作をした値だけを渡す。
local function apply(session, profile)
	session.profile = profile
	local ids = {}
	for _, uid in profile.followers do
		table.insert(ids, profile.owned[uid])
	end
	session.player:SetAttribute("FollowerIds", table.concat(ids, ","))
	sendState(session)
end

-- プロフィールに触る処理はプレイヤーごとに1つずつ行う（古い値で上書きしないため）。
local function locked(session, fn: () -> ())
	GhostService.withLock(session, "busy", fn)
end

local function isActive(session): boolean
	return session ~= nil and session.profile ~= nil and not session.closed and not session.lost
end

-- 他の場所がロックを取った。もう保存できないので、操作を止めて退出させる（やり直さない）。
local function markLost(session)
	session.lost = true
	session.sucking = false
	if session.player.Parent then
		session.player:Kick("データが別の場所で開かれました。入り直してください。")
	end
end

local function openSession(player: Player)
	local userId = player.UserId
	while sessions[userId] do
		if sessions[userId].player == player then
			return
		end
		task.wait()
	end
	if closing or not player.Parent then
		return
	end

	local session = {
		player = player,
		profile = nil,
		busy = false,
		closed = false,
		lost = false,
		dirty = false,
		saving = false,
		lastSave = 0,
		sucking = false,
		suckAt = 0,
		dir = { x = 0, y = 0, z = 0 },
		ownedNoticeAt = 0,
		buckets = {},
	}
	sessions[userId] = session

	locked(session, function()
		-- load は他サーバーのロックでも DataStore の失敗でも nil。空のプロフィールは作らない。
		for attempt = 1, LOAD_ATTEMPTS do
			if session.closed or closing then
				return
			end
			local data = persistence:load(userId)
			if data then
				session.lastSave = os.clock()
				apply(session, data)
				return
			end
			if attempt == 1 then
				notify(player, "データを読み込んでいます…")
			end
			task.wait(LOAD_RETRY_SEC)
		end
		player:Kick("データを読み込めませんでした。少し待ってから入り直してください。")
	end)
end

local function closeSession(session)
	if session.closed then
		return
	end
	session.closed = true
	local userId = session.player.UserId

	locked(session, function()
		if not session.profile or session.lost then
			return
		end
		for attempt = 1, LEAVE_ATTEMPTS do
			local ok, status = persistence:save(userId, session.profile)
			if ok then
				persistence:unlock(userId)
				return
			end
			if status == "lost" then
				markLost(session)
				warn(`[Main] lost the lock of {userId}; profile not saved`)
				return
			end
			if attempt < LEAVE_ATTEMPTS then
				task.wait(LEAVE_RETRY_SEC)
			end
		end
		-- 未保存のままロックは外さない（期限切れに任せる）。
		warn(`[Main] could not save profile of {userId}`)
	end)

	if sessions[userId] == session then
		sessions[userId] = nil
	end
end

local function autosave(session)
	session.saving = true
	task.spawn(function()
		locked(session, function()
			if isActive(session) then
				session.lastSave = os.clock()
				local ok, status = persistence:save(session.player.UserId, session.profile)
				if status == "lost" then
					markLost(session)
				else
					session.dirty = not ok
				end
			end
		end)
		session.saving = false
	end)
end

local function capture(userId: number, def): string
	local session = sessions[userId]
	if not isActive(session) then
		return "gone"
	end
	local result = "gone"
	locked(session, function()
		if not isActive(session) then
			return
		end
		local profile, outcome = persistence:commitCapture(userId, session.profile, def)
		result = outcome
		if outcome == "ok" or outcome == "pendingSave" then
			session.dirty = outcome == "pendingSave"
			session.lastSave = os.clock()
			apply(session, profile)
			notify(session.player, `{def.name}をつかまえた！`)
		elseif outcome == "noStock" then
			notify(session.player, `{def.name}は消えてしまった…`)
		elseif outcome == "capped" then
			notify(session.player, `{def.name}はもう持っています`)
		elseif outcome == "lostLock" then
			markLost(session)
		end
	end)
	return result
end

local function playerStates()
	local states = {}
	local now = os.clock()
	for userId, session in sessions do
		local character = session.player.Character
		if isActive(session) and character then
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			local root = character:FindFirstChild("HumanoidRootPart")
			local head = character:FindFirstChild("Head")
			if humanoid and root and head then
				table.insert(states, {
					userId = userId,
					head = head.Position,
					root = root.Position,
					dir = session.dir,
					sucking = session.sucking and now - session.suckAt <= SUCK_TIMEOUT,
					alive = humanoid.Health > 0,
					profile = session.profile,
				})
			end
		end
	end
	return states
end

-- 読込済みのセッションで、頻度の上限内の時だけ handler を呼ぶ。
local function listen(name: string, handler: (any, ...any) -> ())
	remotes[name].OnServerEvent:Connect(function(player: Player, ...)
		local session = sessions[player.UserId]
		if not isActive(session) or session.player ~= player then
			return
		end
		local bucket = session.buckets[name]
		if not bucket then
			bucket = {}
			session.buckets[name] = bucket
		end
		-- 吸引の停止は間引かない。
		local isStop = name == "Suck" and (...) == false
		local rate = RATES[name]
		if isStop or CaptureSession.allow(bucket, os.clock(), rate[1], rate[2]) then
			handler(session, ...)
		end
	end)
end

local function isFinite(n: number): boolean
	return n == n and math.abs(n) < math.huge
end

listen("Suck", function(session, active, dir)
	if active == false then
		session.sucking = false
		return
	end
	if active ~= true or typeof(dir) ~= "Vector3" then
		return
	end
	if not (isFinite(dir.X) and isFinite(dir.Y) and isFinite(dir.Z)) or dir.Magnitude < 1e-3 then
		return
	end
	session.sucking = true
	session.suckAt = os.clock()
	session.dir = { x = dir.X, y = dir.Y, z = dir.Z }
end)

listen("Release", function(session, uid)
	if type(uid) ~= "string" or #uid > MAX_UID_LENGTH then
		return
	end
	locked(session, function()
		if not isActive(session) then
			return
		end
		local profile, ghostId = Profile.release(session.profile, uid)
		if not ghostId then
			return
		end
		-- 先に所持から消したことを保存し、成功した時だけ在庫へ1回だけ戻す（複製を防ぐ）。
		session.lastSave = os.clock()
		local saved, status = persistence:save(session.player.UserId, profile)
		if status == "lost" then
			markLost(session)
			return
		end
		if not saved then
			-- 書けたかもしれないので、元の値を再保存する。
			session.dirty = true
			notify(session.player, "保存できなかったので、逃がせませんでした")
			sendState(session)
			return
		end
		session.dirty = false
		apply(session, profile)
		local def = Catalog.get(ghostId)
		if def and not persistence:release(def) then
			warn(`[Main] could not return {ghostId} to stock`)
		end
	end)
end)

listen("SetFollowers", function(session, uids)
	if type(uids) ~= "table" then
		return
	end
	locked(session, function()
		if not isActive(session) then
			return
		end
		local profile, ok = Profile.setFollowers(session.profile, uids)
		if ok then
			apply(session, profile)
		else
			sendState(session)
		end
	end)
end)

listen("Emote", function(session, name)
	if type(name) == "string" and EMOTES[name] then
		remotes.Emote:FireAllClients(session.player.UserId, name)
	end
end)

listen("RequestState", function(session)
	sendState(session)
end)

GhostService.start({
	persistence = persistence,
	players = playerStates,
	capture = capture,
	gauge = function(userId: number, ghostUid: string, progress: number)
		local session = sessions[userId]
		if session and session.player.Parent then
			remotes.Gauge:FireClient(session.player, ghostUid, progress)
		end
	end,
	alreadyOwned = function(userId: number, def)
		local session = sessions[userId]
		if session and os.clock() - session.ownedNoticeAt >= OWNED_NOTICE_SEC then
			session.ownedNoticeAt = os.clock()
			notify(session.player, `{def.name}はもう持っています`)
		end
	end,
})

Players.PlayerAdded:Connect(openSession)
for _, player in Players:GetPlayers() do
	task.spawn(openSession, player)
end

Players.PlayerRemoving:Connect(function(player: Player)
	local session = sessions[player.UserId]
	if session and session.player == player then
		closeSession(session)
	end
end)

task.spawn(function()
	while not closing do
		task.wait(1)
		for _, session in sessions do
			local interval = if session.dirty then RETRY_SEC else AUTOSAVE_SEC
			if isActive(session) and not session.saving and os.clock() - session.lastSave >= interval then
				autosave(session)
			end
		end
	end
end)

game:BindToClose(function()
	closing = true
	local stopped = false
	task.spawn(function()
		GhostService.stop()
		stopped = true
	end)
	for _, session in sessions do
		task.spawn(closeSession, session)
	end
	local deadline = os.clock() + SHUTDOWN_SEC
	while (next(sessions) or not stopped) and os.clock() < deadline do
		task.wait(0.1)
	end
end)
