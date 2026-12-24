--!strict
-- LobbyBuilder: the working parts of the pre-game lobby (WorldConfig.Lobby): an invisible floor slab and ring of
-- walls, the only SpawnLocation (tag `LobbySpawn`), the Gathering Point box (tag `LobbyZone`; the client opens the
-- lobby panel only while the player stands inside), the smaller Solo Mode box (tag `SoloZone`), one invisible sensor with a prompt per station (tag
-- `LobbyStation`) and the leaderboard boards (tag `LeaderboardBoard`, text written by LeaderboardService).
-- Everything you SEE is Workspace/World/Lobby/Map, placed in edit mode by src/tools/LobbyDresser.luau and saved in
-- the place file.
-- Safe to call repeatedly: it reuses and re-syncs what exists. SpawnService calls it at server start,
-- WorldBuilder.buildLobby() in edit mode. A LobbySpawn far from the lobby is removed (edit) or disabled (running).

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local LeaderboardConfig = require(ReplicatedStorage.Shared.LeaderboardConfig)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local WorldText = require(script.Parent.WorldText)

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

local function findZone(tag: string): BasePart?
	local center = WorldConfig.Lobby.Center
	for _, instance in CollectionService:GetTagged(tag) do
		if instance:IsA("BasePart") and (instance.Position - center).Magnitude <= LOBBY_RADIUS then
			return instance
		end
	end
	return nil
end

-- Re-syncs (or creates) a start box standing on the platform; its name is also its tag.
local function ensureZone(folder: Folder, tag: string, offset: Vector3, size: Vector3)
	local centerCFrame =
		CFrame.new(WorldConfig.Lobby.Center + offset + Vector3.new(0, size.Y / 2, 0))
	local zone = findZone(tag)
	if zone then
		zone.Size = size
		zone.CFrame = centerCFrame
	else
		zone = newPart(tag, size, centerCFrame, folder)
		zone.CanCollide = false
		zone.CanTouch = false
		zone.CanQuery = false
		CollectionService:AddTag(zone, tag)
	end
	zone.Transparency = 1
	for _, name in { "Sign", "LobbyZoneFloor" } do
		local old = zone:FindFirstChild(name) or folder:FindFirstChild(name)
		if old then
			old:Destroy()
		end
	end
end

-- Phase 2 Bab 9: one docking part per station under Lobby/Stations (reused when it exists, so it is safe to run
-- again). The part is invisible, stands in front of the building and carries the tag `LobbyStation`, the attributes
-- StationId / Milestone and the ProximityPrompt that opens the matching panel on the client.
local SENSOR_FORWARD = 6

