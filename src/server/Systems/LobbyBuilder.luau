--!strict
-- LobbyBuilder: creates the separate pre-game lobby (WorldConfig.Lobby): a 180x180 walled platform
-- far from the island with the only SpawnLocation (tag `LobbySpawn`) players use before a session.
-- The spawn pad (16x16) sits on the south edge (z+74) facing the plaza; the Gathering Point box
-- (34x34) sits in the north court (z-58). Station sensor parts keep their config offsets/yaws,
-- tags and prompts. The Guild Plaza map (Workspace/Map_guild-plaza, saved in the place file)
-- dresses the platform and carries the physical station signboards; buildDecor (below) is only the
-- old graybox fallback used while that map is absent. No floating station name GUIs are created here
-- (legacy ones are removed on ensure). The leaderboard is NOT a station panel: a stepped stone
-- wall relic (ensureLeaderboardMonument, in the old north-east stall pocket and facing the
-- market square) carries the boards listed in GameConfig.Leaderboard.MonumentBoards;
-- LeaderboardService only writes the rows into it.
-- Safe to call repeatedly: it reuses an existing lobby. SpawnService calls it at server start
-- as a fallback; WorldBuilder.buildLobby() calls it in edit mode so the lobby is saved in the
-- place file. Any LobbySpawn left over from the old in-world lobby is removed (edit mode) or
-- disabled (running game), otherwise players would still spawn on the island.
-- The platform also holds the Gathering Point box (tag `LobbyZone`): the client opens the lobby
-- GUI only while the player stands inside it. GetExitCFrame is where the server puts a player
-- who closes the GUI or leaves their group.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local LeaderboardConfig = require(ReplicatedStorage.Shared.LeaderboardConfig)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)

local LOBBY_RADIUS = 200 -- a LobbySpawn farther than this from the lobby centre is a stray

local LobbyBuilder = {}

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

local function newPart(name: string, size: Vector3, cframe: CFrame, parent: Instance): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cframe
	part.Anchored = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

local function lobbyFolder(): Folder
	local world = getOrCreateFolder(workspace, "World")
	return getOrCreateFolder(world, "Lobby")
end

-- Centre of the zone box (it stands on the platform surface).
local function zoneCenter(): Vector3
	local config = WorldConfig.Lobby
	return config.Center + config.ZoneOffset + Vector3.new(0, config.ZoneSize.Y / 2, 0)
end

local function findZone(): BasePart?
	local center = WorldConfig.Lobby.Center
	for _, instance in CollectionService:GetTagged("LobbyZone") do
		if instance:IsA("BasePart") and (instance.Position - center).Magnitude <= LOBBY_RADIUS then
			return instance
		end
	end
	return nil
end

-- Re-syncs (or creates) the Gathering Point box, its floor plate and sign from the config.
local function ensureZone(folder: Folder)
	local config = WorldConfig.Lobby
	local size = config.ZoneSize
	local centerCFrame = CFrame.new(zoneCenter())
	local zone = findZone()
	if zone then
		zone.Size = size
		zone.CFrame = centerCFrame
	else
		zone = newPart("LobbyZone", size, centerCFrame, folder)
		zone.Material = Enum.Material.Neon
		zone.Color = Color3.fromRGB(70, 130, 220)
		zone.Transparency = 0.85
		zone.CanCollide = false
		zone.CanTouch = false
		zone.CanQuery = false
		CollectionService:AddTag(zone, "LobbyZone")

		-- "Gathering Point" is the same in every language, so the sign needs no localization.
		local sign = Instance.new("BillboardGui")
		sign.Name = "Sign"
		sign.Adornee = zone
		sign.Size = UDim2.fromOffset(260, 44)
		sign.StudsOffsetWorldSpace = Vector3.new(0, size.Y / 2 + 3, 0)
		sign.AlwaysOnTop = true
		sign.MaxDistance = 250
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Text = "Gathering Point"
		label.TextScaled = true
		label.Font = Enum.Font.GothamBold
		label.TextColor3 = Color3.fromRGB(235, 238, 245)
		label.TextStrokeTransparency = 0.5
		label.Parent = sign
		sign.Parent = zone
	end

	local floorCframe = CFrame.new(config.Center + config.ZoneOffset + Vector3.new(0, 0.1, 0))
	local floorSize = Vector3.new(size.X, 0.2, size.Z)
	local floorPlate = folder:FindFirstChild("LobbyZoneFloor")
	if floorPlate and floorPlate:IsA("BasePart") then
		floorPlate.Size = floorSize
		floorPlate.CFrame = floorCframe
	else
		floorPlate = newPart("LobbyZoneFloor", floorSize, floorCframe, folder)
		floorPlate.CanCollide = false
		floorPlate.CanTouch = false
		floorPlate.CanQuery = false
	end
	floorPlate.Material = Enum.Material.Neon
	floorPlate.Color = Color3.fromRGB(64, 118, 208)
	floorPlate.Transparency = 0.5
end

-- Phase 2 Bab 9: one docking part per station under Lobby/Stations (reused when it exists, so it is safe to run
-- again). The part carries the tag `LobbyStation` and the attributes StationId / Milestone. Only the Mission Board
-- (L5) has a ProximityPrompt so far: the client opens the matching panel when it is triggered.
-- Visual restyle of each station sensor part (size/position/prompts unchanged; buildDecor
-- frames each part as its fantasy prop).
local STATION_STYLE: { [string]: { Material: Enum.Material, Color: Color3 } } = {
	MissionBoard = { Material = Enum.Material.WoodPlanks, Color = Color3.fromRGB(122, 84, 50) },
	Locker = { Material = Enum.Material.Wood, Color = Color3.fromRGB(140, 102, 64) },
	ShopKiosk = { Material = Enum.Material.WoodPlanks, Color = Color3.fromRGB(150, 108, 68) },
	TutorialPortal = { Material = Enum.Material.Slate, Color = Color3.fromRGB(96, 92, 120) },
	ClassStation = { Material = Enum.Material.Wood, Color = Color3.fromRGB(140, 76, 58) },
}

local LIVE_STATIONS: { [string]: string } = {
	MissionBoard = "Buka misi",
	ClassStation = "Pilih class",
	Locker = "Buka locker",
	ShopKiosk = "Buka shop",
	TutorialPortal = "Buka panduan",
}

local function ensureStations(folder: Folder)
	local config = WorldConfig.Lobby
	local stations = getOrCreateFolder(folder, "Stations")
	local valid: { [string]: boolean } = {}
	for _, spec in config.Stations do
		valid[spec.Id] = true
		local yaw = spec.Yaw or 0
		local stationCFrame = CFrame.new(config.Center + spec.Offset + Vector3.new(0, 3, 0))
			* CFrame.Angles(0, math.rad(yaw), 0)
		local found = stations:FindFirstChild(spec.Id)
		local part: Part
		if found and found:IsA("Part") then
			part = found
			part.Size = Vector3.new(8, 6, 2)
			part.CFrame = stationCFrame
		else
			local created = newPart(spec.Id, Vector3.new(8, 6, 2), stationCFrame, stations)
			created.Material = Enum.Material.SmoothPlastic
			created.Color = Color3.fromRGB(44, 50, 64)
			created.CanQuery = true
			part = created
		end
		-- The station name is painted on the physical signboard in the make-map asset
		-- (maps/guild-plaza/build.luau), so remove the old floating BillboardGui label when a
		-- place built before that restyle is re-ensured.
		local legacySign = part:FindFirstChild("Sign")
		if legacySign and legacySign:IsA("BillboardGui") then
			legacySign:Destroy()
		end
		local style = STATION_STYLE[spec.Id]
		if style then
			part.Material = style.Material
			part.Color = style.Color
		end
		part:SetAttribute("StationId", spec.Id)
		part:SetAttribute("Milestone", spec.Milestone)
		CollectionService:AddTag(part, "LobbyStation")
		local action = LIVE_STATIONS[spec.Id]
		if action and not part:FindFirstChildOfClass("ProximityPrompt") then
			local prompt = Instance.new("ProximityPrompt")
			prompt.ActionText = action
			prompt.ObjectText = spec.Name
			prompt.HoldDuration = 0
			prompt.MaxActivationDistance = 12
			prompt.RequiresLineOfSight = false
			prompt.Parent = part
		end
	end
	-- Remove station parts that are no longer in the config (the retired LeaderboardWall stall;
	-- the leaderboard now lives on the stone monument, so its saved part and prompt must go).
	for _, child in stations:GetChildren() do
		if child:IsA("BasePart") and not valid[child.Name] then
			child:Destroy()
		end
	end
end

-- Removes (edit mode) or disables (running game) spawns outside the lobby.
local function retireStraySpawns(center: Vector3)
	for _, instance in CollectionService:GetTagged("LobbySpawn") do
		if
			instance:IsA("SpawnLocation")
			and (instance.Position - center).Magnitude > LOBBY_RADIUS
		then
			if RunService:IsRunning() then
				instance.Enabled = false
			else
				instance:Destroy()
			end
		end
	end
end

local function findLobbySpawn(center: Vector3): SpawnLocation?
	for _, instance in CollectionService:GetTagged("LobbySpawn") do
		if
			instance:IsA("SpawnLocation")
			and instance.Enabled
			and (instance.Position - center).Magnitude <= LOBBY_RADIUS
		then
			return instance
		end
	end
	return nil
end

-- Decorative plaza dressing (visual only): a guild-hub square built from plain parts in
-- Lobby/Decor. Positions are offsets from WorldConfig.Lobby.Center (platform surface y=0,
-- north = -Z). Nothing here carries tags or prompts, decor cannot be queried by raycasts,
-- and the functional layout (spawn pad south, Gathering Point box north, station row at
-- z+30) is unchanged. ensureDecor rebuilds it from scratch in edit mode so a restyle is one
-- WorldBuilder.buildLobby() away; at runtime it builds once per server.

local decorBuiltAtRuntime = false

type DecorOpts = {
	Collide: boolean?,
	Transparency: number?,
	Shape: Enum.PartType?,
	Shadow: boolean?,
}

