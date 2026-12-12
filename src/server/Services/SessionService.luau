--!strict
-- SessionService (GDD Bab 5, 14, 19.3.1): owns the session state machine
-- Lobby -> Starting -> InSession -> Ending -> Wipe -> Lobby, the lobby countdown, the session
-- id, late join and the wipe. It is the only service allowed to end a session.
-- Lifecycle note: Init/Start are the bootstrap hooks, so the GDD's "Start()" is BeginSession().
-- Not yet implemented (later milestones): PlayerSession records (inventory lives in InventoryService),
-- Night Record / PlayerStats hooks on Ending (M16), reconnect grace (M9+), empty-server pause.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local GroupService = require(ServerScriptService.Services.GroupService)
local InventoryService = require(ServerScriptService.Services.InventoryService)
local PhaseService = require(ServerScriptService.Services.PhaseService)
local ResourceService = require(ServerScriptService.Services.ResourceService)
local SpawnService = require(ServerScriptService.Services.SpawnService)

local state: Types.SessionState = "Lobby"
local session: Types.SessionData? = nil
local sessionToken = 0
local countdownEndsAt: number? = nil
local countdownToken = 0
local forceToken = 0
local forceScheduled = false
local spectators: { [number]: boolean } = {}

local stateRemote: RemoteEvent
local requestRemote: RemoteEvent
local lobbyRemote: RemoteEvent
local snapshotLimiter = RateLimiter.new(5, 10)

local SessionService = {}

-- Fires (newState: SessionState, oldState: SessionState).
SessionService.StateChanged = Signal.new()
-- Fires (reason: string) when a session starts ending. Other services listen to stop work.
SessionService.Ended = Signal.new()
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

local function countdownDuration(): number
	if RunService:IsStudio() then
		return GameConfig.Dev.LobbyCountdown
	end
	return GameConfig.Lobby.CountdownDuration
end

local function sessionDuration(): number
	if RunService:IsStudio() then
		return GameConfig.Dev.SessionDuration
	end
	return GameConfig.Session.MaxDuration
end

local function buildLobbyStatus(playerCount: number): Types.LobbyStatusPayload
	return {
		playerCount = playerCount,
		minPlayers = minPlayers(),
		countdownEndsAt = countdownEndsAt,
	}
end

local function broadcastLobby(playerCount: number)
	lobbyRemote:FireAllClients(buildLobbyStatus(playerCount))
end

local function cancelCountdown()
	countdownToken += 1
	countdownEndsAt = nil
end

local function cancelForce()
	forceToken += 1
	forceScheduled = false
end

-- Start anyway once anyone has waited this long (GDD Bab 5.2: "atau timer habis").
local function scheduleForceStart()
	if forceScheduled then
		return
	end
	forceScheduled = true
	forceToken += 1
	local token = forceToken
	task.delay(GameConfig.Lobby.MaxWait, function()
		if token == forceToken and state == "Lobby" and #Players:GetPlayers() > 0 then
			SessionService.BeginSession()
		end
	end)
end

-- Re-checks whether the lobby countdown should run. `excluding` is a player who is leaving
-- (still listed in Players during PlayerRemoving).
local function evaluateLobby(excluding: Player?)
	if state ~= "Lobby" then
		return
	end
	local count = #Players:GetPlayers()
	if excluding then
		count -= 1
	end

	if count >= 1 then
		scheduleForceStart()
	else
		cancelForce()
	end

	if count >= minPlayers() then
		if countdownEndsAt == nil then
			countdownToken += 1
			local token = countdownToken
			local duration = countdownDuration()
			countdownEndsAt = workspace:GetServerTimeNow() + duration
			task.delay(duration, function()
				if token == countdownToken and state == "Lobby" then
					SessionService.BeginSession()
				end
			end)
		end
	else
		cancelCountdown()
	end
	broadcastLobby(count)
end

local function setState(newState: Types.SessionState)
	local old = state
	state = newState
	-- Group formation is only possible in the lobby.
	GroupService.SetFormationOpen(newState == "Lobby")
	if newState ~= "Lobby" then
		cancelCountdown()
		cancelForce()
		broadcastLobby(#Players:GetPlayers())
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

-- Studio-only: crafting (M5) does not exist yet, so testers get a stone axe and pickaxe.
local function grantDevKit(player: Player)
	if RunService:IsStudio() and GameConfig.Dev.GrantStarterTools then
		InventoryService.AddItem(player, "StoneAxe", 1)
		InventoryService.AddItem(player, "StonePickaxe", 1)
	end
end

-- Late join (GDD Bab 5.4, PROPOSED): Solo until Night 1 ends, otherwise wait as a spectator.
local function handleLatePlayer(player: Player)
	if state ~= "InSession" then
		return
	end
	local phase = PhaseService.GetPhase()
	if phase and phase.day <= GameConfig.LateJoin.LastDay then
		local group = GroupService.ForceSolo(player)
		SpawnService.SpawnLateJoiner(group)
		grantDevKit(player)
	else
		spectators[player.UserId] = true
	end
end

function SessionService.Init()
	stateRemote = Remotes.get("SessionStateChanged")
	requestRemote = Remotes.get("RequestSessionState")
	lobbyRemote = Remotes.get("LobbyStatusChanged")
end

function SessionService.Start()
	requestRemote.OnServerEvent:Connect(function(player: Player)
		-- Takes no arguments, so only rate limiting is needed.
		if not snapshotLimiter:check(player) then
			return
		end
		stateRemote:FireClient(player, buildPayload())
		lobbyRemote:FireClient(player, buildLobbyStatus(#Players:GetPlayers()))
		PhaseService.SendSnapshot(player)
		GroupService.SendSnapshot(player)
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
		spectators[player.UserId] = nil
		if state == "Lobby" then
			evaluateLobby(player)
		end
	end)

	evaluateLobby(nil)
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
	GroupService.AssignUnassignedAsSolo(Players:GetPlayers())
	GroupService.LockAll()
	created.groups = GroupService.GetGroups()
	SpawnService.AllocateInitialSpawns(created.groups)

	setState("InSession")
	InventoryService.Reset()
	ResourceService.SpawnNodes()
	for _, player in Players:GetPlayers() do
		if GroupService.GetGroupOf(player) then
			grantDevKit(player)
		end
	end
	PhaseService.Begin()

	task.delay(sessionDuration(), function()
		if token == sessionToken and SessionService.GetState() == "InSession" then
			SessionService.End("Timeout")
		end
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
	PhaseService.Stop()
	ResourceService.SetGatheringOpen(false)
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
	clearRuntime()
	GroupService.Reset()
	SpawnService.Reset()
	ResourceService.Reset()
	InventoryService.Reset()
	table.clear(spectators)
	session = nil
	SessionService.Wiped:Fire()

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
