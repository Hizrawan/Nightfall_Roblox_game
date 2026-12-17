--!strict
-- Studio-only graybox generator for the island (GDD Bab 3, milestone M1).
-- Lives in ServerStorage.Tools so it never reaches clients. Run it in EDIT mode from the
-- command bar (View > Command Bar), with `rojo serve` connected:
--
--   require(game.ServerStorage.Tools.WorldBuilder).build()
--
-- It writes terrain (heightmap island, ocean at SeaLevel) and creates, under
-- Workspace/World/<IslandId>: zone marker discs (tagged Zone / SafeZone / NoBuildZone /
-- ResourceZone) and SpawnZone parts on the beach, plus dressed scenery (per-zone landmarks,
-- seeded forest/rock scatter) under <IslandId>/Decor. The pre-game lobby (a separate platform with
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
	maxPhase: number?, -- build zones up to this phase (default 2: Ruins/Shipwreck/Extraction/Capture are built content now)
}

export type SpawnLand = { x: number, z: number, h: number }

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

-- River from the highlands down the west side to the Shipwreck coast, and the forest lake.
local RIVER_POINTS: { Vector2 } = {
	Vector2.new(120, -110),
	Vector2.new(40, -100),
	Vector2.new(-80, -40),
	Vector2.new(-160, 60),
	Vector2.new(-215, 160),
	Vector2.new(-245, 245),
}
local LAKE_CENTER = Vector2.new(-150, -20)
local LAKE_RADIUS = 46
-- Surface must sit > VOXEL + 2 above the bowl floor, or no voxel layer lands in the
-- water band and the lake/river come out dry (the original river bug: 2.3 above bed).
local LAKE_SURFACE = 8.6

local function riverDist(x: number, z: number): number
	local best = math.huge
	for i = 1, #RIVER_POINTS - 1 do
		local a = RIVER_POINTS[i]
		local b = RIVER_POINTS[i + 1]
		local abx = b.X - a.X
		local abz = b.Y - a.Y
		local t = math.clamp(((x - a.X) * abx + (z - a.Y) * abz) / (abx * abx + abz * abz), 0, 1)
		local dx = x - (a.X + abx * t)
		local dz = z - (a.Y + abz * t)
		local d = math.sqrt(dx * dx + dz * dz)
		if d < best then
			best = d
		end
	end
	return best
end

-- How much the river carve lowers the ground at an XZ position (0 outside the channel).
local function riverCarveDepth(x: number, z: number): number
	local rd = riverDist(x, z)
	if rd >= 30 then
		return 0
	end
	return 8 * (1 - smoothstep(8, 30, rd))
end

-- Ground height in studs at an XZ position (sea level = WorldConfig.SeaLevel).
-- Semi-realistic island: rolling fbm hills, a highland massif, ridged inland hills, a
-- carved river channel and a forest lake bowl. Zone Elevation/FlattenHeight from
-- WorldConfig still apply on top (applied last, in the loop below).
local function heightAt(x: number, z: number): number
	local dist = math.sqrt(x * x + z * z)
	local effectiveRadius = WorldConfig.IslandRadius
		* (1 + 0.12 * math.noise(x / 220, z / 220, SEED))
	local m = 1 - dist / effectiveRadius

	local h: number
	if m <= 0 then
		h = math.max(-28, -12 + m * 40) -- ocean floor drops away from the coast
	else
		local shore = smoothstep(0, 0.14, m)
		local inland = math.clamp((m - 0.1) / 0.9, 0, 1)
		local rolling = math.noise(x / 55, z / 55, SEED) * 3.4
			+ math.noise(x / 170, z / 170, SEED + 1.7) * 7.5
			+ math.noise(x / 23, z / 23, SEED + 2.9) * 0.9
		h = -12 + shore * 17 + inland * (7 + rolling)

		-- Highland massif under the RockyHighlands zone (which adds its own Elevation).
		local mdx = x - 200
		local mdz = z + 170
		local md2 = (mdx * mdx + mdz * mdz) / (115 * 115)
		if md2 < 4 then
			h += 24 * math.exp(-md2) * (0.8 + 0.2 * math.noise(x / 60, z / 60, SEED + 4.1))
		end

		-- Ridged hills growing inland so the middle stays walkable but the rim rolls.
		local rn = math.noise(x / 135, z / 135, SEED + 5.3)
		h += inland * inland * 10 * math.max(0, rn) ^ 2

		-- Forest lake bowl (floor pulled well below LAKE_SURFACE; see waterLevelAt).
		local ldx = x - LAKE_CENTER.X
		local ldz = z - LAKE_CENTER.Y
		local ld = math.sqrt(ldx * ldx + ldz * ldz)
		if ld < LAKE_RADIUS then
			local w = 1 - smoothstep(LAKE_RADIUS * 0.55, LAKE_RADIUS, ld)
			h += (1.2 - h) * w * 0.92
		end

		-- River channel carve (the water surface follows it in waterLevelAt).
		h -= riverCarveDepth(x, z)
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

