--!strict
-- ShopPreview (L8, GDD Phase 2 Bab 8.2 "mencoba kosmetik sebelum membeli"): a ViewportFrame with a CLONE of the
-- local character wearing the item. Purely client side and cosmetic: nothing is sent to the server and the real
-- character is never touched. Skin = body colours, Nametag = title text under the model, Effect = a colour swatch
-- (a trail needs movement), Emote = the animation plays on the clone.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Locale = require(ReplicatedStorage.Shared.Locale)
local CosmeticConfig = require(ReplicatedStorage.Shared.CosmeticConfig)
local CosmeticArt = require(script.Parent.CosmeticArt)
local UIKit = require(script.Parent.UIKit)

local ShopPreview = {}
ShopPreview.__index = ShopPreview

local function rgb(values: { number }): Color3
	return Color3.fromRGB(values[1], values[2], values[3])
end

local function cloneCharacter(): Model?
	local character = Players.LocalPlayer.Character
	if not character then
		return nil
	end
	local wasArchivable = character.Archivable
	character.Archivable = true
	local ok, clone = pcall(function()
		return character:Clone()
	end)
	character.Archivable = wasArchivable
	if not ok or not clone then
		return nil
	end
	local model = clone :: Model
	for _, descendant in model:GetDescendants() do
		if
			descendant:IsA("BaseScript")
			or descendant:IsA("Tool")
			or descendant:IsA("BillboardGui")
			or descendant:IsA("Trail")
			or descendant:IsA("Sound")
		then
			descendant:Destroy()
		end
	end
	local root = model:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		root.Anchored = true
	end
	return model
end

-- Puts the weapon skin in the hand, tilted up so that the whole model fits the picture.
local function holdWeapon(model: Model, item: CosmeticConfig.Item)
	local folder = ReplicatedStorage:FindFirstChild("WeaponModels")
	local template = if folder then folder:FindFirstChild(item.Id) else nil
	local side = if item.Weapon == "Bow" then "Left" else "Right"
	local hand = model:FindFirstChild(side .. "Hand") or model:FindFirstChild(side .. " Arm")
	if not template or not template:IsA("Model") or not hand or not hand:IsA("BasePart") then
		return
	end
	local tool = template:Clone()
	local drop = if hand.Name == side .. "Hand" then -0.158 else -0.95
	local tilt = if item.Weapon == "Bow" then 0 else math.rad(50)
	tool:PivotTo(hand.CFrame * CFrame.new(0, drop, 0) * CFrame.Angles(tilt, 0, 0))
	tool.Parent = model
end

local function applySkin(model: Model, skin: CosmeticConfig.Item)
	local colors = model:FindFirstChildOfClass("BodyColors")
	if not colors then
		colors = Instance.new("BodyColors")
		colors.Parent = model
	end
	local bodyColors = colors :: BodyColors
	if skin.Head then
		bodyColors.HeadColor3 = rgb(skin.Head)
	end
	if skin.Torso then
		bodyColors.TorsoColor3 = rgb(skin.Torso)
	end
	if skin.Arms then
		bodyColors.LeftArmColor3 = rgb(skin.Arms)
		bodyColors.RightArmColor3 = rgb(skin.Arms)
	end
	if skin.Legs then
		bodyColors.LeftLegColor3 = rgb(skin.Legs)
		bodyColors.RightLegColor3 = rgb(skin.Legs)
	end
end

-- `parent` gets one ViewportFrame (size set by the caller afterwards through `.Frame`).
function ShopPreview.new(parent: Instance)
	local frame = Instance.new("ViewportFrame")
	frame.BackgroundColor3 = UIKit.COLOR_PANEL_DEEP
	frame.BorderSizePixel = 0
	frame.Ambient = Color3.fromRGB(190, 190, 200)
	frame.LightColor = Color3.fromRGB(255, 255, 255)
	frame.Parent = parent
	local camera = Instance.new("Camera")
	camera.FieldOfView = 40
	camera.Parent = frame
	frame.CurrentCamera = camera

	local caption = Instance.new("TextLabel")
	caption.AnchorPoint = Vector2.new(0, 1)
	caption.Position = UDim2.fromScale(0, 1)
	caption.Size = UDim2.new(1, 0, 0, 20)
	caption.BackgroundTransparency = 1
	caption.Font = Enum.Font.BuilderSansMedium
	caption.TextSize = 14
	caption.TextColor3 = UIKit.COLOR_TEXT
	caption.Text = ""
	caption.Parent = frame

	local swatch = Instance.new("Frame")
	swatch.AnchorPoint = Vector2.new(0.5, 1)
	swatch.Position = UDim2.new(0.5, 0, 1, -26)
	swatch.Size = UDim2.fromOffset(90, 8)
	swatch.BorderSizePixel = 0
	swatch.Visible = false
	swatch.Parent = frame

	local self = setmetatable({
		Frame = frame,
		_camera = camera,
		_caption = caption,
		_swatch = swatch,
		_model = nil :: Model?,
		_spin = nil :: RBXScriptConnection?,
		_angle = 160,
	}, ShopPreview)
	return self