local function styleDecorPart(
	part: BasePart,
	material: Enum.Material,
	color: Color3,
	opts: DecorOpts?
)
	part.Material = material
	part.Color = color
	part.Anchored = true
	part.CanTouch = false
	part.CanQuery = false
	if opts then
		if opts.Collide ~= nil then
			part.CanCollide = opts.Collide == true
		end
		if opts.Transparency ~= nil then
			part.Transparency = opts.Transparency
		end
		if opts.Shadow == false then
			part.CastShadow = false
		end
	end
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
end

local function decorPart(
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	material: Enum.Material,
	color: Color3,
	opts: DecorOpts?
): Part
	local part = Instance.new("Part")
	part.Name = name
	if opts and opts.Shape then
		part.Shape = opts.Shape
	end
	part.Size = size
	part.CFrame = cframe
	styleDecorPart(part, material, color, opts)
	part.Parent = parent
	return part
end

local function decorWedge(
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	material: Enum.Material,
	color: Color3,
	opts: DecorOpts?
): WedgePart
	local part = Instance.new("WedgePart")
	part.Name = name
	part.Size = size
	part.CFrame = cframe
	styleDecorPart(part, material, color, opts)
	part.Parent = parent
	return part
end

local function decorCylinder(
	parent: Instance,
	name: string,
	height: number,
	radius: number,
	cframe: CFrame,
	material: Enum.Material,
	color: Color3,
	opts: DecorOpts?
): Part
	local merged: DecorOpts = { Shape = Enum.PartType.Cylinder }
	if opts then
		merged.Collide = opts.Collide
		merged.Transparency = opts.Transparency
		merged.Shadow = opts.Shadow
	end
	return decorPart(
		parent,
		name,
		Vector3.new(height, radius * 2, radius * 2),
		cframe,
		material,
		color,
		merged
	)
end

local function decorBall(
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	material: Enum.Material,
	color: Color3,
	opts: DecorOpts?
): Part
	local merged: DecorOpts = { Shape = Enum.PartType.Ball }
	if opts then
		merged.Collide = opts.Collide
		merged.Transparency = opts.Transparency
		merged.Shadow = opts.Shadow
	end
	return decorPart(parent, name, size, cframe, material, color, merged)
end

local function addPointLight(parent: Instance, color: Color3, range: number, brightness: number)
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = range
	light.Brightness = brightness
	light.Parent = parent
end

