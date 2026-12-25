-- おばけの見た目。ReplicatedStorage.GhostModels/<id> があればそれを複製し、無ければ色付きの仮の形を作る。
-- どちらも PrimaryPart を持つ Model を返す。
local Catalog = require("./Catalog")

local GhostVisual = {}

local RARITY_COLOR = {
	common = Color3.fromRGB(190, 225, 255),
	uncommon = Color3.fromRGB(190, 255, 210),
	superRare = Color3.fromRGB(255, 215, 140),
	legendary = Color3.fromRGB(255, 130, 220),
}

local BODY_SIZE = 3
local EYE_SIZE = 0.5
local EYE_X = 0.6
local EYE_Y = 0.3
local EYE_Z = -1.4

-- 仮の形: 半透明の球に目を2つ付けた Model。目は body に溶接し、当たり判定を持たせない。
local function placeholder(ghostId: string, rarity: string): Model
	local model = Instance.new("Model")
	model.Name = ghostId

	local body = Instance.new("Part")
	body.Name = "Body"
	body.Shape = Enum.PartType.Ball
	body.Size = Vector3.new(BODY_SIZE, BODY_SIZE, BODY_SIZE)
	body.Color = RARITY_COLOR[rarity]
	body.Transparency = 0.2
	body.CanCollide = false
	body.Parent = model
	model.PrimaryPart = body

	for _, sx in ipairs({ -EYE_X, EYE_X }) do
		local eye = Instance.new("Part")
		eye.Name = "Eye"
		eye.Shape = Enum.PartType.Ball
		eye.Size = Vector3.new(EYE_SIZE, EYE_SIZE, EYE_SIZE)
		eye.Color = Color3.new(0, 0, 0)
		eye.CanCollide = false
		eye.Massless = true
		eye.CFrame = body.CFrame * CFrame.new(sx, EYE_Y, EYE_Z)
		eye.Parent = model

		local weld = Instance.new("WeldConstraint")
		weld.Part0 = body
		weld.Part1 = eye
		weld.Parent = eye
	end

	return model
end

function GhostVisual.create(ghostId: string): Model
	local def = Catalog.get(ghostId)
	assert(def, `unknown ghost id: {ghostId}`)

	local ReplicatedStorage = game:GetService("ReplicatedStorage")
	local models = ReplicatedStorage:FindFirstChild("GhostModels")
	local template = models and models:FindFirstChild(ghostId)
	if template and template:IsA("Model") then
		local clone = template:Clone()
		if not clone.PrimaryPart then
			clone.PrimaryPart = clone:FindFirstChildWhichIsA("BasePart", true)
		end
		assert(clone.PrimaryPart, `GhostModels/{ghostId} has no BasePart`)
		return clone
	end

	return placeholder(ghostId, def.rarity)
end

return GhostVisual
