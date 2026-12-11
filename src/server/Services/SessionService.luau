--!strict
-- SessionService (GDD Bab 14, 19.3.1): owns the session state machine
-- Lobby -> Starting -> InSession -> Ending -> Wipe -> Lobby, the session id and the wipe.
-- It is the only service allowed to end a session. Lifecycle note: Init/Start are the
-- bootstrap hooks, so the GDD's "Start()" is BeginSession() here.
-- Not yet implemented (later milestones): RegisterPlayer (needs GroupService, M3),
-- Night Record / PlayerStats hooks on Ending (M16), empty-server pause.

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
local PhaseService = require(ServerScriptService.Services.PhaseService)

local state: Types.SessionState = "Lobby"
local session: Types.SessionData? = nil
local sessionToken = 0

local stateRemote: RemoteEvent
local requestRemote: RemoteEvent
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

local function setState(newState: Types.SessionState)
	local old = state
	state = newState
	stateRemote:FireAllClients(buildPayload())
	SessionService.StateChanged:Fire(newState, old)
end

local function sessionDuration(): number
	if RunService:IsStudio() then
		return GameConfig.Dev.SessionDuration
	end
	return GameConfig.Session.MaxDuration
end

local function clearRuntime()
	local runtime = workspace:FindFirstChild("Runtime")
	if runtime then
		runtime:ClearAllChildren()
	end
end

function SessionService.Init()
	stateRemote = Remotes.get("SessionStateChanged")
	requestRemote = Remotes.get("RequestSessionState")
end

function SessionService.Start()
	requestRemote.OnServerEvent:Connect(function(player: Player)
		-- Takes no arguments, so only rate limiting is needed.
		if not snapshotLimiter:check(player) then
			return
		end
		stateRemote:FireClient(player, buildPayload())
		PhaseService.SendSnapshot(player)
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		snapshotLimiter:clear(player)
	end)

	-- Studio convenience: skip the lobby and start as soon as someone is present.
	if RunService:IsStudio() and GameConfig.Dev.AutoStartInStudio then
		local function tryAutoStart()
			if state == "Lobby" and #Players:GetPlayers() > 0 then
				SessionService.BeginSession()
			end
		end
		SessionService.StateChanged:Connect(function(newState: Types.SessionState)
			if newState == "Lobby" then
				task.defer(tryAutoStart)
			end
		end)
		if #Players:GetPlayers() == 0 then
			Players.PlayerAdded:Wait()
		end
		tryAutoStart()
	end
end

-- Starts a session from the lobby. Returns false if one is already running.
-- Until player formation exists (M3) this goes straight Starting -> InSession.
function SessionService.BeginSession(): boolean
	if state ~= "Lobby" then
		return false
	end

	sessionToken += 1
	local token = sessionToken

	session = {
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
	setState("Starting")
	setState("InSession")
	PhaseService.Begin()

	task.delay(sessionDuration(), function()
		if token == sessionToken and state == "InSession" then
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
	SessionService.Ended:Fire(reason)

	task.delay(GameConfig.Session.EndingDuration, function()
		if token == sessionToken and state == "Ending" then
			SessionService.Wipe()
		end
	end)
end

-- Clears all session state and returns to the lobby. Only valid from Ending.
function SessionService.Wipe()
	if state ~= "Ending" then
		return
	end
	setState("Wipe")
	clearRuntime()
	session = nil
	SessionService.Wiped:Fire()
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

return SessionService
