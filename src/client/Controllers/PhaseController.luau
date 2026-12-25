--!strict
-- PhaseController: mirrors server session/phase state and drives Lighting.ClockTime
-- locally from workspace:GetServerTimeNow() (GDD Bab 10.1). Visual only: gameplay
-- decisions are made by the server, never from ClockTime.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)

local CLOCK_TIME: { [Types.PhaseName]: { From: number, To: number } } = {
	Day = GameConfig.Visual.ClockTime.Day,
	NightPreparation = GameConfig.Visual.ClockTime.NightPreparation,
	RaidActive = GameConfig.Visual.ClockTime.RaidActive,
	NightEnding = GameConfig.Visual.ClockTime.NightEnding,
}

local PHASE_CONFIG: { [Types.PhaseName]: { Duration: number, MinDuration: number } } = {
	Day = GameConfig.Phases.Day,
	NightPreparation = GameConfig.Phases.NightPreparation,
	RaidActive = GameConfig.Phases.RaidActive,
	NightEnding = GameConfig.Phases.NightEnding,
}
local PHASE_ORDER: { Types.PhaseName } = { "Day", "NightPreparation", "RaidActive", "NightEnding" }

local currentPhase: Types.PhaseState? = nil
local sessionState: Types.SessionState = "Lobby"

local PhaseController = {}

-- Fires (phase: PhaseState?) when the phase changes or the session stops running.
-- HUD code (M17) connects here.
PhaseController.Changed = Signal.new()
-- Fires (payload: SessionStatePayload) whenever the server session state changes.
PhaseController.SessionChanged = Signal.new()

local function clockTimeFor(phase: Types.PhaseState): number
	local range = CLOCK_TIME[phase.name]
	local alpha =
		math.clamp((workspace:GetServerTimeNow() - phase.startedAt) / phase.duration, 0, 1)
	local from = range.From
	local to = range.To
	if to < from then
		to += 24 -- wraps past midnight (e.g. RaidActive 20 -> 4)
	end
	return (from + (to - from) * alpha) % 24
end

-- Same clamp PhaseService applies, so client and server agree on every phase length.
local function configuredDuration(name: Types.PhaseName): number
	local config = PHASE_CONFIG[name]
	return math.max(config.Duration, config.MinDuration)
end

function PhaseController.GetPhase(): Types.PhaseState?
	return currentPhase
end

export type Countdowns = {
	phaseRemaining: number, -- seconds left in the current phase
	untilNight: number?, -- seconds until NightPreparation starts (nil during the night)
	untilDawn: number?, -- seconds until the next Day starts (nil during the day)
}

-- Display-only countdowns derived from the server phase timestamps (GDD Bab 10.1).
-- Returns nil while no session phase is running. Never use these for gameplay decisions.
function PhaseController.GetCountdowns(): Countdowns?
	local phase = currentPhase
	if not phase then
		return nil
	end
	local remaining = math.max(0, phase.startedAt + phase.duration - workspace:GetServerTimeNow())

	if phase.name == "Day" then
		return { phaseRemaining = remaining, untilNight = remaining, untilDawn = nil }
	end

	-- Night phases: add the full length of every night phase still to come.
	local untilDawn = remaining
	local currentIndex = table.find(PHASE_ORDER, phase.name) or #PHASE_ORDER
	for index = currentIndex + 1, #PHASE_ORDER do
		untilDawn += configuredDuration(PHASE_ORDER[index])
	end
	return { phaseRemaining = remaining, untilNight = nil, untilDawn = untilDawn }
end

function PhaseController.GetSessionState(): Types.SessionState
	return sessionState
end

-- True while the player is in the lobby (menu panels that only make sense there hide outside it). A match server also has
-- the state "Lobby" for the moment before its match starts: that is not the lobby.
function PhaseController.IsLobby(): boolean
	return sessionState == "Lobby" and workspace:GetAttribute("MatchServer") ~= true
end

function PhaseController.Start()
	local sessionRemote = Remotes.get("SessionStateChanged")
	local phaseRemote = Remotes.get("PhaseChanged")
	local requestRemote = Remotes.get("RequestSessionState")

	sessionRemote.OnClientEvent:Connect(function(payload: Types.SessionStatePayload)
		sessionState = payload.state
		if payload.state ~= "InSession" and payload.state ~= "Starting" then
			currentPhase = nil
			Lighting.ClockTime = GameConfig.Visual.LobbyClockTime
			PhaseController.Changed:Fire(nil)
		end
		PhaseController.SessionChanged:Fire(payload)
	end)

	phaseRemote.OnClientEvent:Connect(function(phase: Types.PhaseState)
		currentPhase = phase
		PhaseController.Changed:Fire(phase)
	end)

	RunService.RenderStepped:Connect(function()
		local phase = currentPhase
		if phase then
			Lighting.ClockTime = clockTimeFor(phase)
		end
	end)

	-- Listeners are connected: ask for a full snapshot (covers late join).
	requestRemote:FireServer()
end

return PhaseController
