--!strict
-- LobbyBuilder: creates the separate pre-game lobby (WorldConfig.Lobby): a walled platform far
-- from the island with the only SpawnLocation (tag `LobbySpawn`) players use before a session.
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

-- Creates the Gathering Point box, or re-syncs size/position of an existing one with the config.
local function ensureZone(folder: Folder)
	local config = WorldConfig.Lobby
	local size = config.ZoneSize
	local zone = findZone()
	if zone then
		zone.Size = size
		zone.CFrame = CFrame.new(zoneCenter())
		return
	end

	zone = newPart("LobbyZone", size, CFrame.new(zoneCenter()), folder)
	if not zone then
		return
	end
	zone.Material = Enum.Material.Neon
	zone.Color = Color3.fromRGB(70, 130, 220)
	zone.Transparency = 0.85
	zone.CanCollide = false
	zone.CanTouch = false
	zone.CanQuery = false
	CollectionService:AddTag(zone, "LobbyZone")

	local floorPlate = newPart(
		"LobbyZoneFloor",
		Vector3.new(size.X, 0.2, size.Z),
		CFrame.new(config.Center + config.ZoneOffset + Vector3.new(0, 0.1, 0)),
		folder
	)
	floorPlate.Material = Enum.Material.Neon
	floorPlate.Color = Color3.fromRGB(70, 130, 220)
	floorPlate.Transparency = 0.4
	floorPlate.CanCollide = false
	floorPlate.CanTouch = false
	floorPlate.CanQuery = false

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

-- Phase 2 Bab 9: one docking part per station under Lobby/Stations (reused when it exists, so it is safe to run
-- again). The part carries the tag `LobbyStation` and the attributes StationId / Milestone. Only the Mission Board
-- (L5) has a ProximityPrompt so far: the client opens the matching panel when it is triggered.
local LIVE_STATIONS: { [string]: string } = {
	MissionBoard = "Buka misi",
	ClassStation = "Pilih class",
	LeaderboardWall = "Lihat papan",
	Locker = "Buka locker",
	ShopKiosk = "Buka shop",
	TutorialPortal = "Buka panduan",
}

local function ensureStations(folder: Folder)
	local config = WorldConfig.Lobby
	local stations = getOrCreateFolder(folder, "Stations")
	for _, spec in config.Stations do
		local found = stations:FindFirstChild(spec.Id)
		local part: Part
		if found and found:IsA("Part") then
			part = found
		else
			local created = newPart(
				spec.Id,
				Vector3.new(8, 6, 2),
				CFrame.new(config.Center + spec.Offset + Vector3.new(0, 3, 0)),
				stations
			)
			created.Material = Enum.Material.SmoothPlastic
			created.Color = Color3.fromRGB(44, 50, 64)
			created.CanQuery = true
			part = created
			local sign = Instance.new("BillboardGui")
			sign.Name = "Sign"
			sign.Adornee = created
			sign.Size = UDim2.fromOffset(160, 32)
			sign.StudsOffsetWorldSpace = Vector3.new(0, 5, 0)
			sign.MaxDistance = 80
			local label = Instance.new("TextLabel")
			label.Size = UDim2.fromScale(1, 1)
			label.BackgroundTransparency = 1
			label.Text = spec.Name
			label.TextScaled = true
			label.Font = Enum.Font.GothamBold
			label.TextColor3 = Color3.fromRGB(235, 238, 245)
			label.TextStrokeTransparency = 0.5
			label.Parent = sign
			sign.Parent = created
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

-- Returns the lobby SpawnLocation, building the platform first if it does not exist.
function LobbyBuilder.ensure(): SpawnLocation
	local config = WorldConfig.Lobby
	local center = config.Center
	retireStraySpawns(center)

	local existing = findLobbySpawn(center)
	if existing then
		local folder = lobbyFolder()
		ensureZone(folder)
		ensureStations(folder)
		return existing
	end

	local folder = lobbyFolder()
	local size = config.PlatformSize

	local platform = newPart(
		"LobbyPlatform",
		Vector3.new(size, 2, size),
		CFrame.new(center - Vector3.new(0, 1, 0)),
		folder
	)
	platform.Material = Enum.Material.Concrete
	platform.Color = Color3.fromRGB(150, 155, 170)
	CollectionService:AddTag(platform, "LobbyPlatform")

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
		local wall = newPart(spec.name, spec.size, CFrame.new(center + spec.offset), folder)
		wall.Transparency = 0.85
		wall.Material = Enum.Material.Glass
		wall.Color = Color3.fromRGB(190, 200, 230)
		wall.CanQuery = false
	end

	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "LobbySpawn"
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Size = Vector3.new(14, 1, 14)
	spawn.CFrame = CFrame.new(center + Vector3.new(0, 0.5, 0))
	spawn.Transparency = 0.5
	CollectionService:AddTag(spawn, "LobbySpawn")
	spawn.Parent = folder
	ensureZone(folder)
	ensureStations(folder)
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
