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

function PhaseController.GetPhase(): Types.PhaseState?
	return currentPhase
end

function PhaseController.GetSessionState(): Types.SessionState
	return sessionState
end

function PhaseController.Start()
	local sessionRemote = Remotes.get("SessionStateChanged")
	local phaseRemote = Remotes.get("PhaseChanged")
	local requestRemote = Remotes.get("RequestSessionState")

	sessionRemote.OnClientEvent:Connect(function(payload: Types.SessionStatePayload)
		sessionState = payload.state
		if payload.state ~= "InSession" and payload.state ~= "Starting" then
			currentPhase = nil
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
