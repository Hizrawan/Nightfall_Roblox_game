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
local DistrictMath = require(ReplicatedStorage.Shared.DistrictMath)
local MatchMode = require(ServerScriptService.Systems.MatchMode)
local MatchServer = require(ServerScriptService.Systems.MatchServer)
local MoveGuard = require(ServerScriptService.Systems.MoveGuard)
local DistrictService = require(ServerScriptService.Services.DistrictService)
local MatchService = require(ServerScriptService.Services.MatchService)
local AllianceService = require(ServerScriptService.Services.AllianceService)
local ExtractionService = require(ServerScriptService.Services.ExtractionService)
local VictoryService = require(ServerScriptService.Services.VictoryService)
local BaseService = require(ServerScriptService.Services.BaseService)
local BuildingService = require(ServerScriptService.Services.BuildingService)
local CaptureFlagService = require(ServerScriptService.Services.CaptureFlagService)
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
local lastCircleFull = false
local circleArrivals: { Player } = {} -- in the start circle, first come first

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

local function isPlayerInBox(
	player: Player,
	zoneOffset: Vector3,
	zoneSize: Vector3,
	alsoMoving: boolean?
): boolean
	if not alsoMoving and player:GetAttribute("MovingToMatch") == true then
		return false -- already on the way to a match server
	end
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return false
	end
	local center = WorldConfig.Lobby.Center + zoneOffset + Vector3.new(0, zoneSize.Y / 2, 0)
	local offset = root.Position - center
	local half = zoneSize / 2
	return math.abs(offset.X) <= half.X
		and math.abs(offset.Y) <= half.Y
		and math.abs(offset.Z) <= half.Z
end

local function isPlayerInStartZone(player: Player): boolean
	return isPlayerInBox(player, WorldConfig.Lobby.ZoneOffset, WorldConfig.Lobby.ZoneSize)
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

-- Who has no place in the start circle, and whether it is full. Players on the way to their match keep their place
-- until they are gone (`alsoMoving`).
local function checkCircle(
	alsoMoving: boolean,
	excluding: Player?
): ({ [number]: boolean }, boolean)
	local lobby = WorldConfig.Lobby
	local arrivals: { DistrictMath.Arrival } = {}
	for _, player in circleArrivals do
		if
			player ~= excluding
			and player.Parent == Players
			and isPlayerInBox(player, lobby.ZoneOffset, lobby.ZoneSize, alsoMoving)
		then
			local group = GroupService.GetGroupOf(player)
			table.insert(arrivals, {
				userId = player.UserId,
				groupId = if group then group.id else nil,
				size = if group then #group.members else 1,
			})
		end
	end
	local social = GameConfig.Social
	local rejected, full =
		DistrictMath.Admit(arrivals, social.MaxPlayers, social.MaxGroups, social.TeamCapacity)
	local out: { [number]: boolean } = {}
	for _, userId in rejected do
		out[userId] = true
	end
	return out, full
end

-- Keeps the order of arrival and sends everybody who does not fit back out of the circle.
local function guardCircle()
	local lobby = WorldConfig.Lobby
	local present: { Player } = {}
	for _, player in circleArrivals do
		if
			player.Parent == Players
			and isPlayerInBox(player, lobby.ZoneOffset, lobby.ZoneSize, true)
		then
			table.insert(present, player)
		end
	end
	for _, player in Players:GetPlayers() do
		if
			not table.find(present, player)
			and isPlayerInBox(player, lobby.ZoneOffset, lobby.ZoneSize, true)
		then
			table.insert(present, player)
		end
	end
	circleArrivals = present
	local rejected = checkCircle(true)
	for index = #present, 1, -1 do
		local player = present[index]
		if rejected[player.UserId] and player:GetAttribute("MovingToMatch") ~= true then
			table.remove(present, index)
			SessionService.ExitLobbyZone(player)
			resultRemote:FireClient(
				player,
				{
					action = "LobbyStart",
					ok = false,
					reason = "CircleFull",
				} :: Types.GroupResultPayload
			)
		end
	end
end

