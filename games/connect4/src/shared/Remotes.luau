-- 通信口。サーバーは無ければ作り、クライアントは出来るまで待つ。
--
-- client -> server
--   RequestState()                          プロフィール・確率表・地域制限フラグを要求
--   SaveDeck(deckIds: { string })           デッキを保存（枚数・コスト・所持をサーバー検証）
--   JoinTable(tableId: number)              ロビーのテーブルに座る
--   LeaveTable()                            テーブルから離れる
--   StartCpu()                              待機10秒後にCPU戦を開始
--   SubmitAction(action: number, turn: number) 行動を送信（サーバーが合法手検証）
--   LeaveMatch()                            対局を退席（PvP=負け、CPU=記録なし中断）
--   PullGacha(count: number)                ガチャを引く（禁止地域では拒否）
--   BuyDirect(itemId: string)               指定購入（通貨）
-- server -> client
--   State(payload)                          プロフィール・テーブル状況・ポリシー情報
--   MatchUpdate(packet)                     安全な対局ビュー（相手の手札・山順・乱数は含まない）
--   MatchResult(result)                     勝敗・理由・報酬
--   GachaResult(result)                     ガチャ/指定購入の結果
--   Notice(text: string)                    エラー・お知らせ
local NAMES = {
	RequestState = true,
	SaveDeck = true,
	JoinTable = true,
	LeaveTable = true,
	StartCpu = true,
	SubmitAction = true,
	LeaveMatch = true,
	PullGacha = true,
	BuyDirect = true,
	State = true,
	MatchUpdate = true,
	MatchResult = true,
	GachaResult = true,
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
