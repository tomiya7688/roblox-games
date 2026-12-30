-- 5x5 盤面・手札・アイテム対象選択の UI（サーバーから来た安全な View だけを描画する）。
-- 対象が必要なアイテムは、選んだカードに応じて盤面タップや選択ボタンを表示して
-- (itemIndex * 65536 + t1 * 256 + t2) を送信する。最終検証はサーバーが行う。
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

local function targetPrompt(kind: string, step: number, name: string): string
	local label = if kind == "cell" then "マスをタップ"
		elseif kind == "column" then "列(1〜5)を選択"
		elseif kind == "row" then "段(1〜5)を選択"
		elseif kind == "side" then "方向(左/右)を選択"
		elseif kind == "hand" then "手札を選択"
		elseif kind == "used" then "使用済みを選択"
		else "対象を選択"
	return `[{name}] 対象{step}: {label}`
end

function BoardView.create(parent: Instance, onAction: (action: number, turn: number) -> (), onLeave: () -> ())
	local root = Instance.new("Frame")
	root.Name = "BoardView"
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundColor3 = Color3.fromRGB(20, 24, 34)
	root.Visible = false
	root.Parent = parent

	local info = Instance.new("TextLabel")
	info.Size = UDim2.new(0, 620, 0, 38)
	info.AnchorPoint = Vector2.new(0.5, 0)
	info.Position = UDim2.new(0.5, -60, 0, 38)
	info.BackgroundTransparency = 1
	info.TextColor3 = Color3.fromRGB(240, 244, 255)
	info.Font = Enum.Font.GothamBold
	info.TextSize = 18
	info.TextXAlignment = Enum.TextXAlignment.Center
	info.Text = ""
	info.Parent = root

	local leaveBtn = makeButton(root, "退席", UDim2.fromOffset(104, 34), UDim2.new(0.5, 290, 0, 40), Color3.fromRGB(168, 62, 62))
	leaveBtn.Font = Enum.Font.GothamBold
	leaveBtn.TextScaled = false
	leaveBtn.TextSize = 16
	local lc = Instance.new("UICorner")
	lc.CornerRadius = UDim.new(0, 8)
	lc.Parent = leaveBtn

	local promptLabel = Instance.new("TextLabel")
	promptLabel.Size = UDim2.new(1, -160, 0, 28)
	promptLabel.Position = UDim2.fromOffset(16, 52)
	promptLabel.BackgroundTransparency = 1
	promptLabel.TextColor3 = Color3.fromRGB(255, 224, 122)
	promptLabel.TextXAlignment = Enum.TextXAlignment.Left
	promptLabel.TextScaled = true
	promptLabel.Text = ""
	promptLabel.Visible = false
	promptLabel.Parent = root

	local cancelBtn = makeButton(root, "取消", UDim2.fromOffset(96, 26), UDim2.new(1, -112, 0, 52), Color3.fromRGB(120, 90, 90))
	cancelBtn.Visible = false

	local grid = Instance.new("Frame")
	grid.Name = "Grid"
	grid.Size = UDim2.fromOffset(360, 360)
	grid.AnchorPoint = Vector2.new(0.5, 0)
	grid.Position = UDim2.new(0.5, 0, 0, 88)
	grid.BackgroundColor3 = Color3.fromRGB(32, 42, 68)
	grid.BorderSizePixel = 0
	local gc = Instance.new("UICorner")
	gc.CornerRadius = UDim.new(0, 14)
	gc.Parent = grid
	grid.Parent = root

	local cells: { [number]: TextButton } = {}
	local colButtons: { TextButton } = {}

	local currentTurn = 1
	local mySeat = 1
	local lastView: any = nil

	-- 選択中のアイテム（対象1〜2を選ぶ途中）
	local pendingItem: number? = nil
	local pendingTargets: { number } = {}

	local pickerBar = Instance.new("Frame")
	pickerBar.Name = "PickerBar"
	pickerBar.Size = UDim2.fromOffset(380, 40)
	pickerBar.AnchorPoint = Vector2.new(0.5, 0)
	pickerBar.Position = UDim2.new(0.5, 0, 0, 494)
	pickerBar.BackgroundTransparency = 1
	pickerBar.Visible = false
	pickerBar.Parent = root

	local pickerLayout = Instance.new("UIListLayout")
	pickerLayout.FillDirection = Enum.FillDirection.Horizontal
	pickerLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	pickerLayout.Padding = UDim.new(0, 6)
	pickerLayout.Parent = pickerBar

	local function clearSelection()
		pendingItem = nil
		pendingTargets = {}
		promptLabel.Visible = false
		cancelBtn.Visible = false
		pickerBar.Visible = false
		for _, child in pickerBar:GetChildren() do
			if child:IsA("TextButton") then
				child:Destroy()
			end
		end
	end

	local showPicker: () -> ()

	local function advanceTarget(value: number)
		if pendingItem == nil then
			return
		end
		local def = byIndex[pendingItem]
		if not def or not def.targets then
			clearSelection()
			return
		end
		table.insert(pendingTargets, value)
		if #pendingTargets >= #def.targets then
			local t1 = pendingTargets[1] or 0
			local t2 = pendingTargets[2] or 0
			local action = pendingItem * 65536 + t1 * 256 + t2
			clearSelection()
			onAction(action, currentTurn)
		else
			showPicker()
		end
	end

	showPicker = function()
		for _, child in pickerBar:GetChildren() do
			if child:IsA("TextButton") then
				child:Destroy()
			end
		end
		if pendingItem == nil then
			clearSelection()
			return
		end
		local def = byIndex[pendingItem]
		local step = #pendingTargets + 1
		local tSpec = def and def.targets and def.targets[step]
		if not def or not tSpec then
			clearSelection()
			return
		end

		promptLabel.Text = targetPrompt(tSpec.kind, step, def.name)
		promptLabel.Visible = true
		cancelBtn.Visible = true

		if tSpec.kind == "cell" then
			pickerBar.Visible = false
			return
		end

		pickerBar.Visible = true
		if tSpec.kind == "column" then
			for col = 1, SIZE do
				local b = makeButton(pickerBar, `列{col}`, UDim2.fromOffset(66, 36), UDim2.fromOffset(0, 0), Color3.fromRGB(80, 146, 210))
				b.MouseButton1Click:Connect(function()
					advanceTarget(col)
				end)
			end
		elseif tSpec.kind == "row" then
			for row = 1, SIZE do
				local b = makeButton(pickerBar, `段{row}`, UDim2.fromOffset(66, 36), UDim2.fromOffset(0, 0), Color3.fromRGB(116, 132, 206))
				b.MouseButton1Click:Connect(function()
					advanceTarget(row)
				end)
			end
		elseif tSpec.kind == "side" then
			local leftBtn = makeButton(pickerBar, "左", UDim2.fromOffset(100, 36), UDim2.fromOffset(0, 0), Color3.fromRGB(92, 138, 198))
			leftBtn.MouseButton1Click:Connect(function()
				advanceTarget(1)
			end)
			local rightBtn = makeButton(pickerBar, "右", UDim2.fromOffset(100, 36), UDim2.fromOffset(0, 0), Color3.fromRGB(92, 138, 198))
			rightBtn.MouseButton1Click:Connect(function()
				advanceTarget(2)
			end)
		elseif tSpec.kind == "hand" and lastView then
			local seen = {}
			for _, idx in lastView.hand do
				if idx ~= pendingItem and not seen[idx] then
					seen[idx] = true
					local d = byIndex[idx]
					local b = makeButton(pickerBar, if d then d.name else tostring(idx), UDim2.fromOffset(92, 36), UDim2.fromOffset(0, 0), Color3.fromRGB(84, 148, 130))
					b.MouseButton1Click:Connect(function()
						advanceTarget(idx)
					end)
				end
			end
		elseif tSpec.kind == "used" and lastView then
			local usedList = if mySeat == 1 then lastView.public.used1 else lastView.public.used2
			local seen = {}
			for _, idx in usedList or {} do
				if not seen[idx] then
					seen[idx] = true
					local d = byIndex[idx]
					local b = makeButton(pickerBar, if d then d.name else tostring(idx), UDim2.fromOffset(92, 36), UDim2.fromOffset(0, 0), Color3.fromRGB(142, 112, 168))
					b.MouseButton1Click:Connect(function()
						advanceTarget(idx)
					end)
				end
			end
		end
	end

	for col = 1, SIZE do
		colButtons[col] = makeButton(
			root,
			tostring(col),
			UDim2.fromOffset(66, 36),
			UDim2.new(0.5, -180 + (col - 1) * 72 + 3, 0, 452),
			Color3.fromRGB(58, 118, 210)
		)
		colButtons[col].MouseButton1Click:Connect(function()
			if pendingItem ~= nil then
				local def = byIndex[pendingItem]
				local tSpec = def and def.targets and def.targets[#pendingTargets + 1]
				if tSpec and tSpec.kind == "column" then
					advanceTarget(col)
					return
				end
			end
			clearSelection()
			onAction(col, currentTurn)
		end)

		for row = 1, SIZE do
			local bitIdx = (col - 1) * 6 + (row - 1)
			local cell = Instance.new("TextButton")
			cell.Text = ""
			cell.AutoButtonColor = false
			cell.Size = UDim2.fromOffset(64, 64)
			cell.Position = UDim2.fromOffset((col - 1) * 72 + 4, (SIZE - row) * 72 + 4)
			cell.BackgroundColor3 = Color3.fromRGB(18, 22, 32)
			cell.BorderSizePixel = 0
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0.5, 0)
			corner.Parent = cell
			cell.Parent = grid
			cells[bitIdx] = cell

			cell.MouseButton1Click:Connect(function()
				if pendingItem ~= nil then
					local def = byIndex[pendingItem]
					local tSpec = def and def.targets and def.targets[#pendingTargets + 1]
					if tSpec and tSpec.kind == "cell" then
						advanceTarget(bitIdx)
					end
				end
			end)
		end
	end

	local drawBtn = makeButton(root, "引く", UDim2.fromOffset(100, 36), UDim2.new(0.5, -180, 0, 540), Color3.fromRGB(80, 128, 92))
	local passBtn = makeButton(root, "パス", UDim2.fromOffset(100, 36), UDim2.new(0.5, -70, 0, 540), Color3.fromRGB(100, 100, 115))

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

	leaveBtn.MouseButton1Click:Connect(function()
		clearSelection()
		onLeave()
	end)
	cancelBtn.MouseButton1Click:Connect(clearSelection)
	drawBtn.MouseButton1Click:Connect(function()
		clearSelection()
		onAction(6, currentTurn)
	end)
	passBtn.MouseButton1Click:Connect(function()
		clearSelection()
		onAction(7, currentTurn)
	end)

	local api = {}

	function api.setVisible(visible: boolean)
		if not visible then
			clearSelection()
		end
		root.Visible = visible
	end

	function api.render(packet: any)
		local v = packet.view
		local pub = v.public
		lastView = v
		currentTurn = packet.turn
		mySeat = v.me
		clearSelection()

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
				local isGuard = bit32.btest(pub.guard, mask)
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
				cell.Text = if isGuard then "守" else ""
				cell.TextColor3 = Color3.fromRGB(255, 240, 140)
				cell.TextScaled = true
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
				local tag = if def.free then "非消費" else "消費"
				local card = makeButton(
					handFrame,
					`{def.name}\n[{tag}] ({def.cost})`,
					UDim2.fromOffset(124, 62),
					UDim2.fromOffset(0, 0),
					if def.free then Color3.fromRGB(68, 128, 118) else Color3.fromRGB(92, 78, 142)
				)
				card.MouseButton1Click:Connect(function()
					if not def.targets or #def.targets == 0 then
						clearSelection()
						onAction(itemIndex * 65536, currentTurn)
					else
						pendingItem = itemIndex
						pendingTargets = {}
						showPicker()
					end
				end)
			end
		end
		handFrame.CanvasSize = UDim2.fromOffset(#v.hand * 132, 0)
		root.Visible = true
	end

	return api
end

return BoardView