-- Station id -> locale key of its name; the action is station.<Id>.
local LIVE_STATIONS: { [string]: string } = {
	MissionBoard = "menu.mission",
	ClassStation = "menu.class",
	Locker = "menu.locker",
	ShopKiosk = "menu.shop",
	TutorialPortal = "menu.tutorial",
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
			* CFrame.new(0, 0, SENSOR_FORWARD)
		local found = stations:FindFirstChild(spec.Id)
		local part: Part
		if found and found:IsA("Part") then
			part = found
			part.Size = Vector3.new(8, 6, 2)
			part.CFrame = stationCFrame
		else
			local created = newPart(spec.Id, Vector3.new(8, 6, 2), stationCFrame, stations)
			part = created
		end
		part.Transparency = 1
		part.CanCollide = false
		part.CanTouch = false
		part:SetAttribute("StationId", spec.Id)
		part:SetAttribute("Milestone", spec.Milestone)
		CollectionService:AddTag(part, "LobbyStation")
		local nameKey = LIVE_STATIONS[spec.Id]
		if nameKey then
			local prompt = part:FindFirstChildOfClass("ProximityPrompt")
				or Instance.new("ProximityPrompt")
			WorldText.Prompt(prompt, "station." .. spec.Id, nameKey)
			prompt.HoldDuration = 0
			prompt.MaxActivationDistance = 12
			prompt.RequiresLineOfSight = false
			prompt.Parent = part
		end
	end
	-- Stations that are no longer in the config.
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

-- The boards of the leaderboard wall: a SurfaceGui skeleton (Title / Hint / Row1..RowN Rank+Name+Value / Footer) on
-- a dark panel; LeaderboardService owns the text.
local function limitText(label: TextLabel, maxText: number)
	local constraint = Instance.new("UITextSizeConstraint")
	constraint.MaxTextSize = maxText * 2
	constraint.MinTextSize = 8
	constraint.Parent = label
end

local function buildBoardGui(panel: BasePart, rows: number, pixelsPerStud: number)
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
		limitText(label, maxText)
		label.Parent = background
		return label
	end

	textLabel(
		"Title",
		"",
		UDim2.fromScale(0.03, 0.012),
		UDim2.fromScale(0.94, 0.07),
		Enum.Font.BuilderSansBold,
		Color3.fromRGB(245, 220, 164),
		Enum.TextXAlignment.Center,
		30
	)
	textLabel(
		"Hint",
		"",
		UDim2.fromScale(0.03, 0.082),
		UDim2.fromScale(0.94, 0.038),
		Enum.Font.BuilderSansMedium,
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
			Enum.Font.BuilderSansBold,
			Color3.fromRGB(150, 164, 170),
			Enum.TextXAlignment.Center,
			20
		)
		local rowName = textLabel(
			"Row" .. index .. "Name",
			"",
			UDim2.fromScale(0.165, y),
			UDim2.fromScale(0.55, rowHeight),
			Enum.Font.BuilderSansMedium,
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
			Enum.Font.BuilderSansBold,
			Color3.fromRGB(245, 220, 164),
			Enum.TextXAlignment.Right,
			20
		)
	end
	local footer = textLabel(
		"Footer",
		"",
		UDim2.fromScale(0.03, 0.95),
		UDim2.fromScale(0.94, 0.04),
		Enum.Font.BuilderSansMedium,
		Color3.fromRGB(150, 164, 170),
		Enum.TextXAlignment.Center,
		14
	)
	WorldText.Set(footer, "common.loading")
	gui.Parent = panel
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
	local startZ = length / 2 - boardWidth / 2 -- +Z is the viewer's left seen from the plaza
	local boardY = 1.5 + boardHeight / 2

	-- Everything is rebuilt: the parts are few and the text comes from LeaderboardService anyway.
	local monoFolder = getOrCreateFolder(folder, "LeaderboardMonument")
	monoFolder:ClearAllChildren()
	local function piece(name: string, size: Vector3, x: number, y: number, z: number): Part
		local part = newPart(
			name,
			size * scale,
			anchorCF * CFrame.new(Vector3.new(x, y, z) * scale),
			monoFolder
		)
		part.Material = Enum.Material.SmoothPlastic
		part.Color = Color3.fromRGB(18, 24, 33)
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		return part
	end

	local sign = piece("TitleSign", Vector3.new(0.35, 2.1, 17), 0.6, 18.7, 0)
	sign.Transparency = 1
	local gui = Instance.new("SurfaceGui")
	gui.Name = "TitleGui"
	gui.Face = Enum.NormalId.Right
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 50 / scale
	gui.LightInfluence = 0
	gui.Parent = sign
	local title = Instance.new("TextLabel")
	title.Size = UDim2.fromScale(1, 1)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.BuilderSansBold
	title.TextScaled = true
	title.TextColor3 = Color3.fromRGB(48, 36, 52) -- carved into the light stone
	WorldText.Set(title, "boards.legend")
	title.Parent = gui

	-- Opens the readable panel (LeaderboardUI).
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "LeaderboardPrompt"
	WorldText.Prompt(prompt, "boards.open", "boards.legend")
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 20
	prompt.RequiresLineOfSight = false
	prompt:SetAttribute("Panel", "Leaderboard")
	prompt.Parent = sign

	for index, def in boards do
		local z = startZ - (index - 1) * (boardWidth + gap)
		local panel =
			piece("Board_" .. def.Id, Vector3.new(0.7, boardHeight, boardWidth), 0.45, boardY, z)
		panel:SetAttribute("BoardId", def.Id)
		CollectionService:AddTag(panel, "LeaderboardBoard")
		buildBoardGui(panel, GameConfig.Leaderboard.MonumentRows, 45 / scale)
	end
end

-- The slab people stand on (the visible floor is a mesh without collision) and a ring of invisible walls.
local WALLS = 24

local function ensurePlatform(folder: Folder)
	local config = WorldConfig.Lobby
	local center = config.Center
	local size = Vector3.new(config.PlatformSize, 2, config.PlatformSize)
	local at = CFrame.new(center - Vector3.new(0, 1, 0))
	local found = folder:FindFirstChild("LobbyPlatform")
	local platform = if found and found:IsA("BasePart")
		then found
		else newPart("LobbyPlatform", size, at, folder)
	platform.Size = size
	platform.CFrame = at
	platform.Transparency = 1
	platform.CastShadow = false
	platform.Material = Enum.Material.Cobblestone -- footstep sound
	CollectionService:AddTag(platform, "LobbyPlatform")

	for _, name in { "WallN", "WallS", "WallE", "WallW" } do
		local old = folder:FindFirstChild(name)
		if old then
			old:Destroy()
		end
	end
	local ring = getOrCreateFolder(folder, "Walls")
	ring:ClearAllChildren()
	local width = 2 * math.pi * config.WallRadius / WALLS + 1
	for index = 1, WALLS do
		local wall = newPart(
			"Wall",
			Vector3.new(width, config.WallHeight, 2),
			CFrame.new(center)
				* CFrame.Angles(0, index * 2 * math.pi / WALLS, 0)
				* CFrame.new(0, config.WallHeight / 2, config.WallRadius + 1),
			ring
		)
		wall.Transparency = 1
		wall.CanQuery = false
		wall.CastShadow = false
	end
end

-- Re-syncs the spawn pad on the south edge facing the plaza.
local function ensureSpawn(folder: Folder, existing: SpawnLocation?): SpawnLocation
	local config = WorldConfig.Lobby
	local spawnCFrame = CFrame.new(config.Center + config.SpawnOffset + Vector3.new(0, 0.5, 0))
	if existing then
		existing.Size = config.SpawnSize
		existing.CFrame = spawnCFrame
		existing.Transparency = 1
		existing.CanCollide = false
		return existing
	end
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "LobbySpawn"
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Size = config.SpawnSize
	spawn.CFrame = spawnCFrame
	spawn.Transparency = 1
	spawn.CanCollide = false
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
	ensureZone(folder, "LobbyZone", config.ZoneOffset, config.ZoneSize)
	ensureZone(folder, "SoloZone", config.SoloZoneOffset, config.SoloZoneSize)
	ensureStations(folder)
	ensureLeaderboardMonument(folder)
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