-- Water surface height for a column: the sea, the river ribbon following its carved
-- channel, or the forest lake surface inside its bowl.
--
-- Voxel warning: terrain resolution is VOXEL (4) studs and buildChunk only writes a
-- Water voxel where a voxel CENTRE is below the surface but above the ground. A water
-- depth under ~6 studs therefore lands on no layer most of the time (the river was dry:
-- depth 2.3). The river surface is pinned to the PRE-CARVE bank height minus 1.8, so
-- depth is 6.2 at the channel centre and tapers to 0 at the shoreline (carve = 1.8,
-- rd ~22), which guarantees a water layer along the middle of the channel.
local function waterLevelAt(x: number, z: number): number
	local level = WorldConfig.SeaLevel
	if riverDist(x, z) < 30 then
		local h = heightAt(x, z)
		local surface = h + riverCarveDepth(x, z) - 1.8
		if surface > level and h < surface then
			level = surface
		end
	end
	local ldx = x - LAKE_CENTER.X
	local ldz = z - LAKE_CENTER.Y
	if ldx * ldx + ldz * ldz < 52 * 52 then
		level = math.max(level, LAKE_SURFACE)
	end
	return level
end

-- Terrain material by rule (slope comes from the height grid in buildChunk):
-- underwater/shore sand, stream bed sand, steep rock, then zone material, then height
-- bands (rock high, mud shore patches inland, leafy forest floor via the zone material).
local function columnMaterial(x: number, z: number, h: number, slope: number): Enum.Material
	if h < 0.9 then
		return Enum.Material.Sand
	end
	if riverDist(x, z) < 14 then
		return Enum.Material.Sand
	end
	if slope > 0.7 then
		return Enum.Material.Rock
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
	if h < 2.8 then
		local distR = math.sqrt(x * x + z * z)
		if distR > WorldConfig.IslandRadius * 0.82 then
			return Enum.Material.Sand
		end
		if math.noise(x / 24, z / 24, SEED + 7.7) > 0.15 then
			return Enum.Material.Mud
		end
		return Enum.Material.Grass
	end
	if math.noise(x / 30, z / 30, SEED + 9.1) > 0.62 then
		return Enum.Material.Mud
	end
	return Enum.Material.Grass
end

local function buildChunk(terrain: Terrain, x0: number, z0: number)
	local nx = CHUNK // VOXEL
	local nz = CHUNK // VOXEL
	local ny = (Y_MAX - Y_MIN) // VOXEL

	local heights: { { number } } = {}
	local waterLevels: { { number } } = {}
	for ix = 1, nx do
		local hRow: { number } = {}
		local wRow: { number } = {}
		local wx = x0 + (ix - 0.5) * VOXEL
		for iz = 1, nz do
			local wz = z0 + (iz - 0.5) * VOXEL
			hRow[iz] = heightAt(wx, wz)
			wRow[iz] = waterLevelAt(wx, wz)
		end
		heights[ix] = hRow
		waterLevels[ix] = wRow
	end

	-- Materials by rule; slope from the height grid (rise per stud, chunk-edge aware).
	local columnMaterials: { { Enum.Material } } = {}
	for ix = 1, nx do
		local mRow: { Enum.Material } = {}
		local wx = x0 + (ix - 0.5) * VOXEL
		for iz = 1, nz do
			local wz = z0 + (iz - 0.5) * VOXEL
			local gx = (heights[math.min(ix + 1, nx)][iz] - heights[math.max(ix - 1, 1)][iz])
				/ (2 * VOXEL)
			local gz = (heights[ix][math.min(iz + 1, nz)] - heights[ix][math.max(iz - 1, 1)])
				/ (2 * VOXEL)
			mRow[iz] = columnMaterial(wx, wz, heights[ix][iz], math.sqrt(gx * gx + gz * gz))
		end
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
				elseif yCenter < waterLevels[ix][iz] then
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
	gui.Size = UDim2.fromOffset(180, 32)
	gui.StudsOffset = Vector3.new(0, 12, 0)
	gui.AlwaysOnTop = true
	gui.MaxDistance = 140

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
	disk.Transparency = 0.92 -- faint dev marker; the dressed world is the visible layer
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
local function findLand(x: number, z: number): SpawnLand?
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

