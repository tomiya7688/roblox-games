-- 仲間（連れ歩きのおばけ）の表示・そわそわ・エモート。
-- 仲間は Player 属性 FollowerIds（ghostId のカンマ区切り、先頭が 1 番目）から作る。自分も他人も同じ仕組み。
-- 表示だけのローカルな模型で、サーバーには置かない（Anchored・当たり判定なし）。
-- エモートは「おばけにエモート」ボタン / G キー / ゲームパッドの X ボタンで開き、送るのは名前だけ。
-- 届いた Emote(userId, name) で、その持ち主の仲間が跳ねる・回る。
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Catalog = require(game:GetService("ReplicatedStorage").Shared.Catalog)
local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
local Follow = require(game:GetService("ReplicatedStorage").Shared.Follow)
local GhostVisual = require(game:GetService("ReplicatedStorage").Shared.GhostVisual)
local Remotes = require(game:GetService("ReplicatedStorage").Shared.Remotes)

local EMOTE_SEC = {
	jump = 0.6,
	spin = 1.0,
}
local EMOTE_LABEL = {
	jump = "跳ねる",
	spin = "回る",
}
local EMOTE_COOLDOWN = 1.5 -- 連打防止（サーバー側でも制限する想定）
local JUMP_HEIGHT = 4
local BOB_HEIGHT = 0.3
local BOB_SPEED = 3
local FIDGET_SHAKE = 0.15
local FIDGET_SPEED = 45
local FOLLOW_SPEED = 10 -- 大きいほど速く追いつく

local COLOR_BUTTON = Color3.fromRGB(70, 86, 140)
local COLOR_PANEL = Color3.fromRGB(28, 26, 40)
local COLOR_TEXT = Color3.fromRGB(245, 245, 250)

type Entry = {
	ids: { string },
	models: { Model },
	poses: { CFrame? },
	emoteKind: string?,
	emoteStart: number,
}

local entries: { [Player]: Entry } = {}

local emoteRemote = Remotes.get("Emote")

-- 仲間を置くフォルダ。このクライアントだけに存在する。
local folder = Instance.new("Folder")
folder.Name = "LocalFollowers"
folder.Parent = workspace

-- ===== 属性からの組み立て =====
local function parseIds(text: string): { string }
	local ids = {}
	for part in string.gmatch(text, "[^,]+") do
		-- 不明な id は飛ばす（GhostVisual.create は不明 id で止まるため）。
		if Catalog.get(part) ~= nil then
			table.insert(ids, part)
			if #ids >= Config.MAX_FOLLOWERS then
				break
			end
		end
	end
	return ids
end

local function clearModels(entry: Entry)
	for _, model in entry.models do
		model:Destroy()
	end
end

local function rebuild(player: Player)
	local old = entries[player]
	local ids = {}
	local emoteKind, emoteStart = nil, 0
	if old then
		clearModels(old)
		emoteKind, emoteStart = old.emoteKind, old.emoteStart
	end

	local attr = player:GetAttribute("FollowerIds")
	if type(attr) == "string" then
		ids = parseIds(attr)
	end

	local entry: Entry = {
		ids = ids,
		models = {},
		poses = {},
		emoteKind = emoteKind,
		emoteStart = emoteStart,
	}
	for i, id in ids do
		local model = GhostVisual.create(id)
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") then
				d.Anchored = true
				d.CanCollide = false
				d.CanTouch = false
				d.CanQuery = false
				d.CastShadow = false
			end
		end
		model.Parent = folder
		entry.models[i] = model
	end
	entries[player] = entry
end

local function watch(player: Player)
	rebuild(player)
	player:GetAttributeChangedSignal("FollowerIds"):Connect(function()
		rebuild(player)
	end)
end

for _, player in Players:GetPlayers() do
	watch(player)
end
Players.PlayerAdded:Connect(watch)
Players.PlayerRemoving:Connect(function(player)
	local entry = entries[player]
	if entry then
		clearModels(entry)
	end
	entries[player] = nil
end)

-- ===== そわそわ判定用の野生おばけ一覧 =====
-- 野生は workspace.Ghosts/<uid> の Model（属性 GhostId）。
local function collectWild(): { { family: string, pos: Vector3 } }
	local wild = {}
	local ghosts = workspace:FindFirstChild("Ghosts")
	if ghosts then
		for _, g in ghosts:GetChildren() do
			local id = g:GetAttribute("GhostId")
			local def = if type(id) == "string" then Catalog.get(id) else nil
			if def ~= nil and g:IsA("Model") then
				table.insert(wild, { family = def.family, pos = g:GetPivot().Position })
			end
		end
	end
	return wild
