-- 通信口。サーバーは無ければ作り、クライアントは出来るまで待つ。
--
-- client -> server
--   Suck(active: boolean, dir: Vector3)  吸引中は 0.1 秒ごとに送る（途切れると停止扱い）
--   Release(uid: string)
--   SetFollowers(uids: { string })
--   Emote(name: "jump" | "spin")
--   RequestState()                       State を送り直してもらう
-- server -> client
--   State(profile)
--   Gauge(ghostUid: string, progress: number)  0 は消去
--   Notice(text: string)
--   Emote(userId: number, name: "jump" | "spin")
local NAMES = {
	Suck = true,
	Release = true,
	SetFollowers = true,
	Emote = true,
	RequestState = true,
	State = true,
	Gauge = true,
	Notice = true,
}

local FOLDER_NAME = "Remotes"

local Remotes = {}

function Remotes.get(name: string): RemoteEvent
	assert(NAMES[name], `unknown remote: {name}`)
	local ReplicatedStorage = game:GetService("ReplicatedStorage")

	if not game:GetService("RunService"):IsServer() then
		return ReplicatedStorage:WaitForChild(FOLDER_NAME):WaitForChild(name) :: RemoteEvent
	end

	local folder = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = ReplicatedStorage
	end
	local remote = folder:FindFirstChild(name)
	if not remote then
		remote = Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = folder
	end
	return remote :: RemoteEvent
end

return Remotes