local function buildSpawnZones(parent: Instance): (number, { SpawnLand })
	local config = WorldConfig.SpawnZones
	local built = 0
	local lands: { SpawnLand } = {}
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
			disk.Transparency = 0.85
			disk:SetAttribute("IslandId", WorldConfig.IslandId)
			disk:SetAttribute("ZoneId", "Beach")
			CollectionService:AddTag(disk, "SpawnZone")
			built += 1
			lands[#lands + 1] = land
		else
			warn(`[WorldBuilder] spawn point {i} found no dry land, skipped`)
		end
	end
	return built, lands
end

-- Dressed scenery (semi-realistic fantasy island): per-zone landmarks plus a seeded
-- forest/rock scatter, all under <IslandId>/Decor and saved in the place file. Decor
-- never carries tags; CanQuery is false everywhere so ground raycasts (GroundProbe) and
-- monster pathing read terrain, not props. Scatter stays out of safe/no-build clearings,
-- spawn discs, the river and the lake.

local function buildIslandDecor(parent: Folder, spawnLands: { SpawnLand })
	local decor = getOrCreateFolder(parent, "Decor")
	for _, child in decor:GetChildren() do
		child:Destroy()
	end

	local rng = Random.new(90210)
	local MAT = Enum.Material
	local function rgb(r: number, g: number, b: number): Color3
		return Color3.fromRGB(r, g, b)
	end
	local COL = {
		cobble = rgb(152, 146, 136),
		cobbleLight = rgb(178, 172, 160),
		stone = rgb(124, 126, 134),
		stoneDark = rgb(88, 90, 98),
		stoneLight = rgb(166, 168, 174),
		rock = rgb(118, 120, 126),
		woodDark = rgb(86, 60, 36),
		wood = rgb(126, 88, 52),
		woodLight = rgb(162, 122, 80),
		woodWet = rgb(72, 56, 40),
		pine = rgb(42, 82, 46),
		pineDark = rgb(32, 64, 38),
		leaf = rgb(90, 146, 64),
		leafDark = rgb(64, 116, 50),
		leafWarm = rgb(118, 158, 70),
		trunk = rgb(100, 70, 42),
		bannerRed = rgb(164, 42, 42),
		bannerBlue = rgb(50, 82, 164),
		teal = rgb(70, 220, 205),
		amber = rgb(255, 186, 92),
		fire = rgb(255, 132, 40),
		flameCore = rgb(255, 214, 110),
		metalDark = rgb(62, 64, 72),
	}

	local counter = 0
	local function uname(prefix: string): string
		counter += 1
		return prefix .. counter
	end
	local function at(x: number, y: number, z: number): CFrame
		return CFrame.new(Vector3.new(x, y, z))
	end
	local function stand(cf: CFrame): CFrame
		return cf * CFrame.Angles(0, 0, math.pi / 2)
	end
	local function gyAt(x: number, z: number, dy: number): number
		return heightAt(x, z) + dy
	end
	local function box(
		name: string,
		sx: number,
		sy: number,
		sz: number,
		cf: CFrame,
		mat: Enum.Material,
		col: Color3,
		collide: boolean?
	): Part
		local part = Instance.new("Part")
		part.Name = name
		part.Size = Vector3.new(sx, sy, sz)
		part.CFrame = cf
		part.Material = mat
		part.Color = col
		part.Anchored = true
		part.CanTouch = false
		part.CanQuery = false
		part.CanCollide = collide == true
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.Parent = decor
		return part
	end
	local function cyl(
		name: string,
		h: number,
		r: number,
		cf: CFrame,
		mat: Enum.Material,
		col: Color3,
		collide: boolean?
	): Part
		local part = box(name, h, r * 2, r * 2, cf, mat, col, collide)
		part.Shape = Enum.PartType.Cylinder
		return part
	end
	local function ball(
		name: string,
		sx: number,
		sy: number,
		sz: number,
		cf: CFrame,
		mat: Enum.Material,
		col: Color3,
		transparency: number?
	): Part
		local part = box(name, sx, sy, sz, cf, mat, col, false)
		part.Shape = Enum.PartType.Ball
		if transparency then
			part.Transparency = transparency
		end
		part.CastShadow = false
		return part
	end
	local function wedge(
		name: string,
		sx: number,
		sy: number,
		sz: number,
		cf: CFrame,
		mat: Enum.Material,
		col: Color3,
		collide: boolean?
	): WedgePart
		local part = Instance.new("WedgePart")
		part.Name = name
		part.Size = Vector3.new(sx, sy, sz)
		part.CFrame = cf
		part.Material = mat
		part.Color = col
		part.Anchored = true
		part.CanTouch = false
		part.CanQuery = false
		part.CanCollide = collide == true
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.Parent = decor
		return part
	end
	local function slopeAt(x: number, z: number): number
		local gx = (heightAt(x + 4, z) - heightAt(x - 4, z)) / 8
		local gz = (heightAt(x, z + 4) - heightAt(x, z - 4)) / 8
		return math.sqrt(gx * gx + gz * gz)
	end

	local function pineTree(x: number, z: number, s: number)
		local gy = gyAt(x, z, 0)
		local name = uname("Pine")
		cyl(
			name .. "Trunk",
			4.5 * s,
			0.7 * s,
			stand(at(x, gy + 2 * s, z)),
			MAT.Wood,
			COL.trunk,
			true
		)
		local tiers = {
			{ 3.4, 3, 3.2 },
			{ 2.5, 5.2, 2.8 },
			{ 1.6, 7.4, 2.6 },
		}
		for ti, tier in tiers do
			local r = tier[1] * s
			local baseY = gy + tier[2] * s
			local h = tier[3] * s
			local col = if ti % 2 == 0 then COL.pineDark else COL.pine
			wedge(
				name .. "T" .. ti .. "E",
				2 * r,
				h,
				r,
				at(x + r / 2, baseY + h / 2, z) * CFrame.Angles(0, -math.pi / 2, 0),
				MAT.SmoothPlastic,
				col
			)
			wedge(
				name .. "T" .. ti .. "W",
				2 * r,
				h,
				r,
				at(x - r / 2, baseY + h / 2, z) * CFrame.Angles(0, math.pi / 2, 0),
				MAT.SmoothPlastic,
				col
			)
			wedge(
				name .. "T" .. ti .. "S",
				2 * r,
				h,
				r,
				at(x, baseY + h / 2, z + r / 2) * CFrame.Angles(0, math.pi, 0),
				MAT.SmoothPlastic,
				col
			)
			wedge(
				name .. "T" .. ti .. "N",
				2 * r,
				h,
				r,
				at(x, baseY + h / 2, z - r / 2),
				MAT.SmoothPlastic,
				col
			)
		end
	end

	local function broadTree(x: number, z: number, s: number)
		local gy = gyAt(x, z, 0)
		local name = uname("Tree")
		cyl(
			name .. "Trunk",
			6.5 * s,
			0.9 * s,
			stand(at(x, gy + 3.25 * s, z)),
			MAT.Wood,
			COL.trunk,
			true
		)
		local greens = { COL.leaf, COL.leafDark, COL.leafWarm }
		ball(
			name .. "Crown",
			9 * s,
			7 * s,
			9 * s,
			at(x, gy + 8.2 * s, z),
			MAT.SmoothPlastic,
			greens[rng:NextInteger(1, 3)]
		)
		ball(
			name .. "CrownL",
			6 * s,
			5 * s,
			6 * s,
			at(x + 3.2 * s, gy + 6.8 * s, z + 1.2 * s),
			MAT.SmoothPlastic,
			greens[rng:NextInteger(1, 3)]
		)
		ball(
			name .. "CrownT",
			5 * s,
			4.5 * s,
			5 * s,
			at(x - 1 * s, gy + 10.8 * s, z - 1 * s),
			MAT.SmoothPlastic,
			greens[rng:NextInteger(1, 3)]
		)
	end

	local function rockProp(x: number, z: number, s: number, baseY: number?)
		local y = baseY or gyAt(x, z, 0)
		local col = if rng:NextNumber() < 0.5 then COL.rock else COL.stoneDark
		wedge(
			uname("Rock"),
			3 * s,
			2 * s,
			2.4 * s,
			at(x, y + 0.4 * s, z)
				* CFrame.Angles(
					rng:NextNumber(-0.15, 0.15),
					rng:NextNumber(0, math.pi),
					rng:NextNumber(-0.15, 0.15)
				),
			MAT.Slate,
			col,
			true
		)
	end

	-- Gathering Point: stone plaza, standing stones, campfire (the one island PointLight).
	local gp = WorldConfig.GetZone("GatheringPoint")
	if gp then
		local cx, cz = gp.Center.X, gp.Center.Y
		local gy = heightAt(cx, cz)
		cyl("GatheringPlaza", 0.6, 19, stand(at(cx, gy + 0.3, cz)), MAT.Cobblestone, COL.cobble)
		cyl("GatheringInner", 0.25, 11, stand(at(cx, gy + 0.72, cz)), MAT.Slate, COL.stoneDark)
		for i = 1, 9 do
			local a = (i - 1) / 9 * math.pi * 2
			if math.abs(a - math.pi / 2) > 0.35 then
				local x = cx + math.cos(a) * 25
				local z = cz + math.sin(a) * 25
				local hgt = rng:NextNumber(7, 12)
				local y = heightAt(x, z)
				box(
					uname("StandingStone"),
					2.4,
					hgt,
					1.4,
					CFrame.lookAt(
						Vector3.new(x, y + hgt / 2 - 1.2, z),
						Vector3.new(cx, y + hgt / 2 - 1.2, cz)
					) * CFrame.Angles(0, 0, rng:NextNumber(-0.07, 0.07)),
					MAT.Slate,
					COL.stoneDark,
					true
				)
			end
		end
		for i = 1, 8 do
			local a = (i - 1) / 8 * math.pi * 2
			box(
				uname("FireStone"),
				0.9,
				0.8,
				0.9,
				at(cx + math.cos(a) * 2.3, gy + 1.15, cz + math.sin(a) * 2.3)
					* CFrame.Angles(0, -a, 0),
				MAT.Slate,
				COL.stoneDark
			)
		end
		for i = 1, 3 do
			cyl(
				uname("FireLog"),
				3.4,
				0.42,
				at(cx, gy + 1.15, cz) * CFrame.Angles(0, (i - 1) * 1.05, 0),
				MAT.Wood,
				COL.woodDark
			)
		end
		local flame =
			ball("CampfireFlame", 3.2, 4.6, 3.2, at(cx, gy + 3.1, cz), MAT.Neon, COL.fire, 0.1)
		ball("CampfireCore", 1.7, 2.7, 1.7, at(cx, gy + 2.5, cz), MAT.Neon, COL.flameCore, 0.1)
		local fireLight = Instance.new("PointLight")
		fireLight.Color = COL.fire
		fireLight.Range = 28
		fireLight.Brightness = 1.6
		fireLight.Parent = flame
		for _, a in { 0.6, 2.7, 4.8 } do
			local x = cx + math.cos(a) * 6.5
			local z = cz + math.sin(a) * 6.5
			cyl(
				uname("SeatLog"),
				5.5,
				0.55,
				CFrame.lookAt(Vector3.new(x, gy + 1.1, z), Vector3.new(cx, gy + 1.1, cz))
					* CFrame.Angles(0, math.pi / 2, 0),
				MAT.Wood,
				COL.wood,
				true
			)
		end
		for _, sx in { -1, 1 } do
			cyl(
				uname("BannerPole"),
				9,
				0.28,
				stand(at(cx + 9 * sx, gy + 4.5, cz + 11)),
				MAT.Metal,
				COL.metalDark,
				true
			)
			box(
				uname("Banner"),
				3.4,
				6,
				0.18,
				at(cx + 9 * sx - sx * 1.9, gy + 6.6, cz + 11),
				MAT.Fabric,
				if sx < 0 then COL.bannerRed else COL.bannerBlue
			)
		end
		box(
			"GatheringCrate1",
			2.2,
			2.2,
			2.2,
			at(cx + 13, gy + 1.7, cz - 8),
			MAT.WoodPlanks,
			COL.wood,
			true
		)
		box(
			"GatheringCrate2",
			1.8,
			1.8,
			1.8,
			at(cx + 13.2, gy + 3.7, cz - 7.8) * CFrame.Angles(0, 0.4, 0),
			MAT.WoodPlanks,
			COL.woodLight,
			true
		)
		cyl(
			"GatheringBarrel",
			2.4,
			1.15,
			stand(at(cx + 11, gy + 1.8, cz - 10.5)),
			MAT.Wood,
			COL.wood,
			true
		)
	end

	-- Capture Point: ruined temple platform, broken columns, altar with a beacon crystal.
	local cp = WorldConfig.GetZone("CapturePoint1")
	if cp then
		local cx, cz = cp.Center.X, cp.Center.Y
		local gy = heightAt(cx, cz)
		cyl("TemplePlatform", 0.8, 17, stand(at(cx, gy + 0.4, cz)), MAT.Cobblestone, COL.stoneDark)
		box("TempleAltar", 4.5, 2.4, 3.2, at(cx, gy + 2, cz), MAT.Slate, COL.stoneDark, true)
		box("TempleAltarTop", 6, 0.6, 4.6, at(cx, gy + 3.5, cz), MAT.Slate, COL.stoneLight, true)
		box(
			"TempleCrystal",
			1.1,
			3,
			1.1,
			at(cx, gy + 5.3, cz) * CFrame.Angles(0.15, 0.5, 0.1),
			MAT.Neon,
			COL.amber
		)
		local beam = cyl("TempleBeam", 34, 0.45, stand(at(cx, gy + 22, cz)), MAT.Neon, COL.amber)
		beam.CanCollide = false
		beam.Transparency = 0.8
		beam.CastShadow = false
		local tallAt: { [number]: boolean } = {}
		for i = 1, 8 do
			local a = (i - 1) / 8 * math.pi * 2
			if math.abs(a + math.pi / 2) > 0.3 then
				local x = cx + math.cos(a) * 13
				local z = cz + math.sin(a) * 13
				local hgt = rng:NextNumber(4, 8)
				if math.abs(a + math.pi / 2) < 1.1 then
					hgt = 10.5
					tallAt[i] = true
				end
				cyl(
					uname("TempleColumn"),
					hgt,
					1.1,
					stand(at(x, gy + 0.8 + hgt / 2, z)),
					MAT.Slate,
					COL.stone,
					true
				)
				if tallAt[i] then
					box(
						uname("TempleCapital"),
						2.8,
						0.8,
						2.8,
						at(x, gy + 0.8 + hgt + 0.4, z),
						MAT.Slate,
						COL.stoneDark,
						true
					)
				end
			end
		end
		box(
			"TempleLintel",
			15,
			1.3,
			2.2,
			at(cx, gy + 12.3, cz - 11.3),
			MAT.Slate,
			COL.stoneDark,
			true
		)
		cyl(
			"TempleFallenColumn",
			7,
			1.1,
			at(cx + 8, gy + 1.9, cz + 9) * CFrame.Angles(0, 0.7, 0),
			MAT.Slate,
			COL.stone,
			true
		)
		for _ = 1, 5 do
			local a = rng:NextNumber(0, math.pi * 2)
			rockProp(
				cx + math.cos(a) * rng:NextNumber(18, 24),
				cz + math.sin(a) * rng:NextNumber(18, 24),
				rng:NextNumber(0.8, 1.6)
			)
		end
	end

	-- Extraction Point: stone portal on a plank dock running into the sea, teal beacon.
	local ex = WorldConfig.GetZone("ExtractionPoint")
	if ex then
		local cx, cz = ex.Center.X, ex.Center.Y
		local gy = heightAt(cx, cz)
		local distC = math.sqrt(cx * cx + cz * cz)
		local ox, oz = cx / distC, cz / distC
		local px, pz = -oz, ox
		local function outAt(d: number): (number, number)
			return cx + ox * d, cz + oz * d
		end
		for _, sgn in { -1, 1 } do
			local x = cx + px * 5.5 * sgn
			local z = cz + pz * 5.5 * sgn
			box(
				uname("PortalPost"),
				2,
				11,
				2,
				CFrame.lookAt(
					Vector3.new(x, gy + 5.5, z),
					Vector3.new(x + ox * 3, gy + 5.5, z + oz * 3)
				),
				MAT.Slate,
				COL.stoneDark,
				true
			)
		end
		box(
			"PortalLintel",
			13.5,
			2,
			2.4,
			CFrame.lookAt(
				Vector3.new(cx, gy + 11.8, cz),
				Vector3.new(cx + ox * 3, gy + 11.8, cz + oz * 3)
			),
			MAT.Slate,
			COL.stoneDark,
			true
		)
		local ocx, ocz = outAt(1.6)
		box(
			"PortalCrystal",
			1.2,
			2.8,
			1.2,
			at(ocx, gy + 11.8, ocz) * CFrame.Angles(0.1, 0.4, 0.12),
			MAT.Neon,
			COL.teal
		)
		local beam = cyl("PortalBeam", 44, 0.6, stand(at(cx, gy + 32, cz)), MAT.Neon, COL.teal)
		beam.CanCollide = false
		beam.Transparency = 0.7
		beam.CastShadow = false
		for i = 1, 6 do
			local x, z = outAt(6 + i * 4.2)
			local y = gy + 0.9 - i * 0.55
			box(
				uname("DockPlank"),
				6,
				0.5,
				4.4,
				CFrame.lookAt(Vector3.new(x, y, z), Vector3.new(x + ox * 3, y, z + oz * 3)),
				MAT.WoodPlanks,
				COL.wood,
				true
			)
			if i % 2 == 0 then
				for _, sgn in { -1, 1 } do
					cyl(
						uname("DockPost"),
						4,
						0.35,
						stand(at(x + px * 2.4 * sgn, y - 1.6, z + pz * 2.4 * sgn)),
						MAT.Wood,
						COL.woodDark,
						true
					)
				end
			end
		end
		box(
			"ExtractionCrate",
			2.2,
			2.2,
			2.2,
			at(cx - px * 8, gy + 1.1, cz - pz * 8),
			MAT.WoodPlanks,
			COL.wood,
			true
		)
		cyl(
			"ExtractionBarrel",
			2.4,
			1.15,
			stand(at(cx - px * 10.5, gy + 1.2, cz - pz * 10.5)),
			MAT.Wood,
			COL.wood,
			true
		)
	end

	-- Shipwreck: broken hull in the shallows.
	local sw = WorldConfig.GetZone("Shipwreck")
	if sw then
		local cx, cz = sw.Center.X, sw.Center.Y
		local baseY = math.max(heightAt(cx, cz), 0.2)
		local base = at(cx, baseY + 1.2, cz) * CFrame.Angles(0, 0.7, 0.28)
		local function L(x: number, y: number, z: number): CFrame
			return base * CFrame.new(x, y, z)
		end
		box("WreckKeel", 17, 1.6, 3.6, L(0, 0, 0), MAT.WoodPlanks, COL.woodWet, true)
		for _, sgn in { -1, 1 } do
			box(
				uname("WreckSide"),
				16,
				3.4,
				0.6,
				L(0, 1.6, 2.2 * sgn) * CFrame.Angles(0.5 * sgn, 0, 0),
				MAT.WoodPlanks,
				COL.woodWet,
				true
			)
		end
		box(
			"WreckBow",
			5,
			0.6,
			3,
			L(9.8, 2.4, 0) * CFrame.Angles(0, 0, -0.55),
			MAT.WoodPlanks,
			COL.woodWet,
			true
		)
		box(
			"WreckStern",
			4,
			2.6,
			3.4,
			L(-9, -0.4, 0) * CFrame.Angles(0, 0, 0.2),
			MAT.WoodPlanks,
			COL.woodWet,
			true
		)
		for _, lx in { -4, 0, 4 } do
			box(
				uname("WreckRib"),
				0.6,
				3,
				5.5,
				L(lx, 2.2, 0) * CFrame.Angles(0.15, 0, 0),
				MAT.WoodPlanks,
				COL.woodLight,
				true
			)
		end
		cyl(
			"WreckMast",
			11,
			0.55,
			L(0, 5.5, 0) * CFrame.Angles(0, 0, math.pi / 2),
			MAT.Wood,
			COL.woodDark,
			true
		)
		cyl(
			"WreckMastFallen",
			6,
			0.5,
			at(cx + 14, 0.4, cz + 8) * CFrame.Angles(0, 0.9, 0),
			MAT.Wood,
			COL.woodWet,
			true
		)
		box(
			"WreckCrate1",
			2.2,
			2.2,
			2.2,
			at(cx - 6, math.max(heightAt(cx - 6, cz - 5), 0) + 1.1, cz - 5)
				* CFrame.Angles(0, 0.4, 0),
			MAT.WoodPlanks,
			COL.woodWet,
			true
		)
		cyl(
			"WreckBarrel",
			2.4,
			1.15,
			stand(at(cx + 7, math.max(heightAt(cx + 7, cz - 6), 0) + 1.2, cz - 6)),
			MAT.Wood,
			COL.woodWet,
			true
		)
	end

	-- Ruins: broken walls, a snapped tower, fallen column drums.
	local ru = WorldConfig.GetZone("Ruins")
	if ru then
		local cx, cz = ru.Center.X, ru.Center.Y
		local function wallRun(ox: number, oz: number, yaw: number, len: number, hgt: number)
			local base = at(cx + ox, 0, cz + oz) * CFrame.Angles(0, yaw, 0)
			local x1 = cx + ox + math.cos(yaw) * (-len * 0.3)
			local z1 = cz + oz - math.sin(yaw) * (-len * 0.3)
			local x2 = cx + ox + math.cos(yaw) * (len * 0.32)
			local z2 = cz + oz - math.sin(yaw) * (len * 0.32)
			box(
				uname("RuinsWall"),
				len * 0.4,
				hgt,
				1.6,
				CFrame.new(Vector3.new(x1, heightAt(x1, z1) + hgt / 2 - 0.5, z1))
					* CFrame.Angles(0, yaw, 0),
				MAT.Brick,
				COL.stone,
				true
			)
			box(
				uname("RuinsWallLow"),
				len * 0.35,
				hgt * 0.7,
				1.6,
				CFrame.new(Vector3.new(x2, heightAt(x2, z2) + hgt * 0.35 - 0.5, z2))
					* CFrame.Angles(0, yaw, 0),
				MAT.Brick,
				COL.stoneDark,
				true
			)
			local _ = base
		end
		wallRun(-14, -10, 0.4, 26, 7)
		wallRun(10, 16, -0.9, 22, 5.5)
		wallRun(-4, 24, 2.6, 18, 6.5)
		local tx, tz = cx + 16, cz - 14
		cyl(
			"RuinsTower",
			10,
			3.2,
			stand(at(tx, gyAt(tx, tz, 0) + 4.5, tz)),
			MAT.Brick,
			COL.stone,
			true
		)
		wedge(
			"RuinsTowerTop",
			6.4,
			2.4,
			6.4,
			at(tx, gyAt(tx, tz, 0) + 10.2, tz) * CFrame.Angles(0, 0.7, 0),
			MAT.Brick,
			COL.stoneDark,
			true
		)
		for _ = 1, 5 do
			local x = cx + rng:NextNumber(-20, 20)
			local z2 = cz + rng:NextNumber(-20, 20)
			cyl(
				uname("RuinsDrum"),
				2.2,
				1.1,
				at(x, gyAt(x, z2, 0) + 1.1, z2) * CFrame.Angles(0, rng:NextNumber(0, 3), 0),
				MAT.Slate,
				COL.stone,
				true
			)
		end
		for _ = 1, 6 do
			local a = rng:NextNumber(0, math.pi * 2)
			rockProp(
				cx + math.cos(a) * rng:NextNumber(14, 30),
				cz + math.sin(a) * rng:NextNumber(14, 30),
				rng:NextNumber(0.8, 1.8)
			)
		end
	end

	-- Highland spires and beach debris.
	local rh = WorldConfig.GetZone("RockyHighlands")
	if rh then
		for i = 1, 5 do
			local a = (i - 1) / 5 * math.pi * 2 + 0.5
			local x = rh.Center.X + math.cos(a) * rng:NextNumber(55, 85)
			local z = rh.Center.Y + math.sin(a) * rng:NextNumber(55, 85)
			local hgt = rng:NextNumber(12, 20)
			wedge(
				uname("Spire"),
				rng:NextNumber(7, 11),
				hgt,
				rng:NextNumber(6, 9),
				at(x, gyAt(x, z, 0) + hgt / 2 - 2, z)
					* CFrame.Angles(0, rng:NextNumber(0, math.pi), 0),
				MAT.Slate,
				COL.stoneDark,
				true
			)
		end
	end
	for _ = 1, 3 do
		local a = rng:NextNumber(0.4, 2.7)
		local x = math.cos(a) * rng:NextNumber(380, 410)
		local z = math.sin(a) * rng:NextNumber(380, 410)
		cyl(
			uname("Driftwood"),
			rng:NextNumber(6, 10),
			0.5,
			at(x, math.max(gyAt(x, z, 0), 0) + 0.5, z)
				* CFrame.Angles(0, rng:NextNumber(0, 3), 0.06),
			MAT.Wood,
			COL.woodWet,
			true
		)
	end

	-- Clearings scatter must avoid (safe/no-build cores, spawn discs, river, lake).
	local function inClearing(x: number, z: number): boolean
		for _, zone in WorldConfig.Zones do
			if zone.Safe or zone.NoBuild then
				local r = zone.Radius * 0.75
				if zone.Id == "GatheringPoint" then
					r = 34
				end
				local dx = x - zone.Center.X
				local dz = z - zone.Center.Y
				if dx * dx + dz * dz < r * r then
					return true
				end
			end
		end
		for _, land in spawnLands do
			local dx = x - land.x
			local dz = z - land.z
			if dx * dx + dz * dz < 17 * 17 then
				return true
			end
		end
		if riverDist(x, z) < 9 then
			return true
		end
		local ldx = x - LAKE_CENTER.X
		local ldz = z - LAKE_CENTER.Y
		if ldx * ldx + ldz * ldz < 40 * 40 then
			return true
		end
		return false
	end

	local accepted: { Vector2 } = {}
	local function farEnough(x: number, z: number, minD: number): boolean
		for _, p in accepted do
			local dx = x - p.X
			local dz = z - p.Y
			if dx * dx + dz * dz < minD * minD then
				return false
			end
		end
		return true
	end

	-- Ancient trees anchoring the forest.
	for _, off in { { -30, 20 }, { 25, -35 }, { -5, -60 } } do
		local x = -220 + off[1]
		local z = -60 + off[2]
		broadTree(x, z, 2.1)
		accepted[#accepted + 1] = Vector2.new(x, z)
	end

	-- Seeded tree scatter (denser in the Forest, sparse on the Beach).
	local treesPlaced = 0
	local attempts = 0
	while treesPlaced < 115 and attempts < 1600 do
		attempts += 1
		local a = rng:NextNumber(0, math.pi * 2)
		local r = math.sqrt(rng:NextNumber()) * 405
		local x = math.cos(a) * r
		local z = math.sin(a) * r
		if heightAt(x, z) < 2.4 or slopeAt(x, z) > 0.55 or inClearing(x, z) then
			continue
		end
		if not farEnough(x, z, 11) then
			continue
		end
		local zone = WorldConfig.ZoneAt(x, z)
		local kind = if zone then zone.Kind else ""
		local chance = if kind == "Forest"
			then 0.95
			elseif kind == "Beach" then 0.15
			elseif kind == "RockyHighlands" then 0.3
			elseif kind == "Ruins" then 0.25
			else 0.55
		if rng:NextNumber() > chance then
			continue
		end
		accepted[#accepted + 1] = Vector2.new(x, z)
		treesPlaced += 1
		local s = rng:NextNumber(0.9, 1.5)
		if kind == "RockyHighlands" or rng:NextNumber() < 0.45 then
			pineTree(x, z, s)
		else
			broadTree(x, z, s)
		end
	end

	-- Seeded rock scatter (denser in the highlands and on steep ground).
	local rocksPlaced = 0
	attempts = 0
	while rocksPlaced < 90 and attempts < 1200 do
		attempts += 1
		local a = rng:NextNumber(0, math.pi * 2)
		local r = math.sqrt(rng:NextNumber()) * 410
		local x = math.cos(a) * r
		local z = math.sin(a) * r
		local h = heightAt(x, z)
		if h < 1.2 or inClearing(x, z) then
			continue
		end
		if not farEnough(x, z, 7) then
			continue
		end
		local zone = WorldConfig.ZoneAt(x, z)
		local kind = if zone then zone.Kind else ""
		local chance = if kind == "RockyHighlands"
			then 0.95
			elseif slopeAt(x, z) > 0.4 then 0.8
			else 0.35
		if rng:NextNumber() > chance then
			continue
		end
		accepted[#accepted + 1] = Vector2.new(x, z)
		rocksPlaced += 1
		rockProp(x, z, rng:NextNumber(0.8, 2.2))
	end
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
	activeMaxPhase = if options and options.maxPhase then options.maxPhase else 2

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
	local spawnCount, spawnLands = buildSpawnZones(spawnFolder)
	buildIslandDecor(island, spawnLands)
	LobbyBuilder.ensure() -- the separate pre-game lobby (WorldConfig.Lobby)

	ChangeHistoryService:SetWaypoint("Nightfall graybox built")
	print(
		`[WorldBuilder] done: {zoneCount} zones, {spawnCount} spawn zones. Save the place (Ctrl+S).`
	)
	return true
end

return WorldBuilder