local function buildDecor(folder: Folder)
	local config = WorldConfig.Lobby
	local center = config.Center
	local decor = getOrCreateFolder(folder, "Decor")
	for _, child in decor:GetChildren() do
		child:Destroy()
	end

	local rng = Random.new(20261216)
	local MAT = Enum.Material
	local function rgb(r: number, g: number, b: number): Color3
		return Color3.fromRGB(r, g, b)
	end
	local COL = {
		grass = rgb(110, 168, 88),
		grassDark = rgb(84, 134, 68),
		cobble = rgb(160, 152, 142),
		cobbleLight = rgb(184, 178, 168),
		stone = rgb(122, 124, 132),
		stoneDark = rgb(86, 88, 96),
		stoneLight = rgb(164, 166, 172),
		rock = rgb(120, 122, 128),
		woodDark = rgb(92, 62, 38),
		wood = rgb(132, 92, 54),
		woodLight = rgb(168, 128, 84),
		plaster = rgb(234, 218, 184),
		roof = rgb(122, 74, 52),
		canvas = rgb(230, 208, 168),
		water = rgb(110, 185, 235),
		crystal = rgb(95, 215, 255),
		amber = rgb(255, 186, 92),
		pine = rgb(44, 84, 48),
		pineDark = rgb(33, 66, 39),
		leaf = rgb(92, 148, 66),
		leafDark = rgb(66, 118, 52),
		trunk = rgb(104, 72, 44),
		bannerRed = rgb(168, 44, 44),
		bannerBlue = rgb(52, 84, 168),
		bannerViolet = rgb(132, 92, 214),
		paper = rgb(242, 232, 206),
		metalDark = rgb(64, 66, 74),
		metal = rgb(150, 154, 164),
		fire = rgb(255, 132, 40),
		smoke = rgb(200, 200, 205),
		mat1 = rgb(154, 72, 62),
	}

	local function at(x: number, y: number, z: number): CFrame
		return CFrame.new(center + Vector3.new(x, y, z))
	end
	local function stand(cf: CFrame): CFrame
		return cf * CFrame.Angles(0, 0, math.pi / 2)
	end
	local function box(
		name: string,
		sx: number,
		sy: number,
		sz: number,
		cf: CFrame,
		mat: Enum.Material,
		col: Color3,
		opts: DecorOpts?
	): Part
		return decorPart(decor, name, Vector3.new(sx, sy, sz), cf, mat, col, opts)
	end
	local function cyl(
		name: string,
		h: number,
		r: number,
		cf: CFrame,
		mat: Enum.Material,
		col: Color3,
		opts: DecorOpts?
	): Part
		return decorCylinder(decor, name, h, r, cf, mat, col, opts)
	end
	local function ball(
		name: string,
		size: Vector3,
		cf: CFrame,
		mat: Enum.Material,
		col: Color3,
		opts: DecorOpts?
	): Part
		return decorBall(decor, name, size, cf, mat, col, opts)
	end
	local function wedge(
		name: string,
		sx: number,
		sy: number,
		sz: number,
		cf: CFrame,
		mat: Enum.Material,
		col: Color3,
		opts: DecorOpts?
	): WedgePart
		return decorWedge(decor, name, Vector3.new(sx, sy, sz), cf, mat, col, opts)
	end

	-- Ground layers: hilltop the platform sits on, grass top, cobble plaza, paths, aprons.
	cyl(
		"HillTop",
		7,
		102,
		stand(at(0, -5.5, 0)),
		MAT.SmoothPlastic,
		COL.grassDark,
		{ Collide = false, Shadow = false }
	)
	cyl(
		"HillCliff1",
		16,
		64,
		stand(at(0, -16, 0)),
		MAT.Slate,
		COL.rock,
		{ Collide = false, Shadow = false }
	)
	cyl(
		"HillCliff2",
		14,
		30,
		stand(at(0, -30, 0)),
		MAT.Slate,
		COL.stoneDark,
		{ Collide = false, Shadow = false }
	)
	box("GrassTop", 120, 0.5, 120, at(0, 0, 0), MAT.SmoothPlastic, COL.grass, { Collide = false })
	cyl("Plaza", 0.35, 34, stand(at(0, 0.42, 2)), MAT.Cobblestone, COL.cobble, { Collide = false })
	cyl(
		"PlazaInner",
		0.12,
		20,
		stand(at(0, 0.66, 2)),
		MAT.Cobblestone,
		COL.cobbleLight,
		{ Collide = false }
	)
	box(
		"PathNorth",
		18,
		0.35,
		38,
		at(0, 0.45, -31),
		MAT.Cobblestone,
		COL.cobbleLight,
		{ Collide = false }
	)
	box(
		"ApronStations",
		96,
		0.35,
		14,
		at(-4, 0.45, 32),
		MAT.Cobblestone,
		COL.cobble,
		{ Collide = false }
	)
	cyl(
		"ApronSpawn",
		0.35,
		12,
		stand(at(0, 0.42, 44)),
		MAT.Cobblestone,
		COL.cobbleLight,
		{ Collide = false }
	)
	box(
		"ApronGuild",
		26,
		0.35,
		22,
		at(-42, 0.42, -34),
		MAT.Cobblestone,
		COL.stone,
		{ Collide = false }
	)
	box(
		"ApronForge",
		26,
		0.35,
		22,
		at(42, 0.42, -32),
		MAT.Cobblestone,
		COL.stone,
		{ Collide = false }
	)

	-- Scattered cobble tiles on the plaza disc (seeded, avoids the fountain).
	local placed = 0
	local attempts = 0
	while placed < 60 and attempts < 500 do
		attempts += 1
		local angle = rng:NextNumber(0, math.pi * 2)
		local radius = math.sqrt(rng:NextNumber()) * 31
		local x = math.cos(angle) * radius
		local z = 2 + math.sin(angle) * radius
		if x * x + (z - 2) * (z - 2) > 13.5 * 13.5 then
			placed += 1
			local s = rng:NextNumber(1.4, 2.2)
			box(
				"Cobble" .. placed,
				s,
				0.1,
				s * rng:NextNumber(0.7, 1.2),
				at(x, 0.64, z) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0),
				MAT.Concrete,
				if placed % 3 == 0 then COL.cobbleLight else COL.cobble,
				{ Collide = false, Shadow = false }
			)
		end
	end

	-- Rune ring around the fountain.
	for i = 1, 16 do
		local a = (i - 1) / 16 * math.pi * 2
		box(
			"Rune" .. i,
			2.4,
			0.12,
			0.9,
			at(math.cos(a) * 15.5, 0.78, 2 + math.sin(a) * 15.5) * CFrame.Angles(0, -a, 0),
			MAT.Neon,
			COL.amber,
			{ Collide = false, Transparency = 0.3, Shadow = false }
		)
	end

	-- Fountain with a glowing crystal at the plaza centre.
	cyl("FountainPlinth", 1.3, 12.4, stand(at(0, 1.35, 2)), MAT.Slate, COL.stoneDark)
	for i = 1, 14 do
		local a = (i - 1) / 14 * math.pi * 2
		local px = math.cos(a) * 11.3
		local pz = 2 + math.sin(a) * 11.3
		box(
			"FountainWallSeg" .. i,
			5.6,
			1.9,
			2.2,
			CFrame.lookAt(center + Vector3.new(px, 2.9, pz), center + Vector3.new(0, 2.9, 2)),
			MAT.Slate,
			COL.stone
		)
		box(
			"FountainRimSeg" .. i,
			5.9,
			0.65,
			2.9,
			CFrame.lookAt(center + Vector3.new(px, 4.05, pz), center + Vector3.new(0, 4.05, 2)),
			MAT.Slate,
			COL.stoneLight
		)
	end
	cyl(
		"FountainWater",
		0.4,
		10.4,
		stand(at(0, 3.15, 2)),
		MAT.Glass,
		COL.water,
		{ Collide = false, Transparency = 0.3, Shadow = false }
	)
	cyl("FountainPillarBase", 1, 3, stand(at(0, 1.5, 2)), MAT.Slate, COL.stone)
	cyl("FountainPillar", 4.6, 1.9, stand(at(0, 3.4, 2)), MAT.Slate, COL.stoneDark)
	cyl("FountainBowl", 0.8, 4.2, stand(at(0, 5.9, 2)), MAT.Cobblestone, COL.stoneLight)
	cyl(
		"FountainBowlWater",
		0.25,
		3.6,
		stand(at(0, 6.3, 2)),
		MAT.Glass,
		COL.water,
		{ Collide = false, Transparency = 0.35, Shadow = false }
	)
	for i = 1, 4 do
		local a = math.rad(45 + (i - 1) * 90)
		local top = center + Vector3.new(math.cos(a) * 3.4, 6.1, 2 + math.sin(a) * 3.4)
		local bottom = center + Vector3.new(math.cos(a) * 5.2, 3.3, 2 + math.sin(a) * 5.2)
		box(
			"FountainFall" .. i,
			0.55,
			0.2,
			3.6,
			CFrame.lookAt(top, bottom),
			MAT.Glass,
			COL.water,
			{ Collide = false, Transparency = 0.45, Shadow = false }
		)
	end
	local crystalMain = box(
		"CrystalMain",
		1.4,
		6.2,
		1.4,
		at(0, 9.3, 2) * CFrame.Angles(0.1, 0.4, 0.12),
		MAT.Neon,
		COL.crystal,
		{ Collide = false }
	)
	addPointLight(crystalMain, COL.crystal, 20, 0.9)
	box(
		"CrystalLeft",
		1.1,
		3.4,
		1.1,
		at(-2, 7.6, 0.8) * CFrame.Angles(-0.15, 1.1, -0.3),
		MAT.Neon,
		COL.crystal,
		{ Collide = false, Transparency = 0.15 }
	)
	box(
		"CrystalRight",
		1.3,
		4.2,
		1.3,
		at(2.1, 7.9, -0.6) * CFrame.Angles(0.2, 0.2, 0.28),
		MAT.Neon,
		COL.crystal,
		{ Collide = false, Transparency = 0.15 }
	)
	for i = 1, 6 do
		local a = rng:NextNumber(0, math.pi * 2)
		box(
			"CrystalSpark" .. i,
			0.28,
			0.28,
			0.28,
			at(
				math.cos(a) * rng:NextNumber(2.5, 4.5),
				rng:NextNumber(6.5, 10.5),
				2 + math.sin(a) * rng:NextNumber(2.5, 4.5)
			),
			MAT.Neon,
			COL.crystal,
			{ Collide = false, Transparency = 0.25, Shadow = false }
		)
	end

	-- Portal pads inside the Gathering Point box + stone arch gate + cliff behind.
	for i, px in { -8.5, 0, 8.5 } do
		box(
			"PortalPad" .. i,
			7,
			0.3,
			15,
			at(px, 0.85, -34),
			MAT.Neon,
			COL.crystal,
			{ Collide = false, Transparency = 0.5, Shadow = false }
		)
	end
	for _, sx in { -1, 1 } do
		box("ArchBase" .. sx, 5, 2, 5, at(15.5 * sx, 1.25, -50), MAT.Slate, COL.stoneDark)
		box("ArchPillar" .. sx, 4, 13, 4, at(15.5 * sx, 8.75, -50), MAT.Slate, COL.stoneDark)
		box("ArchCapital" .. sx, 5.2, 1.6, 5.2, at(15.5 * sx, 16.05, -50), MAT.Slate, COL.stoneDark)
		box(
			"ArchBanner" .. sx,
			3,
			9,
			0.25,
			at(19.8 * sx, 12, -47.5),
			MAT.Fabric,
			if sx < 0 then COL.bannerRed else COL.bannerBlue,
			{ Collide = false }
		)
	end
	box("ArchLintel", 37, 3.4, 4.5, at(0, 18.9, -50), MAT.Slate, COL.stoneDark)
	box("ArchCornice", 39, 1.2, 5.5, at(0, 21.2, -50), MAT.Slate, COL.stoneDark)
	box(
		"ArchDiamond",
		9,
		9,
		3.5,
		at(0, 24.6, -50) * CFrame.Angles(0, 0, math.pi / 4),
		MAT.Slate,
		COL.stone
	)
	local keystone = box(
		"ArchKeystone",
		2,
		3.8,
		0.7,
		at(0, 18.9, -47.5),
		MAT.Neon,
		COL.crystal,
		{ Collide = false }
	)
	addPointLight(keystone, COL.crystal, 18, 0.9)
	for i = 1, 7 do
		cyl(
			"PortcullisBar" .. i,
			5,
			0.18,
			stand(at(-9 + (i - 1) * 3, 13.5, -49.2)),
			MAT.Metal,
			COL.metalDark,
			{ Collide = false }
		)
	end
	box(
		"PortcullisRailTop",
		19,
		0.4,
		0.3,
		at(0, 15.8, -49.2),
		MAT.Metal,
		COL.metalDark,
		{ Collide = false }
	)
	box(
		"PortcullisRailLow",
		19,
		0.4,
		0.3,
		at(0, 11.6, -49.2),
		MAT.Metal,
		COL.metalDark,
		{ Collide = false }
	)
	for i, rx in { -26, -16, -6, 6, 16, 26 } do
		local h = rng:NextNumber(19, 26)
		box(
			"CliffRock" .. i,
			11,
			h,
			9,
			at(rx, h / 2 - 1, -57)
				* CFrame.Angles(
					rng:NextNumber(-0.05, 0.05),
					rng:NextNumber(-0.2, 0.2),
					rng:NextNumber(-0.05, 0.05)
				),
			MAT.Slate,
			if i % 2 == 0 then COL.stoneDark else COL.rock,
			{ Shadow = false }
		)
		box(
			"CliffRockTop" .. i,
			rng:NextNumber(6, 9),
			rng:NextNumber(3, 5),
			7,
			at(rx + rng:NextNumber(-2, 2), h - 0.5, -57)
				* CFrame.Angles(0, rng:NextNumber(0, math.pi), 0),
			MAT.Slate,
			COL.rock,
			{ Shadow = false }
		)
	end
	for _, sx in { -1, 1 } do
		box(
			"CliffSide" .. sx,
			7,
			6,
			6,
			at(24 * sx, 2.2, -50) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0.3 * sx),
			MAT.Slate,
			COL.stoneDark,
			{ Shadow = false }
		)
	end

	-- Timber-framed house (local frame: front door on +Z local face).
	local function timberHouse(name: string, ox: number, oz: number, yaw: number)
		local base = at(ox, 0, oz) * CFrame.Angles(0, yaw, 0)
		local function L(x: number, y: number, z: number): CFrame
			return base * CFrame.new(x, y, z)
		end
		box(name .. "Foundation", 19, 1.2, 14, L(0, 0.85, 0), MAT.Slate, COL.stoneDark)
		box(name .. "Walls", 18, 10, 13, L(0, 6.45, 0), MAT.SmoothPlastic, COL.plaster)
		for _, sx in { -1, 1 } do
			for _, sz in { -1, 1 } do
				box(
					name .. "CornerPost",
					1.3,
					10,
					1.3,
					L(8.6 * sx, 6.45, 6.1 * sz),
					MAT.Wood,
					COL.woodDark
				)
			end
			box(
				name .. "BeamFrontTop",
				18.4,
				1.1,
				0.5,
				L(0, 10.6, 6.55 * sx),
				MAT.Wood,
				COL.woodDark
			)
			box(name .. "BeamFrontMid", 18.4, 1, 0.5, L(0, 2.4, 6.55 * sx), MAT.Wood, COL.woodDark)
		end
		for _, sx in { -6, 0, 6 } do
			box(
				name .. "Stud",
				1,
				8,
				0.4,
				L(sx, 6.4, 6.56),
				MAT.Wood,
				COL.woodDark,
				{ Collide = false }
			)
		end
		box(
			name .. "Door",
			3.4,
			6.4,
			0.4,
			L(0, 4.6, 6.56),
			MAT.Wood,
			COL.woodDark,
			{ Collide = false }
		)
		box(name .. "DoorStep", 4.4, 0.5, 1.8, L(0, 1.7, 7.3), MAT.Slate, COL.stone)
		for _, sx in { -5.2, 5.2 } do
			box(
				name .. "WinFrame",
				2.6,
				3,
				0.3,
				L(sx, 7.6, 6.56),
				MAT.Wood,
				COL.woodDark,
				{ Collide = false }
			)
			box(
				name .. "WinGlow",
				2,
				2.4,
				0.34,
				L(sx, 7.6, 6.6),
				MAT.Neon,
				COL.amber,
				{ Collide = false, Transparency = 0.15, Shadow = false }
			)
		end
		box(
			name .. "SideWinFrame",
			0.3,
			2.6,
			2.4,
			L(9.06, 7.4, 0),
			MAT.Wood,
			COL.woodDark,
			{ Collide = false }
		)
		box(
			name .. "SideWinGlow",
			0.34,
			2,
			1.8,
			L(9.1, 7.4, 0),
			MAT.Neon,
			COL.amber,
			{ Collide = false, Transparency = 0.15, Shadow = false }
		)
		wedge(
			name .. "RoofL",
			15.5,
			5,
			10.5,
			L(-4.6, 14, 0) * CFrame.Angles(0, math.pi / 2, 0),
			MAT.Slate,
			COL.roof
		)
		wedge(
			name .. "RoofR",
			15.5,
			5,
			10.5,
			L(4.6, 14, 0) * CFrame.Angles(0, -math.pi / 2, 0),
			MAT.Slate,
			COL.roof
		)
		for _, sz in { -6.2, 6.2 } do
			wedge(
				name .. "GableL",
				1,
				5,
				9,
				L(-4.5, 14, sz) * CFrame.Angles(0, math.pi / 2, 0),
				MAT.SmoothPlastic,
				COL.plaster
			)
			wedge(
				name .. "GableR",
				1,
				5,
				9,
				L(4.5, 14, sz) * CFrame.Angles(0, -math.pi / 2, 0),
				MAT.SmoothPlastic,
				COL.plaster
			)
		end
		box(name .. "Chimney", 2, 7, 2, L(-5.5, 17.5, -3), MAT.Slate, COL.stoneDark)
		box(name .. "ChimneyCap", 2.6, 0.8, 2.6, L(-5.5, 21.3, -3), MAT.Slate, COL.stone)
		for i = 1, 3 do
			ball(
				name .. "Smoke" .. i,
				Vector3.new(1.6 + i * 0.7, 1.6 + i * 0.7, 1.6 + i * 0.7),
				L(-5.5 + i * 0.9, 22.4 + i * 1.9, -3 - i * 0.7),
				MAT.SmoothPlastic,
				COL.smoke,
				{ Collide = false, Transparency = 0.78, Shadow = false }
			)
		end
		box(
			name .. "DoorLantern",
			0.7,
			1,
			0.7,
			L(2.6, 7.8, 6.9),
			MAT.Neon,
			COL.amber,
			{ Collide = false, Transparency = 0.15, Shadow = false }
		)
	end
	timberHouse("GuildHouse", -42, -34, 0.86)

	-- Notice board in the guild house's front yard.
	box("GuildBoardPanel", 0.5, 4.5, 7, at(-33, 3.2, -26), MAT.WoodPlanks, COL.wood)
	box(
		"GuildBoardRoof",
		2.2,
		0.3,
		8,
		at(-33, 5.9, -26) * CFrame.Angles(0, 0, -0.3),
		MAT.WoodPlanks,
		COL.woodDark
	)
	for _, px in { -3.2, 3.2 } do
		box("GuildBoardPost", 0.7, 5.4, 0.7, at(-33.2, 2.9, -26 + px), MAT.Wood, COL.woodDark)
	end
	for r = 1, 2 do
		for c = 1, 3 do
			box(
				"GuildBoardPaper",
				0.16,
				1.5,
				1.8,
				at(-32.6, 2.4 + (r - 1) * 2.1, -28.2 + (c - 1) * 2.2) * CFrame.Angles(0, 0, 0.12),
				MAT.SmoothPlastic,
				COL.paper,
				{ Collide = false }
			)
		end
	end

	-- Open forge pavilion (local frame: open front on +Z local face, yawed to face west).
	local function forge()
		local base = at(42, 0, -32) * CFrame.Angles(0, -0.89, 0)
		local function L(x: number, y: number, z: number): CFrame
			return base * CFrame.new(x, y, z)
		end
		box("ForgeSlab", 20, 0.8, 16, L(0, 0.65, 0), MAT.Slate, COL.stoneDark)
		box("ForgeBackLow", 18, 4, 1, L(0, 3.2, -6.5), MAT.Slate, COL.stone)
		box("ForgeBackUp", 18, 4, 0.8, L(0, 7.2, -6.5), MAT.WoodPlanks, COL.wood)
		for _, sx in { -1, 1 } do
			for _, sz in { -1, 1 } do
				box("ForgePost", 1.2, 9, 1.2, L(8.4 * sx, 5.75, 6 * sz), MAT.Wood, COL.woodDark)
			end
			box("ForgeSideWall", 0.8, 5, 11, L(8.6 * sx, 3.7, -1), MAT.Slate, COL.stone)
		end
		box("ForgeFrontBeam", 18, 1.2, 1, L(0, 9.6, 6), MAT.Wood, COL.woodDark)
		box(
			"ForgeRoof",
			19,
			0.7,
			13.5,
			L(0, 10.9, -0.5) * CFrame.Angles(0.18, 0, 0),
			MAT.WoodPlanks,
			COL.roof
		)
		box("ForgeChimney", 2.2, 15, 2.2, L(6.5, 8.5, -5), MAT.Slate, COL.stoneDark)
		box("ForgeChimneyCap", 2.8, 0.8, 2.8, L(6.5, 16.3, -5), MAT.Slate, COL.stone)
		for i = 1, 4 do
			ball(
				"ForgeSmoke" .. i,
				Vector3.new(1.8 + i * 0.8, 1.8 + i * 0.8, 1.8 + i * 0.8),
				L(6.5 + i * 1.1, 17.6 + i * 2, -5 - i * 0.8),
				MAT.SmoothPlastic,
				COL.smoke,
				{ Collide = false, Transparency = 0.78, Shadow = false }
			)
		end
		box("ForgeHearth", 5, 3.4, 2.4, L(-3, 2.95, -5.2), MAT.Slate, COL.stoneDark)
		local fire = box(
			"ForgeFire",
			3,
			1.8,
			0.5,
			L(-3, 2.6, -3.9),
			MAT.Neon,
			COL.fire,
			{ Collide = false, Shadow = false }
		)
		addPointLight(fire, COL.fire, 20, 2)
		box("AnvilBase", 2.4, 1.2, 1.6, L(2.5, 1.85, 0.5), MAT.Metal, COL.metalDark)
		box("AnvilWaist", 1.2, 1, 1, L(2.5, 2.95, 0.5), MAT.Metal, COL.metalDark)
		box("AnvilTop", 3.2, 0.9, 1.4, L(2.5, 3.9, 0.5), MAT.Metal, COL.metal)
		box("ForgeBenchTop", 6, 0.5, 2.4, L(5.5, 3.4, -2), MAT.WoodPlanks, COL.woodLight)
		for _, sx in { -2.4, 2.4 } do
			box("ForgeBenchLeg", 0.5, 2.2, 2, L(5.5 + sx, 2.15, -2), MAT.Wood, COL.woodDark)
		end
		for i, sx in { 5.8, 6.8, 7.8 } do
			box(
				"ForgeSword" .. i,
				0.35,
				3.4,
				0.12,
				L(sx, 3.1, 4.4) * CFrame.Angles(-0.25, 0, 0),
				MAT.Metal,
				COL.metal,
				{ Collide = false }
			)
		end
		box(
			"ForgeRackBar",
			3.4,
			0.4,
			0.4,
			L(6.8, 4.6, 4.6),
			MAT.Wood,
			COL.woodDark,
			{ Collide = false }
		)
	end
	forge()

	-- Station dressing: the tagged sensor parts keep size/position (see STATION_STYLE in
	-- ensureStations); this frames each one as its fantasy prop. Row at z+30.
	local function stationPosts(x: number)
		for _, dx in { -4.6, 4.6 } do
			for _, dz in { -1.8, 1.8 } do
				box("StationPost", 0.9, 7.6, 0.9, at(x + dx, 4.43, 30 + dz), MAT.Wood, COL.woodDark)
			end
		end
	end
	local function stationCanopy(x: number, col: Color3)
		box(
			"StationCanopyF",
			11.5,
			0.45,
			3.9,
			at(x, 8.35, 28.35) * CFrame.Angles(0.41, 0, 0),
			MAT.Fabric,
			col,
			{ Collide = false }
		)
		box(
			"StationCanopyB",
			11.5,
			0.45,
			3.9,
			at(x, 8.35, 31.65) * CFrame.Angles(-0.41, 0, 0),
			MAT.Fabric,
			col,
			{ Collide = false }
		)
		box(
			"StationRidge",
			11.7,
			0.5,
			0.8,
			at(x, 9.15, 30),
			MAT.Wood,
			COL.woodDark,
			{ Collide = false }
		)
		box(
			"StationValanceF",
			11.5,
			0.9,
			0.25,
			at(x, 7.55, 26.75),
			MAT.Wood,
			COL.woodDark,
			{ Collide = false }
		)
		box(
			"StationValanceB",
			11.5,
			0.9,
			0.25,
			at(x, 7.55, 33.25),
			MAT.Wood,
			COL.woodDark,
			{ Collide = false }
		)
	end

	-- MissionBoard: notice board with papers.
	stationPosts(-42)
	stationCanopy(-42, COL.wood)
	box(
		"MissionHeader",
		8.4,
		0.9,
		0.3,
		at(-42, 5.9, 28.8),
		MAT.Wood,
		COL.woodDark,
		{ Collide = false }
	)
	for r = 1, 2 do
		for c = 1, 3 do
			box(
				"MissionPaper",
				1.7,
				2.1,
				0.16,
				at(-42 + (c - 2) * 2.4, 2.2 + (r - 1) * 2.4, 28.85) * CFrame.Angles(0, 0, 0.1),
				MAT.SmoothPlastic,
				COL.paper,
				{ Collide = false }
			)
		end
	end
	box(
		"MissionLantern",
		0.7,
		1,
		0.7,
		at(-46.8, 6.9, 28.4),
		MAT.Neon,
		COL.amber,
		{ Collide = false, Transparency = 0.15, Shadow = false }
	)

	-- Locker: stall with bench, crates and a barrel.
	stationPosts(-14)
	stationCanopy(-14, COL.canvas)
	box("LockerBench", 5, 0.5, 1.6, at(-14, 1.6, 26.5), MAT.WoodPlanks, COL.woodLight)
	for _, dx in { -2, 2 } do
		box("LockerBenchLeg", 0.5, 1, 1.3, at(-14 + dx, 1.0, 26.5), MAT.Wood, COL.woodDark)
	end
	box("LockerCrate1", 2.2, 2.2, 2.2, at(-8.6, 1.7, 27.5), MAT.WoodPlanks, COL.wood)
	box(
		"LockerCrate2",
		1.8,
		1.8,
		1.8,
		at(-8.4, 3.7, 27.4) * CFrame.Angles(0, 0.4, 0),
		MAT.WoodPlanks,
		COL.woodLight
	)
	cyl("LockerBarrel", 2.4, 1.15, stand(at(-19.6, 1.8, 28)), MAT.Wood, COL.wood)

	-- ShopKiosk: market stall with counter, potion bottles, barrels.
	stationPosts(0)
	stationCanopy(0, COL.canvas)
	box(
		"ShopTrim",
		11.5,
		0.8,
		0.3,
		at(0, 8.9, 26.9),
		MAT.Fabric,
		COL.bannerRed,
		{ Collide = false }
	)
	box("ShopCounter", 9, 2.4, 2, at(0, 1.85, 26.6), MAT.WoodPlanks, COL.wood)
	box("ShopCounterTop", 9.6, 0.35, 2.6, at(0, 3.2, 26.6), MAT.WoodPlanks, COL.woodLight)
	local bottleCols = {
		rgb(90, 220, 130),
		rgb(170, 100, 255),
		rgb(255, 110, 180),
		rgb(90, 170, 255),
		rgb(255, 190, 90),
		rgb(255, 90, 90),
	}
	for i, bc in bottleCols do
		cyl(
			"ShopBottle" .. i,
			1.1,
			0.34,
			CFrame.new(center + Vector3.new(-3.5 + (i - 1) * 1.4, 3.95, 26.6)),
			MAT.Neon,
			bc,
			{ Collide = false, Shadow = false }
		)
	end
	box("ShopShelf", 8, 0.3, 1.2, at(0, 5, 28.6), MAT.Wood, COL.woodLight, { Collide = false })
	for i, bc in bottleCols do
		if i <= 4 then
			cyl(
				"ShopBottleShelf" .. i,
				0.9,
				0.3,
				CFrame.new(center + Vector3.new(-2.7 + (i - 1) * 1.8, 5.6, 28.6)),
				MAT.Neon,
				bc,
				{ Collide = false, Shadow = false }
			)
		end
	end
	for _, dx in { -5.9, 5.9 } do
		cyl("ShopBarrel", 2.4, 1.15, stand(at(dx, 1.85, 27)), MAT.Wood, COL.wood)
		cyl(
			"ShopBarrelBand",
			0.3,
			1.22,
			stand(at(dx, 2.4, 27)),
			MAT.Metal,
			COL.metalDark,
			{ Collide = false }
		)
	end
	for _, dx in { -3.5, 3.5 } do
		box(
			"ShopLantern",
			0.7,
			1,
			0.7,
			at(dx, 7.6, 27.2),
			MAT.Neon,
			COL.amber,
			{ Collide = false, Transparency = 0.15, Shadow = false }
		)
	end

	-- TutorialPortal: stone frame with a floating violet crystal.
	for _, dx in { -4.6, 4.6 } do
		box("TutorialPillar", 1.4, 9.5, 1.4, at(14 + dx, 5.4, 28.2), MAT.Slate, COL.stone)
	end
	box("TutorialLintel", 11, 1.4, 1.6, at(14, 10.4, 28.2), MAT.Slate, COL.stoneDark)
	local tutCrystal = box(
		"TutorialCrystal",
		1.4,
		3,
		1.4,
		at(14, 7.6, 28.2) * CFrame.Angles(0.15, 0.6, 0.1),
		MAT.Neon,
		COL.bannerViolet,
		{ Collide = false }
	)
	addPointLight(tutCrystal, COL.bannerViolet, 16, 1.2)
	box(
		"TutorialStep",
		8,
		0.4,
		3,
		at(14, 0.85, 26.4),
		MAT.Slate,
		COL.stoneLight,
		{ Collide = false }
	)

	-- ClassStation: training mat, dummy and banners.
	box("ClassMat", 10, 0.25, 6, at(28, 0.78, 26), MAT.Fabric, COL.mat1, { Collide = false })
	box("DummyPost", 0.7, 5, 0.7, at(33.5, 3.1, 27), MAT.Wood, COL.woodDark)
	box("DummyTorso", 2.2, 2.6, 0.9, at(33.5, 4.9, 27), MAT.WoodPlanks, COL.woodLight)
	ball("DummyHead", Vector3.new(1.7, 1.7, 1.7), at(33.5, 6.9, 27), MAT.WoodPlanks, COL.woodLight)
	box("DummyArms", 3.4, 0.6, 0.6, at(33.5, 5.4, 27), MAT.Wood, COL.wood)
	box(
		"DummyShield",
		1.8,
		2.4,
		0.3,
		at(33.5, 4.7, 26.2),
		MAT.WoodPlanks,
		COL.bannerBlue,
		{ Collide = false }
	)
	for _, side in { -1, 1 } do
		box(
			"ClassBannerPole",
			0.35,
			8,
			0.35,
			at(28 + 5.5 * side, 4.6, 26.8),
			MAT.Metal,
			COL.metalDark,
			{ Collide = false }
		)
		box(
			"ClassBanner",
			2.2,
			4.5,
			0.18,
			at(28 + 4.2 * side, 6.2, 26.8),
			MAT.Fabric,
			if side < 0 then COL.bannerRed else COL.bannerBlue,
			{ Collide = false }
		)
	end

	-- Station backs (seen from the spawn pad): planks, doors, signs and banners.
	box(
		"MissionBackPanel",
		8.4,
		5.5,
		0.4,
		at(-42, 3.4, 31.35),
		MAT.WoodPlanks,
		COL.wood,
		{ Collide = false }
	)
	box(
		"MissionBackPaper",
		3,
		3.6,
		0.2,
		at(-42, 3.4, 31.65),
		MAT.SmoothPlastic,
		COL.paper,
		{ Collide = false }
	)
	for _, dx in { -1.7, 1.7 } do
		box(
			"LockerDoor",
			3.2,
			5,
			0.25,
			at(-14 + dx, 3.2, 31.3),
			MAT.WoodPlanks,
			COL.woodLight,
			{ Collide = false }
		)
		box(
			"LockerHandle",
			0.35,
			0.8,
			0.3,
			at(-14 + dx * 0.35, 3.2, 31.55),
			MAT.Metal,
			COL.metalDark,
			{ Collide = false }
		)
	end
	box(
		"ShopBackSign",
		6.5,
		1.7,
		0.3,
		at(0, 6.6, 31.35),
		MAT.Wood,
		COL.woodDark,
		{ Collide = false }
	)
	box(
		"ShopBackSignTrim",
		6.5,
		0.45,
		0.34,
		at(0, 7.3, 31.35),
		MAT.Fabric,
		COL.bannerRed,
		{ Collide = false }
	)
	box(
		"TutorialBackGlow",
		7,
		0.8,
		0.25,
		at(14, 5.6, 31.2),
		MAT.Neon,
		COL.bannerViolet,
		{ Collide = false, Shadow = false }
	)
	box(
		"ClassBackBannerL",
		3.8,
		5,
		0.25,
		at(28 - 1.95, 3.4, 31.25),
		MAT.Fabric,
		COL.bannerRed,
		{ Collide = false }
	)
	box(
		"ClassBackBannerR",
		3.8,
		5,
		0.25,
		at(28 + 1.95, 3.4, 31.25),
		MAT.Fabric,
		COL.bannerBlue,
		{ Collide = false }
	)
	for _, dx in { -6.2, 6.2 } do
		box(
			"TabletFaceBack",
			2.6,
			5.4,
			0.2,
			at(-28 + dx, 4.2, 31.25),
			MAT.SmoothPlastic,
			COL.paper,
			{ Collide = false }
		)
	end

	-- Trees: pyramid-tier pines and ball-crown leafy trees.
	local function pine(
		name: string,
		x: number,
		z: number,
		groundY: number,
		s: number,
		collide: boolean
	)
		cyl(
			name .. "Trunk",
			4 * s,
			0.8 * s,
			stand(at(x, groundY + 2 * s, z)),
			MAT.Wood,
			COL.trunk,
			{ Collide = collide }
		)
		-- Pyramid tiers from four wedges each (radius, base height, tier height, all x s).
		local tiers = {
			{ 3.6, 3.2, 3.4 },
			{ 2.7, 5.4, 3 },
			{ 1.8, 7.8, 2.8 },
			{ 0.95, 10.2, 2 },
		}
		for ti, tier in tiers do
			local r = tier[1] * s
			local baseY = groundY + tier[2] * s
			local h = tier[3] * s
			local col = if ti % 2 == 0 then COL.pineDark else COL.pine
			wedge(
				name .. "T" .. ti .. "E",
				2 * r,
				h,
				r,
				at(x + r / 2, baseY + h / 2, z) * CFrame.Angles(0, -math.pi / 2, 0),
				MAT.SmoothPlastic,
				col,
				{ Collide = false }
			)
			wedge(
				name .. "T" .. ti .. "W",
				2 * r,
				h,
				r,
				at(x - r / 2, baseY + h / 2, z) * CFrame.Angles(0, math.pi / 2, 0),
				MAT.SmoothPlastic,
				col,
				{ Collide = false }
			)
			wedge(
				name .. "T" .. ti .. "S",
				2 * r,
				h,
				r,
				at(x, baseY + h / 2, z + r / 2) * CFrame.Angles(0, math.pi, 0),
				MAT.SmoothPlastic,
				col,
				{ Collide = false }
			)
			wedge(
				name .. "T" .. ti .. "N",
				2 * r,
				h,
				r,
				at(x, baseY + h / 2, z - r / 2),
				MAT.SmoothPlastic,
				col,
				{ Collide = false }
			)
		end
	end
	local function leafy(
		name: string,
		x: number,
		z: number,
		groundY: number,
		s: number,
		collide: boolean
	)
		cyl(
			name .. "Trunk",
			6.5 * s,
			0.95 * s,
			stand(at(x, groundY + 3.25 * s, z)),
			MAT.Wood,
			COL.trunk,
			{ Collide = collide }
		)
		ball(
			name .. "Crown",
			Vector3.new(9 * s, 7 * s, 9 * s),
			at(x, groundY + 8.4 * s, z),
			MAT.SmoothPlastic,
			COL.leaf,
			{ Collide = false }
		)
		ball(
			name .. "CrownL",
			Vector3.new(6.5 * s, 5 * s, 6.5 * s),
			at(x + 3.4 * s, groundY + 7 * s, z + 1 * s),
			MAT.SmoothPlastic,
			COL.leafDark,
			{ Collide = false }
		)
		ball(
			name .. "CrownT",
			Vector3.new(5.5 * s, 4.5 * s, 5.5 * s),
			at(x - 1 * s, groundY + 11 * s, z - 1 * s),
			MAT.SmoothPlastic,
			COL.leaf,
			{ Collide = false }
		)
	end
	pine("PineNW", -53, -52, 0.25, 1.15, true)
	pine("PineNE", 53, -54, 0.25, 1.0, true)
	pine("PineW", -54, 8, 0.25, 0.9, true)
	leafy("LeafySW", -52, 46, 0.25, 1.0, true)
	leafy("LeafySE", 52, 42, 0.25, 0.9, true)
	for i = 1, 10 do
		local a = (i - 1) / 10 * math.pi * 2 + rng:NextNumber(-0.15, 0.15)
		local r = rng:NextNumber(70, 90)
		local x = math.cos(a) * r
		local z = math.sin(a) * r
		if not (z < -60 and math.abs(x) < 22) then
			pine("HillPine" .. i, x, z, -2, rng:NextNumber(1.2, 1.7), false)
		end
	end
	for i = 1, 8 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(66, 92)
		local s = rng:NextNumber(3, 6)
		wedge(
			"HillRock" .. i,
			s * 2,
			s * 1.4,
			s * 1.6,
			at(math.cos(a) * r, -2 + s * 0.5, math.sin(a) * r)
				* CFrame.Angles(0, rng:NextNumber(0, math.pi), rng:NextNumber(-0.2, 0.2)),
			MAT.Slate,
			COL.rock,
			{ Collide = false, Shadow = false }
		)
	end
	for i, bp in { { -31, -21 }, { 35, -19 }, { -47, 22 }, { 45, 24 } } do
		ball(
			"Bush" .. i,
			Vector3.new(2.8, 1.8, 2.8),
			at(bp[1], 1.05, bp[2]),
			MAT.SmoothPlastic,
			COL.leafDark,
			{ Collide = false }
		)
	end

	-- Fences, benches and lanterns around the plaza.
	local fenceCount = 0
	local function fenceRun(x1: number, z1: number, x2: number, z2: number)
		fenceCount += 1
		local dx = x2 - x1
		local dz = z2 - z1
		local len = math.sqrt(dx * dx + dz * dz)
		local yaw = math.atan2(-dz, dx)
		local mx = (x1 + x2) / 2
		local mz = (z1 + z2) / 2
		box(
			"Fence" .. fenceCount .. "RailTop",
			len,
			0.45,
			0.3,
			at(mx, 2.45, mz) * CFrame.Angles(0, yaw, 0),
			MAT.Wood,
			COL.woodLight,
			{ Collide = false }
		)
		box(
			"Fence" .. fenceCount .. "RailLow",
			len,
			0.45,
			0.3,
			at(mx, 1.45, mz) * CFrame.Angles(0, yaw, 0),
			MAT.Wood,
			COL.wood,
			{ Collide = false }
		)
		local count = math.max(2, math.floor(len / 4) + 1)
		for i = 0, count - 1 do
			local t = i / (count - 1)
			box(
				"Fence" .. fenceCount .. "Post",
				0.7,
				2.9,
				0.7,
				at(x1 + dx * t, 1.7, z1 + dz * t),
				MAT.Wood,
				COL.woodDark,
				{ Collide = false }
			)
		end
	end
	fenceRun(-12, -16, -12, -30)
	fenceRun(12, -16, 12, -30)
	fenceRun(-34, -22, -34, -44)
	fenceRun(34, -18, 34, -42)

	local function bench(name: string, x: number, z: number, yaw: number)
		local b = at(x, 0.72, z) * CFrame.Angles(0, yaw, 0)
		local function L(lx: number, ly: number, lz: number): CFrame
			return b * CFrame.new(lx, ly, lz)
		end
		box(name .. "Seat", 6, 0.5, 1.9, L(0, 1.45, 0), MAT.WoodPlanks, COL.wood)
		for _, sx in { -2.4, 2.4 } do
			box(name .. "Leg", 0.6, 1.3, 1.6, L(sx, 0.65, 0), MAT.Wood, COL.woodDark)
		end
		box(
			name .. "Back",
			6,
			1.7,
			0.4,
			L(0, 2.7, -1) * CFrame.Angles(math.rad(10), 0, 0),
			MAT.WoodPlanks,
			COL.woodLight
		)
	end
	bench("BenchE", 17, 2, -math.pi / 2)
	bench("BenchW", -17, 2, math.pi / 2)
	bench("BenchNE", 13, -11, math.rad(-135))
	bench("BenchNW", -13, -11, math.rad(135))

	local function lampPost(name: string, x: number, z: number, groundY: number)
		cyl(
			name .. "Post",
			7,
			0.32,
			stand(at(x, groundY + 3.5, z)),
			MAT.Metal,
			COL.metalDark,
			{ Collide = false }
		)
		cyl(
			name .. "Base",
			0.8,
			0.7,
			stand(at(x, groundY + 0.4, z)),
			MAT.Metal,
			COL.metalDark,
			{ Collide = false }
		)
		box(
			name .. "Head",
			0.85,
			1.15,
			0.85,
			at(x, groundY + 7.3, z),
			MAT.Neon,
			COL.amber,
			{ Collide = false, Transparency = 0.1, Shadow = false }
		)
		box(
			name .. "Cap",
			1.3,
			0.3,
			1.3,
			at(x, groundY + 8.2, z),
			MAT.Metal,
			COL.metalDark,
			{ Collide = false }
		)
	end
	lampPost("Lamp1", 26, 17, 0.25)
	lampPost("Lamp2", -26, 17, 0.25)
	lampPost("Lamp3", 26, -13, 0.25)
	lampPost("Lamp4", -26, -13, 0.25)
	lampPost("Lamp5", 12, -20, 0.63)
	lampPost("Lamp6", -12, -20, 0.63)

	-- Sky backdrop: distant mountains and floating islands with waterfalls.
	local function mountain(name: string, x: number, y: number, z: number, s: number)
		box(
			name,
			s,
			s,
			s,
			at(x, y, z) * CFrame.Angles(0, 0.4, math.pi / 4),
			MAT.SmoothPlastic,
			rgb(132, 142, 158),
			{ Collide = false, Shadow = false }
		)
	end
	mountain("MountainL", -165, -34, -215, 80)
	mountain("MountainC", 15, -40, -255, 105)
	mountain("MountainR", 185, -30, -205, 70)
	local function floatingIsle(name: string, x: number, y: number, z: number, s: number)
		box(
			name .. "Cap",
			26 * s,
			3,
			20 * s,
			at(x, y, z),
			MAT.Grass,
			COL.grassDark,
			{ Collide = false, Shadow = false }
		)
		cyl(
			name .. "Rock1",
			8,
			11 * s,
			stand(at(x, y - 6, z)),
			MAT.Slate,
			COL.rock,
			{ Collide = false, Shadow = false }
		)
		cyl(
			name .. "Rock2",
			9,
			6 * s,
			stand(at(x, y - 14, z)),
			MAT.Slate,
			COL.stoneDark,
			{ Collide = false, Shadow = false }
		)
		box(
			name .. "Fall",
			3.5 * s,
			30,
			0.8,
			at(x, y - 17, z - 10 * s),
			MAT.Glass,
			COL.water,
			{ Collide = false, Transparency = 0.4, Shadow = false }
		)
		ball(
			name .. "Mist",
			Vector3.new(10 * s, 4, 10 * s),
			at(x, y - 31, z - 10 * s),
			MAT.SmoothPlastic,
			COL.smoke,
			{ Collide = false, Transparency = 0.6, Shadow = false }
		)
		local saveX, saveY, saveZ = x, y, z
		x, y, z = saveX + 4 * s, saveY + 1.5, saveZ + 2
		pine(name .. "Pine", x, z, y, 1.2 * s, false)
	end
	floatingIsle("IsleL", -72, 24, -98, 1)
	floatingIsle("IsleR", 78, 29, -92, 0.8)
