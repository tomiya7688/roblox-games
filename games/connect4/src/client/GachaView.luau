-- ガチャ（確率表示必須）と、有料ランダムアイテム禁止地域用の指定購入 UI。
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Config = require(Shared.Config)
local Gacha = require(Shared.Gacha)
local Items = require(Shared.Items)

local GachaView = {}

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

function GachaView.create(
	parent: Instance,
	onPull: (count: number) -> (),
	onBuyDirect: (itemId: string) -> (),
	onClose: () -> ()
)
	local root = Instance.new("Frame")
	root.Name = "GachaView"
	root.Size = UDim2.fromScale(0.84, 0.84)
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

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, -140, 0, 40)
	title.Position = UDim2.fromOffset(16, 10)
	title.BackgroundTransparency = 1
	title.TextColor3 = Color3.fromRGB(255, 255, 255)
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Font = Enum.Font.GothamBold
	title.TextSize = 22
	title.Text = "ショップ / ガチャ"
	title.Parent = root

	local closeBtn = makeButton(root, "閉じる", UDim2.fromOffset(96, 36), UDim2.new(1, -112, 0, 12), Color3.fromRGB(140, 70, 70))
	local pull1Btn = makeButton(root, `1回引く ({Gacha.defaults.pullCost})`, UDim2.fromOffset(180, 42), UDim2.fromOffset(16, 60), Color3.fromRGB(130, 88, 210))
	local pull5Btn = makeButton(root, `5回引く ({Gacha.defaults.pullCost * 5})`, UDim2.fromOffset(180, 42), UDim2.fromOffset(208, 60), Color3.fromRGB(158, 92, 224))

	local resultLabel = Instance.new("TextLabel")
	resultLabel.Size = UDim2.new(1, -32, 0, 32)
	resultLabel.Position = UDim2.fromOffset(16, 110)
	resultLabel.BackgroundTransparency = 1
	resultLabel.TextColor3 = Color3.fromRGB(255, 232, 130)
	resultLabel.TextXAlignment = Enum.TextXAlignment.Left
	resultLabel.TextScaled = true
	resultLabel.Text = ""
	resultLabel.Parent = root

	local list = Instance.new("ScrollingFrame")
	list.Size = UDim2.new(1, -32, 1, -162)
	list.Position = UDim2.fromOffset(16, 148)
	list.BackgroundColor3 = Color3.fromRGB(32, 34, 52)
	list.ScrollBarThickness = 6
	list.Parent = root

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.Parent = list

	local restricted = false
	local currency = 0
	local owned: { [string]: number } = {}
	local odds: { any } = {}

	local function refresh()
		pull1Btn.Visible = not restricted
		pull5Btn.Visible = not restricted
		title.Text = if restricted
			then `指定購入ショップ | 所持通貨: {currency}`
			else `ガチャ / 確率表示 | 所持通貨: {currency}`

		for _, child in list:GetChildren() do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end

		local yCount = 0
		for _, entry in odds do
			local def = defById[entry.id]
			if def then
				yCount += 1
				local row = Instance.new("Frame")
				row.Size = UDim2.new(1, -10, 0, 38)
				row.BackgroundColor3 = Color3.fromRGB(44, 48, 70)
				row.BorderSizePixel = 0
				row.Parent = list

				local pct = string.format("%.2f%%", entry.probability * 100)
				local have = owned[def.id] or 0
				local price = Gacha.directPrice(def)
				local lbl = Instance.new("TextLabel")
				lbl.Size = UDim2.new(1, -130, 1, 0)
				lbl.Position = UDim2.fromOffset(10, 0)
				lbl.BackgroundTransparency = 1
				lbl.TextColor3 = Color3.fromRGB(240, 240, 250)
				lbl.TextXAlignment = Enum.TextXAlignment.Left
				lbl.Font = Enum.Font.GothamMedium
				lbl.TextSize = 15
				lbl.Text = if restricted
					then `{def.name} [{Config.rarityNames[def.rarity]}] 所持:{have}/{Config.maxCopies}`
					else `{def.name} [{Config.rarityNames[def.rarity]}] {pct} 所持:{have}/{Config.maxCopies}`
				lbl.Parent = row

				local buyBtn = makeButton(
					row,
					if have >= Config.maxCopies then "上限" else `購入 {price}`,
					UDim2.fromOffset(110, 30),
					UDim2.new(1, -118, 0, 4),
					if have >= Config.maxCopies then Color3.fromRGB(90, 90, 100) else Color3.fromRGB(62, 146, 108)
				)
				if have < Config.maxCopies then
					buyBtn.MouseButton1Click:Connect(function()
						onBuyDirect(def.id)
					end)
				end
			end
		end
		list.CanvasSize = UDim2.fromOffset(0, yCount * 44)
	end

	pull1Btn.MouseButton1Click:Connect(function()
		onPull(1)
	end)
	pull5Btn.MouseButton1Click:Connect(function()
		onPull(5)
	end)
	closeBtn.MouseButton1Click:Connect(onClose)

	local api = {}
	function api.setVisible(visible: boolean)
		root.Visible = visible
		if visible then
			refresh()
		end
	end
	function api.update(payload: any)
		restricted = payload.paidRandomRestricted == true
		currency = payload.profile.currency or 0
		owned = payload.profile.owned or {}
		odds = payload.odds or {}
		if root.Visible then
			refresh()
		end
	end
	function api.showResult(res: any)
		if res.results then
			local names = {}
			for _, r in res.results do
				local d = defById[r.itemId]
				local label = if d then d.name else r.itemId
				if r.isDuplicate then
					label = `{label}(+{r.refund})`
				end
				table.insert(names, label)
			end
			resultLabel.Text = "結果: " .. table.concat(names, ", ")
		elseif res.itemId then
			local d = defById[res.itemId]
			resultLabel.Text = `購入完了: {if d then d.name else res.itemId}`
		end
	end
	return api
end

return GachaView