end

function ShopPreview._clear(self: any)
	if self._spin then
		self._spin:Disconnect()
		self._spin = nil
	end
	if self._model then
		self._model:Destroy()
		self._model = nil
	end
	self._swatch.Visible = false
	self._caption.Text = ""
end

-- Shows the local character wearing `item` (nil = just the character).
function ShopPreview.Show(self: any, item: CosmeticConfig.Item?)
	self:_clear()
	local model = cloneCharacter()
	if not model then
		self._caption.Text = Locale.get("cos.notReady")
		return
	end
	model.Parent = self.Frame
	self._model = model
	if item and item.Category == "Skin" then
		applySkin(model, item)
	elseif item and item.Weapon then
		holdWeapon(model, item)
	elseif item and item.Category == "Nametag" and item.Title then
		self._caption.Text = CosmeticArt.name(item)
		self._caption.TextColor3 = if item.TitleColor
			then rgb(item.TitleColor)
			else Color3.new(1, 1, 1)
	elseif item and item.Category == "Effect" and item.Trail then
		self._swatch.BackgroundColor3 = rgb(item.Trail)
		self._swatch.Visible = true
		self._caption.Text = Locale.get("cos.trailCaption")
		self._caption.TextColor3 = UIKit.COLOR_TEXT
	end
	if item and item.Category == "Emote" and item.AnimationId and item.AnimationId ~= "" then
		local humanoid = model:FindFirstChildOfClass("Humanoid")
		local animator = if humanoid then humanoid:FindFirstChildOfClass("Animator") else nil
		if animator then
			pcall(function()
				local animation = Instance.new("Animation")
				animation.AnimationId = item.AnimationId
				local track = animator:LoadAnimation(animation)
				track.Looped = true
				track:Play()
			end)
		end
	end

	self:_turn(model)
end

-- Frames the model and turns it slowly.
function ShopPreview._turn(self: any, model: Model)
	local _, size = model:GetBoundingBox()
	local height = math.max(size.Y, 4)
	local root = model.PrimaryPart or model:FindFirstChild("HumanoidRootPart")
	local center = if root and root:IsA("BasePart") then root.Position else Vector3.zero
	self._spin = RunService.RenderStepped:Connect(function(dt: number)
		self._angle += dt * 30
		local rotation = CFrame.Angles(0, math.rad(self._angle), 0)
		model:PivotTo(CFrame.new(center) * rotation)
		self._camera.CFrame =
			CFrame.lookAt(center + Vector3.new(0, height * 0.1, -height * 1.9), center)
	end)
end

-- What each class holds in the Class panel (a template of WeaponModels).
local CLASS_TOOL: { [string]: string } = {
	Forager = "StoneAxe",
	Builder = "IronPickaxe",
	Hunter = "HuntingBow",
	Scout = "Machete",
}

-- The local character dressed as a class: its hat (ItemIcons/Hat<Class>, made for a head 1.2 studs wide) and a tool.
function ShopPreview.ShowClass(self: any, classId: string)
	self:_clear()
	local model = cloneCharacter()
	if not model then
		self._caption.Text = Locale.get("cos.notReady")
		return
	end
	model.Parent = self.Frame
	self._model = model
	local icons = ReplicatedStorage:FindFirstChild("ItemIcons")
	local hat = if icons then icons:FindFirstChild("Hat" .. classId) else nil
	local head = model:FindFirstChild("Head")
	if hat and head and head:IsA("BasePart") then
		for _, accessory in model:GetChildren() do
			local handle = if accessory:IsA("Accessory")
				then accessory:FindFirstChild("Handle")
				else nil
			if
				handle
				and (
					handle:FindFirstChild("HatAttachment") or handle:FindFirstChild(
						"HairAttachment"
					)
				)
			then
				accessory:Destroy() -- would stick out of the hat
			end
		end
		local scale = head.Size.Y / 1.2
		for _, piece in hat:GetChildren() do
			if piece:IsA("BasePart") then
				local part = piece:Clone()
				part.Size *= scale
				part.CFrame = head.CFrame
					* CFrame.new(piece.Position * scale)
					* piece.CFrame.Rotation
				part.Parent = model
			end
		end
	end
	local toolId = CLASS_TOOL[classId]
	if toolId then
		local slot = if toolId == "HuntingBow" then "Bow" else nil
		holdWeapon(model, { Id = toolId, Weapon = slot } :: any)
	end
	self._angle = 205
	self:_turn(model)
end

function ShopPreview.Hide(self: any)
	self:_clear()
end

return ShopPreview