end

local function ensureDecor(folder: Folder)
	-- The make-map lobby (maps/guild-plaza, Workspace/Map_guild-plaza) replaces the graybox decor:
	-- while the map exists, do not rebuild it (the graybox is stashed in ServerStorage.MapStash).
	if workspace:FindFirstChild("Map_guild-plaza") then
		return
	end
	if RunService:IsRunning() and decorBuiltAtRuntime then
		return
	end
	decorBuiltAtRuntime = true
	buildDecor(folder)
end

-- Leaderboard monument (the "Papan Legenda"): a stepped stone wall relic standing in the
-- north-east pocket where the old LeaderboardWall stall used to be, set back from the market
-- square and turned to face the fountain. Its world footprint is compact (WorldConfig
-- LeaderboardMonument.Scale) so it stays clear of the north avenue, the market disc and the
-- Shop. Carries one permanent board for each category listed in
-- GameConfig.Leaderboard.MonumentBoards (3-5 boards; more would make the text too small).
-- Each board is a dark slate panel (tag `LeaderboardBoard`, attribute BoardId) in a stone frame
-- with gold trim, carrying a SurfaceGui skeleton (Title / Hint / Row1..RowN Rank+Name+Value /
-- Footer) whose TEXT is owned by LeaderboardService; this builder owns the geometry so the
-- monument can be built once in edit mode (WorldBuilder.buildLobby) and saved into the place.
-- At runtime small map props whose pivots fall inside the terrace or the viewing apron in front
-- are hidden (small prop models only), so the relic never grows through a bush if the saved map
-- predates a rebuild; in edit mode nothing is hidden.

