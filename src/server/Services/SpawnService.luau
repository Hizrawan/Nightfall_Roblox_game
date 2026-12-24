--!strict
-- SpawnService (docs/DISTRICTS.md): moves players from the pre-game lobby to their district when a session starts, places
-- late joiners and players who come back, and sends teams that lost or escaped to the lobby. Where a character
-- appears in the middle of a session is decided by the resolver DownService registers.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Types = require(ReplicatedStorage.Shared.Types)
local LobbyBuilder = require(ServerScriptService.Systems.LobbyBuilder)
local MoveGuard = require(ServerScriptService.Systems.MoveGuard)

local pending: { [Player]: Vector3 } = {}
local inWorld: { [Player]: boolean } = {} -- placed in the world this session

local SpawnService = {}

-- Set by DownService: picks where a player who died comes back (nil = default).
local respawnResolver: ((Player) -> Vector3?)? = nil

function SpawnService.SetRespawnResolver(resolver: (Player) -> Vector3?)
	respawnResolver = resolver
end

local function groundPosition(position: Vector3): Vector3
	local include: { Instance } = { workspace.Terrain }
	local world = workspace:FindFirstChild("World")
	if world then
		table.insert(include, world)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = include
	local result =
		workspace:Raycast(position + Vector3.new(0, 300, 0), Vector3.new(0, -600, 0), params)
	return if result then result.Position else position
end

local function pivotCharacter(character: Model, position: Vector3)
	MoveGuard.Allow(Players:GetPlayerFromCharacter(character))
	character:PivotTo(CFrame.new(groundPosition(position) + Vector3.new(0, 4, 0)))
end

-- Moves the player's character now, or queues the move for when it has loaded. The player
-- comes from a lobby thousands of studs away, so the destination is streamed in first
-- (StreamingEnabled) or they would fall through terrain the client has not received yet.
local function placeCharacter(player: Player, position: Vector3)
	inWorld[player] = true
	task.spawn(function()
		pcall(function()
			player:RequestStreamAroundAsync(groundPosition(position), 5)
		end)
		local character = player.Character
		if character and character:FindFirstChild("HumanoidRootPart") then
			pivotCharacter(character, position)
		else
			pending[player] = position
		end
	end)
end

local function onCharacterAdded(player: Player, character: Model)
	local position: Vector3? = pending[player]
	if not position then
		-- Respawn during a session: back to where the resolver says instead of the lobby.
		if not inWorld[player] then
			return
		end
		position = if respawnResolver then respawnResolver(player) else nil
		if not position then
			return
		end
		local destination: Vector3 = position
		pcall(function()
			player:RequestStreamAroundAsync(groundPosition(destination), 5)
		end)
	end
	if character:WaitForChild("HumanoidRootPart", 5) and position then
		pending[player] = nil
		pivotCharacter(character, position)
	end
end

local function watchPlayer(player: Player)
	player.CharacterAdded:Connect(function(character: Model)
		onCharacterAdded(player, character)
	end)
end

-- Spreads a group's members in a small ring around the zone centre.
local function spawnMembers(group: Types.GroupData, center: Vector3)
	local members: { Player } = {}
	for _, userId in group.members do
		local player = Players:GetPlayerByUserId(userId)
		if player then
			table.insert(members, player)
		end
	end
	for i, player in members do
		local offset = Vector3.zero
		local angle = (i - 1) / #members * math.pi * 2
		local radius = GameConfig.Spawn.MemberSpawnRadius
		offset = Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
		placeCharacter(player, center + offset)
	end
end

function SpawnService.Init()
	-- Make sure the pre-game lobby and its SpawnLocation exist before any character loads.
	LobbyBuilder.ensure()
end

function SpawnService.Start()
	Players.PlayerAdded:Connect(watchPlayer)
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		pending[player] = nil
		inWorld[player] = nil
	end)
end

-- Puts the online members of a group around `center` (their flag).
function SpawnService.SpawnGroup(group: Types.GroupData, center: Vector3)
	spawnMembers(group, center)
end

-- Places ONE player (a grouped member who rejoined mid-session) without moving their teammates.
function SpawnService.PlaceSingle(player: Player)
	local position: Vector3? = if respawnResolver then respawnResolver(player) else nil
	if position then
		placeCharacter(player, position)
	end
end

-- Takes a player out of the island (Flee Victory); they respawn on the lobby platform.
function SpawnService.SendToLobby(player: Player)
	inWorld[player] = nil
	pending[player] = nil
	task.spawn(player.LoadCharacter, player)
end

-- Moves a living player to `position` (Recruitment Join: they respawned before choosing).
function SpawnService.Teleport(player: Player, position: Vector3)
	local character = player.Character
	if not character or not character:FindFirstChild("HumanoidRootPart") then
		return
	end
	pcall(function()
		player:RequestStreamAroundAsync(groundPosition(position), 5)
	end)
	local current = player.Character
	if current and current:FindFirstChild("HumanoidRootPart") then
		pivotCharacter(current, position)
	end
end

function SpawnService.Reset()
	table.clear(pending)
	table.clear(inWorld)
end

return SpawnService
