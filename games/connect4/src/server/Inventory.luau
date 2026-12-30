-- connect4 のプレイヤーデータ保存（DataStore UpdateAsync + 読み込み失敗時は上書きしない）。
-- 未公開プレース（ローカル Studio）で DataStore が使えない場合も、メモリ上でそのまま遊べる。
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Items = require(Shared.Items)
local Profile = require(Shared.Profile)

local STORE_NAME = "Connect4Profiles"
local START_CURRENCY = 200

local Inventory = {}
local cache: { [number]: any } = {}
local loaded: { [number]: boolean } = {}
local sessions: { [number]: string } = {}

local okStore, storeOrErr = pcall(function()
	return DataStoreService:GetDataStore(STORE_NAME)
end)
local store = if okStore then storeOrErr else nil
if not okStore then
	warn("[connect4] DataStore unavailable (running in-memory):", storeOrErr)
end

local function keyOf(userId: number): string
	return "p_" .. tostring(userId)
end

function Inventory.load(userId: number): any
	local token = HttpService:GenerateGUID(false)
	if not store then
		loaded[userId] = false
		sessions[userId] = token
		cache[userId] = Profile.new(Items.starter, START_CURRENCY)
		return cache[userId]
	end
	local ok, result = pcall(function()
		return store:UpdateAsync(keyOf(userId), function(old)
			local data = old or Profile.new(Items.starter, START_CURRENCY)
			data.session = token
			return data, { userId }
		end)
	end)
	if not ok or result == nil then
		-- 読み込み失敗時はメモリ上の仮プロフィールを使い、保存時に上書きしない
		loaded[userId] = false
		sessions[userId] = token
		cache[userId] = Profile.new(Items.starter, START_CURRENCY)
		return cache[userId]
	end
	loaded[userId] = true
	sessions[userId] = token
	cache[userId] = result
	return result
end

function Inventory.get(userId: number): any
	return cache[userId]
end

function Inventory.set(userId: number, profile: any)
	cache[userId] = profile
end

function Inventory.save(userId: number): boolean
	if not store or not loaded[userId] then
		return false
	end
	local data = cache[userId]
	local token = sessions[userId]
	if not data or not token then
		return false
	end
	local ok, err = pcall(function()
		store:UpdateAsync(keyOf(userId), function(old)
			if old ~= nil and old.session ~= nil and old.session ~= token then
				-- 別サーバーの新しいセッションに上書きしない
				return nil
			end
			local copy = table.clone(data)
			copy.session = token
			return copy, { userId }
		end)
	end)
	if not ok then
		warn("[connect4] save failed for", userId, err)
	end
	return ok
end

function Inventory.release(userId: number)
	Inventory.save(userId)
	cache[userId] = nil
	loaded[userId] = nil
	sessions[userId] = nil
end

return Inventory
