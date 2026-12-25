-- 本番の保存先。Roblox の中でしか動かない。
local DataStoreService = game:GetService("DataStoreService")
local Persistence = require(game:GetService("ReplicatedStorage").Shared.Persistence)

local Stores = {}

function Stores.real()
	return Persistence.new(DataStoreService:GetDataStore("GhostCollector"), game.JobId, os.time)
end

return Stores
