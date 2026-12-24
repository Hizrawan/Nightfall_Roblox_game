--!strict
-- ItemIcon: draws an item or building piece as a small 3D model, so players recognise things by their look
-- instead of reading names. Models: ReplicatedStorage/WeaponModels and /ItemIcons (server IconService).
-- Not a controller.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ArmorConfig = require(ReplicatedStorage.Shared.ArmorConfig)
local UIKit = require(script.Parent.UIKit)

local FIELD_OF_VIEW = 20
local VIEW_THING = Vector3.new(0.75, 0.5, -1).Unit -- from where the camera looks at it
local VIEW_ARMOR = Vector3.new(0.4, 0.12, -1).Unit
local VIEW_MENU = Vector3.new(0.3, 0.2, 1).Unit -- menu pictures (Icon...) face +Z
local LIGHT = Vector3.new(-0.6, -1, 0.7)
local VIEW_HELD = Vector3.new(1, 0, 0) -- tools point along -Z: from the side, then turned to a diagonal

local ItemIcon = {}

local function sourceOf(id: string): (Instance?, boolean)
	local weapons = ReplicatedStorage:FindFirstChild("WeaponModels")
	local held = if weapons then weapons:FindFirstChild(id) else nil
	if held then
		return held, true
	end
	local icons = ReplicatedStorage:FindFirstChild("ItemIcons")
	return if icons then icons:FindFirstChild(id) else nil, false
end

-- An empty icon; fill it with ItemIcon.set.
function ItemIcon.new(parent: Instance, props: { [string]: any }?): any
	local view = UIKit.make(
		"ViewportFrame",
		UIKit.with({
			Name = "Icon",
			BackgroundTransparency = 1,
			Ambient = Color3.fromRGB(205, 205, 215),
			LightColor = Color3.fromRGB(255, 244, 224),
			LightDirection = LIGHT,
			Active = false,
		}, props),
		nil
	)
	local camera = Instance.new("Camera")
	camera.FieldOfView = FIELD_OF_VIEW
	camera.Parent = view
	view.CurrentCamera = camera
	view.Parent = parent
	return view
end

-- A copy of the visible parts of `id`, and whether it is a held tool (those point along -Z). nil = no model (yet).
function ItemIcon.model(id: string): (Model?, boolean)
	local source, held = sourceOf(id)
	if not source then
		return nil, false
	end
	local model = Instance.new("Model")
	for _, piece in source:GetDescendants() do
		if piece:IsA("BasePart") and piece.Transparency < 1 then
			piece:Clone().Parent = model
		end
	end
	return model, held
end

-- Shows `id` (nil = nothing). Returns false when there is no model for it.
function ItemIcon.set(view: any, id: string?): boolean
	if view:GetAttribute("ItemId") == id then
		return view:GetAttribute("HasModel") == true
	end
	local old = view:FindFirstChildOfClass("Model")
	if old then
		old:Destroy()
	end
	local model: Model?, held = nil, false
	if id then
		model, held = ItemIcon.model(id)
	end
	-- Not remembered when missing: the models may still be on their way from the server.
	view:SetAttribute("ItemId", if model then id else nil)
	view:SetAttribute("HasModel", model ~= nil)
	if not model or not id then
		return false
	end
	model.Parent = view
	local frame, size = model:GetBoundingBox()
	local menu = string.sub(id, 1, 4) == "Icon"
	view.LightDirection = if menu then LIGHT * Vector3.new(1, 1, -1) else LIGHT
	local from = if held
		then VIEW_HELD
		elseif menu then VIEW_MENU
		elseif ArmorConfig.Get(id) then VIEW_ARMOR
		else VIEW_THING
	local radius = if held then math.max(size.Y, size.Z) * 0.5 else size.Magnitude * 0.42
	local distance = radius / math.tan(math.rad(FIELD_OF_VIEW / 2)) + size.X * 0.5
	local look = CFrame.lookAt(frame.Position + from * distance, frame.Position)
	view.CurrentCamera.CFrame = if held then look * CFrame.Angles(0, 0, math.rad(-45)) else look
	return true
end

return ItemIcon
