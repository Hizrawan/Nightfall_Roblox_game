--!strict
-- IconService: the UI draws items and building pieces as small 3D models. Those models live in ServerStorage,
-- so at boot a bare copy (no colliders, lights or scripts) goes to ReplicatedStorage/ItemIcons/<Id>.
-- Client side: Controllers/ItemIcon.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

-- Items whose model has another name.
local ALIASES: { [string]: string } = {
	Wood = "WoodLog",
	Stone = "StoneChunk",
	Fiber = "FiberBundle",
	Food = "FoodMeat",
	Water = "WaterFlask",
	Scrap = "ScrapChunk",
	Fuel = "FuelCan",
	MedicalSupply = "MedKit",
	NavigationDevice = "Phone",
}

local FLOOR_SQUASH =
	Vector3.new(1, GameConfig.Building.FloorThickness / GameConfig.Building.FoundationThickness, 1)

local IconService = {}

local function copy(source: Instance, id: string, target: Folder)
	if target:FindFirstChild(id) then
		return
	end
	local model = Instance.new("Model")
	model.Name = id
	for _, piece in source:GetDescendants() do
		if piece:IsA("BasePart") and piece.Transparency < 1 then
			local part = piece:Clone()
			for _, child in part:GetChildren() do
				if not child:IsA("SurfaceAppearance") and not child:IsA("DataModelMesh") then
					child:Destroy()
				end
			end
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.Parent = model
		end
	end
	-- The build ghost (BuildController) puts these models where the server will put the real ones.
	model.WorldPivot = if source:IsA("PVInstance") then source:GetPivot() else CFrame.identity
	model.Parent = target
end

function IconService.Init()
	local target = Instance.new("Folder")
	target.Name = "ItemIcons"
	local items = ServerStorage:FindFirstChild("ItemModels")
	if items then
		for id, name in ALIASES do
			local model = items:FindFirstChild(name)
			if model then
				copy(model, id, target)
			end
		end
	end
	for _, name in { "ItemModels", "StationModels", "BuildingModels", "ArmorModels", "MenuIcons" } do
		local folder = ServerStorage:FindFirstChild(name)
		if folder then
			for _, model in folder:GetChildren() do
				copy(model, model.Name, target)
			end
		end
	end
	-- The upper floor has no model of its own: BuildingService flattens the foundation, so its picture does too.
	local foundation = target:FindFirstChild("Foundation")
	if foundation and not target:FindFirstChild("Floor") then
		local floor = foundation:Clone()
		floor.Name = "Floor"
		for _, part in floor:GetChildren() do
			if part:IsA("BasePart") then
				part.Size *= FLOOR_SQUASH
				part.Position *= FLOOR_SQUASH
			end
		end
		floor.Parent = target
	end
	target.Parent = ReplicatedStorage
end

return IconService