local keptParts: { [string]: boolean } = {}

local function monoPart(
	folder: Folder,
	name: string,
	size: Vector3,
	cframe: CFrame,
	material: Enum.Material,
	color: Color3,
	opts: DecorOpts?
): Part
	keptParts[name] = true
	local found = folder:FindFirstChild(name)
	if found and found:IsA("Part") then
		found.Size = size
		found.CFrame = cframe
		styleDecorPart(found, material, color, opts)
		return found
	end
	local part = newPart(name, size, cframe, folder)
	styleDecorPart(part, material, color, opts)
	return part
end

local function UIKitSizeConstraint(label: TextLabel, maxText: number)
	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MaxTextSize = maxText
	constraint.MinTextSize = 8
	constraint.Parent = label
end

local function buildBoardGui(
	panel: BasePart,
	def: LeaderboardConfig.Board,
	rows: number,
	pixelsPerStud: number
)
	local existing = panel:FindFirstChild("Board")
	if existing and existing:IsA("SurfaceGui") then
		existing.PixelsPerStud = pixelsPerStud
		return
	end
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Board"
	gui.Face = Enum.NormalId.Right -- boards face local +X, turned toward the fountain by the part CFrame
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = pixelsPerStud
	gui.LightInfluence = 0
	gui.Adornee = panel

	local background = Instance.new("Frame")
	background.Name = "Background"
	background.Size = UDim2.fromScale(1, 1)
	background.BackgroundColor3 = Color3.fromRGB(18, 24, 33)
	background.BorderSizePixel = 0
	background.Parent = gui

	local function textLabel(
		name: string,
		text: string,
		position: UDim2,
		size: UDim2,
		font: Enum.Font,
		color: Color3,
		align: Enum.TextXAlignment,
		maxText: number
	): TextLabel
		local label = Instance.new("TextLabel")
		label.Name = name
		label.BackgroundTransparency = 1
		label.Position = position
		label.Size = size
		label.Font = font
		label.TextScaled = true
		label.TextColor3 = color
		label.TextXAlignment = align
		label.TextYAlignment = Enum.TextYAlignment.Center
		label.Text = text
		UIKitSizeConstraint(label, maxText)
		label.Parent = background
		return label
	end

	textLabel(
		"Title",
		def.Title,
		UDim2.fromScale(0.03, 0.012),
		UDim2.fromScale(0.94, 0.07),
		Enum.Font.Garamond,
		Color3.fromRGB(245, 220, 164),
		Enum.TextXAlignment.Center,
		30
	)
	textLabel(
		"Hint",
		def.Hint,
		UDim2.fromScale(0.03, 0.082),
		UDim2.fromScale(0.94, 0.038),
		Enum.Font.Gotham,
		Color3.fromRGB(150, 164, 170),
		Enum.TextXAlignment.Center,
		15
	)
	local divider = Instance.new("Frame")
	divider.Name = "Divider"
	divider.Position = UDim2.fromScale(0.06, 0.128)
	divider.Size = UDim2.fromScale(0.88, 0.006)
	divider.BackgroundColor3 = Color3.fromRGB(196, 159, 92)
	divider.BackgroundTransparency = 0.35
	divider.BorderSizePixel = 0
	divider.Parent = background

	local top = 0.142
	local rowHeight = 0.8 / rows
	for index = 1, rows do
		local y = top + (index - 1) * rowHeight
		if index % 2 == 0 then
			local stripe = Instance.new("Frame")
			stripe.Name = "RowBg" .. index
			stripe.Position = UDim2.fromScale(0.035, y + 0.004)
			stripe.Size = UDim2.fromScale(0.93, rowHeight - 0.008)
			stripe.BackgroundColor3 = Color3.fromRGB(235, 238, 245)
			stripe.BackgroundTransparency = 0.93
			stripe.BorderSizePixel = 0
			stripe.Parent = background
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0, 6)
			corner.Parent = stripe
		end
		textLabel(
			"Row" .. index .. "Rank",
			"",
			UDim2.fromScale(0.045, y),
			UDim2.fromScale(0.11, rowHeight),
			Enum.Font.GothamBold,
			Color3.fromRGB(150, 164, 170),
			Enum.TextXAlignment.Center,
			20
		)
		local rowName = textLabel(
			"Row" .. index .. "Name",
			if index == 1 then "Memuat..." else "",
			UDim2.fromScale(0.165, y),
			UDim2.fromScale(0.55, rowHeight),
			Enum.Font.Gotham,
			Color3.fromRGB(238, 231, 214),
			Enum.TextXAlignment.Left,
			21
		)
		rowName.TextTruncate = Enum.TextTruncate.AtEnd
		textLabel(
			"Row" .. index .. "Value",
			"",
			UDim2.fromScale(0.73, y),
			UDim2.fromScale(0.225, rowHeight),
			Enum.Font.GothamBold,
			Color3.fromRGB(245, 220, 164),
			Enum.TextXAlignment.Right,
			20
		)
	end
	textLabel(
		"Footer",
		"Memuat...",
		UDim2.fromScale(0.03, 0.95),
		UDim2.fromScale(0.94, 0.04),
		Enum.Font.Gotham,
		Color3.fromRGB(150, 164, 170),
		Enum.TextXAlignment.Center,
		14
	)
	gui.Parent = panel
