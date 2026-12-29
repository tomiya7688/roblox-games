-- 対局ライフサイクル管理（サーバー権限）。PvP と CPU 戦の両方を扱う。
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AI = require(Shared.AI)
local ItemSet = require(Shared.ItemSet)
local Items = require(Shared.Items)
local Match = require(Shared.Match)
local Profile = require(Shared.Profile)
local View = require(Shared.View)

local Inventory = require(script.Parent.Inventory)

local REWARD_PVP_WIN = 80
local REWARD_PVP_DRAW = 35
local REWARD_PVP_LOSS = 15
local REWARD_CPU_WIN = 30
local REWARD_CPU_DRAW = 15
local REWARD_CPU_LOSS = 5

export type ActiveMatch = {
	id: number,
	match: any,
	players: { [number]: number? }, -- seat -> userId (CPU は nil)
	mode: "pvp" | "cpu",
	cpuSeat: number?,
	seed: number,
}

local MatchService = {}
MatchService.set = ItemSet.build(Items.defs)

local nextId = 1
local byId: { [number]: ActiveMatch } = {}
local playerToMatch: { [number]: number } = {}

local onUpdate: ((userId: number, packet: any) -> ())? = nil
local onResult: ((userId: number, result: any, reward: number) -> ())? = nil

function MatchService.setCallbacks(
	updateCb: (userId: number, packet: any) -> (),
	resultCb: (userId: number, result: any, reward: number) -> ()
)
	onUpdate = updateCb
	onResult = resultCb
end

function MatchService.isPlaying(userId: number): boolean
	return playerToMatch[userId] ~= nil
end

local function broadcast(am: ActiveMatch, now: number)
	if not onUpdate then
		return
	end
	for seat = 1, 2 do
		local uid = am.players[seat]
		if uid then
			onUpdate(uid, Match.viewFor(am.match, seat, now))
		end
	end
end

local function rewardFor(mode: "pvp" | "cpu", outcome: "win" | "loss" | "draw"): number
	if mode == "pvp" then
		return if outcome == "win" then REWARD_PVP_WIN elseif outcome == "draw" then REWARD_PVP_DRAW else REWARD_PVP_LOSS
	end
	return if outcome == "win" then REWARD_CPU_WIN elseif outcome == "draw" then REWARD_CPU_DRAW else REWARD_CPU_LOSS
end

local function finishIfDone(am: ActiveMatch)
	if not Match.isFinished(am.match) then
		return
	end
	byId[am.id] = nil
	local res = Match.result(am.match)
	for seat = 1, 2 do
		local uid = am.players[seat]
		if uid then
			playerToMatch[uid] = nil
			local reward = 0
			if res.recorded then
				local outcome: "win" | "loss" | "draw" =
					if res.over == 3 then "draw" elseif res.over == seat then "win" else "loss"
				reward = rewardFor(am.mode, outcome)
				local p = Inventory.get(uid)
				if p then
					Inventory.set(uid, Profile.recordMatch(p, am.mode, outcome, reward))
				end
			end
			if onResult then
				onResult(uid, res, reward)
			end
		end
	end
end

local function stepCpuIfNeeded(am: ActiveMatch, now: number)
	if not am.cpuSeat then
		return
	end
	while not Match.isFinished(am.match) and am.match.state.p == am.cpuSeat do
		local view = View.of(am.match.state, am.cpuSeat)
		local seed = am.seed + am.match.state.turn * 31 + am.match.state.free * 7
		local action = AI.choose(view, seed)
		local ok = Match.submit(am.match, am.cpuSeat, action, now)
		if not ok then
			break
		end
	end
end

local function deckFor(userId: number?): { string }
	if userId then
		local p = Inventory.get(userId)
		if p and Profile.checkDeck(p, MatchService.set, p.deck) then
			return p.deck
		end
	end
	return Items.starter
end

function MatchService.startPvp(p1: number, p2: number, now: number): ActiveMatch?
	if playerToMatch[p1] or playerToMatch[p2] then
		return nil
	end
	local id = nextId
	nextId += 1
	local seed = math.floor(now * 1000) + id * 97
	local am: ActiveMatch = {
		id = id,
		match = Match.new(MatchService.set, deckFor(p1), deckFor(p2), seed, { mode = "pvp", now = now }),
		players = { [1] = p1, [2] = p2 },
		mode = "pvp",
		cpuSeat = nil,
		seed = seed,
	}
	byId[id] = am
	playerToMatch[p1] = id
	playerToMatch[p2] = id
	broadcast(am, now)
	return am
end

function MatchService.startCpu(userId: number, now: number): ActiveMatch?
	if playerToMatch[userId] then
		return nil
	end
	local id = nextId
	nextId += 1
	local seed = math.floor(now * 1000) + id * 131
	local am: ActiveMatch = {
		id = id,
		match = Match.new(MatchService.set, deckFor(userId), Items.starter, seed, { mode = "cpu", now = now }),
		players = { [1] = userId, [2] = nil },
		mode = "cpu",
		cpuSeat = 2,
		seed = seed,
	}
	byId[id] = am
	playerToMatch[userId] = id
	stepCpuIfNeeded(am, now)
	broadcast(am, now)
	finishIfDone(am)
	return am
end

local function seatOf(am: ActiveMatch, userId: number): number?
	if am.players[1] == userId then
		return 1
	elseif am.players[2] == userId then
		return 2
	end
	return nil
end

function MatchService.submit(userId: number, action: number, expectedTurn: number?, now: number): (boolean, string?)
	local mid = playerToMatch[userId]
	local am = mid and byId[mid]
	if not am then
		return false, "noMatch"
	end
	local seat = seatOf(am, userId)
	if not seat then
		return false, "noSeat"
	end
	local ok, reason = Match.submit(am.match, seat, action, now, expectedTurn)
	if not ok then
		return false, reason
	end
	stepCpuIfNeeded(am, now)
	broadcast(am, now)
	finishIfDone(am)
	return true
end

function MatchService.leave(userId: number, now: number): boolean
	local mid = playerToMatch[userId]
	local am = mid and byId[mid]
	if not am then
		return false
	end
	local seat = seatOf(am, userId)
	if not seat then
		return false
	end
	Match.leave(am.match, seat)
	broadcast(am, now)
	finishIfDone(am)
	return true
end

function MatchService.tick(now: number)
	local active = {}
	for _, am in byId do
		table.insert(active, am)
	end
	for _, am in active do
		local acted = Match.tick(am.match, now)
		if acted then
			stepCpuIfNeeded(am, now)
			broadcast(am, now)
			finishIfDone(am)
		end
	end
end

return MatchService
