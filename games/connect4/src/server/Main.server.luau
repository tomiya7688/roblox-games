-- connect4 サーバー起点。通信・テーブル・対局・保存・ガチャ/地域別直買いを繋ぐ。
local Players = game:GetService("Players")
local PolicyService = game:GetService("PolicyService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Gacha = require(Shared.Gacha)
local Profile = require(Shared.Profile)
local Remotes = require(Shared.Remotes)
local Tables = require(Shared.Tables)

local Inventory = require(script.Parent.Inventory)
local MatchService = require(script.Parent.MatchService)

local TABLE_COUNT = 6
local tablesState = Tables.new(TABLE_COUNT, 10)
local restrictedByUser: { [number]: boolean } = {}
local rngSeed = os.time()

local rRequestState = Remotes.get("RequestState")
local rSaveDeck = Remotes.get("SaveDeck")
local rJoinTable = Remotes.get("JoinTable")
local rLeaveTable = Remotes.get("LeaveTable")
local rStartCpu = Remotes.get("StartCpu")
local rSubmitAction = Remotes.get("SubmitAction")
local rLeaveMatch = Remotes.get("LeaveMatch")
local rPullGacha = Remotes.get("PullGacha")
local rBuyDirect = Remotes.get("BuyDirect")

local rState = Remotes.get("State")
local rMatchUpdate = Remotes.get("MatchUpdate")
local rMatchResult = Remotes.get("MatchResult")
local rGachaResult = Remotes.get("GachaResult")
local rNotice = Remotes.get("Notice")

local oddsTable = Gacha.odds(MatchService.set)

local function sendState(player: Player)
	local p = Inventory.get(player.UserId)
	if not p then
		return
	end
	rState:FireClient(player, {
		profile = p,
		tables = Tables.snapshot(tablesState, os.clock()),
		paidRandomRestricted = restrictedByUser[player.UserId] == true,
		odds = oddsTable,
	})
end

local function broadcastTables()
	for _, player in Players:GetPlayers() do
		sendState(player)
	end
end

local function checkPolicy(player: Player)
	local ok, info = pcall(function()
		return PolicyService:GetPolicyInfoForPlayerAsync(player)
	end)
	-- 判定に失敗したら安全側（ガチャ禁止・指定購入のみ）に倒す
	if ok and info then
		restrictedByUser[player.UserId] = info.ArePaidRandomItemsRestricted == true
	else
		restrictedByUser[player.UserId] = true
	end
end

MatchService.setCallbacks(function(userId: number, packet: any)
	local plr = Players:GetPlayerByUserId(userId)
	if plr then
		rMatchUpdate:FireClient(plr, packet)
	end
end, function(userId: number, result: any, reward: number)
	local plr = Players:GetPlayerByUserId(userId)
	if plr then
		rMatchResult:FireClient(plr, { result = result, reward = reward })
		sendState(plr)
	end
end)

local function onPlayerAdded(player: Player)
	if Inventory.get(player.UserId) then
		return
	end
	Inventory.load(player.UserId)
	checkPolicy(player)
	sendState(player)
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end

Players.PlayerRemoving:Connect(function(player: Player)
	local uid = player.UserId
	Tables.leave(tablesState, uid)
	MatchService.leave(uid, os.clock())
	Inventory.release(uid)
	restrictedByUser[uid] = nil
	broadcastTables()
end)

rRequestState.OnServerEvent:Connect(function(player: Player)
	sendState(player)
end)

rSaveDeck.OnServerEvent:Connect(function(player: Player, deckIds: any)
	if type(deckIds) ~= "table" then
		rNotice:FireClient(player, "デッキの形式が不正です")
		return
	end
	local p = Inventory.get(player.UserId)
	if not p then
		return
	end
	local updated, ok, reason = Profile.setDeck(p, MatchService.set, deckIds)
	if not ok then
		rNotice:FireClient(player, `デッキを保存できません（{reason}）`)
		return
	end
	Inventory.set(player.UserId, updated)
	sendState(player)
end)

rJoinTable.OnServerEvent:Connect(function(player: Player, tableId: any)
	if type(tableId) ~= "number" or MatchService.isPlaying(player.UserId) then
		return
	end
	local ok, reason, pair = Tables.join(tablesState, tableId, player.UserId, os.clock())
	if not ok then
		rNotice:FireClient(player, `着席できません（{reason}）`)
		return
	end
	if pair then
		MatchService.startPvp(pair[1], pair[2], os.clock())
	end
	broadcastTables()
end)

rLeaveTable.OnServerEvent:Connect(function(player: Player)
	if Tables.leave(tablesState, player.UserId) then
		broadcastTables()
	end
end)

rStartCpu.OnServerEvent:Connect(function(player: Player)
	if MatchService.isPlaying(player.UserId) then
		return
	end
	local ok, reason = Tables.startCpu(tablesState, player.UserId, os.clock())
	if not ok then
		local msg = if reason == "notSeated" then "先にテーブルに座ってください"
			elseif reason == "waiting" then "あと少し待ってからCPU戦を始められます（10秒待機）"
			elseif reason == "notAlone" then "他のプレイヤーが座っています"
			else `CPU戦を始められません（{reason}）`
		rNotice:FireClient(player, msg)
		return
	end
	MatchService.startCpu(player.UserId, os.clock())
	broadcastTables()
end)

rSubmitAction.OnServerEvent:Connect(function(player: Player, action: any, turn: any)
	if type(action) ~= "number" then
		return
	end
	local expectedTurn = if type(turn) == "number" then turn else nil
	local ok, reason = MatchService.submit(player.UserId, action, expectedTurn, os.clock())
	if not ok then
		rNotice:FireClient(player, `その操作はできません（{reason}）`)
	end
end)

rLeaveMatch.OnServerEvent:Connect(function(player: Player)
	MatchService.leave(player.UserId, os.clock())
end)

rPullGacha.OnServerEvent:Connect(function(player: Player, count: any)
	if restrictedByUser[player.UserId] then
		rNotice:FireClient(player, "この地域ではガチャの代わりに指定購入を利用できます")
		return
	end
	if type(count) ~= "number" then
		return
	end
	local p = Inventory.get(player.UserId)
	if not p then
		return
	end
	rngSeed += 1
	local res = Gacha.pull(MatchService.set, p.currency, p.owned, rngSeed, count)
	if not res.ok then
		rNotice:FireClient(player, `ガチャを引けません（{res.reason}）`)
		return
	end
	Inventory.set(player.UserId, Profile.withEconomy(p, res.wallet, res.owned))
	rGachaResult:FireClient(player, res)
	sendState(player)
end)

rBuyDirect.OnServerEvent:Connect(function(player: Player, itemId: any)
	if type(itemId) ~= "string" then
		return
	end
	local p = Inventory.get(player.UserId)
	if not p then
		return
	end
	local res = Gacha.buyDirect(MatchService.set, p.currency, p.owned, itemId)
	if not res.ok then
		rNotice:FireClient(player, `購入できません（{res.reason}）`)
		return
	end
	Inventory.set(player.UserId, Profile.withEconomy(p, res.wallet, res.owned))
	rGachaResult:FireClient(player, res)
	sendState(player)
end)

local elapsed = 0
RunService.Heartbeat:Connect(function(dt: number)
	elapsed += dt
	if elapsed >= 0.5 then
		elapsed = 0
		MatchService.tick(os.clock())
	end
end)

game:BindToClose(function()
	for _, player in Players:GetPlayers() do
		Inventory.release(player.UserId)
	end
end)
