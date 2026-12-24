--!strict
-- Studio-only: builds the district island (docs/DISTRICTS.md) from WorldConfig / DistrictConfig: terrain, water,
-- roads and the scenery made in Blender (art/blender/map/RAX_Map.blend, templates from PropMeshBuilder.installKit).
--
--   require(game.ServerStorage.Tools.IslandBuilder).build() -- edit mode, then Ctrl+S
--
-- FAIR BY CONSTRUCTION: what matters for a match is written once, in polar coordinates around the island centre, and
-- turned to each of the twelve districts. Only looks (tree species, ground, tint, landmark) come from the theme.
-- What was in Workspace.World.Island01 and in the terrain before the first run is kept in ServerStorage.OldIsland.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DistrictConfig = require(Shared.DistrictConfig)
local WorldConfig = require(Shared.WorldConfig)

local VOXEL = 4
local CHUNK = 100
local FLOOR = -20 -- sea bed
local SEA_EXTENT = 1000 -- the sea reaches this far from the centre
local GROUND = 16 -- the plain
local RIVER = 12 -- fresh water level
local TERRACE = 52 -- the castle
local DOCK = 6
local RING_RIVER = 205 -- the river around the middle
local RING_ROAD = 455
local OUTFLOWS = { 97.5, 262.5 } -- the river leaves between two districts, east and west alike
local BEACHES = { 51.5, 74.5, 120.5, 143.5, 167, 193, 216.5, 239.5, 285.5, 308.5 } -- the ways up from the sea
local ROADS: { number } = { 0, 180 }
for _, district in DistrictConfig.List do
	table.insert(ROADS, district.Angle)
end
table.sort(ROADS)

type Look = { ground: Enum.Material, grass: Color3, flower: Color3 }
local M = Enum.Material
local rgb = Color3.fromRGB
local LOOKS: { [string]: Look } = {
	Autumn = { ground = M.LeafyGrass, grass = rgb(206, 146, 62), flower = rgb(226, 96, 44) },
	Desert = { ground = M.Sand, grass = rgb(196, 176, 96), flower = rgb(240, 120, 150) },
	Bamboo = { ground = M.Grass, grass = rgb(142, 190, 78), flower = rgb(250, 240, 170) },
	Ancient = { ground = M.Grass, grass = rgb(70, 120, 70), flower = rgb(170, 220, 200) },
	Tropic = { ground = M.Grass, grass = rgb(84, 176, 100), flower = rgb(255, 120, 80) },
	Lake = { ground = M.Grass, grass = rgb(90, 156, 110), flower = rgb(150, 180, 255) },
	Haunted = { ground = M.Mud, grass = rgb(104, 92, 122), flower = rgb(150, 100, 200) },
	Mushroom = { ground = M.Salt, grass = rgb(128, 110, 150), flower = rgb(240, 130, 190) },
	Blossom = { ground = M.Grass, grass = rgb(122, 176, 100), flower = rgb(255, 176, 208) },
	Crystal = { ground = M.Glacier, grass = rgb(150, 160, 210), flower = rgb(200, 190, 255) },
	Snow = { ground = M.Snow, grass = rgb(206, 220, 232), flower = rgb(170, 210, 255) },
	Ember = { ground = M.Basalt, grass = rgb(96, 78, 74), flower = rgb(250, 130, 50) },
}
local MEADOW: Look = { ground = M.Grass, grass = rgb(108, 160, 84), flower = rgb(255, 226, 120) }

local COLORS: { [Enum.Material]: Color3 } = {
	[M.Grass] = rgb(96, 138, 72),
	[M.LeafyGrass] = rgb(178, 118, 56),
	[M.Sand] = rgb(222, 194, 140),
	[M.Mud] = rgb(82, 74, 92),
	[M.Salt] = rgb(116, 94, 128),
	[M.Glacier] = rgb(150, 148, 196),
	[M.Snow] = rgb(228, 236, 246),
	[M.Basalt] = rgb(62, 56, 60),
	[M.Ground] = rgb(150, 118, 82),
	[M.Rock] = rgb(110, 106, 112),
	[M.Cobblestone] = rgb(146, 142, 138),
	[M.Pavement] = rgb(112, 104, 108),
}

local function smooth(a: number, b: number, x: number): number
	local t = math.clamp((x - a) / (b - a), 0, 1)
	return t * t * (3 - 2 * t)
end