end

-- ===== 毎フレームの追従 =====
local function emoteOffset(entry: Entry, now: number): (number, number)
	if entry.emoteKind == nil then
		return 0, 0
	end
	local dur = EMOTE_SEC[entry.emoteKind]
	local p = (now - entry.emoteStart) / dur
	if p >= 1 then
		entry.emoteKind = nil
		return 0, 0
	end
	if p < 0 then
		return 0, 0
	end
	if entry.emoteKind == "jump" then
		return math.sin(p * math.pi) * JUMP_HEIGHT, 0
	end
	-- spin: 1回転
	return 0, p * math.pi * 2
end

RunService.RenderStepped:Connect(function(dt)
	local now = os.clock()
	local t = now
	local alpha = 1 - math.exp(-FOLLOW_SPEED * dt)
	local wild = nil

	for player, entry in entries do
		local character = player.Character
		local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
		if root == nil or not root:IsA("BasePart") then
			-- 持ち主がいない（退出・死亡・読み込み中）。仲間は見えないようにして、姿勢を忘れる。
			for i, model in entry.models do
				model.Parent = nil
				entry.poses[i] = nil
			end
			continue
		end

		local ownerPos = root.Position
		local look = root.CFrame.LookVector
		local jumpY, yaw = emoteOffset(entry, now)

		for i, model in entry.models do
			if model.Parent == nil then
				model.Parent = folder
			end

			local slot = Follow.slot(i, ownerPos, look)
			local target = Vector3.new(slot.x, slot.y, slot.z)

			if wild == nil then
				wild = collectWild()
			end
			local family = Catalog.get(entry.ids[i]).family
			local fidget = Follow.isFidgeting(family, target, wild, Config.FIDGET_RADIUS)

			local bob = math.sin(t * BOB_SPEED + i) * BOB_HEIGHT
			local shake = Vector3.zero
			if fidget then
				shake = Vector3.new(
					math.sin(t * FIDGET_SPEED + i * 2) * FIDGET_SHAKE,
					0,
					math.cos(t * (FIDGET_SPEED - 6) + i) * FIDGET_SHAKE
				)
			end

			local pos = target + shake + Vector3.new(0, bob + jumpY, 0)
			-- 持ち主の方を向く（水平のみ）。エモートの回転はその上に乗せる。
			local facing = CFrame.lookAt(pos, Vector3.new(ownerPos.X, pos.Y, ownerPos.Z))
			local goal = facing * CFrame.Angles(0, yaw, 0)

			local current = entry.poses[i]
			if current == nil then
				current = goal
			else
				current = current:Lerp(goal, alpha)
			end
			entry.poses[i] = current
			model:PivotTo(current)
		end
	end
end)

-- ===== 他人・自分のエモートを受けて跳ねる・回る =====
emoteRemote.OnClientEvent:Connect(function(userId: any, name: any)
	if type(userId) ~= "number" or type(name) ~= "string" or EMOTE_SEC[name] == nil then
		return
	end
	local player = Players:GetPlayerByUserId(userId)
	local entry = if player then entries[player] else nil
	if entry == nil then
		return
	end
	entry.emoteKind = name
	entry.emoteStart = os.clock()
end)

-- ===== エモートの送信（ボタン・キー） =====
local lastSent = -math.huge

local function sendEmote(name: string)
	local now = os.clock()
	if now - lastSent < EMOTE_COOLDOWN then
		return
	end
	lastSent = now
	emoteRemote:FireServer(name)
end

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
local gui = Instance.new("ScreenGui")
gui.Name = "EmoteGui"
gui.ResetOnSpawn = false
gui.DisplayOrder = 5
gui.Parent = playerGui

local function button(props: { [string]: any }, parent: Instance): TextButton
	local b = Instance.new("TextButton")
	b.AutoButtonColor = true
	b.BorderSizePixel = 0
	b.Font = Enum.Font.GothamBold
	b.TextSize = 20
	b.TextColor3 = COLOR_TEXT
	b.BackgroundColor3 = COLOR_BUTTON
	for k, v in props do
		(b :: any)[k] = v
	end
	b.Parent = parent
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = b
	return b
end

local toggleButton = button({
	Name = "EmoteOpen",
	Text = if UserInputService.KeyboardEnabled then "おばけにエモート (G)" else "おばけにエモート",
	Position = UDim2.fromOffset(12, 68),
	Size = UDim2.fromOffset(180, 48),
}, gui)

