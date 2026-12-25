-- 図鑑と保管の画面。サーバーの State（プロフィール）を描画し、仲間の入れ替えと「逃がす」を要求する。
-- 開く: B キー / ゲームパッドの Y ボタン / 左上の「図鑑」ボタン。閉じる: 同じ操作、または ゲームパッドの B ボタン。
-- 判定はすべてサーバー側。ここで変えた値は表示を先に合わせるためだけで、次の State で上書きされる。
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local Catalog = require(game:GetService("ReplicatedStorage").Shared.Catalog)
local Config = require(game:GetService("ReplicatedStorage").Shared.Config)
local Remotes = require(game:GetService("ReplicatedStorage").Shared.Remotes)

local stateRemote = Remotes.get("State")
local releaseRemote = Remotes.get("Release")
local setFollowersRemote = Remotes.get("SetFollowers")
local requestStateRemote = Remotes.get("RequestState")

type Profile = {
	version: number,
	nextUid: number,
	owned: { [string]: string },
	dex: { [string]: boolean },
	followers: { string },
}

local RARITY_LABEL = {
	common = "ふつう",
	uncommon = "めずらしい",
	superRare = "超レア",
	legendary = "伝説",
}

local RARITY_COLOR = {
	common = Color3.fromRGB(190, 225, 255),
	uncommon = Color3.fromRGB(190, 255, 210),
	superRare = Color3.fromRGB(255, 215, 140),
	legendary = Color3.fromRGB(255, 130, 220),
}

local COLOR_PANEL = Color3.fromRGB(28, 26, 40)
local COLOR_ROW = Color3.fromRGB(44, 42, 60)
local COLOR_BUTTON = Color3.fromRGB(70, 86, 140)
local COLOR_TAB_ON = Color3.fromRGB(110, 140, 220)
local COLOR_TAB_OFF = Color3.fromRGB(56, 54, 78)
local COLOR_DANGER = Color3.fromRGB(170, 60, 70)
local COLOR_TEXT = Color3.fromRGB(245, 245, 250)
local COLOR_SUB = Color3.fromRGB(190, 190, 205)
local COLOR_WARN = Color3.fromRGB(255, 200, 120)

-- プロパティを先に入れてから親につける（親に付けた後の再描画を避ける）。
local function make(className: string, props: { [string]: any }, parent: Instance?): any
	local obj = Instance.new(className)
	for k, v in props do
		(obj :: any)[k] = v
	end
	if parent then
		obj.Parent = parent
	end
	return obj
end

local function corner(parent: Instance)
	make("UICorner", { CornerRadius = UDim.new(0, 8) }, parent)
end

local function button(props: { [string]: any }, parent: Instance): TextButton
	props.AutoButtonColor = true
	props.BorderSizePixel = 0
	props.Font = props.Font or Enum.Font.GothamBold
	props.TextSize = props.TextSize or 20
	props.TextColor3 = props.TextColor3 or COLOR_TEXT
	props.BackgroundColor3 = props.BackgroundColor3 or COLOR_BUTTON
	local b = make("TextButton", props, parent)
	corner(b)
	return b
end

local function label(props: { [string]: any }, parent: Instance): TextLabel
	props.BackgroundTransparency = props.BackgroundTransparency or 1
	props.Font = props.Font or Enum.Font.GothamMedium
	props.TextSize = props.TextSize or 20
	props.TextColor3 = props.TextColor3 or COLOR_TEXT
	props.TextXAlignment = props.TextXAlignment or Enum.TextXAlignment.Left
	props.TextWrapped = true
	return make("TextLabel", props, parent)
end

-- ===== 状態 =====
local profile: Profile = { version = 1, nextUid = 1, owned = {}, dex = {}, followers = {} }
local tab: "dex" | "storage" = "dex"
local confirmUid: string? = nil
local refresh: () -> ()
local closeConfirm: () -> ()
local openConfirm: (string, string) -> ()

-- ===== GUI の骨組み =====
local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

local gui = make("ScreenGui", {
	Name = "DexGui",
	ResetOnSpawn = false,
	DisplayOrder = 10,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}, playerGui)

local openButton = button({
	Name = "DexOpen",
	-- 一人称ではマウスが中央に固定されるので、PC ではキーを表示する。
	Text = if UserInputService.KeyboardEnabled then "図鑑 (B)" else "図鑑",
	Size = UDim2.fromOffset(120, 48),
	Position = UDim2.fromOffset(12, 12),
}, gui)

