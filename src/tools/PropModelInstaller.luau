--!strict
-- Studio-only prop installer: turns an imported Blender GLB (art/out/glb/<Id>.glb, File > Import 3D
-- into ServerStorage.PropMeshes.<Id>) into a cloneable template the services pick up automatically:
--   ServerStorage.BuildingModels.<Id>   BuildingService (Foundation/Wall/Door/Roof today)
--   ServerStorage.ResourceModels.<Id>   ResourceService (nodes; sets the `Solid` attr it restores)
--   ServerStorage.StationModels.<Id>    StationService (Campfire/Workbench) + BaseService (ClaimFlag)
--   ServerStorage.ItemModels.<Id>       small items/materials (loot/world use, not wired yet)
--   ServerStorage.PropModels.<Id>       dressing props (Barrel/Lantern, not wired yet)
--   ReplicatedStorage.WeaponModels.<Id> CombatAnim held tools (client clones + welds to the hand)
-- With no template installed every service keeps its graybox, so this file is safe to ship.
--
-- Run in EDIT mode from the command bar:
--   require(game.ServerStorage.Tools.PropModelInstaller).install("StoneAxe")
--   require(game.ServerStorage.Tools.PropModelInstaller).installAll()
--
-- install() clones the parts out of the import (the PropMeshes source is left intact, so install()
-- can be re-run) and normalizes them: Import 3D lands a model at an arbitrary position and yawed
-- around Y, so the parts are first re-expressed in the authored frame (origin at the import pivot,
-- world-aligned axes), then uniformly scaled so the spec Axis measures TargetLen studs, then the
-- pivot is fixed -- "Bottom" puts the bottom-centre of the combined bounds at the origin,
-- "Authored" trusts the Blender origin (building frames and tool grips). Parts named
-- *Glow*/*Screen* become Neon, *Water* becomes Glass, and resource parts get the `Solid` attribute
-- ResourceService.setDepletedVisual relies on. Templates have NO PrimaryPart: their pivot is the
-- model WorldPivot at the origin, which is what clone:PivotTo(frame) moves (services rely on it).
-- Verify the result in Studio (screenshot + the checklist in assets/README.md): if an import still
-- arrives turned, set that spec's Yaw (degrees, around Y) here and re-run; re-running replaces the
-- template (the old one is kept under <Folder>_Backup).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

type Spec = {
	Folder: string, -- "Building" | "Resource" | "Station" | "Item" | "Prop" | "Weapon"
	Axis: string, -- "X" | "Y" | "Z": Roblox axis measured for TargetLen
	TargetLen: number,
	Pivot: string, -- "Bottom" | "Authored"
	Yaw: number?, -- extra yaw correction in degrees (default 0)
	Solid: { [string]: boolean }?, -- part name -> Solid attr (resources)
	TemplateName: string?, -- install under this name when it differs from the asset id
}

type FolderInfo = { Replicated: boolean, Name: string }

local FOLDERS: { [string]: FolderInfo } = {
	Building = { Replicated = false, Name = "BuildingModels" },
	Resource = { Replicated = false, Name = "ResourceModels" },
	Station = { Replicated = false, Name = "StationModels" },
	Item = { Replicated = false, Name = "ItemModels" },
	Prop = { Replicated = false, Name = "PropModels" },
	Weapon = { Replicated = true, Name = "WeaponModels" },
}

local SPECS: { [string]: Spec } = {
	-- Held tools (Authored = the Blender grip origin is the template pivot).
	WoodAxe = { Folder = "Weapon", Axis = "Z", TargetLen = 4.2, Pivot = "Authored" },
	WoodPickaxe = { Folder = "Weapon", Axis = "Z", TargetLen = 4.2, Pivot = "Authored" },
	StoneAxe = { Folder = "Weapon", Axis = "Z", TargetLen = 4.2, Pivot = "Authored" },
	StonePickaxe = { Folder = "Weapon", Axis = "Z", TargetLen = 4.2, Pivot = "Authored" },
	IronAxe = { Folder = "Weapon", Axis = "Z", TargetLen = 4.2, Pivot = "Authored" },
	IronPickaxe = { Folder = "Weapon", Axis = "Z", TargetLen = 4.2, Pivot = "Authored" },
	Machete = { Folder = "Weapon", Axis = "Z", TargetLen = 4.2, Pivot = "Authored" },
	WoodenSpear = { Folder = "Weapon", Axis = "Z", TargetLen = 7.1, Pivot = "Authored" },
	HuntingBow = { Folder = "Weapon", Axis = "Y", TargetLen = 3.7, Pivot = "Authored" },
	Arrow = { Folder = "Weapon", Axis = "Z", TargetLen = 3.0, Pivot = "Authored" },
	-- Small items and materials.
	WoodLog = { Folder = "Item", Axis = "X", TargetLen = 2.6, Pivot = "Bottom" },
	StoneChunk = { Folder = "Item", Axis = "X", TargetLen = 1.9, Pivot = "Bottom" },
	FiberBundle = { Folder = "Item", Axis = "Y", TargetLen = 1.9, Pivot = "Bottom" },
	FoodMeat = { Folder = "Item", Axis = "Y", TargetLen = 1.9, Pivot = "Bottom" },
	BerryCluster = { Folder = "Item", Axis = "Y", TargetLen = 1.3, Pivot = "Bottom" },
	WaterFlask = { Folder = "Item", Axis = "Y", TargetLen = 1.95, Pivot = "Bottom" },
	ScrapChunk = { Folder = "Item", Axis = "X", TargetLen = 2.5, Pivot = "Bottom" },
	FuelCan = { Folder = "Item", Axis = "Y", TargetLen = 1.7, Pivot = "Bottom" },
	RadioPart = { Folder = "Item", Axis = "Y", TargetLen = 2.7, Pivot = "Bottom" },
	MedKit = { Folder = "Item", Axis = "X", TargetLen = 1.85, Pivot = "Bottom" },
	Bandage = { Folder = "Item", Axis = "X", TargetLen = 2.0, Pivot = "Bottom" },
	SignalFlare = { Folder = "Item", Axis = "Y", TargetLen = 2.1, Pivot = "Bottom" },
	Phone = { Folder = "Item", Axis = "Y", TargetLen = 2.05, Pivot = "Bottom" },
	IronIngot = { Folder = "Item", Axis = "X", TargetLen = 3.2, Pivot = "Bottom" },
	IronOre = { Folder = "Item", Axis = "X", TargetLen = 1.9, Pivot = "Bottom" },
	PlankStack = { Folder = "Item", Axis = "X", TargetLen = 4.2, Pivot = "Bottom" },
	LootBag = { Folder = "Item", Axis = "X", TargetLen = 2.0, Pivot = "Bottom" },
	-- Stations and the claim flag (BaseService/CaptureFlagService look parts up by name).
	Campfire = {
		Folder = "Station",
		Axis = "X",
		TargetLen = 3.9,
		Pivot = "Bottom",
	},
	Workbench = {
		Folder = "Station",
		Axis = "X",
		TargetLen = 5.2,
		Pivot = "Bottom",
	},
	ClaimFlag = {
		Folder = "Station",
		Axis = "Y",
		TargetLen = 15.2,
		Pivot = "Bottom",
	},
	-- Resource nodes (`Solid` mirrors the graybox collision: canopy/foliage/water stay non-solid).
	Tree = {
		Folder = "Resource",
		Axis = "Y",
		TargetLen = 16,
		Pivot = "Bottom",
		Solid = { Main = true },
	},
	PineTree = {
		Folder = "Resource",
		Axis = "Y",
		TargetLen = 16,
		Pivot = "Bottom",
		Solid = { Main = true },
	},
	RockBoulder = {
		Folder = "Resource",
		Axis = "Y",
		TargetLen = 5,
		Pivot = "Bottom",
		Solid = { Main = true },
		TemplateName = "Rock", -- ResourceConfig.NodeType; ResourceService looks up the template by it
	},
	Bush = {
		Folder = "Resource",
		Axis = "Y",
		TargetLen = 4,
		Pivot = "Bottom",
		Solid = { Main = false },
	},
	BerryBush = {
		Folder = "Resource",
		Axis = "Y",
		TargetLen = 4,
		Pivot = "Bottom",
		Solid = { Main = false },
	},
	ScrapPile = {
		Folder = "Resource",
		Axis = "Y",
		TargetLen = 3.4,
		Pivot = "Bottom",
		Solid = { Main = true },
	},
	FuelDrum = {
		Folder = "Resource",
		Axis = "Y",
		TargetLen = 3.3,
		Pivot = "Bottom",
		Solid = { Main = true },
	},
	RadioCrate = {
		Folder = "Resource",
		Axis = "X",
		TargetLen = 3.35,
		Pivot = "Bottom",
		Solid = { Main = true },
	},
	MedCrate = {
		Folder = "Resource",
		Axis = "X",
		TargetLen = 3.35,
		Pivot = "Bottom",
		Solid = { Main = true },
	},
	WaterSpring = {
		Folder = "Resource",
		Axis = "X",
		TargetLen = 7.4,
		Pivot = "Bottom",
		Solid = { Main = false, Water = false },
	},
	-- Building pieces. Foundation/Wall/Door/Roof are live today; the rest become templates for the
	-- Phase 2/3 pieces (BuildingConfig lists Window/Stairs/Fence/Watchtower/Trap as future).
	Foundation = {
		Folder = "Building",
		Axis = "X",
		TargetLen = 8,
		Pivot = "Authored",
	},
	Wall = {
		Folder = "Building",
		Axis = "X",
		TargetLen = 8,
		Pivot = "Authored",
	},
	Door = {
		Folder = "Building",
		Axis = "X",
		TargetLen = 8,
		Pivot = "Authored",
	},
	Roof = {
		Folder = "Building",
		Axis = "X",
		TargetLen = 8,
		Pivot = "Authored",
	},
	Stairs = { Folder = "Building", Axis = "Z", TargetLen = 8, Pivot = "Bottom" },
	Ramp = { Folder = "Building", Axis = "Z", TargetLen = 8, Pivot = "Bottom" },
	Fence = { Folder = "Building", Axis = "X", TargetLen = 8, Pivot = "Authored" },
	Window = { Folder = "Building", Axis = "X", TargetLen = 8, Pivot = "Authored" },
	Ladder = { Folder = "Building", Axis = "Y", TargetLen = 9.2, Pivot = "Bottom" },
	SpikeTrap = { Folder = "Building", Axis = "X", TargetLen = 7.9, Pivot = "Bottom" },
	TorchPost = { Folder = "Building", Axis = "Y", TargetLen = 8.6, Pivot = "Bottom" },
	Watchtower = { Folder = "Building", Axis = "Y", TargetLen = 19.8, Pivot = "Bottom" },
	Turret = {
		Folder = "Building",
		Axis = "Z",
		TargetLen = 7.0,
		Pivot = "Bottom",
	},
	StorageChest = { Folder = "Building", Axis = "X", TargetLen = 3.3, Pivot = "Bottom" },
	-- Dressing props.
	Barrel = { Folder = "Prop", Axis = "Y", TargetLen = 3.4, Pivot = "Bottom" },
	Lantern = { Folder = "Prop", Axis = "Y", TargetLen = 2.9, Pivot = "Bottom" },
}

local PropModelInstaller = {}

local function getOrCreateFolder(parent: Instance, name: string): Folder
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder
end

-- Combined world-space bounds of the given parts (8 corners each): (centre, size).
local function combinedBounds(parts: { BasePart }): (Vector3, Vector3)
	local mn = Vector3.new(math.huge, math.huge, math.huge)
	local mx = Vector3.new(-math.huge, -math.huge, -math.huge)
	for _, part in parts do
		local h = part.Size / 2
		for _, c in
			{
				Vector3.new(h.X, h.Y, h.Z),
				Vector3.new(-h.X, h.Y, h.Z),
				Vector3.new(h.X, -h.Y, h.Z),
				Vector3.new(h.X, h.Y, -h.Z),
				Vector3.new(-h.X, -h.Y, h.Z),
				Vector3.new(-h.X, h.Y, -h.Z),
				Vector3.new(h.X, -h.Y, -h.Z),
				Vector3.new(-h.X, -h.Y, -h.Z),
			}
		do
			local w = part.CFrame:PointToWorldSpace(c)
			mn = Vector3.new(math.min(mn.X, w.X), math.min(mn.Y, w.Y), math.min(mn.Z, w.Z))
			mx = Vector3.new(math.max(mx.X, w.X), math.max(mx.Y, w.Y), math.max(mx.Z, w.Z))
		end
	end
	return (mn + mx) / 2, mx - mn
end

local function axisOf(size: Vector3, axis: string): number
	if axis == "X" then
		return size.X
	elseif axis == "Y" then
		return size.Y
	end
	return size.Z
end

function PropModelInstaller.install(id: string): boolean
	assert(not RunService:IsRunning(), "PropModelInstaller runs in edit mode only")
	local spec = SPECS[id]
	assert(spec ~= nil, "unknown prop id: " .. id)
	local meshesFolder = ServerStorage:FindFirstChild("PropMeshes")
	local source = meshesFolder and meshesFolder:FindFirstChild(id)
	assert(
		source ~= nil and #source:GetDescendants() > 0,
		`PropMeshes.{id} not found or empty: import art/out/glb/{id}.glb (File > Import 3D), move it under ServerStorage/PropMeshes/{id}, then re-run`
	)
	local sourcePivot = (source :: PVInstance):GetPivot()

	local folderInfo = FOLDERS[spec.Folder]
	local targetParent: Instance = if folderInfo.Replicated
		then ReplicatedStorage
		else ServerStorage
	local modelsFolder = getOrCreateFolder(targetParent, folderInfo.Name)
	local backupFolder = getOrCreateFolder(targetParent, folderInfo.Name .. "_Backup")

	-- No PrimaryPart on templates: the pivot is the model WorldPivot at the origin, so
	-- clone:PivotTo(frame) puts the authored origin (or bottom-centre) exactly on `frame`.
	local templateName = spec.TemplateName or id
	local model = Instance.new("Model")
	model.Name = templateName
	model.WorldPivot = CFrame.new()

	-- Import 3D places a model at an arbitrary position and yawed around Y, with parts nested
	-- under <Part>_Node models. Clone the BaseParts (the PropMeshes source stays untouched) and
	-- re-express them in the authored frame: origin at the import pivot, axes world-aligned.
	local look = sourcePivot.LookVector
	local importYaw = if math.abs(look.Y) < 0.99 then math.atan2(-look.X, -look.Z) else 0
	local toAuthored = CFrame.Angles(0, -importYaw, 0) * CFrame.new(-sourcePivot.Position)
	local parts: { BasePart } = {}
	local candidates: { Instance } = { source }
	for _, descendant in source:GetDescendants() do
		table.insert(candidates, descendant)
	end
	for _, descendant in candidates do
		if descendant:IsA("BasePart") then
			local part = (descendant :: BasePart):Clone()
			part.Anchored = true
			part.Massless = true
			part.CanTouch = false
			part.CFrame = toAuthored * part.CFrame
			part.Parent = model
			table.insert(parts, part)
		end
	end
	if #parts == 0 then
		model:Destroy()
		error(`[PropModelInstaller] no mesh parts found in PropMeshes.{id}; nothing installed`)
	end

	-- Normalize scale on the spec axis. ScaleTo scales about the model pivot, which is the origin
	-- here (the model is still parented nowhere and has no PrimaryPart; WorldPivot is identity).
	for _ = 1, 3 do
		local _, sizeNow = combinedBounds(parts)
		local f = spec.TargetLen / axisOf(sizeNow, spec.Axis)
		if math.abs(f - 1) < 0.02 then
			break
		end
		model:ScaleTo(model:GetScale() * f)
	end
	-- Authored already sits on the origin (the Blender origin = building frame / tool grip);
	-- Bottom moves the bottom-centre of the combined bounds to the origin.
	local center, sizeFinal = combinedBounds(parts)
	local pivotPoint = if spec.Pivot == "Authored"
		then Vector3.new(0, 0, 0)
		else Vector3.new(center.X, center.Y - sizeFinal.Y / 2, center.Z)
	local yaw = math.rad(spec.Yaw or 0)
	local place = if yaw ~= 0 then CFrame.Angles(0, yaw, 0) else CFrame.new()
	for _, part in parts do
		part.CFrame = place * (part.CFrame - pivotPoint)
	end

	-- Import 3D sometimes renames mesh parts; the services look Door/ClaimFlag parts up by name,
	-- so restore those two shapes heuristically when the expected names are missing.
	local function hasPart(name: string): boolean
		for _, part in parts do
			if part.Name == name then
				return true
			end
		end
		return false
	end
	if id == "Door" and #parts == 2 and not (hasPart("Panel") and hasPart("Frame")) then
		local a, b = parts[1], parts[2]
		local va = a.Size.X * a.Size.Y * a.Size.Z
		local vb = b.Size.X * b.Size.Y * b.Size.Z
		local frame = if va >= vb then a else b
		local panel = if va >= vb then b else a
		frame.Name = "Frame"
		panel.Name = "Panel"
	elseif id == "ClaimFlag" and not (hasPart("Pole") and hasPart("Cloth")) and #parts >= 2 then
		table.sort(parts, function(p, q)
			return p.Size.Y > q.Size.Y
		end)
		parts[1].Name = "Pole"
		parts[2].Name = "Cloth"
	end

	-- Part roles: glow/screen/water materials and resource solidity.
	for _, part in parts do
		if string.find(part.Name, "Glow", 1, true) or string.find(part.Name, "Screen", 1, true) then
			part.Material = Enum.Material.Neon
			part.CastShadow = false
		elseif string.find(part.Name, "Water", 1, true) then
			part.Material = Enum.Material.Glass
			part.Transparency = 0.35
		end
		if spec.Solid then
			local solidFlag = spec.Solid[part.Name] == true
			part:SetAttribute("Solid", solidFlag)
			part.CanCollide = solidFlag
		end
	end

	local old = modelsFolder:FindFirstChild(templateName)
	if old then
		local oldBackup = backupFolder:FindFirstChild(templateName)
		if oldBackup then
			oldBackup:Destroy()
		end
		old.Parent = backupFolder
	end
	model.Parent = modelsFolder
	print(
		`[PropModelInstaller] {templateName} ready in {folderInfo.Name} ({#parts} parts, {spec.Axis}={axisOf(
			sizeFinal,
			spec.Axis
		)}). Save the place (Ctrl+S).`
	)
	return true
end

function PropModelInstaller.installAll(): number
	local installed = 0
	for id in SPECS do
		local ok, err = pcall(PropModelInstaller.install, id)
		if ok then
			installed += 1
		else
			warn(`[PropModelInstaller] skipped {id}: {tostring(err)}`)
		end
	end
	print(`[PropModelInstaller] {installed} template(s) installed. Save the place (Ctrl+S).`)
	return installed
end

return PropModelInstaller
