-- 所持アイテムから 10 枚 / コスト上限 100 以内のデッキを編成・保存する最小 UI。
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Items = require(Shared.Items)

local DeckBuilder = {}

local defById = {}
for _, def in Items.defs do
	defById[def.id] = def
end

local function addCorner(inst: GuiObject, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = inst
end

local function makeButton(parent: Instance, text: string, size: UDim2, pos: UDim2, color: Color3): TextButton
	local b = Instance.new("TextButton")
	b.Size = size
	b.Position = pos
	b.Text = text
	b.BackgroundColor3 = color
	b.TextColor3 = Color3.fromRGB(255, 255, 255)
	b.Font = Enum.Font.GothamBold
	b.TextSize = 15
	b.BorderSizePixel = 0
	addCorner(b, 8)
	b.Parent = parent
	return b
end

function DeckBuilder.create(parent: Instance, onSave: (deckIds: { string }) -> (), onClose: () -> ())
	local root = Instance.new("Frame")
	root.Name = "DeckBuilder"
	root.Size = UDim2.fromScale(0.86, 0.86)
	root.AnchorPoint = Vector2.new(0.5, 0.5)
	root.Position = UDim2.fromScale(0.5, 0.5)
	root.BackgroundColor3 = Color3.fromRGB(24, 30, 44)
	root.BorderSizePixel = 0
	addCorner(root, 14)
	local rs = Instance.new("UIStroke")
	rs.Color = Color3.fromRGB(58, 72, 102)
	rs.Thickness = 1.5
	rs.Parent = root
	root.Visible = false
	root.Parent = parent

	local header = Instance.new("TextLabel")
	header.Size = UDim2.new(1, -240, 0, 40)
	header.Position = UDim2.fromOffset(16, 10)
	header.BackgroundTransparency = 1
	header.TextColor3 = Color3.fromRGB(255, 255, 255)
	header.TextXAlignment = Enum.TextXAlignment.Left
	header.Font = Enum.Font.GothamBold
	header.TextSize = 22
	header.Text = "デッキ編成"
	header.Parent = root

	local saveBtn = makeButton(root, "保存", UDim2.fromOffset(96, 36), UDim2.new(1, -210, 0, 12), Color3.fromRGB(58, 150, 96))
	local closeBtn = makeButton(root, "閉じる", UDim2.fromOffset(96, 36), UDim2.new(1, -106, 0, 12), Color3.fromRGB(140, 70, 70))

	local list = Instance.new("ScrollingFrame")
	list.Size = UDim2.new(1, -32, 1, -72)
	list.Position = UDim2.fromOffset(16, 58)
	list.BackgroundColor3 = Color3.fromRGB(30, 36, 52)
	list.ScrollBarThickness = 6
	list.Parent = root

	local layout = Instance.new("UIGridLayout")
	layout.CellSize = UDim2.fromOffset(160, 56)
	layout.CellPadding = UDim2.fromOffset(8, 8)
	layout.Parent = list

	local workingDeck: { string } = {}
	local owned: { [string]: number } = {}

	local function countInDeck(id: string): number
		local n = 0
		for _, v in workingDeck do
			if v == id then
				n += 1
			end
		end
		return n
	end

	local function totalCost(): number
		local total = 0
		for _, id in workingDeck do
			local d = defById[id]
			if d then
				total += d.cost
			end
		end
		return total
	end

	local function refresh()
		header.Text = `デッキ編成: {#workingDeck}/{Config.deckSize}枚  コスト {totalCost()}/{Config.maxDeckCost}`
		for _, child in list:GetChildren() do
			if child:IsA("TextButton") then
				child:Destroy()
			end
		end
		local count = 0
		for _, def in Items.defs do
			local have = owned[def.id] or 0
			if have > 0 then
				count += 1
				local used = countInDeck(def.id)
				local btn = makeButton(
					list,
					`{def.name} ({def.cost})\n{used}/{have}`,
					UDim2.fromOffset(160, 56),
					UDim2.fromOffset(0, 0),
					if used > 0 then Color3.fromRGB(70, 128, 198) else Color3.fromRGB(54, 62, 84)
				)
				btn.MouseButton1Click:Connect(function()
					local cur = countInDeck(def.id)
					if cur < math.min(have, Config.maxCopies) and #workingDeck < Config.deckSize then
						table.insert(workingDeck, def.id)
					elseif cur > 0 then
						local idx = table.find(workingDeck, def.id)
						if idx then
							table.remove(workingDeck, idx)
						end
					end
					refresh()
				end)
			end
		end
		local cols = math.max(1, math.floor(math.max(160, list.AbsoluteSize.X) / 168))
		local rows = math.ceil(count / cols)
		list.CanvasSize = UDim2.fromOffset(0, rows * 64 + 12)
	end

	saveBtn.MouseButton1Click:Connect(function()
		onSave(table.clone(workingDeck))
	end)
	closeBtn.MouseButton1Click:Connect(onClose)

	local api = {}
	function api.setVisible(visible: boolean)
		root.Visible = visible
		if visible then
			refresh()
		end
	end
	function api.update(profile: any)
		owned = profile.owned or {}
		workingDeck = table.clone(profile.deck or {})
		if root.Visible then
			refresh()
		end
	end
	return api
end

return DeckBuilder