-- Waiting mode starts: enough players, or the match has no room for one more (12 solo players for example).
local function isCircleReady(playersInZone: number, excluding: Player?): boolean
	if playersInZone >= fullLobby() then
		return true
	end
	local _, full = checkCircle(false, excluding)
	return full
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
		circleFull = lastCircleFull,
		waitingForPlayers = waitingForPlayers,
		countdownEndsAt = countdownEndsAt,
		countdownMode = countdownMode,
	}
end

local function broadcastLobby(playerCount: number, playersInZone: number)
	lastZonePlayerCount = playersInZone
	local _, full = checkCircle(true)
	lastCircleFull = full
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
			if MatchServer.IsLobby then
				SessionService.SendToMatch()
			else
				SessionService.BeginSession()
			end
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
		local ready = if countdownMode == "WaitForPlayers"
			then isCircleReady(playersInZone, excluding)
			else playersInZone >= minPlayers()
		if not ready then
			cancelCountdown()
		end
	end
	if waitingForPlayers and isCircleReady(playersInZone, excluding) then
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

-- Match server: UserId -> the group this player was sent with ("" = the whole team was still missing at the start).
local rosterGroup: { [number]: string } = {}

local function returnLater(player: Player, seconds: number)
	if MatchServer.IsMatch then
		task.delay(seconds, MatchServer.ReturnToLobby, { player })
	end
end

-- A player who arrives while the match runs: somebody coming back, or a slow teleport. Nobody else can join a match.
local function handleLatePlayer(player: Player)
	while state == "Starting" do
		task.wait(0.5)
	end
	if player.Parent ~= Players then
		return
	end
	if state ~= "InSession" then
		returnLater(player, 1)
		return
	end
	if fled[player.UserId] then
		spectators[player.UserId] = true
		returnLater(player, 5)
		return
	end
	local sentWith = rosterGroup[player.UserId]
	if sentWith and sentWith ~= "" then
		GroupService.AddLate(player, sentWith)
	end
	-- A grouped player who reconnected keeps their group (and base): place only them, never the team.
	if GroupService.GetGroupOf(player) then
		SpawnService.PlaceSingle(player)
		grantStarterKit(player)
		SurvivalService.Enroll(player)
		return
	end
	local phase = PhaseService.GetPhase()
	if
		sentWith
		and phase
		and phase.day <= GameConfig.LateJoin.LastDay
		and DistrictService.HasFree()
	then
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
		returnLater(player, 1)
	end
end

-- Players of the roster who are still in the match (they may come back after a disconnect).
local function rejoinable(): { number }
	local ids: { number } = {}
	for _, group in GroupService.GetGroups() do
		for _, userId in group.members do
			table.insert(ids, userId)
		end
	end
	return ids
end

