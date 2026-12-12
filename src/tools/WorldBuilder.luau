--!strict
-- Studio-only graybox generator for the island (GDD Bab 3, milestone M1).
-- Lives in ServerStorage.Tools so it never reaches clients. Run it in EDIT mode from the
-- command bar (View > Command Bar), with `rojo serve` connected:
--
--   require(game.ServerStorage.Tools.WorldBuilder).build()
--
-- It writes terrain (heightmap island, ocean at SeaLevel) and creates, under
-- Workspace/World/<IslandId>: zone marker discs (tagged Zone / SafeZone / NoBuildZone /
-- ResourceZone) and SpawnZone parts on the beach. The pre-game lobby (a separate platform with
-- the only SpawnLocation) is built by LobbyBuilder; run `WorldBuilder.buildLobby()` alone to
-- add it to an existing graybox without touching terrain.
-- The result is saved in the place file; Rojo does not sync it.
-- WARNING: build() calls Terrain:Clear(); hand-sculpted terrain is lost. Re-running needs
-- build({ rebuild = true }).

local ChangeHistoryService = game:GetService("ChangeHistoryService")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ServerScriptService = game:GetService("ServerScriptService")

local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local LobbyBuilder = require(ServerScriptService.Systems.LobbyBuilder)

type Zone = WorldConfig.Zone

export type BuildOptions = {
	rebuild: boolean?, -- replace an existing island (clears all terrain)
	maxPhase: number?, -- build zones up to this phase (default 1 = MVP)
}

local VOXEL = 4
local CHUNK = 256 -- studs per chunk side; WriteVoxels regions stay small
local Y_MIN = -32
local Y_MAX = 128
local SEED = 7.3

local activeMaxPhase = 1

local WorldBuilder = {}

local function smoothstep(edge0: number, edge1: number, x: number): number
	local t = math.clamp((x - edge0) / (edge1 - edge0), 0, 1)
	return t * t * (3 - 2 * t)
end

local function zoneActive(zone: Zone): boolean
	return zone.Phase <= activeMaxPhase
end

-- Ground height in studs at an XZ position (sea level = WorldConfig.SeaLevel).
local function heightAt(x: number, z: number): number
	local dist = math.sqrt(x * x + z * z)
	local effectiveRadius = WorldConfig.IslandRadius
		* (1 + 0.12 * math.noise(x / 220, z / 220, SEED))
	local m = 1 - dist / effectiveRadius

	local h: number
	if m <= 0 then
		h = math.max(-28, -12 + m * 40) -- ocean floor drops away from the coast
	else
		local shore = smoothstep(0, 0.12, m)
		local inland = math.clamp((m - 0.12) / 0.88, 0, 1)
		h = -12 + shore * 15 + inland * (10 + 8 * math.noise(x / 70, z / 70, SEED))
	end

	for _, zone in WorldConfig.Zones do
		if zoneActive(zone) then
			local dx = x - zone.Center.X
			local dz = z - zone.Center.Y
			local zoneDist = math.sqrt(dx * dx + dz * dz)

			local elevation = zone.Elevation
			if elevation and zoneDist < zone.Radius then
				h += elevation * smoothstep(0, 1, 1 - zoneDist / zone.Radius)
			end

			local flat = zone.FlattenHeight
			if flat then
				local weight = 1 - smoothstep(zone.Radius * 0.8, zone.Radius * 1.3, zoneDist)
				h += (flat - h) * weight
			end
		end
	end
	return h
end

local function columnMaterial(x: number, z: number, h: number): Enum.Material
	if h < 4 then
		return Enum.Material.Sand
	end
	for _, zone in WorldConfig.Zones do
		local material = zone.Material
		if material and zoneActive(zone) then
			local dx = x - zone.Center.X
			local dz = z - zone.Center.Y
			if dx * dx + dz * dz <= zone.Radius * zone.Radius then
				return material
			end
		end
	end
	if h > 40 then
		return Enum.Material.Rock
	end
	return Enum.Material.Grass
end

