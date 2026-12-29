-- 5x5 盤面と手札表示の最小 UI（サーバーから来た安全な View だけを描画する）。
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Items = require(Shared.Items)

local BoardView = {}

local byIndex = Items.defs
local SIZE = Config.size

local function makeButton(parent: Instance, text: string, size: UDim2, pos: UDim2, color: Color3): TextButton
	local b = Instance.new("TextButton")
	b.Size = size
	b.Position = pos
	b.Text = text
	b.BackgroundColor3 = color
	b.TextColor3 = Color3.fromRGB(255, 255, 255)
	b.TextScaled = true
	b.BorderSizePixel = 0
	b.Parent = parent
	return b
end

function BoardView.create(parent: Instance, onAction: (action: number, turn: number) -> (), onLeave: () -> ())
	local root = Instance.new("Frame")
	root.Name = "BoardView"
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundColor3 = Color3.fromRGB(20, 24, 34)
	root.Visible = false
	root.Parent = parent

	local info = Instance.new("TextLabel")
	info.Size = UDim2.new(1, -180, 0, 42)
	info.Position = UDim2.fromOffset(16, 10)
	info.BackgroundTransparency = 1
	info.TextColor3 = Color3.fromRGB(240, 244, 255)
	info.TextXAlignment = Enum.TextXAlignment.Left
	info.TextScaled = true
	info.Text = ""
	info.Parent = root

	local leaveBtn = makeButton(root, "退席", UDim2.fromOffset(120, 38), UDim2.new(1, -136, 0, 12), Color3.fromRGB(168, 62, 62))

	local grid = Instance.new("Frame")
	grid.Name = "Grid"
	grid.Size = UDim2.fromOffset(360, 360)
	grid.AnchorPoint = Vector2.new(0.5, 0)
	grid.Position = UDim2.new(0.5, 0, 0, 72)
	grid.BackgroundColor3 = Color3.fromRGB(32, 42, 68)
	grid.Parent = root

	local cells: { [number]: Frame } = {}
	local colButtons: { TextButton } = {}
	for col = 1, SIZE do
		colButtons[col] = makeButton(
			root,
			tostring(col),
			UDim2.fromOffset(66, 36),
			UDim2.new(0.5, -180 + (col - 1) * 72 + 3, 0, 440),
			Color3.fromRGB(58, 118, 210)
		)
		for row = 1, SIZE do
			local bitIdx = (col - 1) * 6 + (row - 1)
			local cell = Instance.new("Frame")
			cell.Size = UDim2.fromOffset(64, 64)
			cell.Position = UDim2.fromOffset((col - 1) * 72 + 4, (SIZE - row) * 72 + 4)
			cell.BackgroundColor3 = Color3.fromRGB(18, 22, 32)
			cell.BorderSizePixel = 0
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0.5, 0)
			corner.Parent = cell
			cell.Parent = grid
			cells[bitIdx] = cell
		end
	end

	local drawBtn = makeButton(root, "引く", UDim2.fromOffset(100, 36), UDim2.new(0.5, -180, 0, 488), Color3.fromRGB(80, 128, 92))
	local passBtn = makeButton(root, "パス", UDim2.fromOffset(100, 36), UDim2.new(0.5, -70, 0, 488), Color3.fromRGB(100, 100, 115))

	local handFrame = Instance.new("ScrollingFrame")
	handFrame.Size = UDim2.new(1, -32, 0, 74)
	handFrame.Position = UDim2.new(0, 16, 1, -86)
	handFrame.BackgroundColor3 = Color3.fromRGB(28, 34, 48)
	handFrame.ScrollBarThickness = 6
	handFrame.Parent = root

	local handLayout = Instance.new("UIListLayout")
	handLayout.FillDirection = Enum.FillDirection.Horizontal
	handLayout.Padding = UDim.new(0, 8)
	handLayout.Parent = handFrame

	local currentTurn = 1
	local mySeat = 1

	leaveBtn.MouseButton1Click:Connect(onLeave)
	for col = 1, SIZE do
		colButtons[col].MouseButton1Click:Connect(function()
			onAction(col, currentTurn)
		end)
	end
	drawBtn.MouseButton1Click:Connect(function()
		onAction(6, currentTurn)
	end)
	passBtn.MouseButton1Click:Connect(function()
		onAction(7, currentTurn)
	end)

	local api = {}

	function api.setVisible(visible: boolean)
		root.Visible = visible
	end

	function api.render(packet: any)
		local v = packet.view
		local pub = v.public
		currentTurn = packet.turn
		mySeat = v.me
		local turnLabel = if pub.p == mySeat then "あなたの手番" else "相手の手番"
		local modeLabel = if packet.mode == "cpu" then "CPU戦" else "対人戦"
		info.Text = `{modeLabel} | T{packet.turn} | {turnLabel} | 残り{math.floor(packet.remaining)}秒 | 相手手札:{v.enemyHandCount} 山:{v.enemyDeckCount}`

		for col = 1, SIZE do
			for row = 1, SIZE do
				local bitIdx = (col - 1) * 6 + (row - 1)
				local mask = bit32.lshift(1, bitIdx)
				local isA = bit32.btest(pub.a, mask)
				local isB = bit32.btest(pub.b, mask)
				local isStone = bit32.btest(pub.stone, mask)
				local cell = cells[bitIdx]
				if isA and isB then
					cell.BackgroundColor3 = Color3.fromRGB(220, 130, 255)
				elseif isA then
					cell.BackgroundColor3 = Color3.fromRGB(245, 92, 92)
				elseif isB then
					cell.BackgroundColor3 = Color3.fromRGB(82, 168, 255)
				elseif isStone then
					cell.BackgroundColor3 = Color3.fromRGB(130, 130, 140)
				else
					cell.BackgroundColor3 = Color3.fromRGB(18, 22, 32)
				end
			end
		end

		for _, child in handFrame:GetChildren() do
			if child:IsA("TextButton") then
				child:Destroy()
			end
		end
		for _, itemIndex in v.hand do
			local def = byIndex[itemIndex]
			if def then
				local card = makeButton(
					handFrame,
					`{def.name}\n({def.cost})`,
					UDim2.fromOffset(110, 62),
					UDim2.fromOffset(0, 0),
					if def.free then Color3.fromRGB(68, 128, 118) else Color3.fromRGB(92, 78, 142)
				)
				card.MouseButton1Click:Connect(function()
					-- 対象不要のアイテムはそのまま送信（対象選択UIは次の拡張で接続）
					if not def.targets or #def.targets == 0 then
						onAction(itemIndex * 65536, currentTurn)
					end
				end)
			end
		end
		handFrame.CanvasSize = UDim2.fromOffset(#v.hand * 118, 0)
		root.Visible = true
	end

	return api
end

return BoardView