-- 中央の大きな画面。幅・高さは画面に合わせつつ、大きすぎないよう上限を付ける。
local panel = make("Frame", {
	Name = "Panel",
	Visible = false,
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.new(0.92, 0, 0.88, 0),
	BackgroundColor3 = COLOR_PANEL,
	BorderSizePixel = 0,
}, gui)
make("UISizeConstraint", { MaxSize = Vector2.new(680, 720), MinSize = Vector2.new(300, 240) }, panel)
corner(panel)

label({
	Name = "Title",
	Text = "図鑑・保管",
	TextSize = 26,
	Font = Enum.Font.GothamBold,
	Position = UDim2.fromOffset(16, 10),
	Size = UDim2.new(1, -150, 0, 40),
}, panel)

local closeButton = button({
	Name = "Close",
	Text = "とじる",
	BackgroundColor3 = COLOR_TAB_OFF,
	Position = UDim2.new(1, -124, 0, 8),
	Size = UDim2.fromOffset(112, 44),
}, panel)

local tabDexButton = button({
	Name = "TabDex",
	Text = "図鑑",
	Position = UDim2.fromOffset(12, 60),
	Size = UDim2.new(0.5, -18, 0, 44),
}, panel)

local tabStorageButton = button({
	Name = "TabStorage",
	Text = "保管",
	Position = UDim2.new(0.5, 6, 0, 60),
	Size = UDim2.new(0.5, -18, 0, 44),
}, panel)

local countLabel = label({
	Name = "Count",
	TextColor3 = COLOR_SUB,
	Position = UDim2.fromOffset(16, 112),
	Size = UDim2.new(1, -32, 0, 28),
}, panel)

local list = make("ScrollingFrame", {
	Name = "List",
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	Position = UDim2.fromOffset(12, 148),
	Size = UDim2.new(1, -24, 1, -200),
	CanvasSize = UDim2.new(0, 0, 0, 0),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollBarThickness = 8,
	ScrollingDirection = Enum.ScrollingDirection.Y,
}, panel)
make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8) }, list)

local notice = label({
	Name = "Notice",
	Visible = false,
	TextColor3 = COLOR_WARN,
	Position = UDim2.new(0, 16, 1, -44),
	Size = UDim2.new(1, -32, 0, 36),
}, panel)

-- 逃がす確認。画面全体を覆う黒幕（TextButton）。Modal にして、開いている間は下の操作を一切受けない。
local confirm = make("TextButton", {
	Name = "Confirm",
	Text = "",
	AutoButtonColor = false,
	Modal = false,
	Visible = false,
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.new(0, 0, 0),
	BackgroundTransparency = 0.4,
	BorderSizePixel = 0,
	ZIndex = 5,
}, gui)

local confirmBox = make("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.new(0.9, 0, 0, 230),
	BackgroundColor3 = COLOR_PANEL,
	BorderSizePixel = 0,
	ZIndex = 6,
}, confirm)
make("UISizeConstraint", { MaxSize = Vector2.new(480, 260) }, confirmBox)
corner(confirmBox)

local confirmText = label({
	Name = "Text",
	TextXAlignment = Enum.TextXAlignment.Center,
	TextYAlignment = Enum.TextYAlignment.Top,
	Position = UDim2.fromOffset(16, 16),
	Size = UDim2.new(1, -32, 0, 120),
	ZIndex = 6,
}, confirmBox)

local releaseYes = button({
	Name = "ReleaseYes",
	Text = "逃がす",
	BackgroundColor3 = COLOR_DANGER,
	Position = UDim2.new(0, 16, 1, -64),
	Size = UDim2.new(0.5, -24, 0, 48),
	ZIndex = 6,
}, confirmBox)

local releaseNo = button({
	Name = "ReleaseNo",
	Text = "やめる",
	BackgroundColor3 = COLOR_TAB_OFF,
	Position = UDim2.new(0.5, 8, 1, -64),
	Size = UDim2.new(0.5, -24, 0, 48),
	ZIndex = 6,
}, confirmBox)

-- ===== 補助 =====
local function isFollower(uid: string): boolean
	for _, f in profile.followers do
		if f == uid then
			return true
		end
	end
	return false
end

local function withoutUid(uid: string): { string }
	local kept = {}
	for _, f in profile.followers do
		if f ~= uid then
			table.insert(kept, f)
		end
	end
	return kept
end

local function showNotice(text: string)
	notice.Text = text
	notice.Visible = true
	local shown = text
	task.delay(3, function()
		if notice.Text == shown then
			notice.Visible = false
		end
	end)
end

local function clearList()
	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

