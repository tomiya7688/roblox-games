-- 掃除機（右手）のクライアント側。吸引の開始・継続・終了を送り、画面中央の照準と吸引ゲージを出す。
-- 判定はすべてサーバーが行う。ここから送るのは狙いの向きと吸引中かどうかだけ。
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Remotes = require(game:GetService("ReplicatedStorage").Shared.Remotes)

local SEND_INTERVAL = 0.1 -- 吸引中に Suck を送る間隔（秒）。途切れるとサーバーは停止扱いにする
local GAUGE_STALE_SEC = 0.5 -- この時間ゲージの更新が無ければ消す
local NOTICE_SEC = 2.5 -- 通知を出しておく時間

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local suckRemote = Remotes.get("Suck")
local gaugeRemote = Remotes.get("Gauge")
local noticeRemote = Remotes.get("Notice")

---------------------------------------------------------------------------
-- 画面の部品
---------------------------------------------------------------------------
local gui = Instance.new("ScreenGui")
gui.Name = "VacuumUI"
gui.ResetOnSpawn = false

-- 照準とゲージは、上の標準バーの分ずれないよう画面全体を使う別の ScreenGui に置く
-- （カメラの中心と一致させる。ボタンと通知は標準の余白のまま）。
local aimGui = Instance.new("ScreenGui")
aimGui.Name = "VacuumAimUI"
aimGui.ResetOnSpawn = false
aimGui.IgnoreGuiInset = true
aimGui.ScreenInsets = Enum.ScreenInsets.None

-- 画面中央の照準（小さな輪）
local reticle = Instance.new("Frame")
reticle.Name = "Reticle"
reticle.AnchorPoint = Vector2.new(0.5, 0.5)
reticle.Position = UDim2.fromScale(0.5, 0.5)
reticle.Size = UDim2.fromOffset(14, 14)
reticle.BackgroundTransparency = 1
reticle.Parent = aimGui

local reticleCorner = Instance.new("UICorner")
reticleCorner.CornerRadius = UDim.new(1, 0)
reticleCorner.Parent = reticle

local reticleStroke = Instance.new("UIStroke")
reticleStroke.Thickness = 2
reticleStroke.Color = Color3.new(1, 1, 1)
reticleStroke.Parent = reticle

-- 吸引ゲージ（照準の少し下）
local gauge = Instance.new("Frame")
gauge.Name = "Gauge"
gauge.AnchorPoint = Vector2.new(0.5, 0)
gauge.Position = UDim2.new(0.5, 0, 0.5, 24)
gauge.Size = UDim2.fromOffset(140, 10)
gauge.BackgroundColor3 = Color3.fromRGB(20, 20, 30)
gauge.BackgroundTransparency = 0.3
gauge.BorderSizePixel = 0
gauge.Visible = false
gauge.Parent = aimGui

local fill = Instance.new("Frame")
fill.Name = "Fill"
fill.Size = UDim2.fromScale(0, 1)
fill.BackgroundColor3 = Color3.fromRGB(190, 255, 210)
fill.BorderSizePixel = 0
fill.Parent = gauge

-- 短い通知（画面上部）
local notice = Instance.new("TextLabel")
notice.Name = "Notice"
notice.AnchorPoint = Vector2.new(0.5, 0)
notice.Position = UDim2.fromScale(0.5, 0.1)
notice.Size = UDim2.fromOffset(480, 36)
notice.BackgroundTransparency = 1
notice.Font = Enum.Font.GothamBold
notice.TextSize = 24
notice.TextColor3 = Color3.new(1, 1, 1)
notice.TextStrokeTransparency = 0.5
notice.Text = ""
notice.Visible = false
notice.Parent = gui

-- 画面右下の長押しボタン（スマホ用）
local touchButton = Instance.new("TextButton")
touchButton.Name = "SuckButton"
touchButton.AnchorPoint = Vector2.new(1, 1)
-- 右下の標準のジャンプボタンと重ならないよう、右下から上・左へずらす
touchButton.Position = UDim2.new(1, -200, 1, -230)
touchButton.Size = UDim2.fromOffset(110, 110)
touchButton.BackgroundColor3 = Color3.fromRGB(60, 70, 90)
touchButton.BackgroundTransparency = 0.3
touchButton.AutoButtonColor = false
touchButton.Font = Enum.Font.GothamBold
touchButton.TextSize = 20
touchButton.TextColor3 = Color3.new(1, 1, 1)
touchButton.Text = "吸う"
touchButton.Visible = UserInputService.TouchEnabled
touchButton.Parent = gui

local buttonCorner = Instance.new("UICorner")
buttonCorner.CornerRadius = UDim.new(1, 0)
buttonCorner.Parent = touchButton

gui.Parent = playerGui
aimGui.Parent = playerGui

