--!strict
-- LobbyBuilder: creates the separate pre-game lobby (WorldConfig.Lobby): a walled platform far
-- from the island with the only SpawnLocation (tag `LobbySpawn`) players use before a session.
-- Safe to call repeatedly: it reuses an existing lobby. SpawnService calls it at server start
-- as a fallback; WorldBuilder.buildLobby() calls it in edit mode so the lobby is saved in the
-- place file. Any LobbySpawn left over from the old in-world lobby is removed (edit mode) or
-- disabled (running game), otherwise players would still spawn on the island.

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
		return existing
	end

	local world = getOrCreateFolder(workspace, "World")
	local folder = getOrCreateFolder(world, "Lobby")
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
	return spawn
end

return LobbyBuilder
