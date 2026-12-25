-- 左手のライトと、おばけの見え方（見た目だけ。判定には使わない）。
-- 暗い部屋のおばけは光の円すいの中だけ見える。明るい部屋のおばけは常に見える。
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage").Shared
local Aim = require(Shared.Aim)
local Flashlight = require(Shared.Flashlight)
local WorldLayout = require(Shared.WorldLayout)

local LIGHT_RANGE = 40
local LIGHT_ANGLE_DEG = 60 -- SpotLight.Angle。円すいの全角として扱い、判定は半分の角度で行う
local LIGHT_BRIGHTNESS = 2
local LIGHT_COLOR = Color3.fromRGB(255, 226, 170)

local player = Players.LocalPlayer
local ghosts = workspace:WaitForChild("Ghosts")

-- ライトの発射位置。見た目だけなので、透明な小さい Part に SpotLight を付けて置く。
local lightPart = Instance.new("Part")
lightPart.Name = "FlashlightOrigin"
lightPart.Anchored = true
lightPart.CanCollide = false
lightPart.CanTouch = false
lightPart.CanQuery = false
lightPart.CastShadow = false
lightPart.Transparency = 1
lightPart.Size = Vector3.new(0.2, 0.2, 0.2)
lightPart.Parent = workspace

local spot = Instance.new("SpotLight")
spot.Brightness = LIGHT_BRIGHTNESS
spot.Range = LIGHT_RANGE
spot.Angle = LIGHT_ANGLE_DEG
spot.Color = LIGHT_COLOR
spot.Shadows = true -- 影を付けて、壁越しに光が漏れないようにする
spot.Parent = lightPart

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude
rayParams.RespectCanCollide = true -- 壁など CanCollide の無いものは光を遮らない

-- Flashlight は {x,y,z} の表で計算する。Roblox の Vector3 との相互変換。
local function toTable(v: Vector3)
	return { x = v.X, y = v.Y, z = v.Z }
end

local function toVector(t): Vector3
	return Vector3.new(t.x, t.y, t.z)
end

local dirState = toTable(Vector3.new(0, 0, -1))

-- 点 p を含む部屋。どの部屋にも入らなければ nil（階段の途中など）。
local function roomAt(p: Vector3)
	for _, r in WorldLayout.rooms do
		if p.X >= r.min.x and p.X < r.max.x
			and p.Y >= r.min.y and p.Y < r.max.y
			and p.Z >= r.min.z and p.Z < r.max.z then
			return r
		end
	end
	return nil
end

-- ライトの円すいに入っていて、壁に遮られていないか。
local function inBeam(origin: Vector3, dir: Vector3, target: Vector3): boolean
	if not Aim.isOnTarget(toTable(origin), toTable(dir), toTable(target), LIGHT_RANGE, LIGHT_ANGLE_DEG / 2) then
		return false
	end
	local delta = target - origin
	local hit = workspace:Raycast(origin, delta, rayParams)
	if not hit then
		return true
	end
	-- 手前で何かに当たったら遮られている（1スタッドの余裕）
	return (hit.Position - origin).Magnitude >= delta.Magnitude - 1
end

-- 見えるかどうかは BasePart.LocalTransparencyModifier で切り替える（この端末だけに効く）。
local shownState = setmetatable({}, { __mode = "k" })

local function setGhostVisible(ghost: Model, visible: boolean)
	if shownState[ghost] == visible then
		return
	end
	shownState[ghost] = visible
	local modifier = if visible then 0 else 1
	for _, d in ghost:GetDescendants() do
		if d:IsA("BasePart") then
			d.LocalTransparencyModifier = modifier
		end
	end
end

RunService.RenderStepped:Connect(function(dt)
	local cam = workspace.CurrentCamera
	if not cam then
		return
	end

	-- 自分と光源は遮蔽の判定から外す
	local character = player.Character
	rayParams.FilterDescendantsInstances = if character then { ghosts, lightPart, character } else { ghosts, lightPart }

	-- 左手のライト: 位置は頭（無ければ胴）から左下、向きは狙いに少し遅れて追う
	local cf = cam.CFrame
	local base = cf.Position
	local body = if character
		then character:FindFirstChild("Head") or character:FindFirstChild("HumanoidRootPart")
		else nil
	if body and body:IsA("BasePart") then
		base = body.Position
	end
	local origin = toVector(Flashlight.origin(toTable(base), toTable(cf.RightVector), toTable(cf.UpVector)))
	-- 壁際では左手の位置が壁にめり込むので、体との間に何かあれば手前に寄せる
	local block = workspace:Raycast(base, origin - base, rayParams)
	if block then
		origin = base:Lerp(block.Position, 0.8)
	end
	dirState = Flashlight.step(dirState, toTable(cf.LookVector), dt)
	local dir = toVector(dirState)
	lightPart.CFrame = CFrame.lookAt(origin, origin + dir)

	for _, ghost in ghosts:GetChildren() do
		if ghost:IsA("Model") then
			local pos = ghost:GetPivot().Position
			local room = roomAt(pos)
			local visible = (room ~= nil and room.bright) or inBeam(origin, dir, pos)
			setGhostVisible(ghost, visible)
		end
	end
end)