-- ===== 描画 =====
local function renderDex()
	local seenCount = 0
	for i, def in Catalog.list do
		local seen = profile.dex[def.id] == true
		if seen then
			seenCount += 1
		end
		local row = label({
			Name = `Dex{i}`,
			Text = if seen then `No.{i}　{def.name}（{RARITY_LABEL[def.rarity]}）` else `No.{i}　？？？`,
			TextColor3 = if seen then RARITY_COLOR[def.rarity] else COLOR_SUB,
			LayoutOrder = i,
			Size = UDim2.new(1, -12, 0, 52),
			BackgroundTransparency = 0.5,
			BackgroundColor3 = COLOR_ROW,
		}, list)
		corner(row)
		make("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12) }, row)
	end
	countLabel.Text = `発見 {seenCount}/{#Catalog.list}　仲間 {#profile.followers}/{Config.MAX_FOLLOWERS}`
end

local function renderStorage()
	local uids = {}
	for uid in profile.owned do
		table.insert(uids, uid)
	end
	table.sort(uids, function(a, b)
		return (tonumber(a) or 0) < (tonumber(b) or 0)
	end)
	countLabel.Text = `所持 {#uids}　仲間 {#profile.followers}/{Config.MAX_FOLLOWERS}`

	if #uids == 0 then
		label({
			Name = "Empty",
			Text = "まだおばけがいません。ライトで照らして、掃除機で吸い込もう。",
			TextColor3 = COLOR_SUB,
			TextXAlignment = Enum.TextXAlignment.Center,
			LayoutOrder = 1,
			Size = UDim2.new(1, -12, 0, 64),
		}, list)
		return
	end

	for i, uid in uids do
		local id = profile.owned[uid]
		local def = Catalog.get(id)
		local name = if def then def.name else "不明"
		local rarity = if def then def.rarity else "common"
		local following = isFollower(uid)
		local badge = if following then "　★仲間" else ""

		local row = make("Frame", {
			Name = `Row{uid}`,
			LayoutOrder = i,
			Size = UDim2.new(1, -12, 0, 112),
			BackgroundColor3 = COLOR_ROW,
			BorderSizePixel = 0,
		}, list)
		corner(row)

		label({
			Name = "Name",
			Text = `{name}（{RARITY_LABEL[rarity]}）{badge}`,
			TextColor3 = RARITY_COLOR[rarity],
			Position = UDim2.fromOffset(12, 8),
			Size = UDim2.new(1, -24, 0, 34),
		}, row)

		local toggle = button({
			Name = `Toggle{uid}`,
			Text = if following then "仲間から外す" else "仲間にする",
			BackgroundColor3 = if following then COLOR_TAB_OFF else COLOR_BUTTON,
			Position = UDim2.fromOffset(12, 52),
			Size = UDim2.new(0.5, -18, 0, 48),
		}, row)
		toggle.Activated:Connect(function()
			if following then
				profile.followers = withoutUid(uid)
				setFollowersRemote:FireServer(profile.followers)
				refresh()
			elseif #profile.followers >= Config.MAX_FOLLOWERS then
				showNotice(`仲間は{Config.MAX_FOLLOWERS}匹までです。先に1匹外してください。`)
			else
				local added = table.clone(profile.followers)
				table.insert(added, uid)
				profile.followers = added
				setFollowersRemote:FireServer(added)
				refresh()
			end
		end)

		local release = button({
			Name = `Release{uid}`,
			Text = "逃がす",
			BackgroundColor3 = COLOR_DANGER,
			Position = UDim2.new(0.5, 6, 0, 52),
			Size = UDim2.new(0.5, -18, 0, 48),
		}, row)
		release.Activated:Connect(function()
			openConfirm(uid, name)
		end)
	end
end

-- 選択中のボタンの名前（パネル内のみ）。再描画で消える前に覚えておく。
local function selectedNameInPanel(): string?
	local sel = GuiService.SelectedObject
	if sel ~= nil and sel:IsA("GuiButton") and panel:IsAncestorOf(sel) then
		return sel.Name
	end
	return nil
end

-- 名前で選択を戻す。無ければタブに戻す（パネルが開いているときだけ）。
local function restoreSelection(name: string?)
	if name ~= nil then
		local found = panel:FindFirstChild(name, true)
		if found ~= nil and found:IsA("GuiButton") then
			GuiService.SelectedObject = found
			return
		end
	end
	if panel.Visible then
		GuiService.SelectedObject = tabDexButton
	end
end

-- パネル内のボタンを一括で受け付け／止める（確認を開いている間は止める）。
local function setUnderlying(enabled: boolean)
	for _, d in panel:GetDescendants() do
		if d:IsA("GuiButton") then
			d.Selectable = enabled
			d.Active = enabled
		end
	end
end

refresh = function()
	local prev = selectedNameInPanel()
	clearList()
	if tab == "dex" then
		renderDex()
	else
		renderStorage()
	end
	tabDexButton.BackgroundColor3 = if tab == "dex" then COLOR_TAB_ON else COLOR_TAB_OFF
	tabStorageButton.BackgroundColor3 = if tab == "storage" then COLOR_TAB_ON else COLOR_TAB_OFF
	if confirm.Visible then
		setUnderlying(false)
		GuiService.SelectedObject = releaseNo
	else
		restoreSelection(prev)
	end
end

-- ===== 逃がす確認 =====
closeConfirm = function()
	local uid = confirmUid
	confirmUid = nil
	confirm.Visible = false
	confirm.Modal = false
	setUnderlying(true)
	if panel.Visible then
		-- 「逃がす」を押したボタンへ戻す。その行が消えていればタブへ。
		local back = if uid ~= nil then panel:FindFirstChild(`Release{uid}`, true) else nil
		if back ~= nil and back:IsA("GuiButton") then
			GuiService.SelectedObject = back
		else
			GuiService.SelectedObject = tabDexButton
		end
	end
end

openConfirm = function(uid: string, name: string)
	confirmUid = uid
	confirmText.Text = `「{name}」を逃がしますか？\n逃がしたおばけは手元に戻りません。図鑑の記録は残ります。\n（ほかのプレイヤーが捕まえられるようになります）`
	setUnderlying(false)
	confirm.Modal = true
	confirm.Visible = true
	GuiService.SelectedObject = releaseNo
end

releaseYes.Activated:Connect(function()
	local uid = confirmUid
	closeConfirm()
	if uid == nil or profile.owned[uid] == nil then
		return
	end
	releaseRemote:FireServer(uid)
	-- 表示を先に合わせる。サーバーの State が来ればそちらで上書きされる。
	profile.owned[uid] = nil
	profile.followers = withoutUid(uid)
	refresh()
end)

releaseNo.Activated:Connect(closeConfirm)

-- ===== 開閉・タブ =====
local function setOpen(open: boolean)
	panel.Visible = open
	-- パネルは入力を受け止める（後ろの掃除機の操作が届かないように）。
	panel.Active = open
	-- 一人称の固定マウスは、表示中の Modal なボタンがある間だけ自由になる。
	closeButton.Modal = open
	-- 掃除機のスクリプトはこの属性を見て、開いている間は吸引しない。
	Players.LocalPlayer:SetAttribute("UiOpen", open)
	if open then
		refresh()
		GuiService.SelectedObject = tabDexButton
	else
		closeConfirm()
		local selected = GuiService.SelectedObject
		if selected ~= nil and (panel:IsAncestorOf(selected) or confirm:IsAncestorOf(selected)) then
			GuiService.SelectedObject = nil
		end
	end
end

local function setTab(t: "dex" | "storage")
	tab = t
	refresh()
end

openButton.Activated:Connect(function()
	setOpen(not panel.Visible)
end)
closeButton.Activated:Connect(function()
	setOpen(false)
end)
tabDexButton.Activated:Connect(function()
	setTab("dex")
end)
tabStorageButton.Activated:Connect(function()
	setTab("storage")
end)

ContextActionService:BindAction("ToggleDex", function(_, inputState)
	if inputState == Enum.UserInputState.Begin then
		setOpen(not panel.Visible)
	end
	return Enum.ContextActionResult.Pass
end, false, Enum.KeyCode.B, Enum.KeyCode.ButtonY)

ContextActionService:BindAction("CloseDex", function(_, inputState)
	if inputState == Enum.UserInputState.Begin and panel.Visible then
		if confirm.Visible then
			closeConfirm()
		else
			setOpen(false)
		end
	end
	return Enum.ContextActionResult.Pass
end, false, Enum.KeyCode.ButtonB)

-- ===== リモート =====
stateRemote.OnClientEvent:Connect(function(data: any)
	if type(data) ~= "table" then
		return
	end
	profile = data
	if confirmUid ~= nil and profile.owned[confirmUid] == nil then
		closeConfirm()
	end
	if panel.Visible then
		refresh()
	end
end)

-- 接続後に一度だけ要求する。仲間の表示は Player 属性 FollowerIds で別に行う（Followers.client）。
requestStateRemote:FireServer()