local function mix(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- Degrees clockwise from north (-Z), 0-360.
local function angleOf(x: number, z: number): number
	return math.deg(math.atan2(x, -z)) % 360
end

local function turn(a: number, b: number): number -- signed difference in degrees
	return (a - b + 180) % 360 - 180
end

local function noise(x: number, z: number, size: number, seed: number): number
	return math.clamp(math.noise(x / size, z / size, seed), -1, 1)
end

local function coastAt(angle: number): number
	local a = math.rad(angle)
	local wave = 9 * math.noise(math.cos(a) * 9, math.sin(a) * 9, 3)
	return 712 + wave - 46 * (1 - smooth(5, 13, math.abs(turn(angle, 180))))
end

local function ringRiverAt(angle: number): number
	local a = math.rad(angle)
	return RING_RIVER + 12 * math.noise(math.cos(a) * 1.7, math.sin(a) * 1.7, 9)
end

local function segment(x: number, z: number, ax: number, az: number, bx: number, bz: number): number
	local dx, dz = bx - ax, bz - az
	local t = math.clamp(((x - ax) * dx + (z - az) * dz) / (dx * dx + dz * dz), 0, 1)
	return math.sqrt((x - ax - dx * t) ^ 2 + (z - az - dz * t) ^ 2)
end

local STREAM = { { 88, -462 }, { 74, -385 }, { 62, -290 }, { 46, -200 } } -- mirrored in x

-- Distance to the edge of fresh water (negative = in it).
local function riverEdge(x: number, z: number, r: number, angle: number): number
	local best = math.abs(r - ringRiverAt(angle)) - 11
	if r > RING_RIVER then
		for _, out in OUTFLOWS do
			local side = math.rad(turn(angle, out))
			if math.abs(side) < 0.5 then
				local bend = 6 * math.sin((r - RING_RIVER) / 50)
				best = math.min(best, math.abs(r * math.sin(side) + bend) - 9)
			end
		end
	end
	if z < -190 and math.abs(x) < 130 then
		for i = 1, #STREAM - 1 do
			local a, b = STREAM[i], STREAM[i + 1]
			best = math.min(best, segment(math.abs(x), z, a[1], a[2], b[1], b[2]) - 7)
		end
		best = math.min(best, math.sqrt((math.abs(x) - 88) ^ 2 + (z + 456) ^ 2) - 15)
	end
	-- The pond of the Lake district, behind its flag.
	local px, pz = DistrictConfig.Point(155, 660)
	return math.min(best, math.sqrt((x - px) ^ 2 + (z - pz) ^ 2) - 19)
end

-- Distance to the middle of the nearest road.
local function roadDistance(x: number, z: number, r: number, angle: number): number
	local best = math.huge
	if r > 60 then
		for index, road in ROADS do
			local side = turn(angle, road)
			local last = if road == 0 then 392 elseif road == 180 then 640 else 560
			if math.abs(side) < 40 and r < last then
				local bend = 0
				if road ~= 0 and road ~= 180 and r > RING_RIVER + 30 then
					bend = (if index % 2 == 0 then 11 else -11)
						* math.sin(math.clamp((r - 235) / 220, 0, 1) * math.pi * 2)
				end
				best = math.min(best, math.abs(r * math.sin(math.rad(side)) + bend))
			end
		end
	end
	if math.abs(turn(angle, 0)) > 34 then
		best = math.min(best, math.abs(r - RING_ROAD) + 0.5)
	end
	return best
end

local function nearestDistrict(angle: number): DistrictConfig.District?
	for _, district in DistrictConfig.List do
		if math.abs(turn(angle, district.Angle)) <= 11.5 then
			return district
		end
	end
	return nil
end

local function districtDistance(x: number, z: number): number
	local best = math.huge
	for _, district in DistrictConfig.List do
		local cx, cz = DistrictConfig.Point(district.Angle, DistrictConfig.Ring)
		best = math.min(best, (x - cx) ^ 2 + (z - cz) ^ 2)
	end
	return math.sqrt(best)
end

local function beachAt(angle: number): number
	local best = 0
	for _, beach in BEACHES do
		best = math.max(best, 1 - smooth(2.5, 5, math.abs(turn(angle, beach))))
	end
	return best
end

-- Ground height and the fresh water level there (nil = none).
local function column(x: number, z: number): (number, number?)
	local r = math.sqrt(x * x + z * z)
	local angle = angleOf(x, z)
	local coast = coastAt(angle)
	if r > coast + 40 then
		return FLOOR + 2, nil
	end
	local road = roadDistance(x, z, r, angle)
	local flat = (1 - smooth(66, 102, districtDistance(x, z)))
	flat = math.max(flat, 1 - smooth(122, 150, r), 0.75 * (1 - smooth(6, 22, road)))
	local hills = 2.5 + 4 * noise(x, z, 90, 1) + 2 * noise(x, z, 34, 2)
	local h = GROUND + math.max(hills, -1) * (1 - flat)

	-- The castle mountain.
	local north = math.sqrt((x * 0.85) ^ 2 + (z + 590) ^ 2)
	if north < 230 then
		local top = TERRACE
		local wild = math.max(smooth(-622, -665, z), smooth(98, 128, math.abs(x)))
		local ridge = 1 - math.abs(noise(x, z, 60, 5)) * 1.6
		top += wild * (18 + 46 * math.max(ridge, 0) + 8 * noise(x, z, 18, 6)) * (if z < -600
			then 1
			else 0.45)
		h = mix(top, h, smooth(125, 150, north + 7 * noise(x, z, 26, 7)))
		-- Two sheer walls for the waterfalls.
		local fall = 1 - smooth(13, 20, math.abs(math.abs(x) - 88))
		if fall > 0 and z > -520 then
			h = mix(h, if z < -474 then TERRACE else GROUND, fall)
		end
		-- The way up.
		local ramp = 1 - smooth(13, 19, math.abs(x))
		if ramp > 0 and z > -480 then
			h = mix(h, mix(TERRACE, GROUND, math.clamp((z + 471) / 78, 0, 1)), ramp)
		end
	end

	-- The dock plaza lies low.
	h = mix(h, DOCK, smooth(556, 604, z) * (1 - smooth(62, 84, math.abs(x))))

	local fresh: number? = nil
	local river = riverEdge(x, z, r, angle)
	if river < 9 and h < TERRACE - 4 and r < coast - 2 then
		local bed = RIVER - 1.5 + math.max(river, -7) * 0.8
		h = if river < 0
			then math.min(h, bed)
			else mix(math.min(h, RIVER + 1), h, smooth(0, 9, river))
		if river < 6 then
			fresh = RIVER
		end
	end
	if math.abs(math.abs(x) - 88) < 9 and z > -512 and z < -474 then
		h = TERRACE - 8
		fresh = TERRACE - 4
	end

	-- The coast: cliffs, or a beach that can be walked up.
	local inside = coast - r
	if inside < 90 then
		local beach = beachAt(angle)
		local cliff = mix(FLOOR + 2, h, smooth(-10, 4, inside))
		local shore = mix(-10, h, smooth(-34, 84, inside))
		h = mix(cliff, math.min(cliff, shore), beach)
		if inside < 3 then
			fresh = nil
		end
	end
	return h, fresh
end

local function materialAt(x: number, z: number, h: number, slope: number): Enum.Material
	local r = math.sqrt(x * x + z * z)
	local angle = angleOf(x, z)
	if h < 3 then
		return M.Sand
	end
	if math.abs(x) < 16 and z > 645 then
		return M.Ground -- under the pier: grass would grow through its boards
	end
	local coast = coastAt(angle)
	if r > coast - 70 and h < 11 and beachAt(angle) > 0.2 then
		return M.Sand
	end
	if h > 30 then
		if z > -622 and math.abs(x) < 96 and slope < 0.5 then
			return if math.sqrt(x * x + (z + 548) ^ 2) < 44 or math.abs(x) < 11
				then M.Cobblestone
				else M.Grass
		end
		return if h > 88 and slope < 1.6 then M.Snow elseif slope < 0.5 then M.Grass else M.Rock
	end
	if slope > 0.95 then
		return M.Rock
	end
	if riverEdge(x, z, r, angle) < 3 and h < RIVER + 2 then
		return M.Sand
	end
	if r < 64 then
		return if (r > 17 and r < 22)
				or (r > 38 and r < 43)
				or r > 57
			then M.Pavement
			else M.Cobblestone
	end
	if z > 590 and math.sqrt(x * x + (z - 626) ^ 2) < 36 then
		return M.Cobblestone
	end
	if roadDistance(x, z, r, angle) < 6.4 + noise(x, z, 9, 4) then
		return M.Ground
	end
	if math.sqrt(x * x + (z - 92) ^ 2) < 34 + 5 * noise(x, z, 12, 8) then
		return M.Ground -- the market
	end
	if districtDistance(x, z) < 23 + 3 * noise(x, z, 9, 4) then
		return M.Ground
	end
	local district = nearestDistrict(angle + 3 * noise(x, z, 40, 11))
	if district and r > 292 + 24 * noise(x, z, 40, 12) then
		local ground = LOOKS[district.Theme].ground
		return ground
	end
	return M.Grass
end

local function writeChunk(x0: number, z0: number)
	local n = CHUNK // VOXEL
	local heights: { { number } } = table.create(n + 2)
	local fresh: { { number } } = table.create(n + 2)
	local top = FLOOR + 4
	for ix = 0, n + 1 do
		local row, water = table.create(n + 2), table.create(n + 2)
		for iz = 0, n + 1 do
			local h, level = column(x0 + (ix - 0.5) * VOXEL, z0 + (iz - 0.5) * VOXEL)
			row[iz + 1] = h
			water[iz + 1] = level or WorldConfig.SeaLevel
			top = math.max(top, h, water[iz + 1])
		end
		heights[ix + 1] = row
		fresh[ix + 1] = water
	end
	local ny = math.ceil((top - FLOOR) / VOXEL) + 1
	local materials, occupancy = table.create(n), table.create(n)
	for ix = 1, n do
		local matX, occX = table.create(ny), table.create(ny)
		for iy = 1, ny do
			matX[iy] = table.create(n, M.Air)
			occX[iy] = table.create(n, 0)
		end
		for iz = 1, n do
			local h = heights[ix + 1][iz + 1]
			local slope = math.sqrt(
				((heights[ix + 2][iz + 1] - heights[ix][iz + 1]) / (2 * VOXEL)) ^ 2
					+ ((heights[ix + 1][iz + 2] - heights[ix + 1][iz]) / (2 * VOXEL)) ^ 2
			)
			local material = materialAt(x0 + (ix - 0.5) * VOXEL, z0 + (iz - 0.5) * VOXEL, h, slope)
			local under = if material == M.Rock or h < 3 then material else M.Rock
			for iy = 1, ny do
				local bottom = FLOOR + (iy - 1) * VOXEL
				local fill = (h - 2 - bottom) / VOXEL -- a surface is drawn 2 studs above its cells
				if fill > 0.02 or iy == 1 then
					matX[iy][iz] = if fill > 2.2 then under else material
					occX[iy][iz] = math.clamp(fill, 0.1, 1)
				elseif bottom < fresh[ix + 1][iz + 1] then
					matX[iy][iz] = M.Water
					occX[iy][iz] = 1
				end
			end
		end
		materials[ix] = matX
		occupancy[ix] = occX
	end
	workspace.Terrain:WriteVoxels(
		Region3.new(
			Vector3.new(x0, FLOOR, z0),
			Vector3.new(x0 + CHUNK, FLOOR + ny * VOXEL, z0 + CHUNK)
		),
		VOXEL,
		materials :: any,
		occupancy
	)
end

local function buildTerrain()
	local terrain = workspace.Terrain
	terrain:Clear()
	for material, color in COLORS do
		terrain:SetMaterialColor(material, color)
	end
	terrain.WaterColor = rgb(38, 128, 156)
	terrain.WaterTransparency = 0.45
	terrain.WaterReflectance = 0.35
	terrain.WaterWaveSize = 0.12
	terrain.WaterWaveSpeed = 8
	local tile = 200
	for x = -SEA_EXTENT, SEA_EXTENT - tile, tile do
		for z = -SEA_EXTENT, SEA_EXTENT - tile, tile do
			local at = Vector3.new(x + tile / 2, 0, z + tile / 2)
			terrain:FillBlock(
				CFrame.new(at + Vector3.new(0, FLOOR - 2, 0)),
				Vector3.new(tile, 4, tile),
				M.Sand
			)
			terrain:FillBlock(
				CFrame.new(at + Vector3.new(0, FLOOR / 2, 0)),
				Vector3.new(tile, -FLOOR, tile),
				M.Water
			)
		end
		task.wait()
	end
	local half = WorldConfig.Size // 2
	for x = -half - 50, half - 50, CHUNK do
		for z = -half - 50, half - 50, CHUNK do
			writeChunk(x, z)
		end
		task.wait()
	end
	if not terrain:FindFirstChildOfClass("Clouds") then
		local clouds = Instance.new("Clouds")
		clouds.Cover = 0.55
		clouds.Density = 0.6
		clouds.Color = rgb(255, 246, 232)
		clouds.Parent = terrain
	end
end

-- ---------------------------------------------------------------------------------------------------- scenery

local kit: Instance
local decor: Folder
local art: Folder
local treeCount = 0

type Options = { solid: boolean?, color: Color3?, shadow: boolean?, stretch: Vector3? }

local function place(name: string, frame: CFrame, scale: number, options: Options?): { BasePart }
	local settings: Options = options or {}
	local stretch = (settings.stretch or Vector3.one) * scale
	local parts: { BasePart } = {}
	for _, source in (kit :: any)[name]:GetChildren() do
		if source:IsA("BasePart") then
			local part = source:Clone()
			part.Name = name .. (if source.Name == "Main" then "" else source.Name)
			part.Size = source.Size * stretch
			part.CFrame = frame * CFrame.new(source.Position * stretch)
			part.CanCollide = settings.solid == true
			part.CanQuery = settings.solid == true
			part.CastShadow = settings.shadow ~= false
			if settings.color then
				part.Color = settings.color
			end
			part.Parent = decor
			table.insert(parts, part)
		end
	end
	return parts
end

local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Include
groundParams.FilterDescendantsInstances = { workspace.Terrain }
groundParams.IgnoreWater = true

local function ground(x: number, z: number): Vector3
	local hit = workspace:Raycast(Vector3.new(x, 300, z), Vector3.new(0, -400, 0), groundParams)
	return if hit then hit.Position else Vector3.new(x, GROUND, z)
end

-- One mesh plus an invisible trunk; ResourceService turns it into a tree that can be felled (adoptSceneryTrees).
local function tree(theme: string, x: number, z: number, scale: number, yaw: number)
	treeCount += 1
	local at = CFrame.new(ground(x, z)) * CFrame.Angles(0, yaw, 0)
	local source = (kit :: any)["Tree_" .. theme].Main :: MeshPart
	local part = source:Clone()
	part.Name = `Tree{treeCount}`
	part.Size = source.Size * scale
	part.CFrame = at * CFrame.new(source.Position * scale)
	part:SetAttribute("Template", "Tree_" .. theme)
	part.Parent = art
	local trunk = Instance.new("Part")
	trunk.Name = `Tree{treeCount}Trunk`
	trunk.Size = Vector3.new(2.6, 9, 2.6) * scale
	trunk.CFrame = at * CFrame.new(0, 4.5 * scale, 0)
	trunk.Transparency = 1
	trunk.Anchored = true
	trunk.CastShadow = false
	trunk.Parent = decor
end

-- A spot in a sector, the same for all twelve: r from the centre, side = degrees off the middle line.
type Spot = { r: number, side: number, yaw: number, scale: number }

local function free(spot: Spot, gap: number, taken: { Spot }, spacing: number): boolean
	local side = math.rad(spot.side)
	if math.abs(spot.r * math.sin(side)) < gap + 12 and spot.r < 560 then
		return false -- the road, whichever way it bends
	end
	if math.abs(spot.r - RING_ROAD) < gap + 5 then
		return false
	end
	local core = math.sqrt(
		(spot.r * math.cos(side) - DistrictConfig.Ring) ^ 2 + (spot.r * math.sin(side)) ^ 2
	)
	if core < DistrictConfig.Core + 5 + gap / 2 then
		return false
	end
	if spot.r > 625 and math.abs(spot.r * math.sin(side)) < 26 then
		return false -- the landmark
	end
	for _, other in taken do
		local dx = spot.r - other.r
		local dz = math.rad(spot.side - other.side) * spot.r
		if dx * dx + dz * dz < spacing * spacing then
			return false
		end
	end
	return true
end

local function sector(
	rng: Random,
	count: number,
	gap: number,
	spacing: number,
	low: number,
	high: number
): { Spot }
	local spots: { Spot } = {}
	for _ = 1, count * 60 do
		if #spots == count then
			break
		end
		local spot = {
			r = math.sqrt(rng:NextNumber(low * low, high * high)),
			side = rng:NextNumber(-9.5, 9.5),
			yaw = rng:NextNumber(0, math.pi * 2),
			scale = rng:NextNumber(),
		}
		if free(spot, gap, spots, spacing) then
			table.insert(spots, spot)
		end
	end
	return spots
end

local function buildDistricts(rng: Random)
	local trees = sector(rng, 38, 4, 13, 292, 690)
	local boulders = sector(rng, 6, 5, 40, 292, 680)
	local tufts = sector(rng, 80, 0, 9, 285, 690)
	local flowers = sector(rng, 16, 0, 20, 285, 690)
	local pebbles = sector(rng, 10, 0, 30, 285, 690)
	for _, district in DistrictConfig.List do
		local look = LOOKS[district.Theme]
		local function at(spot: Spot): (number, number)
			return DistrictConfig.Point(district.Angle + spot.side, spot.r)
		end
		for _, spot in trees do
			local x, z = at(spot)
			tree(district.Theme, x, z, 0.95 + 0.6 * spot.scale, spot.yaw)
		end
		for _, spot in boulders do
			local x, z = at(spot)
			place(
				"Boulder",
				CFrame.new(ground(x, z)) * CFrame.Angles(0, spot.yaw, 0),
				0.8 + 0.9 * spot.scale,
				{ solid = true }
			)
		end
		for index, spot in tufts do
			local x, z = at(spot)
			place(
				if index % 3 == 0 then "Grass" else "GrassWide",
				CFrame.new(ground(x, z)) * CFrame.Angles(0, spot.yaw, 0),
				1.1 + spot.scale,
				{ color = look.grass, shadow = false }
			)
		end
		for _, spot in flowers do
			local x, z = at(spot)
			place(
				"Flowers",
				CFrame.new(ground(x, z)) * CFrame.Angles(0, spot.yaw, 0),
				1.2 + 0.6 * spot.scale,
				{ color = look.flower, shadow = false }
			)
		end
		for _, spot in pebbles do
			local x, z = at(spot)
			place(
				"Pebbles",
				CFrame.new(ground(x, z)) * CFrame.Angles(0, spot.yaw, 0),
				1.2 + spot.scale,
				{ shadow = false }
			)
		end

		-- The base: a ring of kerb stones open towards the road, the landmark behind it, lamps at the entrance.
		local cx, cz = DistrictConfig.Point(district.Angle, DistrictConfig.Ring)
		local centre = Vector3.new(cx, GROUND, cz)
		local home = CFrame.lookAt(centre, Vector3.new(0, GROUND, 0)) -- -Z = towards the middle
		for k = 1, 23 do
			place(
				"CurbStone",
				home * CFrame.Angles(0, math.rad(k * 15), 0) * CFrame.new(0, -0.3, -62),
				1
			)
		end
		local back = home * CFrame.new(0, 0, 86)
		local foot = ground(back.X, back.Z)
		place(
			"Mark_" .. district.Theme,
			CFrame.new(
				foot.X,
				if district.Theme == "Lake" then RIVER + 0.5 else foot.Y - 0.2,
				foot.Z
			)
				* home.Rotation
				* CFrame.Angles(0, math.pi, 0),
			1.25,
			{ solid = true }
		)
		for _, side in { -1, 1 } do
			for name, spot in
				{
					LampPost = Vector3.new(11 * side, 0, -66),
					Crates = Vector3.new(44 * side, 0, -54),
				}
			do
				local where = home * CFrame.new(spot)
				place(
					name,
					CFrame.new(ground(where.X, where.Z))
						* home.Rotation
						* CFrame.Angles(0, if side < 0 then math.pi else 0, 0),
					1,
					{ solid = true }
				)
			end
		end

		-- The wilds in front of it: a ruin beside the road.
		local wx, wz = DistrictConfig.Point(district.Angle + 6, 345)
		place(
			"RuinWall",
			CFrame.new(ground(wx, wz) - Vector3.new(0, 0.4, 0))
				* home.Rotation
				* CFrame.Angles(0, 0.5, 0),
			1.1,
			{ solid = true }
		)
		local ax, az = DistrictConfig.Point(district.Angle - 5.5, 390)
		place(
			"RuinArch",
			CFrame.new(ground(ax, az) - Vector3.new(0, 0.4, 0))
				* home.Rotation
				* CFrame.Angles(0, -0.4, 0),
			0.9,
			{ solid = true }
		)
	end
end

local function radial(angle: number, r: number, y: number): CFrame -- -Z = towards the middle
	local x, z = DistrictConfig.Point(angle, r)
	return CFrame.lookAt(Vector3.new(x, y, z), Vector3.new(0, y, 0))
end

local function buildMiddle(rng: Random)
	for index, road in ROADS do
		local following = ROADS[index % #ROADS + 1]
		local middle = road + ((following - road) % 360) / 2
		place(
			if index % 2 == 0 then "PillarTall" else "PillarBroken",
			radial(middle, 72, GROUND),
			1.1,
			{ solid = true }
		)
		if index % 2 == 0 then
			place("RuinWall", radial(middle, 104, GROUND - 0.3), 0.9, { solid = true })
		end
		place("Bridge", radial(road, ringRiverAt(road), GROUND + 0.1), 1, { solid = true })
	end
	for _, out in OUTFLOWS do
		local bend = math.deg(6 * math.sin((RING_ROAD - RING_RIVER) / 50) / RING_ROAD)
		place(
			"Bridge",
			radial(out - bend, RING_ROAD, GROUND + 0.1) * CFrame.Angles(0, math.pi / 2, 0),
			1,
			{ solid = true }
		)
		-- Over the cliff into the sea.
		local coast = coastAt(out)
		local shift = math.deg(6 * math.sin((coast - RING_RIVER) / 50) / coast)
		place(
			"Waterfall",
			radial(out - shift, coast - 4, -1),
			1,
			{ stretch = Vector3.new(0.9, 0.56, 1), shadow = false }
		)
	end

	-- Market = the shop placeholder.
	local function market(name: string, x: number, z: number, yaw: number)
		place(
			name,
			CFrame.new(ground(x, z)) * CFrame.Angles(0, math.rad(yaw), 0),
			1.15,
			{ solid = true }
		)
	end
	market("StallRed", -19, 92, 90)
	market("StallViolet", 19, 92, -90)
	market("Tent", -33, 104, 0)
	market("Cart", 33, 106, 20)
	market("Crates", -28, 80, 30)
	market("Crates", 29, 80, -40)
	market("LampPost", -10, 78, 90)
	market("LampPost", 10, 78, -90)
	for _, side in { -1, 1 } do
		local board = Instance.new("Part")
		board.Name = "ShopPlaceholder"
		board.Size = Vector3.new(9, 2.6, 0.4)
		board.CFrame = CFrame.new(ground(side * 13.4, 92) + Vector3.new(0, 11.4, 0))
			* CFrame.Angles(0, math.rad(side * 90), 0)
		board.Color = rgb(84, 56, 38)
		board.Material = M.Wood
		board.Anchored = true
		board.CanCollide = false
		board.CanQuery = false
		for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
			local gui = Instance.new("SurfaceGui")
			gui.Face = face
			gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			gui.PixelsPerStud = 40
			gui.Parent = board
			local label = Instance.new("TextLabel")
			label.Size = UDim2.fromScale(1, 1)
			label.BackgroundTransparency = 1
			label.Font = Enum.Font.Merriweather
			label.TextScaled = true
			label.TextColor3 = rgb(248, 220, 150)
			label:SetAttribute("Key", "sign.shopSoon") -- client WorldText
			label.Text = "SHOP\nComing soon"
			game:GetService("CollectionService"):AddTag(label, "LobbySign")
			label.Parent = gui
		end
		board.Parent = decor
	end

	-- Meadow between the arena and the river, and just outside it.
	local function meadow(name: string, count: number, color: Color3?)
		for _ = 1, count do
			local angle, r = rng:NextNumber(0, 360), rng:NextNumber(126, 285)
			local x, z = DistrictConfig.Point(angle, r)
			if
				riverEdge(x, z, r, angle) > 5
				and roadDistance(x, z, r, angle) > 7
				and (z < 60 or r > 145)
			then
				if name == "Tree" then
					tree("Pine", x, z, rng:NextNumber(0.8, 1.2), rng:NextNumber(0, 6))
				else
					place(
						name,
						CFrame.new(ground(x, z)) * CFrame.Angles(0, rng:NextNumber(0, 6), 0),
						rng:NextNumber(1.1, 2),
						{ color = color, shadow = false }
					)
				end
			end
		end
	end
	meadow("GrassWide", 170, MEADOW.grass)
	meadow("Grass", 90, MEADOW.grass)
	meadow("Flowers", 60, MEADOW.flower)
	for k = 1, 28 do
		local angle = k * 360 / 28 + 6
		if math.abs(turn(angle, 180)) > 14 then
			local r = if k % 2 == 0 then 160 else 250
			local x, z = DistrictConfig.Point(angle, r)
			if riverEdge(x, z, r, angle) > 6 and roadDistance(x, z, r, angle) > 11 then
				tree("Pine", x, z, 0.9 + 0.1 * (k % 4), k)
			end
		end
	end
	for k = 1, 60 do
		local angle = k * 6 + 2
		local r = ringRiverAt(angle) + (if k % 2 == 0 then 12 else -12)
		local x, z = DistrictConfig.Point(angle, r)
		if roadDistance(x, z, r, angle) > 10 then
			place(
				"Reeds",
				CFrame.new(ground(x, z)) * CFrame.Angles(0, k, 0),
				rng:NextNumber(0.9, 1.4),
				{ shadow = false }
			)
		end
	end
end

local function buildNorth(rng: Random)
	local y = TERRACE - 0.2
	local solid = { solid = true }
	place("CastleGate", CFrame.new(0, y, -582), 1, solid)
	place("CastleSpire", CFrame.new(0, y, -612), 1.35, solid)
	for _, side in { -1, 1 } do
		place("CastleTower", CFrame.new(26 * side, y, -584), 1, solid)
		place("CastleWall", CFrame.new(49 * side, y, -584), 1, solid)
		place("CastleSpire", CFrame.new(72 * side, y, -588), 1, solid)
		place("LampPost", CFrame.new(ground(15 * side, -472)), 1.2, solid)
		place("LampPost", CFrame.new(ground(15 * side, -390)), 1.2, solid)
		place("Mark_Crystal", CFrame.new(ground(40 * side, -540)), 0.55, solid)
		place(
			"Waterfall",
			CFrame.new(88 * side, RIVER - 0.5, -474),
			1,
			{ stretch = Vector3.new(0.82, 1.54, 1), shadow = false }
		)
		for k = 0, 3 do
			place(
				`Cliff{k % 3 + 1}`,
				CFrame.new(ground((112 + k * 9) * side, -470 - k * 26) - Vector3.new(0, 5, 0))
					* CFrame.Angles(0, k * 1.7, 0),
				1.3 + 0.2 * k,
				solid
			)
		end
	end
	-- Two flights of steps on the ramp (36 studs down over 78).
	for k = 0, 1 do
		place(
			"Stairs",
			CFrame.new(0, TERRACE + 0.3 - 18 * k, -470 + 39 * k),
			1,
			{ solid = true, stretch = Vector3.new(1, 18 / 14, 39 / 28) }
		)
	end
	local planted = 0
	for _ = 1, 900 do
		if planted == 64 then
			break
		end
		local x, z = rng:NextNumber(-190, 190), rng:NextNumber(-690, -300)
		local r = math.sqrt(x * x + z * z)
		local h, fresh = column(x, z)
		local steep = math.abs(column(x + 4, z) - h) + math.abs(column(x, z + 4) - h)
		if
			fresh == nil
			and steep < 5
			and h > GROUND - 2
			and not (math.abs(x) < 98 and z < -462)
			and math.abs(x) > 24
			and math.abs(turn(angleOf(x, z), 0)) < 25
			and riverEdge(x, z, r, angleOf(x, z)) > 6
		then
			planted += 1
			tree("Pine", x, z, rng:NextNumber(0.85, 1.35), rng:NextNumber(0, 6))
		end
	end
end

local function buildCoast(rng: Random)
	-- Woods on both sides of the road to the dock, mirrored: neither neighbour has more.
	for _ = 1, 26 do
		local r, side = rng:NextNumber(300, 560), rng:NextNumber(3.5, 11)
		local yaw, scale = rng:NextNumber(0, 6), rng:NextNumber(0.9, 1.4)
		if r * math.sin(math.rad(side)) > 15 and math.abs(r - RING_ROAD) > 11 then
			for _, sign in { -1, 1 } do
				local x, z = DistrictConfig.Point(180 + side * sign, r)
				tree("Pine", x, z, scale, yaw)
			end
		end
	end
	place(
		"Pier",
		CFrame.new(0, DOCK + 0.2, 654),
		1,
		{ solid = true, stretch = Vector3.new(1, 1, 0.83) }
	)
	for _, side in { -1, 1 } do
		place("LampPost", CFrame.new(ground(12 * side, 648)), 1.1, { solid = true })
		place(
			"Crates",
			CFrame.new(ground(27 * side, 632)) * CFrame.Angles(0, side, 0),
			1.2,
			{ solid = true }
		)
		place("Tent", CFrame.new(ground(34 * side, 604)), 1.2, { solid = true })
	end
	for k = 0, 59 do
		local angle = k * 6 + rng:NextNumber(-1, 1)
		local skip = beachAt(angle) > 0.1 or math.abs(turn(angle, 180)) < 14
		for _, out in OUTFLOWS do
			skip = skip or math.abs(turn(angle, out)) < 3.4
		end
		if not skip then
			local x, z = DistrictConfig.Point(angle, coastAt(angle) - 1)
			place(
				`Cliff{k % 3 + 1}`,
				CFrame.new(x, -3, z) * CFrame.Angles(0, rng:NextNumber(0, 6), 0),
				rng:NextNumber(1.1, 1.5),
				{ solid = true }
			)
		end
		if k % 2 == 0 and math.abs(turn(angle, 180)) > 16 then
			local x, z = DistrictConfig.Point(angle, rng:NextNumber(765, 860))
			place(
				"SeaRock",
				CFrame.new(x, -4, z) * CFrame.Angles(0, rng:NextNumber(0, 6), 0),
				rng:NextNumber(0.8, 1.9),
				{ solid = true }
			)
		end
	end
end

local IslandBuilder = {}

IslandBuilder.column = column

local function keepOld(world: Instance)
	if ServerStorage:FindFirstChild("OldIsland") then
		return
	end
	local store = Instance.new("Folder")
	store.Name = "OldIsland"
	local old = world:FindFirstChild(WorldConfig.IslandId)
	if old then
		old.Parent = store
	end
	local terrain = workspace.Terrain
	local copy = terrain:CopyRegion(terrain.MaxExtents)
	copy.Name = "Terrain"
	copy.Parent = store
	for material in COLORS do
		store:SetAttribute(material.Name, terrain:GetMaterialColor(material))
	end
	store.Parent = ServerStorage
end

-- `part` = "terrain" or "scenery" to redo only that; both by default.
function IslandBuilder.build(part: string?): string
	assert(not RunService:IsRunning(), "IslandBuilder runs in edit mode only")
	local world = workspace:FindFirstChild("World") :: Instance
	keepOld(world)
	if part ~= "scenery" then
		buildTerrain()
	end
	if part == "terrain" then
		return "terrain done"
	end
	kit = ServerStorage:FindFirstChild("MapKit_Island") :: Instance
	assert(kit, "run PropMeshBuilder.installKit() first")
	local last = world:FindFirstChild(WorldConfig.IslandId)
	if last then
		last:Destroy()
	end
	local island = Instance.new("Folder")
	island.Name = WorldConfig.IslandId
	island:SetAttribute("IslandId", WorldConfig.IslandId)
	decor = Instance.new("Folder")
	decor.Name = "Decor"
	decor.Parent = island
	art = Instance.new("Folder")
	art.Name = "DecorArt"
	art.Parent = island
	treeCount = 0
	local rng = Random.new(20261223)
	buildDistricts(rng)
	task.wait()
	buildMiddle(rng)
	buildNorth(rng)
	buildCoast(rng)
	task.wait()
	island.Parent = world
	return `{treeCount} trees, {#decor:GetChildren()} parts. Save the place (Ctrl+S).`
end

return IslandBuilder
