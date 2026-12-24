--!strict
-- CosmeticAppearance (L7): the only place that turns a resolved loadout into Instances on a character
-- (GDD Phase 2 Bab 8.3). Pure presentation: it touches BodyColors, one title BillboardGui on the Head and one
-- Trail on the root part, nothing else, so it can never change hitbox, damage or visibility (GDD 8.1):
-- no transparency, size or material changes, and the trail is forced to stay semi-transparent.
-- Safe to call again at any time: it removes its own previous instances first. Studio only (needs real Instances),
-- not covered by the Lune tests.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local CosmeticConfig = require(ReplicatedStorage.Shared.CosmeticConfig)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local WorldText = require(ServerScriptService.Systems.WorldText)

local CONFIG = GameConfig.Cosmetics

local TAG_ATTRIBUTE = "RAXCosmetic"

export type Resolved = {
	skin: CosmeticConfig.Item?,
	nametag: CosmeticConfig.Item?,
	effect: CosmeticConfig.Item?,
}

type BodyColorsBackup = {
	Head: Color3,
	Torso: Color3,
	LeftArm: Color3,
	RightArm: Color3,
	LeftLeg: Color3,
	RightLeg: Color3,
}

-- The colours the character had before the first skin was applied, so "no skin" can restore them.
local backups: { [Instance]: BodyColorsBackup } = setmetatable({}, { __mode = "k" }) :: any

local CosmeticAppearance = {}

local function color(rgb: CosmeticConfig.Rgb): Color3
	return Color3.fromRGB(rgb[1], rgb[2], rgb[3])
end

local function clearOwn(character: Model)
	for _, descendant in character:GetDescendants() do
		if descendant:GetAttribute(TAG_ATTRIBUTE) == true then
			descendant:Destroy()
		end
	end
end

local function applySkin(character: Model, skin: CosmeticConfig.Item?)
	local colors = character:FindFirstChildOfClass("BodyColors")
	if not colors then
		if not skin then
			return
		end
		colors = Instance.new("BodyColors")
		colors.Parent = character
	end
	local bodyColors = colors :: BodyColors
	if not backups[character] then
		backups[character] = {
			Head = bodyColors.HeadColor3,
			Torso = bodyColors.TorsoColor3,
			LeftArm = bodyColors.LeftArmColor3,
			RightArm = bodyColors.RightArmColor3,
			LeftLeg = bodyColors.LeftLegColor3,
			RightLeg = bodyColors.RightLegColor3,
		}
	end
	local base = backups[character]
	local head, torso, arms, legs = base.Head, base.Torso, nil, nil
	if skin then
		head = if skin.Head then color(skin.Head) else base.Head
		torso = if skin.Torso then color(skin.Torso) else base.Torso
		arms = if skin.Arms then color(skin.Arms) else nil
		legs = if skin.Legs then color(skin.Legs) else nil
	end
	bodyColors.HeadColor3 = head
	bodyColors.TorsoColor3 = torso
	bodyColors.LeftArmColor3 = arms or base.LeftArm
	bodyColors.RightArmColor3 = arms or base.RightArm
	bodyColors.LeftLegColor3 = legs or base.LeftLeg
	bodyColors.RightLegColor3 = legs or base.RightLeg
end

local function applyNametag(character: Model, nametag: CosmeticConfig.Item?)
	local head = character:FindFirstChild("Head")
	if not nametag or not nametag.Title or not head or not head:IsA("BasePart") then
		return
	end
	local gui = Instance.new("BillboardGui")
	gui.Name = "CosmeticNametag"
	gui.Adornee = head
	gui.Size = UDim2.fromOffset(160, 22)
	gui.StudsOffsetWorldSpace = Vector3.new(0, CONFIG.NametagOffset, 0)
	gui.MaxDistance = CONFIG.NametagMaxDistance
	gui.AlwaysOnTop = false
	gui:SetAttribute(TAG_ATTRIBUTE, true)
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	WorldText.Set(label, "cosmetic." .. nametag.Id)
	label.TextScaled = true
	label.Font = Enum.Font.BuilderSansMedium
	label.TextColor3 = if nametag.TitleColor then color(nametag.TitleColor) else Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.5
	label.Parent = gui
	gui.Parent = head
end

local function applyEffect(character: Model, effect: CosmeticConfig.Item?)
	local root = character:FindFirstChild("HumanoidRootPart")
	if not effect or not effect.Trail or not root or not root:IsA("BasePart") then
		return
	end
	local top = Instance.new("Attachment")
	top.Name = "CosmeticTrailTop"
	top.Position = Vector3.new(0, 0.4, 0)
	top:SetAttribute(TAG_ATTRIBUTE, true)
	top.Parent = root
	local bottom = Instance.new("Attachment")
	bottom.Name = "CosmeticTrailBottom"
	bottom.Position = Vector3.new(0, -2.6, 0)
	bottom:SetAttribute(TAG_ATTRIBUTE, true)
	bottom.Parent = root
	local trail = Instance.new("Trail")
	trail.Name = "CosmeticTrail"
	trail.Attachment0 = top
	trail.Attachment1 = bottom
	trail.Lifetime = CONFIG.TrailLifetime
	trail.Color = ColorSequence.new(color(effect.Trail))
	trail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, CONFIG.TrailMinTransparency),
		NumberSequenceKeypoint.new(1, 1),
	})
	trail.LightEmission = 0.4
	trail.FaceCamera = true
	trail:SetAttribute(TAG_ATTRIBUTE, true)
	trail.Parent = root
end

-- Replaces whatever cosmetics are on `character` with `resolved` (any field may be nil).
function CosmeticAppearance.Apply(character: Model, resolved: Resolved)
	clearOwn(character)
	applySkin(character, resolved.skin)
	applyNametag(character, resolved.nametag)
	applyEffect(character, resolved.effect)
end

return CosmeticAppearance