end

local function hideClashingProps(anchorCF: CFrame, scale: number, length: number)
	-- Runtime only (see the section comment): hide small prop models of the saved map whose pivot
	-- falls inside the rotated terrace footprint or its front viewing apron, never a whole
	-- building (those are far bigger than 16 studs).
	if not RunService:IsRunning() then
		return
	end
	local map = workspace:FindFirstChild("Map_guild-plaza")
	if not map then
		return
	end
	-- Local X runs from behind the wall (-8) to the front apron (+20), Z along the wall.
	local minX, maxX = -9 * scale, 20 * scale
	local maxZ = length / 2 + 5 * scale
	for _, descendant in map:GetDescendants() do
		if descendant:IsA("Model") then
			local localPos = anchorCF:PointToObjectSpace(descendant:GetPivot().Position)
			if localPos.X >= minX and localPos.X <= maxX and math.abs(localPos.Z) <= maxZ then
				local _, size = descendant:GetBoundingBox()
				if size.X <= 16 and size.Z <= 16 then
					for _, part in descendant:GetDescendants() do
						if part:IsA("BasePart") then
							part.Transparency = 1
							part.CanCollide = false
							part.CanQuery = false
						elseif part:IsA("PointLight") then
							part.Enabled = false
						end
					end
				end
			end
		end
	end