local function buildChunk(terrain: Terrain, x0: number, z0: number)
	local nx = CHUNK // VOXEL
	local nz = CHUNK // VOXEL
	local ny = (Y_MAX - Y_MIN) // VOXEL

	local heights: { { number } } = {}
	local columnMaterials: { { Enum.Material } } = {}
	for ix = 1, nx do
		local hRow: { number } = {}
		local mRow: { Enum.Material } = {}
		local wx = x0 + (ix - 0.5) * VOXEL
		for iz = 1, nz do
			local wz = z0 + (iz - 0.5) * VOXEL
			local h = heightAt(wx, wz)
			hRow[iz] = h
			mRow[iz] = columnMaterial(wx, wz, h)
		end
		heights[ix] = hRow
		columnMaterials[ix] = mRow
	end

	local materials: { { { Enum.Material } } } = {}
	local occupancy: { { { number } } } = {}
	for ix = 1, nx do
		local matLayers: { { Enum.Material } } = {}
		local occLayers: { { number } } = {}
		for iy = 1, ny do
			local matRow: { Enum.Material } = {}
			local occRow: { number } = {}
			local yCenter = Y_MIN + (iy - 0.5) * VOXEL
			for iz = 1, nz do
				local fill = math.clamp((heights[ix][iz] - (yCenter - VOXEL / 2)) / VOXEL, 0, 1)
				if fill > 0 then
					matRow[iz] = columnMaterials[ix][iz]
					occRow[iz] = fill
				elseif yCenter < WorldConfig.SeaLevel then
					matRow[iz] = Enum.Material.Water
					occRow[iz] = 1
				else
					matRow[iz] = Enum.Material.Air
					occRow[iz] = 0
				end
			end
			matLayers[iy] = matRow
			occLayers[iy] = occRow
		end
		materials[ix] = matLayers
		occupancy[ix] = occLayers
	end

	local region =
		Region3.new(Vector3.new(x0, Y_MIN, z0), Vector3.new(x0 + CHUNK, Y_MAX, z0 + CHUNK))
	terrain:WriteVoxels(region, VOXEL, materials, occupancy)
end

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

local function newPart(name: string, parent: Instance): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false -- keeps ground raycasts from hitting graybox markers
	part.CastShadow = false
	part.Parent = parent
	return part
end

local function newDisk(name: string, center: Vector3, radius: number, parent: Instance): Part
	local part = newPart(name, parent)
	part.Shape = Enum.PartType.Cylinder
	-- A cylinder's axis is X; rotating 90 degrees about Z lays it flat on the ground.
	part.Size = Vector3.new(1, radius * 2, radius * 2)
	part.CFrame = CFrame.new(center) * CFrame.Angles(0, 0, math.rad(90))
	return part
end

local function addLabel(part: Part, text: string)
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(220, 40)
	gui.StudsOffset = Vector3.new(0, 24, 0)
	gui.AlwaysOnTop = true
	gui.MaxDistance = 600

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.TextScaled = true
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.3
	label.Text = text
	label.Parent = gui

	gui.Parent = part
end

local function buildZoneMarker(zone: Zone, parent: Instance)
	local y = heightAt(zone.Center.X, zone.Center.Y)
	local disk =
		newDisk(zone.Id, Vector3.new(zone.Center.X, y + 1, zone.Center.Y), zone.Radius, parent)
	disk.Color = zone.Color
	disk.Transparency = 0.75
	disk.Material = Enum.Material.SmoothPlastic

	disk:SetAttribute("IslandId", WorldConfig.IslandId)
	disk:SetAttribute("ZoneId", zone.Id)
	disk:SetAttribute("ZoneKind", zone.Kind)
	disk:SetAttribute("Phase", zone.Phase)
	disk:SetAttribute("Risk", zone.Risk)
	disk:SetAttribute("Resources", table.concat(zone.Resources, ","))
	disk:SetAttribute("Safe", zone.Safe)
	disk:SetAttribute("NoBuild", zone.NoBuild)

	CollectionService:AddTag(disk, "Zone")
	if zone.Safe then
		CollectionService:AddTag(disk, "SafeZone")
	end
	if zone.NoBuild then
		CollectionService:AddTag(disk, "NoBuildZone")
	end
	if #zone.Resources > 0 then
		CollectionService:AddTag(disk, "ResourceZone")
	end

	addLabel(disk, zone.Id)
end

-- Pulls a candidate point inland until it is on dry land. Returns nil if none found.
local function findLand(x: number, z: number): { x: number, z: number, h: number }?
	local dist = math.sqrt(x * x + z * z)
	if dist < 1 then
		return nil
	end
	local dirX = x / dist
	local dirZ = z / dist
	for step = 0, 20 do
		local px = x - dirX * step * 10
		local pz = z - dirZ * step * 10
		local h = heightAt(px, pz)
		if h >= WorldConfig.SeaLevel + 2.5 then
			return { x = px, z = pz, h = h }
		end
	end
	return nil
