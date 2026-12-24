--!strict
-- SessionService (GDD Bab 5, 14, 19.3.1): owns the session state machine
-- Lobby -> Starting -> InSession -> Ending -> Wipe -> Lobby, the lobby Start button and its
-- countdown (the lobby is a separate platform; the session teleports players into the world), the session
-- id, late join and the wipe. It is the only service allowed to end a session.
-- Lifecycle note: Init/Start are the bootstrap hooks, so the GDD's "Start()" is BeginSession().
-- The lobby GUI only opens inside the Gathering Point box on the lobby platform: Close / Leave
-- send LobbyZoneExit and the server walks the player out of the box (see LobbyBuilder).
-- Not yet implemented (later milestones): PlayerSession records (inventory lives in InventoryService),
-- Night Record / PlayerStats hooks on Ending (M16), reconnect grace (M9+), empty-server pause.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local LobbyBuilder = require(ServerScriptService.Systems.LobbyBuilder)
local DistrictService = require(ServerScriptService.Services.DistrictService)
local MatchService = require(ServerScriptService.Services.MatchService)
local AllianceService = require(ServerScriptService.Services.AllianceService)
local ExtractionService = require(ServerScriptService.Services.ExtractionService)
local VictoryService = require(ServerScriptService.Services.VictoryService)
local BaseService = require(ServerScriptService.Services.BaseService)
local BuildingService = require(ServerScriptService.Services.BuildingService)
local CaptureFlagService = require(ServerScriptService.Services.CaptureFlagService)
local RecruitmentService = require(ServerScriptService.Services.RecruitmentService)
local SurrenderService = require(ServerScriptService.Services.SurrenderService)
local NightRecordService = require(ServerScriptService.Services.NightRecordService)
local ChestService = require(ServerScriptService.Services.ChestService)
local CombatService = require(ServerScriptService.Services.CombatService)
local CraftingService = require(ServerScriptService.Services.CraftingService)
local DefenseService = require(ServerScriptService.Services.DefenseService)
local GroupService = require(ServerScriptService.Services.GroupService)
local InventoryService = require(ServerScriptService.Services.InventoryService)
local LootService = require(ServerScriptService.Services.LootService)
local MonsterService = require(ServerScriptService.Services.MonsterService)
local PhaseService = require(ServerScriptService.Services.PhaseService)
local ResourceService = require(ServerScriptService.Services.ResourceService)
local SpawnService = require(ServerScriptService.Services.SpawnService)
local StationService = require(ServerScriptService.Services.StationService)
local SurvivalService = require(ServerScriptService.Services.SurvivalService)

local ZONE_EXIT_MARGIN = 4 -- studs of tolerance around the Gathering Point box

local state: Types.SessionState = "Lobby"
local session: Types.SessionData? = nil
local sessionToken = 0
local countdownEndsAt: number? = nil
local countdownMode: Types.LobbyStartMode? = nil
local waitingForPlayers = false
local countdownToken = 0
local spectators: { [number]: boolean } = {}
local lastZonePlayerCount = -1

local stateRemote: RemoteEvent
local requestRemote: RemoteEvent
local lobbyRemote: RemoteEvent
local snapshotLimiter = RateLimiter.new(5, 10)
local startLimiter = RateLimiter.new(3, 5)
local exitLimiter = RateLimiter.new(4, 5)
local startRemote: RemoteEvent
local exitRemote: RemoteEvent
local resultRemote: RemoteEvent

local SessionService = {}

-- Fires (newState: SessionState, oldState: SessionState).
SessionService.StateChanged = Signal.new()
-- Fires (reason: string) when a session starts ending. Other services listen to stop work.
SessionService.Ended = Signal.new()
-- Fires (player: Player) when their team lost while the match goes on, still with their group: everything that is paid
-- for "playing to the end" is paid now.
SessionService.Eliminated = Signal.new()
-- Fires after Workspace/Runtime is cleared. Services must drop runtime caches here.
SessionService.Wiped = Signal.new()

