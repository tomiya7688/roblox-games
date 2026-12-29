-- connect4 クライアント起点。ロビー・盤面・デッキ編成・ガチャ/指定購入の画面を繋ぐ。
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared.Remotes)

local BoardView = require(script.Parent.BoardView)
local DeckBuilder = require(script.Parent.DeckBuilder)
local GachaView = require(script.Parent.GachaView)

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

local player = Players.LocalPlayer
local gui = Instance.new("ScreenGui")
gui.Name = "Connect4Gui"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local lobby = Instance.new("Frame")
lobby.Name = "Lobby"
lobby.Size = UDim2.fromScale(1, 1)
lobby.BackgroundColor3 = Color3.fromRGB(18, 22, 32)
lobby.Parent = gui

local status = Instance.new("TextLabel")
status.Size = UDim2.new(1, -32, 0, 40)
status.Position = UDim2.fromOffset(16, 12)
status.BackgroundTransparency = 1
status.TextColor3 = Color3.fromRGB(240, 244, 255)
status.TextXAlignment = Enum.TextXAlignment.Left
status.TextScaled = true
status.Text = "connect4 読み込み中..."
status.Parent = lobby

local function makeBtn(text: string, size: UDim2, pos: UDim2, color: Color3): TextButton
	local b = Instance.new("TextButton")
	b.Size = size
	b.Position = pos
	b.Text = text
	b.BackgroundColor3 = color
	b.TextColor3 = Color3.fromRGB(255, 255, 255)
	b.TextScaled = true
	b.BorderSizePixel = 0
	b.Parent = lobby
	return b
end

local deckBtn = makeBtn("デッキ編成", UDim2.fromOffset(150, 42), UDim2.fromOffset(16, 64), Color3.fromRGB(68, 118, 198))
local gachaBtn = makeBtn("ガチャ / ショップ", UDim2.fromOffset(180, 42), UDim2.fromOffset(178, 64), Color3.fromRGB(130, 88, 210))
local leaveTableBtn = makeBtn("席を立つ", UDim2.fromOffset(120, 42), UDim2.fromOffset(370, 64), Color3.fromRGB(120, 96, 72))
local cpuBtn = makeBtn("CPUと対戦", UDim2.fromOffset(140, 42), UDim2.fromOffset(502, 64), Color3.fromRGB(72, 148, 108))

local tablesFrame = Instance.new("Frame")
tablesFrame.Size = UDim2.new(1, -32, 0, 220)
tablesFrame.Position = UDim2.fromOffset(16, 122)
tablesFrame.BackgroundTransparency = 1
tablesFrame.Parent = lobby

local grid = Instance.new("UIGridLayout")
grid.CellSize = UDim2.fromOffset(160, 72)
grid.CellPadding = UDim2.fromOffset(10, 10)
grid.Parent = tablesFrame

local notice = Instance.new("TextLabel")
notice.Size = UDim2.new(1, -32, 0, 34)
notice.Position = UDim2.new(0, 16, 1, -46)
notice.BackgroundTransparency = 1
notice.TextColor3 = Color3.fromRGB(255, 216, 112)
notice.TextXAlignment = Enum.TextXAlignment.Left
notice.TextScaled = true
notice.Text = ""
notice.Parent = gui

local boardView = BoardView.create(gui, function(action, turn)
	rSubmitAction:FireServer(action, turn)
end, function()
	rLeaveMatch:FireServer()
end)

local deckBuilder = DeckBuilder.create(gui, function(deckIds)
	rSaveDeck:FireServer(deckIds)
end, function()
	deckBuilder.setVisible(false)
end)

local gachaView = GachaView.create(gui, function(count)
	rPullGacha:FireServer(count)
end, function(itemId)
	rBuyDirect:FireServer(itemId)
end, function()
	gachaView.setVisible(false)
end)

deckBtn.MouseButton1Click:Connect(function()
	deckBuilder.setVisible(true)
end)
gachaBtn.MouseButton1Click:Connect(function()
	gachaView.setVisible(true)
end)
leaveTableBtn.MouseButton1Click:Connect(function()
	rLeaveTable:FireServer()
end)
cpuBtn.MouseButton1Click:Connect(function()
	rStartCpu:FireServer()
end)

rState.OnClientEvent:Connect(function(payload: any)
	local p = payload.profile
	status.Text = `通貨:{p.currency} | 対人 {p.stats.pvp.wins}勝{p.stats.pvp.losses}敗{p.stats.pvp.draws}分 | CPU {p.stats.cpu.wins}勝{p.stats.cpu.losses}敗`
	deckBuilder.update(p)
	gachaView.update(payload)

	for _, child in tablesFrame:GetChildren() do
		if child:IsA("TextButton") then
			child:Destroy()
		end
	end
	for _, t in payload.tables do
		local b = Instance.new("TextButton")
		b.Text = `テーブル{t.id}\n{t.count}/2`
		b.BackgroundColor3 = if t.count == 1 then Color3.fromRGB(168, 128, 52) else Color3.fromRGB(48, 62, 92)
		b.TextColor3 = Color3.fromRGB(255, 255, 255)
		b.TextScaled = true
		b.BorderSizePixel = 0
		b.Parent = tablesFrame
		b.MouseButton1Click:Connect(function()
			rJoinTable:FireServer(t.id)
		end)
	end
end)

rMatchUpdate.OnClientEvent:Connect(function(packet: any)
	lobby.Visible = false
	boardView.render(packet)
end)

rMatchResult.OnClientEvent:Connect(function(data: any)
	local res = data.result
	notice.Text = `対局終了（{res.why}）報酬 +{data.reward}`
	boardView.setVisible(false)
	lobby.Visible = true
end)

rGachaResult.OnClientEvent:Connect(function(res: any)
	gachaView.showResult(res)
end)

rNotice.OnClientEvent:Connect(function(text: string)
	notice.Text = text
end)

rRequestState:FireServer()
