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
gui.IgnoreGuiInset = true
gui.Parent = player:WaitForChild("PlayerGui")

local function addCorner(inst: GuiObject, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = inst
end

local function addPadding(inst: GuiObject, h: number, v: number)
	local p = Instance.new("UIPadding")
	p.PaddingLeft = UDim.new(0, h)
	p.PaddingRight = UDim.new(0, h)
	p.PaddingTop = UDim.new(0, v)
	p.PaddingBottom = UDim.new(0, v)
	p.Parent = inst
end

local lobby = Instance.new("Frame")
lobby.Name = "Lobby"
lobby.Size = UDim2.fromScale(1, 1)
lobby.BackgroundColor3 = Color3.fromRGB(16, 20, 30)
lobby.BorderSizePixel = 0
lobby.Parent = gui

-- チャット欄を避けるため、ロビー全体を中央カードにまとめる
local panel = Instance.new("Frame")
panel.Name = "LobbyPanel"
panel.Size = UDim2.fromOffset(720, 440)
panel.AnchorPoint = Vector2.new(0.5, 0.5)
panel.Position = UDim2.fromScale(0.5, 0.54)
panel.BackgroundColor3 = Color3.fromRGB(24, 30, 44)
panel.BorderSizePixel = 0
addCorner(panel, 16)
addPadding(panel, 24, 20)
panel.Parent = lobby

local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(58, 72, 102)
stroke.Thickness = 1.5
stroke.Parent = panel

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, 0, 0, 38)
title.BackgroundTransparency = 1
title.TextColor3 = Color3.fromRGB(244, 248, 255)
title.Font = Enum.Font.GothamBold
title.TextSize = 28
title.TextXAlignment = Enum.TextXAlignment.Left
title.Text = "connect4  —  アイテム有り 5×5 4目並べ"
title.Parent = panel

local status = Instance.new("TextLabel")
status.Size = UDim2.new(1, 0, 0, 26)
status.Position = UDim2.fromOffset(0, 42)
status.BackgroundTransparency = 1
status.TextColor3 = Color3.fromRGB(182, 198, 224)
status.Font = Enum.Font.GothamMedium
status.TextSize = 16
status.TextXAlignment = Enum.TextXAlignment.Left
status.Text = "読み込み中..."
status.Parent = panel

local btnRow = Instance.new("Frame")
btnRow.Size = UDim2.new(1, 0, 0, 44)
btnRow.Position = UDim2.fromOffset(0, 84)
btnRow.BackgroundTransparency = 1
btnRow.Parent = panel

local btnLayout = Instance.new("UIListLayout")
btnLayout.FillDirection = Enum.FillDirection.Horizontal
btnLayout.Padding = UDim.new(0, 12)
btnLayout.Parent = btnRow

local function makeBtn(text: string, width: number, color: Color3): TextButton
	local b = Instance.new("TextButton")
	b.Size = UDim2.fromOffset(width, 42)
	b.Text = text
	b.BackgroundColor3 = color
	b.TextColor3 = Color3.fromRGB(255, 255, 255)
	b.Font = Enum.Font.GothamBold
	b.TextSize = 16
	b.BorderSizePixel = 0
	addCorner(b, 10)
	b.Parent = btnRow
	return b
end

local deckBtn = makeBtn("デッキ編成", 148, Color3.fromRGB(64, 114, 198))
local gachaBtn = makeBtn("ガチャ / ショップ", 180, Color3.fromRGB(126, 86, 206))
local leaveTableBtn = makeBtn("席を立つ", 120, Color3.fromRGB(122, 92, 68))
local cpuBtn = makeBtn("CPUと対戦", 148, Color3.fromRGB(60, 146, 104))

local tablesTitle = Instance.new("TextLabel")
tablesTitle.Size = UDim2.new(1, 0, 0, 22)
tablesTitle.Position = UDim2.fromOffset(0, 146)
tablesTitle.BackgroundTransparency = 1
tablesTitle.TextColor3 = Color3.fromRGB(154, 170, 198)
tablesTitle.Font = Enum.Font.GothamBold
tablesTitle.TextSize = 14
tablesTitle.TextXAlignment = Enum.TextXAlignment.Left
tablesTitle.Text = "対戦テーブル（2人で対人戦 / 10秒待機でCPU戦も可）"
tablesTitle.Parent = panel

local tablesFrame = Instance.new("Frame")
tablesFrame.Size = UDim2.new(1, 0, 0, 200)
tablesFrame.Position = UDim2.fromOffset(0, 176)
tablesFrame.BackgroundTransparency = 1
tablesFrame.Parent = panel

local grid = Instance.new("UIGridLayout")
grid.CellSize = UDim2.fromOffset(212, 86)
grid.CellPadding = UDim2.fromOffset(14, 14)
grid.Parent = tablesFrame

local notice = Instance.new("TextLabel")
notice.Size = UDim2.new(0.8, 0, 0, 32)
notice.AnchorPoint = Vector2.new(0.5, 1)
notice.Position = UDim2.new(0.5, 0, 1, -20)
notice.BackgroundTransparency = 1
notice.TextColor3 = Color3.fromRGB(255, 218, 118)
notice.Font = Enum.Font.GothamMedium
notice.TextSize = 16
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
	status.Text = `通貨 {p.currency}   |   対人 {p.stats.pvp.wins}勝 {p.stats.pvp.losses}敗 {p.stats.pvp.draws}分   |   CPU {p.stats.cpu.wins}勝 {p.stats.cpu.losses}敗`
	deckBuilder.update(p)
	gachaView.update(payload)

	for _, child in tablesFrame:GetChildren() do
		if child:IsA("TextButton") then
			child:Destroy()
		end
	end
	for _, t in payload.tables do
		local b = Instance.new("TextButton")
		b.Text = `テーブル {t.id}\n{t.count} / 2 人`
		b.BackgroundColor3 = if t.count == 1 then Color3.fromRGB(168, 126, 48) else Color3.fromRGB(40, 52, 78)
		b.TextColor3 = Color3.fromRGB(244, 248, 255)
		b.Font = Enum.Font.GothamBold
		b.TextSize = 18
		b.BorderSizePixel = 0
		addCorner(b, 12)
		local s = Instance.new("UIStroke")
		s.Color = if t.count == 1 then Color3.fromRGB(224, 178, 84) else Color3.fromRGB(72, 92, 130)
		s.Thickness = 1
		s.Parent = b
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
	notice.Text = `対局終了（{res.why}） 報酬 +{data.reward}`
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