local function buildPayload(): Types.SessionStatePayload
	local current = session
	return {
		state = state,
		sessionId = if current then current.id else nil,
		startedAt = if current then current.startedAt else nil,
	}
end

local function minPlayers(): number
	if RunService:IsStudio() then
		return GameConfig.Dev.MinPlayers
	end
	return GameConfig.Lobby.MinPlayers
end

-- A full session, or a full server when that is smaller.
local function fullLobby(): number
	return math.min(GameConfig.Lobby.WaitForPlayers, Players.MaxPlayers)
end

local function countdownDuration(): number
	if RunService:IsStudio() then
		return GameConfig.Dev.LobbyCountdown
	end
	return GameConfig.Lobby.CountdownDuration
end

local function isPlayerInStartZone(player: Player): boolean
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return false
	end
	local lobby = WorldConfig.Lobby
	local center = lobby.Center + lobby.ZoneOffset + Vector3.new(0, lobby.ZoneSize.Y / 2, 0)
	local offset = root.Position - center
	local half = lobby.ZoneSize / 2
	return math.abs(offset.X) <= half.X
		and math.abs(offset.Y) <= half.Y
		and math.abs(offset.Z) <= half.Z
end

local function countPlayersInStartZone(excluding: Player?): number
	local count = 0
	for _, player in Players:GetPlayers() do
		if player ~= excluding and isPlayerInStartZone(player) then
			count += 1
		end
	end
	return count
end

local function buildLobbyStatus(
	playerCount: number,
	playersInZone: number
): Types.LobbyStatusPayload
	return {
		playerCount = playerCount,
		minPlayers = minPlayers(),
		playersInZone = playersInZone,
		waitForPlayers = fullLobby(),
		waitingForPlayers = waitingForPlayers,
		countdownEndsAt = countdownEndsAt,
		countdownMode = countdownMode,
	}
end

local function broadcastLobby(playerCount: number, playersInZone: number)
	lastZonePlayerCount = playersInZone
	lobbyRemote:FireAllClients(buildLobbyStatus(playerCount, playersInZone))
end

local function cancelCountdown()
	local previousMode = countdownMode
	countdownToken += 1
	countdownEndsAt = nil
	countdownMode = nil
	if previousMode == "WaitForPlayers" and state == "Lobby" then
		waitingForPlayers = true
	end
end