end

local function ensureLeaderboardMonument(folder: Folder)
	local config = WorldConfig.Lobby
	local mono = config.LeaderboardMonument
	local centre = config.Center + mono.Offset
	local boards: { LeaderboardConfig.Board } = {}
	for _, boardId in GameConfig.Leaderboard.MonumentBoards do
		local def = LeaderboardConfig.ById[boardId]
		if def then
			table.insert(boards, def)
		else
			warn(`[LobbyBuilder] unknown leaderboard id in MonumentBoards: {boardId}`)
		end
	end
	if #boards == 0 then
		table.insert(boards, LeaderboardConfig.Boards[1])
	end
	local anchor = centre
	local lookX = config.Center.X + mono.LookAt.X
	local lookZ = config.Center.Z + mono.LookAt.Z
	local yaw = math.atan2(-(lookZ - anchor.Z), lookX - anchor.X) -- local +X faces LookAt
	local scale = mono.Scale
	local anchorCF = CFrame.new(anchor.X, anchor.Y, anchor.Z) * CFrame.Angles(0, yaw, 0)
	local count = #boards
	local boardWidth = mono.BoardWidth
	local boardHeight = mono.BoardHeight
	local gap = mono.BoardGap
	local length = count * boardWidth + (count - 1) * gap
	local baseY = 1.5 -- top of the third plinth step

	local monoFolder = getOrCreateFolder(folder, "LeaderboardMonument")
	keptParts = {}
	local function cf(x: number, y: number, z: number): CFrame
		return anchorCF * CFrame.new(x, y, z)
	end

	local stone = Color3.fromRGB(128, 130, 138)
	local stoneDark = Color3.fromRGB(86, 88, 96)
	local stoneLight = Color3.fromRGB(164, 166, 172)
	local gold = Color3.fromRGB(196, 159, 92)
	local woodDark = Color3.fromRGB(92, 62, 38)
	local panelDark = Color3.fromRGB(18, 24, 33)

	-- Stepped plinth the wall stands on (front = +X, facing LookAt). Centres sit 2 studs
	-- forward of the wall centreline; the end of the north-east footpath meets the front step.
	local steps = {
		{ depth = 20, len = length + 10, y = 0.25, h = 0.5, col = stoneDark },
		{ depth = 16, len = length + 6, y = 0.75, h = 0.5, col = stone },
		{ depth = 12, len = length + 2, y = 1.25, h = 0.5, col = stoneDark },
	}
	for index, step in steps do
		monoPart(
			monoFolder,
			"Step" .. index,
			Vector3.new(step.depth, step.h, step.len),
			cf(2, step.y, 0),
			Enum.Material.Slate,
			step.col
		)
	end
	-- Amber glow line along the front edge of the top step (the warm accent of the reference,
	-- toned to the plaza palette).
	monoPart(
		monoFolder,
		"StepGlow",
		Vector3.new(0.2, 0.25, length + 2),
		cf(8.05, 1.35, 0),
		Enum.Material.Neon,
		Color3.fromRGB(255, 170, 80),
		{ Collide = false, Transparency = 0.3, Shadow = false }
	)

	-- Back wall, top beam, gold trim and the painted title sign.
	monoPart(
		monoFolder,
		"BackWall",
		Vector3.new(2.5, 12.5, length + 1),
		cf(-2.2, baseY + 6.25, 0),
		Enum.Material.Slate,
		stoneDark
	)
	monoPart(
		monoFolder,
		"TopBeam",
		Vector3.new(3.4, 1.4, length + 5),
		cf(-2.2, 15.6, 0),
		Enum.Material.Slate,
		stone
	)
	monoPart(
		monoFolder,
		"BeamTrim",
		Vector3.new(0.3, 0.35, length + 5),
		cf(-0.35, 15.0, 0),
		Enum.Material.Metal,
		gold,
		{ Collide = false }
	)
	local sign = monoPart(
		monoFolder,
		"TitleSign",
		Vector3.new(0.35, 2.1, 17),
		cf(0.2, 16.75, 0), -- mounted above the beam/pilaster caps so the name reads whole
		Enum.Material.Wood,
		woodDark,
		{ Collide = false }
	)
	if not sign:FindFirstChild("TitleGui") then
		local gui = Instance.new("SurfaceGui")
		gui.Name = "TitleGui"
		gui.Face = Enum.NormalId.Right
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 50 / scale
		gui.LightInfluence = 0
		gui.Adornee = sign
		local bg = Instance.new("Frame")
		bg.Size = UDim2.fromScale(1, 1)
		bg.BackgroundColor3 = Color3.fromRGB(62, 44, 32)
		bg.BorderSizePixel = 0
		bg.Parent = gui
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.Garamond
		label.TextScaled = true
		label.TextColor3 = gold
		label.Text = "PAPAN LEGENDA"
		label.Parent = bg
		local constraint = Instance.new("UITextSizeConstraint")
		constraint.MaxTextSize = 70
		constraint.MinTextSize = 10
		constraint.Parent = label
		gui.Parent = sign
	else
		local gui = sign:FindFirstChild("TitleGui")
		if gui and gui:IsA("SurfaceGui") then
			gui.PixelsPerStud = 50 / scale
		end
	end
	-- Press E on the signboard to open the readable "Papan Legenda" panel (LeaderboardUI).
	local readPrompt = sign:FindFirstChild("LeaderboardPrompt")
	if not readPrompt or not readPrompt:IsA("ProximityPrompt") then
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "LeaderboardPrompt"
		prompt.ActionText = "Lihat papan"
		prompt.ObjectText = "Papan Legenda"
		prompt.KeyboardKeyCode = Enum.KeyCode.E
		prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = 20
		prompt.RequiresLineOfSight = false
		prompt.Parent = sign
		readPrompt = prompt
	end
	readPrompt.ActionText = "Lihat papan"
	readPrompt.ObjectText = "Papan Legenda"
	readPrompt.HoldDuration = 0
	readPrompt.MaxActivationDistance = 20
	readPrompt.RequiresLineOfSight = false
	readPrompt:SetAttribute("Panel", "Leaderboard")
	for _, side in { -1, 1 } do
		monoPart(
			monoFolder,
			"BeamDiamond" .. side,
			Vector3.new(0.5, 1.6, 1.6),
			cf(-0.2, 15.6, 10.5 * side) * CFrame.Angles(math.rad(45), 0, 0),
			Enum.Material.Metal,
			gold,
			{ Collide = false }
		)
	end

	-- End pillars with caps and amber lanterns (two point lights for the whole monument).
	local startZ = length / 2 - boardWidth / 2 -- +Z is the viewer's left seen from the plaza
	for index, side in { -1, 1 } do
		local pz = side * (length / 2 + 2.1)
		monoPart(
			monoFolder,
			"Pillar" .. index,
			Vector3.new(4.5, 13.8, 3.4),
			cf(-1, baseY + 6.9, pz),
			Enum.Material.Slate,
			stone
		)
		monoPart(
			monoFolder,
			"PillarCap" .. index,
			Vector3.new(5.3, 0.7, 4.3),
			cf(-1, baseY + 14.15, pz),
			Enum.Material.Slate,
			stoneLight
		)
		local lantern = monoPart(
			monoFolder,
			"PillarLantern" .. index,
			Vector3.new(0.9, 1.3, 0.9),
			cf(1.6, 4.5, pz),
			Enum.Material.Neon,
			Color3.fromRGB(255, 186, 92),
			{ Collide = false, Transparency = 0.1, Shadow = false }
		)
		if not lantern:FindFirstChildOfClass("PointLight") then
			addPointLight(lantern, Color3.fromRGB(255, 186, 92), 18 * scale, 1.2)
		end
	end

	-- Pilasters between the boards.
	for index = 1, count - 1 do
		local pz = startZ - (index - 0.5) * (boardWidth + gap)
		monoPart(
			monoFolder,
			"Pilaster" .. index,
			Vector3.new(1.4, boardHeight, 1.2),
			cf(0.55, baseY + boardHeight / 2, pz),
			Enum.Material.Slate,
			stoneLight
		)
		monoPart(
			monoFolder,
			"PilasterCap" .. index,
			Vector3.new(1.7, 0.6, 1.7),
			cf(0.55, baseY + boardHeight + 0.3, pz),
			Enum.Material.Metal,
			gold,
			{ Collide = false }
		)
	end

	-- One board per category, in LeaderboardConfig order (north to south).
	for index, def in boards do
		local pz = startZ - (index - 1) * (boardWidth + gap)
		local cy = baseY + boardHeight / 2
		monoPart(
			monoFolder,
			"Frame_" .. def.Id,
			Vector3.new(0.9, boardHeight + 0.9, boardWidth + 0.9),
			cf(0.15, cy, pz),
			Enum.Material.Slate,
			stone
		)
		monoPart(
			monoFolder,
			"TrimT_" .. def.Id,
			Vector3.new(0.18, 0.22, boardWidth + 0.4),
			cf(0.85, baseY + boardHeight - 0.18, pz),
			Enum.Material.Metal,
			gold,
			{ Collide = false }
		)
		monoPart(
			monoFolder,
			"TrimB_" .. def.Id,
			Vector3.new(0.18, 0.22, boardWidth + 0.4),
			cf(0.85, baseY + 0.18, pz),
			Enum.Material.Metal,
			gold,
			{ Collide = false }
		)
		for _, side in { -1, 1 } do
			monoPart(
				monoFolder,
				(if side < 0 then "TrimL_" else "TrimR_") .. def.Id,
				Vector3.new(0.18, boardHeight, 0.22),
				cf(0.85, cy, pz + side * (boardWidth / 2 - 0.18)),
				Enum.Material.Metal,
				gold,
				{ Collide = false }
			)
		end
		local panel = monoPart(
			monoFolder,
			"Board_" .. def.Id,
			Vector3.new(0.7, boardHeight, boardWidth),
			cf(0.45, cy, pz),
			Enum.Material.SmoothPlastic,
			panelDark
		)
		panel:SetAttribute("BoardId", def.Id)
		CollectionService:AddTag(panel, "LeaderboardBoard")
		buildBoardGui(panel, def, GameConfig.Leaderboard.MonumentRows, 45 / scale)
	end

	-- Drop parts of boards/categories that are no longer in MonumentBoards from an older save.
	for _, child in monoFolder:GetChildren() do
		if not keptParts[child.Name] then
			child:Destroy()
		end
	end

	-- Scale the whole build about the anchor (sizes and local offsets) so the geometry above stays
	-- authored in intuitive unscaled studs while the placed relic fits the compact stall pocket.
	if scale ~= 1 then
		for _, child in monoFolder:GetChildren() do
			if child:IsA("BasePart") and keptParts[child.Name] then
				local localCF = anchorCF:ToObjectSpace(child.CFrame)
				child.Size = child.Size * scale
				child.CFrame = anchorCF * CFrame.new(localCF.Position * scale) * localCF.Rotation
			end
		end
	end

	hideClashingProps(anchorCF, scale, length)