-- Match server: wait for the players the lobby server sent, rebuild their groups and start.
local function runMatchServer()
	GroupService.SetFormationOpen(false)
	while #Players:GetPlayers() == 0 do
		task.wait(0.2)
	end
	local roster = MatchServer.LoadRoster()
	if not roster then
		-- Not a match (any more): everybody back to a lobby.
		while true do
			MatchServer.ReturnToLobby(Players:GetPlayers())
			task.wait(15)
		end
	end
	local expected: { number } = {}
	for _, entry in roster.groups do
		for _, userId in entry.members do
			table.insert(expected, userId)
			rosterGroup[userId] = ""
		end
	end
	workspace:SetAttribute("MatchExpected", #expected)
	local deadline = os.clock() + GameConfig.MatchServer.ArriveSeconds
	while os.clock() < deadline do
		local arrived = 0
		for _, userId in expected do
			if Players:GetPlayerByUserId(userId) then
				arrived += 1
			end
		end
		workspace:SetAttribute("MatchArrived", arrived)
		if arrived >= #expected then
			break
		end
		task.wait(0.5)
	end
	for _, entry in roster.groups do
		local id = GroupService.Restore(entry.name, entry.kind, entry.leaderId, entry.members)
		if id then
			for _, userId in entry.members do
				rosterGroup[userId] = id
			end
		end
	end
	workspace:SetAttribute("MatchExpected", nil)
	game:BindToClose(function()
		MatchServer.DropRejoin(expected)
		task.wait(2)
	end)
	SessionService.BeginSession(roster.solo == true)
	while state == "InSession" do
		MatchServer.KeepRejoin(rejoinable())
		task.wait(GameConfig.MatchServer.RejoinRefreshSeconds)
	end
end

-- Lobby server: offer the way back to a match that is still running.
local rejoinIds: { [Player]: string } = {}
local function offerRejoin(player: Player)
	local id = MatchServer.FindRejoin(player)
	if id and player.Parent == Players then
		rejoinIds[player] = id
		player:SetAttribute("RejoinMatch", true)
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
		if MatchServer.IsMatch then
			MatchServer.DropRejoin(userIds)
		end
		if MatchService.CountTeams() == 0 then
			SessionService.End("NoTeams")
		elseif MatchServer.IsMatch then
			-- The match goes on without them: back to a lobby, where they can start again.
			task.delay(GameConfig.MatchServer.DefeatReturnSeconds, function()
				local losers: { Player } = {}
				for _, userId in userIds do
					local player = Players:GetPlayerByUserId(userId)
					if player then
						table.insert(losers, player)
					end
				end
				MatchServer.ReturnToLobby(losers)
			end)
		end
	end)
	if MatchServer.IsLobby then
		GroupService.SetGroupLimit(Players.MaxPlayers)
		Remotes.get("MatchRejoin").OnServerEvent:Connect(function(player: Player, accept: unknown)
			local id = rejoinIds[player]
			rejoinIds[player] = nil
			player:SetAttribute("RejoinMatch", nil)
			if id and accept == true then
				player:SetAttribute("MovingToMatch", true)
				if not MatchServer.Rejoin(player, id) then
					MatchServer.Failed:Fire(player)
				end
			end
		end)
		MatchServer.Failed:Connect(function(player: Player)
			if player.Parent == Players then
				player:SetAttribute("MovingToMatch", nil)
				local group = GroupService.GetGroupOf(player)
				if group then
					group.locked = false
				end
				resultRemote:FireClient(
					player,
					{
						action = "LobbyStart",
						ok = false,
						reason = "TeleportFailed",
					} :: Types.GroupResultPayload
				)
			end
		end)
		for _, player in Players:GetPlayers() do
			task.spawn(offerRejoin, player)
		end
	end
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

	Remotes.get("SoloStart").OnServerEvent:Connect(function(player: Player)
		if not startLimiter:check(player) then
			return
		end
		local ok, reason = SessionService.StartSolo(player)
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
		if MatchServer.IsLobby then
			task.spawn(offerRejoin, player)
		end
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
		rejoinIds[player] = nil
		if state == "Lobby" then
			evaluateLobby(player)
		end
	end)

	evaluateLobby(nil)
	if MatchServer.IsMatch then
		task.spawn(runMatchServer)
	end

	task.spawn(function()
		while true do
			task.wait(0.25)
			if state == "Lobby" and not MatchServer.IsMatch then
				guardCircle()
				local _, full = checkCircle(true)
				if
					full ~= lastCircleFull
					or countPlayersInStartZone(nil) ~= lastZonePlayerCount
				then
					evaluateLobby(nil)
				end
			end
		end
	end)
end

-- Schedules the selected start mode or begins waiting for the configured number of players.
-- Returns a stable error code when the player's request cannot be accepted.
function SessionService.RequestStart(player: Player, mode: Types.LobbyStartMode): (boolean, string?)
	if SessionService.GetState() ~= "Lobby" or MatchServer.IsMatch then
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
	MoveGuard.Allow(player)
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