local menu = Instance.new("Frame")
menu.Name = "EmoteMenu"
menu.Visible = false
menu.Position = UDim2.fromOffset(12, 124)
menu.Size = UDim2.fromOffset(180, 112)
menu.BackgroundColor3 = COLOR_PANEL
menu.BorderSizePixel = 0
menu.Parent = gui
local menuCorner = Instance.new("UICorner")
menuCorner.CornerRadius = UDim.new(0, 8)
menuCorner.Parent = menu

local menuItems: { GuiObject } = {}

local function setMenuOpen(open: boolean)
	menu.Visible = open
	-- 中央固定（マウスロック）中でも項目をクリックできるように Modal にする。閉じたら解除する。
	local first = menuItems[1]
	if first ~= nil and first:IsA("TextButton") then
		(first :: TextButton).Modal = open and first.Visible
	end
	if open and menuItems[1] ~= nil then
		GuiService.SelectedObject = menuItems[1]
	elseif not open then
		local selected = GuiService.SelectedObject
		if selected ~= nil and menu:IsAncestorOf(selected) then
			GuiService.SelectedObject = nil
		end
	end
end

local function emoteItem(name: string, y: number)
	local b = button({
		Name = `Emote_{name}`,
		Text = EMOTE_LABEL[name],
		Position = UDim2.fromOffset(8, y),
		Size = UDim2.new(1, -16, 0, 44),
	}, menu)
	table.insert(menuItems, b)
	b.Activated:Connect(function()
		setMenuOpen(false)
		sendEmote(name)
	end)
end

emoteItem("jump", 8)
emoteItem("spin", 60)

toggleButton.Activated:Connect(function()
	setMenuOpen(not menu.Visible)
end)

ContextActionService:BindAction("ToggleEmote", function(_, inputState)
	if inputState == Enum.UserInputState.Begin then
		setMenuOpen(not menu.Visible)
	end
	return Enum.ContextActionResult.Pass
end, false, Enum.KeyCode.G, Enum.KeyCode.ButtonX)

ContextActionService:BindAction("CloseEmote", function(_, inputState)
	if inputState == Enum.UserInputState.Begin and menu.Visible then
		setMenuOpen(false)
	end
	return Enum.ContextActionResult.Pass
end, false, Enum.KeyCode.ButtonB)

-- ===== 自分のエモートを検知して、仲間に跳ねてもらう =====
-- Animate スクリプトのエモート（wave/point/dance*/laugh/cheer）と、HumanoidDescription のエモートを照合する。
local function emoteAnimationIds(character: Model): { [string]: boolean }
	local ids: { [string]: boolean } = {}
	local animate = character:FindFirstChild("Animate")
	if animate then
		for _, group in animate:GetChildren() do
			local n = string.lower(group.Name)
			if n == "wave" or n == "point" or n == "laugh" or n == "cheer" or string.match(n, "^dance%d*$") then
				for _, anim in group:GetDescendants() do
					if anim:IsA("Animation") and anim.AnimationId ~= "" then
						ids[anim.AnimationId] = true
					end
				end
			end
		end
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local description = if humanoid then humanoid:FindFirstChildOfClass("HumanoidDescription") else nil
	if description then
		local ok, emotes = pcall(function()
			return description:GetEmotes()
		end)
		if ok and type(emotes) == "table" then
			for _, assets in emotes do
				if type(assets) == "table" then
					for _, asset in assets do
						if type(asset) == "number" then
							ids["rbxassetid://" .. tostring(asset)] = true
						elseif type(asset) == "string" then
							ids[asset] = true
						end
					end
				end
			end
		end
	end
	return ids
end

local function watchCharacter(character: Model)
	task.spawn(function()
		local humanoid = character:WaitForChild("Humanoid", 10)
		local animator = if humanoid then humanoid:WaitForChild("Animator", 10) else nil
		if animator == nil or not animator:IsA("Animator") then
			return
		end
		local ids: { [string]: boolean }? = nil
		animator.AnimationPlayed:Connect(function(track)
			local anim = track.Animation
			if anim == nil then
				return
			end
			if ids == nil then
				ids = emoteAnimationIds(character)
			end
			if ids[anim.AnimationId] then
				sendEmote("jump")
			end
		end)
	end)
end

local localPlayer = Players.LocalPlayer
if localPlayer.Character then
	watchCharacter(localPlayer.Character)
end
localPlayer.CharacterAdded:Connect(watchCharacter)