---------------------------------------------------------------------------
-- 吸引の状態。押している入力源（マウス・画面ボタン・R2）のどれかが押されていれば吸引中。
---------------------------------------------------------------------------
local holds: { [string]: boolean } = {}
local sucking = false
local sendTimer = 0
local lastGaugeAt = -math.huge
local noticeToken = 0
local uiOpen = false
local touchInput: InputObject? = nil -- 画面ボタンを押し始めた入力（離すときに同じものか確かめる）

local function aimDir(): Vector3
	local cam = workspace.CurrentCamera
	if cam then
		return cam.CFrame.LookVector
	end
	return Vector3.new(0, 0, -1)
end

local function updateHold()
	local want = next(holds) ~= nil
	if want == sucking then
		return
	end
	sucking = want
	sendTimer = 0
	suckRemote:FireServer(want, aimDir())
	if not want then
		gauge.Visible = false
	end
end

local function setHold(source: string, on: boolean)
	if on then
		if uiOpen then
			return -- 図鑑などの画面を開いている間は吸わない
		end
		holds[source] = true
	else
		holds[source] = nil
	end
	updateHold()
end

-- 全ての押下を取り消す（画面を開いた・フォーカスを失った・キャラクターが変わった）。
local function releaseAll()
	table.clear(holds)
	touchInput = nil
	updateHold()
end

-- Dex の画面が開いている間は UiOpen 属性が true になる。開いたら吸引を止め、ボタンも隠す。
local function onUiOpenChanged()
	uiOpen = player:GetAttribute("UiOpen") == true
	touchButton.Visible = not uiOpen and UserInputService.TouchEnabled
	if uiOpen then
		releaseAll()
	end
end
player:GetAttributeChangedSignal("UiOpen"):Connect(onUiOpenChanged)
onUiOpenChanged()

-- PC: 左クリック長押し
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		setHold("mouse", true)
	elseif input.KeyCode == Enum.KeyCode.ButtonR2 then
		setHold("gamepad", true)
	end
end)

UserInputService.InputEnded:Connect(function(input)
	-- 画面ボタンは、押し始めたのと同じ入力が離れたときだけ止める
	if input == touchInput then
		setHold("touch", false)
		touchInput = nil
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		setHold("mouse", false)
	elseif input.KeyCode == Enum.KeyCode.ButtonR2 then
		setHold("gamepad", false)
	end
end)

-- スマホ: 画面右下のボタンを押している間。押し始めの入力を覚えておく。
touchButton.InputBegan:Connect(function(input)
	if touchInput ~= nil then
		return -- 別の指で押しても二重には数えない
	end
	if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
		touchInput = input
		setHold("touch", true)
	end
end)

-- 別のウィンドウに移ると指を離した通知が来ないことがあるので、フォーカスを失ったら止める。
UserInputService.WindowFocusReleased:Connect(releaseAll)

-- 死亡・リスポーンでは吸引を止める（サーバー側も死亡で止める）。
local function onCharacterChanged()
	releaseAll()
end
player.CharacterAdded:Connect(onCharacterChanged)
player.CharacterRemoving:Connect(onCharacterChanged)

---------------------------------------------------------------------------
-- 吸引中は 0.1 秒ごとに Suck(true, 狙い) を送り続ける。ゲージの消し忘れも見張る。
---------------------------------------------------------------------------
RunService.Heartbeat:Connect(function(dt)
	if sucking then
		sendTimer += dt
		if sendTimer >= SEND_INTERVAL then
			sendTimer -= SEND_INTERVAL
			suckRemote:FireServer(true, aimDir())
		end
	end

	if gauge.Visible and os.clock() - lastGaugeAt > GAUGE_STALE_SEC then
		gauge.Visible = false
	end
end)

---------------------------------------------------------------------------
-- サーバーからの表示
---------------------------------------------------------------------------
-- Gauge(ghostUid, progress): progress 0 でゲージを消す。ghostUid は今は表示に使わない。
gaugeRemote.OnClientEvent:Connect(function(_ghostUid: string, progress: number)
	if type(progress) ~= "number" or progress <= 0 or not sucking then
		gauge.Visible = false
		return
	end
	fill.Size = UDim2.fromScale(math.clamp(progress, 0, 1), 1)
	gauge.Visible = true
	lastGaugeAt = os.clock()
end)

-- Notice(text): 短く出して自動で消す。新しい通知が来たら前のタイマーは無効にする。
noticeRemote.OnClientEvent:Connect(function(text: string)
	if type(text) ~= "string" then
		return
	end
	noticeToken += 1
	local token = noticeToken
	notice.Text = text
	notice.Visible = true
	task.delay(NOTICE_SEC, function()
		if token == noticeToken then
			notice.Visible = false
		end
	end)
end)