end

-- Re-syncs (or creates) the platform slab and its four glass edge walls from the config, so an
-- already-saved lobby can be resized (e.g. the 120 -> 180 lobby for 30 players) by running ensure().
local function ensurePlatform(folder: Folder)
	local config = WorldConfig.Lobby
	local center = config.Center
	local size = config.PlatformSize
	local platform = folder:FindFirstChild("LobbyPlatform")
	if platform and platform:IsA("BasePart") then
		platform.Size = Vector3.new(size, 2, size)
		platform.CFrame = CFrame.new(center - Vector3.new(0, 1, 0))
	else
		platform = newPart(
			"LobbyPlatform",
			Vector3.new(size, 2, size),
			CFrame.new(center - Vector3.new(0, 1, 0)),
			folder
		)
		platform.Material = Enum.Material.Concrete
		platform.Color = Color3.fromRGB(150, 155, 170)
		CollectionService:AddTag(platform, "LobbyPlatform")
	end

	-- Invisible-ish walls so nobody walks off the edge of a platform floating in the sky.
	local wallHeight = config.WallHeight
	local half = size / 2
	local wallSpecs: { { name: string, size: Vector3, offset: Vector3 } } = {
		{
			name = "WallN",
			size = Vector3.new(size, wallHeight, 2),
			offset = Vector3.new(0, wallHeight / 2, -half),
		},
		{
			name = "WallS",
			size = Vector3.new(size, wallHeight, 2),
			offset = Vector3.new(0, wallHeight / 2, half),
		},
		{
			name = "WallE",
			size = Vector3.new(2, wallHeight, size),
			offset = Vector3.new(half, wallHeight / 2, 0),
		},
		{
			name = "WallW",
			size = Vector3.new(2, wallHeight, size),
			offset = Vector3.new(-half, wallHeight / 2, 0),
		},
	}
	for _, spec in wallSpecs do
		local wall = folder:FindFirstChild(spec.name)
		if wall and wall:IsA("BasePart") then
			wall.Size = spec.size
			wall.CFrame = CFrame.new(center + spec.offset)
		else
			wall = newPart(spec.name, spec.size, CFrame.new(center + spec.offset), folder)
			wall.Transparency = 0.85
			wall.Material = Enum.Material.Glass
			wall.Color = Color3.fromRGB(190, 200, 230)
			wall.CanQuery = false
		end
	end
end

-- Re-syncs the spawn pad on the south edge facing the plaza.
local function ensureSpawn(folder: Folder, existing: SpawnLocation?): SpawnLocation
	local config = WorldConfig.Lobby
	local spawnCFrame = CFrame.new(config.Center + config.SpawnOffset + Vector3.new(0, 0.5, 0))
	if existing then
		existing.Size = config.SpawnSize
		existing.CFrame = spawnCFrame
		return existing
	end
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "LobbySpawn"
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Size = config.SpawnSize
	spawn.CFrame = spawnCFrame
	spawn.Transparency = 0.5
	CollectionService:AddTag(spawn, "LobbySpawn")
	spawn.Parent = folder
	return spawn
end

-- Returns the lobby SpawnLocation, building (or re-syncing) the platform, walls, zone box,
-- stations and spawn pad from WorldConfig.Lobby.
function LobbyBuilder.ensure(): SpawnLocation
	local config = WorldConfig.Lobby
	retireStraySpawns(config.Center)
	local folder = lobbyFolder()
	ensurePlatform(folder)
	local spawn = ensureSpawn(folder, findLobbySpawn(config.Center))
	ensureZone(folder)
	ensureStations(folder)
	ensureLeaderboardMonument(folder)
	ensureDecor(folder)
	return spawn
end

-- Where a player is placed after closing the lobby GUI or leaving their group: just outside the
-- box on the side facing the spawn pad, looking at the box.
function LobbyBuilder.GetExitCFrame(): CFrame
	local config = WorldConfig.Lobby
	local boxCenter = config.Center + config.ZoneOffset
	local position = boxCenter + Vector3.new(0, 3, config.ZoneSize.Z / 2 + config.ZoneExitMargin)
	return CFrame.lookAt(position, Vector3.new(boxCenter.X, position.Y, boxCenter.Z))
end

return LobbyBuilder