end

local function buildSpawnZones(parent: Instance): number
	local config = WorldConfig.SpawnZones
	local built = 0
	for i = 1, config.Count do
		local alpha = if config.Count > 1 then (i - 1) / (config.Count - 1) else 0.5
		local angle = math.rad(config.ArcCenterDeg + (alpha - 0.5) * config.ArcSpanDeg)
		local land =
			findLand(config.RingRadius * math.cos(angle), config.RingRadius * math.sin(angle))
		if land then
			local disk = newDisk(
				`SpawnZone{i}`,
				Vector3.new(land.x, land.h + 1, land.z),
				config.ZoneRadius,
				parent
			)
			disk.Color = Color3.fromRGB(80, 220, 120)
			disk.Transparency = 0.5
			disk:SetAttribute("IslandId", WorldConfig.IslandId)
			disk:SetAttribute("ZoneId", "Beach")
			CollectionService:AddTag(disk, "SpawnZone")
			built += 1
		else
			warn(`[WorldBuilder] spawn point {i} found no dry land, skipped`)
		end
	end
	return built
end

-- Builds only the separate lobby (edit mode) and removes the old in-world lobby spawn.
-- Use this on a place built before the lobby was split from the island.
function WorldBuilder.buildLobby(): boolean
	assert(not RunService:IsRunning(), "WorldBuilder runs in edit mode only")
	ChangeHistoryService:SetWaypoint("Before Nightfall lobby")
	LobbyBuilder.ensure()
	ChangeHistoryService:SetWaypoint("Nightfall lobby built")
	print("[WorldBuilder] lobby ready. Save the place (Ctrl+S).")
	return true
end

function WorldBuilder.heightAt(x: number, z: number): number
	return heightAt(x, z)
end

-- Removes the generated island and ALL terrain.
function WorldBuilder.clear()
	assert(not RunService:IsRunning(), "WorldBuilder runs in edit mode only")
	local world = workspace:FindFirstChild("World")
	local island = if world then world:FindFirstChild(WorldConfig.IslandId) else nil
	if island then
		island:Destroy()
	end
	workspace.Terrain:Clear()
end

-- Generates terrain + markers. Returns false if an island exists and rebuild is not set.
function WorldBuilder.build(options: BuildOptions?): boolean
	assert(not RunService:IsRunning(), "WorldBuilder runs in edit mode only")
	local rebuild = options ~= nil and options.rebuild == true
	activeMaxPhase = if options and options.maxPhase then options.maxPhase else 1

	local world = getOrCreateFolder(workspace, "World")
	if world:FindFirstChild(WorldConfig.IslandId) and not rebuild then
		warn("[WorldBuilder] island already exists; use build({ rebuild = true }) to replace it")
		return false
	end

	ChangeHistoryService:SetWaypoint("Before Nightfall graybox")
	WorldBuilder.clear()

	local terrain = workspace.Terrain
	local half = WorldConfig.Size // 2
	local chunks = WorldConfig.Size // CHUNK
	for cx = 0, chunks - 1 do
		for cz = 0, chunks - 1 do
			buildChunk(terrain, -half + cx * CHUNK, -half + cz * CHUNK)
			task.wait() -- keep Studio responsive
		end
		print(`[WorldBuilder] terrain {cx + 1}/{chunks} columns done`)
	end

	local island = getOrCreateFolder(world, WorldConfig.IslandId)
	island:SetAttribute("IslandId", WorldConfig.IslandId)
	local zonesFolder = getOrCreateFolder(island, "Zones")
	local spawnFolder = getOrCreateFolder(island, "SpawnZones")

	local zoneCount = 0
	for _, zone in WorldConfig.Zones do
		if zoneActive(zone) then
			buildZoneMarker(zone, zonesFolder)
			zoneCount += 1
		end
	end
	local spawnCount = buildSpawnZones(spawnFolder)
	LobbyBuilder.ensure() -- the separate pre-game lobby (WorldConfig.Lobby)

	ChangeHistoryService:SetWaypoint("Nightfall graybox built")
	print(
		`[WorldBuilder] done: {zoneCount} zones, {spawnCount} spawn zones. Save the place (Ctrl+S).`
	)
	return true
end

return WorldBuilder