-- Lobby server: sends everybody in the start box, with their whole team, to a new match server. The lobby stays open.
function SessionService.SendToMatch()
	guardCircle() -- somebody may have walked in just now
	local inZone: { Player } = {}
	for _, player in Players:GetPlayers() do
		if isPlayerInStartZone(player) then
			table.insert(inZone, player)
		end
	end
	safe("GroupService.AssignUnassigned", function()
		local taken: { [string]: boolean } = {}
		local free = GameConfig.Social.MaxGroups
		for _, player in inZone do
			local group = GroupService.GetGroupOf(player)
			if group and not taken[group.id] then
				taken[group.id] = true
				free -= 1
			end
		end
		GroupService.AssignUnassigned(inZone, free)
	end)
	local moving: { Player } = {}
	local entries: { MatchServer.RosterGroup } = {}
	local seen: { [string]: boolean } = {}
	for _, player in inZone do
		local group = GroupService.GetGroupOf(player)
		if group and not seen[group.id] then
			seen[group.id] = true
			local members = GroupService.GetMemberPlayers(group)
			if
				#entries < GameConfig.Social.MaxGroups
				and #moving + #members <= GameConfig.Social.MaxPlayers
			then
				group.locked = true
				table.insert(entries, {
					name = group.name,
					kind = group.kind :: any,
					leaderId = group.leaderId,
					members = table.clone(group.members),
				})
				for _, member in members do
					member:SetAttribute("MovingToMatch", true)
					table.insert(moving, member)
				end
			end
		end
	end
	evaluateLobby(nil)
	if #moving > 0 and not MatchServer.Send(moving, entries) then
		for _, player in moving do
			MatchServer.Failed:Fire(player)
		end
	end
end

-- Solo Mode: this player alone gets an island at once, without a countdown. A lobby server sends them to an own match
-- server. Where the match runs in place (Studio, private server) it is refused while anybody else is here.
function SessionService.StartSolo(player: Player): (boolean, string?)
	if state ~= "Lobby" or MatchServer.IsMatch then
		return false, "NotInLobby"
	end
	local lobby = WorldConfig.Lobby
	if not isPlayerInBox(player, lobby.SoloZoneOffset, lobby.SoloZoneSize) then
		return false, "NotInStartZone"
	end
	local group = GroupService.GetGroupOf(player)
	if group and group.kind ~= "Solo" then
		return false, "LeaveTeamFirst"
	end
	if not MatchServer.IsLobby then
		if #Players:GetPlayers() > 1 then
			return false, "SoloNotAlone"
		end
		GroupService.ForceSolo(player)
		task.spawn(SessionService.BeginSession, true)
		return true, nil
	end
	local solo = GroupService.ForceSolo(player)
	solo.locked = true
	player:SetAttribute("MovingToMatch", true)
	local entry: MatchServer.RosterGroup = {
		name = solo.name,
		kind = "Solo",
		leaderId = player.UserId,
		members = { player.UserId },
	}
	if not MatchServer.Send({ player }, { entry }, true) then
		MatchServer.Failed:Fire(player)
	end
	return true, nil
end

-- Starts a session from the lobby (`solo` = Solo Mode). Returns false if one is already running.
function SessionService.BeginSession(solo: boolean?): boolean
	if state ~= "Lobby" then
		return false
	end
	MatchMode.SetSolo(solo == true)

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
			safe("start kit", function()
				grantStarterKit(player)
				grantDevKit(player)
				SurvivalService.Enroll(player)
			end)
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

	local lastPhase = PhaseService.GetPhase() -- gone after Stop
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
	safe("NightRecordService.SetOpen", function()
		NightRecordService.SetOpen(false)
	end)
	local startedAt = if session then session.startedAt else workspace:GetServerTimeNow()
	safe("VictoryService.SendSummary", function()
		VictoryService.SendSummary(
			reason,
			workspace:GetServerTimeNow() - startedAt,
			if lastPhase then lastPhase.night else 0,
			function(player: Player)
				return NightRecordService.GetTotals(player.UserId)
			end
		)
	end)
	SessionService.Ended:Fire(reason)
	if MatchServer.IsMatch then
		MatchServer.DropRejoin(rejoinable())
	end

	task.delay(GameConfig.Session.EndingDuration, function()
		if MatchServer.IsMatch then
			-- One match per server: everybody goes back to a lobby and this empty server closes by itself.
			while true do
				MatchServer.ReturnToLobby(Players:GetPlayers())
				task.wait(15)
			end
		end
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
	MatchMode.SetSolo(false)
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