-- Starts the lobby countdown; when it ends the session begins and everyone is teleported
-- from the lobby platform into the world.
local function startCountdown(duration: number, mode: Types.LobbyStartMode)
	countdownToken += 1
	local token = countdownToken
	countdownMode = mode
	waitingForPlayers = false
	countdownEndsAt = workspace:GetServerTimeNow() + duration
	task.delay(duration, function()
		if token == countdownToken and SessionService.GetState() == "Lobby" then
			countdownEndsAt = nil
			countdownMode = nil
			waitingForPlayers = false
			SessionService.BeginSession()
		end
	end)
	broadcastLobby(#Players:GetPlayers(), countPlayersInStartZone(nil))
end

-- Keeps the lobby status fresh when players come and go. A running countdown is cancelled
-- if its player threshold is no longer met. Wait mode starts automatically when enough players
-- enter the box; immediate start still requires a player to choose it.
-- `excluding` is a player who is leaving (still listed in Players during PlayerRemoving).
local function evaluateLobby(excluding: Player?)
	if state ~= "Lobby" then
		return
	end
	local count = #Players:GetPlayers()
	if excluding then
		count -= 1
	end
	local playersInZone = countPlayersInStartZone(excluding)
	if countdownEndsAt ~= nil then
		local required = if countdownMode == "WaitForPlayers" then fullLobby() else minPlayers()
		if playersInZone < required then
			cancelCountdown()
		end
	end
	if waitingForPlayers and playersInZone >= fullLobby() then
		startCountdown(countdownDuration(), "WaitForPlayers")
		return
	end
	broadcastLobby(count, playersInZone)
end

local function setState(newState: Types.SessionState)
	local old = state
	state = newState
	-- Group formation is only possible in the lobby.
	GroupService.SetFormationOpen(newState == "Lobby")
	if newState ~= "Lobby" then
		waitingForPlayers = false
		cancelCountdown()
		broadcastLobby(#Players:GetPlayers(), countPlayersInStartZone(nil))
	end
	stateRemote:FireAllClients(buildPayload())
	SessionService.StateChanged:Fire(newState, old)
	if newState == "Lobby" then
		evaluateLobby(nil)
	end
end

local function clearRuntime()
	local runtime = workspace:FindFirstChild("Runtime")
	if runtime then
		runtime:ClearAllChildren()
	end
end

-- Studio-only test kit: tools (so gathering works without crafting first) and raw materials
-- (so every recipe can be crafted right away). Never granted in a live server.
local function grantDevKit(player: Player)
	if not RunService:IsStudio() then
		return
	end
	if GameConfig.Dev.GrantStarterTools then
		InventoryService.AddItem(player, "WoodAxe", 1)
		InventoryService.AddItem(player, "WoodPickaxe", 1)
	end
	if GameConfig.Dev.GrantSurvivalSupplies then
		InventoryService.AddItem(player, "Food", 5)
		InventoryService.AddItem(player, "Water", 5)
	end
	if GameConfig.Dev.GrantStarterMaterials then
		local materials: { [string]: number } = GameConfig.Dev.StarterMaterials
		for itemId, qty in materials do
			InventoryService.AddItem(player, itemId, qty)
		end
	end
	if GameConfig.Dev.GrantBuildingMaterials then
		local materials: { [string]: number } = GameConfig.Dev.BuildingMaterials
		for itemId, qty in materials do
			InventoryService.AddItem(player, itemId, qty)
		end
	end
end

-- Starter kit: granted to every player when a session starts (and on a late join), live servers
-- included. Required because gathering only works while the right tool is HELD (ResourceService)
-- and the Lv2 Stone recipes need Wood + Stone; the bow is here so the trial ranged weapon can be
-- tried without crafting. Guarded so a reconnect inside the same session (whose inventory
-- survived) never gets a second copy; a StoneAxe from an older build also counts as "has tools".
-- Values: GameConfig.StarterKit.
local function grantStarterKit(player: Player)
	if
		InventoryService.CountItem(player, "WoodAxe") > 0
		or InventoryService.CountItem(player, "StoneAxe") > 0
	then
		return
	end
	local kit = GameConfig.StarterKit :: { [string]: number }
	for itemId, qty in kit do
		InventoryService.AddItem(player, itemId, qty)
	end
end

-- UserIds that escaped or lost in this session; they stay out until the wipe, also after rejoining.
local fled: { [number]: boolean } = {}

-- Late join: Solo in a free district during the first days, otherwise wait in the lobby.
local function handleLatePlayer(player: Player)
	if state ~= "InSession" then
		return
	end
	if fled[player.UserId] then
		spectators[player.UserId] = true
		return
	end
	-- A grouped player who reconnected keeps their group (and base): place only them, never the team.
	if GroupService.GetGroupOf(player) then
		SpawnService.PlaceSingle(player)
		grantStarterKit(player)
		SurvivalService.Enroll(player)
		return
	end
	local phase = PhaseService.GetPhase()
	if phase and phase.day <= GameConfig.LateJoin.LastDay and DistrictService.HasFree() then
		local group = GroupService.ForceSolo(player)
		DistrictService.AssignLate(group.id)
		local home = DistrictService.GetHome(group.id)
		if home then
			BaseService.GrantBase(group, home)
			SpawnService.SpawnGroup(group, home)
		end
		MatchService.TeamJoined()
		grantStarterKit(player)
		grantDevKit(player)
		SurvivalService.Enroll(player)
	else
		spectators[player.UserId] = true
	end
end

function SessionService.Init()
	stateRemote = Remotes.get("SessionStateChanged")
	requestRemote = Remotes.get("RequestSessionState")
	lobbyRemote = Remotes.get("LobbyStatusChanged")
	startRemote = Remotes.get("LobbyStartRequest")
	exitRemote = Remotes.get("LobbyZoneExit")
	resultRemote = Remotes.get("GroupResult")
end

function SessionService.Start()
	VictoryService.Recorded:Connect(function(victory: VictoryService.Victory)
		if victory.type ~= "Flee" then
			return
		end
		for _, userId in victory.playerIds do
			fled[userId] = true
			spectators[userId] = true
			local player = Players:GetPlayerByUserId(userId)
			if player then
				SurvivalService.Unenroll(player)
			end
		end
		-- The last team left the island: nobody is playing any more.
		task.delay(GameConfig.Session.AfterEscapeSeconds, SessionService.End, "Escaped")
	end)
	MatchService.Defeating:Connect(function(group: Types.GroupData)
		for _, player in GroupService.GetMemberPlayers(group) do
			SessionService.Eliminated:Fire(player)
		end
	end)
	MatchService.Defeated:Connect(function(userIds: { number })
		for _, userId in userIds do
			fled[userId] = true
			spectators[userId] = true
			local player = Players:GetPlayerByUserId(userId)
			if player then
				SurvivalService.Unenroll(player)
			end
		end
		if MatchService.CountTeams() == 0 then
			SessionService.End("NoTeams")
		end
	end)
	requestRemote.OnServerEvent:Connect(function(player: Player)
		-- Takes no arguments, so only rate limiting is needed.
		if not snapshotLimiter:check(player) then
			return
		end
		stateRemote:FireClient(player, buildPayload())
		lobbyRemote:FireClient(
			player,
			buildLobbyStatus(#Players:GetPlayers(), countPlayersInStartZone(nil))
		)
		PhaseService.SendSnapshot(player)
		GroupService.SendSnapshot(player)
		BaseService.SendSnapshot(player)
		CaptureFlagService.SendSnapshot(player)
		MatchService.SendSnapshot(player)
	end)

	startRemote.OnServerEvent:Connect(function(player: Player, mode: unknown)
		if typeof(mode) ~= "string" then
			return
		end
		if not startLimiter:check(player) then
			return
		end
		if mode ~= "Immediate" and mode ~= "WaitForPlayers" then
			local payload: Types.GroupResultPayload =
				{ action = "LobbyStart", ok = false, reason = "InvalidStartMode" }
			resultRemote:FireClient(player, payload)
			return
		end
		local ok, reason = SessionService.RequestStart(player, mode)
		if not ok then
			local payload: Types.GroupResultPayload =
				{ action = "LobbyStart", ok = false, reason = reason }
			resultRemote:FireClient(player, payload)
		end
	end)

	exitRemote.OnServerEvent:Connect(function(player: Player)
		-- Takes no arguments, so only rate limiting is needed; the rest is state validation.
		if not exitLimiter:check(player) then
			return
		end
		SessionService.ExitLobbyZone(player)
	end)

	Players.PlayerAdded:Connect(function(player: Player)
		if state == "Lobby" then
			evaluateLobby(nil)
		else
			handleLatePlayer(player)
		end
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		snapshotLimiter:clear(player)
		startLimiter:clear(player)
		exitLimiter:clear(player)
		spectators[player.UserId] = nil
		if state == "Lobby" then
			evaluateLobby(player)
		end
	end)

	evaluateLobby(nil)

	task.spawn(function()
		while true do
			task.wait(0.5)
			if state == "Lobby" and countPlayersInStartZone(nil) ~= lastZonePlayerCount then
				evaluateLobby(nil)
			end
		end
	end)
end

-- Schedules the selected start mode or begins waiting for the configured number of players.
-- Returns a stable error code when the player's request cannot be accepted.
function SessionService.RequestStart(player: Player, mode: Types.LobbyStartMode): (boolean, string?)
	if SessionService.GetState() ~= "Lobby" then
		return false, "NotInLobby"
	end
	if mode ~= "Immediate" and mode ~= "WaitForPlayers" then
		return false, "InvalidStartMode"
	end
	if countdownEndsAt ~= nil then
		return false, "AlreadyCounting"
	end
	if not isPlayerInStartZone(player) then
		return false, "NotInStartZone"
	end
	if GroupService.GetGroupOf(player) == nil then
		return false, "NeedGroup"
	end
	local playersInZone = countPlayersInStartZone(nil)
	if mode == "Immediate" then
		if playersInZone < minPlayers() then
			return false, "NotEnoughPlayers"
		end
		waitingForPlayers = false
		startCountdown(GameConfig.Lobby.ImmediateCountdownDuration, "Immediate")
	else
		waitingForPlayers = true
		evaluateLobby(nil)
	end
	return true, nil
end

-- Walks a player out of the Gathering Point box (Close / Leave in the lobby GUI). Only valid in
-- the Lobby state and only for a living character on the lobby platform, so it cannot be used to
-- teleport out of the world.
function SessionService.ExitLobbyZone(player: Player): boolean
	if state ~= "Lobby" then
		return false
	end
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if
		not character
		or not humanoid
		or humanoid.Health <= 0
		or not root
		or not root:IsA("BasePart")
	then
		return false
	end
	-- Only from inside the box (plus a small margin for lag), so it is not a free teleport.
	local lobby = WorldConfig.Lobby
	local boxCenter = lobby.Center + lobby.ZoneOffset + Vector3.new(0, lobby.ZoneSize.Y / 2, 0)
	local offset = root.Position - boxCenter
	local half = lobby.ZoneSize / 2
	if
		math.abs(offset.X) > half.X + ZONE_EXIT_MARGIN
		or math.abs(offset.Y) > half.Y + ZONE_EXIT_MARGIN
		or math.abs(offset.Z) > half.Z + ZONE_EXIT_MARGIN
	then
		return false
	end
	character:PivotTo(LobbyBuilder.GetExitCFrame())
	root.AssemblyLinearVelocity = Vector3.zero
	return true
end

-- Runs one lifecycle step; a throw is logged and the rest of the lifecycle still happens, so a single
-- faulty service can never leave the server stuck in Starting/InSession/Wipe.
local function safe(name: string, step: () -> ())
	local ok, err = pcall(step)
	if not ok then
		warn(`[SessionService] step "{name}" failed: {err}`)
	end
end

-- Starts a session from the lobby. Returns false if one is already running.
function SessionService.BeginSession(): boolean
	if state ~= "Lobby" then
		return false
	end

	sessionToken += 1
	local token = sessionToken

	local created: Types.SessionData = {
		id = HttpService:GenerateGUID(false),
		state = "Starting",
		startedAt = workspace:GetServerTimeNow(),
		dayNumber = 0,
		nightNumber = 0,
		players = {},
		groups = {},
		alliances = {},
		bases = {},
		victories = {},
	}
	session = created

	-- Starting (GDD Bab 14): setState closes group formation first.
	setState("Starting")
	safe("GroupService.AssignUnassigned", function()
		for _, player in GroupService.AssignUnassigned(Players:GetPlayers()) do
			spectators[player.UserId] = true
		end
	end)
	safe("GroupService.LockAll", function()
		GroupService.LockAll()
	end)
	created.groups = GroupService.GetGroups()
	-- Every leader picks a district; this waits (GameConfig.Session.DistrictPickSeconds).
	safe("DistrictService.Choose", function()
		DistrictService.Choose(GameConfig.Session.DistrictPickSeconds)
	end)
	if token ~= sessionToken then
		return false
	end
	created.startedAt = workspace:GetServerTimeNow()
	safe("SpawnService.SpawnGroup", function()
		for groupId, group in created.groups do
			local home = DistrictService.GetHome(groupId)
			if home then
				SpawnService.SpawnGroup(group, home)
			end
		end
	end)

	setState("InSession") -- no time limit: it ends when the last team escapes or loses
	safe("InventoryService.Reset", function()
		InventoryService.Reset()
	end)
	safe("ResourceService.SpawnNodes", function()
		ResourceService.SpawnNodes()
	end)
	safe("CraftingService.SetOpen", function()
		CraftingService.SetOpen(true)
	end)
	safe("StationService.SetOpen", function()
		StationService.SetOpen(true)
	end)
	safe("BaseService.SetOpen", function()
		BaseService.SetOpen(true)
	end)
	safe("BuildingService.SetOpen", function()
		BuildingService.SetOpen(true)
	end)
	safe("CaptureFlagService.SetOpen", function()
		CaptureFlagService.SetOpen(true)
	end)
	safe("MatchService.SetOpen", function()
		MatchService.SetOpen(true)
	end)
	safe("BaseService.GrantBase", function()
		for groupId, group in created.groups do
			local home = DistrictService.GetHome(groupId)
			if home then
				BaseService.GrantBase(group, home)
			end
		end
	end)
	for _, player in Players:GetPlayers() do
		if GroupService.GetGroupOf(player) then
			grantStarterKit(player)
			grantDevKit(player)
			SurvivalService.Enroll(player)
		end
	end
	safe("SurvivalService.SetOpen", function()
		SurvivalService.SetOpen(true)
	end)
	safe("CombatService.SetOpen", function()
		CombatService.SetOpen(true)
	end)
	safe("MonsterService.SetOpen", function()
		MonsterService.SetOpen(true)
	end)
	safe("ChestService.Spawn", function()
		ChestService.Spawn()
	end)
	safe("AllianceService.SetOpen", function()
		AllianceService.SetOpen(true)
	end)
	safe("ExtractionService.SetOpen", function()
		ExtractionService.SetOpen(true)
	end)
	safe("RecruitmentService.SetOpen", function()
		RecruitmentService.SetOpen(true)
	end)
	safe("SurrenderService.SetOpen", function()
		SurrenderService.SetOpen(true)
	end)
	safe("NightRecordService.SetOpen", function()
		NightRecordService.SetOpen(true)
	end)
	safe("PhaseService.Begin", function()
		PhaseService.Begin()
	end)
	return true
end

-- Ends the running session, then wipes after GameConfig.Session.EndingDuration.
function SessionService.End(reason: string)
	if state ~= "InSession" then
		return
	end
	sessionToken += 1
	local token = sessionToken

	setState("Ending")
	safe("PhaseService.Stop", function()
		PhaseService.Stop()
	end)
	safe("ResourceService.SetGatheringOpen", function()
		ResourceService.SetGatheringOpen(false)
	end)
	safe("CraftingService.SetOpen", function()
		CraftingService.SetOpen(false)
	end)
	safe("StationService.SetOpen", function()
		StationService.SetOpen(false)
	end)
	safe("BaseService.SetOpen", function()
		BaseService.SetOpen(false)
	end)
	safe("BuildingService.SetOpen", function()
		BuildingService.SetOpen(false)
	end)
	safe("SurvivalService.SetOpen", function()
		SurvivalService.SetOpen(false)
	end)
	safe("CombatService.SetOpen", function()
		CombatService.SetOpen(false)
	end)
	safe("MonsterService.SetOpen", function()
		MonsterService.SetOpen(false)
	end)
	safe("AllianceService.SetOpen", function()
		AllianceService.SetOpen(false)
	end)
	safe("ExtractionService.SetOpen", function()
		ExtractionService.SetOpen(false)
	end)
	safe("CaptureFlagService.SetOpen", function()
		CaptureFlagService.SetOpen(false)
	end)
	safe("RecruitmentService.SetOpen", function()
		RecruitmentService.SetOpen(false)
	end)
	safe("SurrenderService.SetOpen", function()
		SurrenderService.SetOpen(false)
	end)
	safe("NightRecordService.SetOpen", function()
		NightRecordService.SetOpen(false)
	end)
	local startedAt = if session then session.startedAt else workspace:GetServerTimeNow()
	safe("VictoryService.SendSummary", function()
		VictoryService.SendSummary(
			reason,
			workspace:GetServerTimeNow() - startedAt,
			function(player: Player)
				return NightRecordService.GetTotals(player.UserId)
			end
		)
	end)
	SessionService.Ended:Fire(reason)

	task.delay(GameConfig.Session.EndingDuration, function()
		if token == sessionToken and SessionService.GetState() == "Ending" then
			SessionService.Wipe()
		end
	end)
end

-- Clears all session state and returns everyone to the lobby. Only valid from Ending.
function SessionService.Wipe()
	if state ~= "Ending" then
		return
	end
	setState("Wipe")
	safe("DistrictService.Reset", function()
		DistrictService.Reset()
	end)
	safe("MatchService.Reset", function()
		MatchService.Reset()
	end)
	safe("clearRuntime", clearRuntime)
	safe("GroupService.Reset", function()
		GroupService.Reset()
	end)
	safe("SpawnService.Reset", function()
		SpawnService.Reset()
	end)
	safe("ResourceService.Reset", function()
		ResourceService.Reset()
	end)
	safe("CraftingService.Reset", function()
		CraftingService.Reset()
	end)
	safe("StationService.Reset", function()
		StationService.Reset()
	end)
	safe("BaseService.Reset", function()
		BaseService.Reset()
	end)
	safe("BuildingService.Reset", function()
		BuildingService.Reset()
	end)
	safe("DefenseService.Reset", function()
		DefenseService.Reset()
	end)
	safe("SurvivalService.Reset", function()
		SurvivalService.Reset()
	end)
	safe("CombatService.Reset", function()
		CombatService.Reset()
	end)
	safe("MonsterService.Reset", function()
		MonsterService.Reset()
	end)
	safe("AllianceService.Reset", function()
		AllianceService.Reset()
	end)
	safe("ExtractionService.Reset", function()
		ExtractionService.Reset()
	end)
	safe("CaptureFlagService.Reset", function()
		CaptureFlagService.Reset()
	end)
	safe("RecruitmentService.Reset", function()
		RecruitmentService.Reset()
	end)
	safe("SurrenderService.Reset", function()
		SurrenderService.Reset()
	end)
	safe("NightRecordService.Reset", function()
		NightRecordService.Reset()
	end)
	table.clear(fled)
	safe("VictoryService.Reset", function()
		VictoryService.Reset()
	end)
	safe("ChestService.Reset", function()
		ChestService.Reset()
	end)
	safe("LootService.Reset", function()
		LootService.Reset()
	end)
	safe("InventoryService.Reset", function()
		InventoryService.Reset()
	end)
	table.clear(spectators)
	session = nil
	safe("Wiped", function()
		SessionService.Wiped:Fire()
	end)

	-- Respawning puts everyone back on the lobby SpawnLocation.
	for _, player in Players:GetPlayers() do
		task.spawn(function()
			pcall(player.LoadCharacter, player)
		end)
	end
	setState("Lobby")
end

function SessionService.GetState(): Types.SessionState
	return state
end

function SessionService.GetSessionId(): string?
	local current = session
	return if current then current.id else nil
end

function SessionService.IsInSession(): boolean
	return state == "InSession"
end

-- True for players who joined too late and wait for the next session.
function SessionService.IsSpectator(player: Player): boolean
	return spectators[player.UserId] == true
end

return SessionService
