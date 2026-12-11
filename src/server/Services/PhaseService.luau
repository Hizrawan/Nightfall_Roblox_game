--!strict
-- PhaseService (GDD Bab 10, 19.3.2): runs Day -> NightPreparation -> RaidActive -> NightEnding.
-- Timestamp-based (workspace:GetServerTimeNow), never accumulated dt, so server lag
-- cannot stretch a phase. Durations come from GameConfig.Phases.
-- Lifecycle note: Init/Start are the bootstrap hooks; the GDD's "Start()/Stop()" are
-- named Begin()/Stop() here to avoid clashing with them.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)

local ORDER: { Types.PhaseName } = { "Day", "NightPreparation", "RaidActive", "NightEnding" }

local PHASE_CONFIG: { [Types.PhaseName]: { Duration: number, MinDuration: number } } = {
	Day = GameConfig.Phases.Day,
	NightPreparation = GameConfig.Phases.NightPreparation,
	RaidActive = GameConfig.Phases.RaidActive,
	NightEnding = GameConfig.Phases.NightEnding,
}

local TICK_INTERVAL = 0.25

local phaseRemote: RemoteEvent
local current: Types.PhaseState? = nil
local running = false
local runToken = 0
local orderIndex = 1
local dayCount = 0
local nightCount = 0

local PhaseService = {}

-- Fires (phase: Types.PhaseState) whenever a new phase begins.
PhaseService.PhaseChanged = Signal.new()

local function enterPhase(name: Types.PhaseName, startedAt: number)
	local config = PHASE_CONFIG[name]
	-- Enforce the minimum so a bad config value cannot spin the loop.
	local duration = math.max(config.Duration, config.MinDuration)

	if name == "Day" then
		dayCount += 1
	elseif name == "NightPreparation" then
		nightCount += 1
	end

	local phase: Types.PhaseState = {
		name = name,
		startedAt = startedAt,
		duration = duration,
		night = nightCount,
		day = dayCount,
	}
	table.freeze(phase)
	current = phase

	phaseRemote:FireAllClients(phase)
	PhaseService.PhaseChanged:Fire(phase)
end

function PhaseService.Init()
	phaseRemote = Remotes.get("PhaseChanged")
end

function PhaseService.Start()
	-- Nothing runs until SessionService calls Begin().
end

function PhaseService.Begin()
	if running then
		return
	end
	running = true
	runToken += 1
	local token = runToken

	dayCount = 0
	nightCount = 0
	orderIndex = 1
	enterPhase(ORDER[orderIndex], workspace:GetServerTimeNow())

	task.spawn(function()
		while running and token == runToken do
			task.wait(TICK_INTERVAL)
			local phase = current
			if running and token == runToken and phase then
				local endsAt = phase.startedAt + phase.duration
				if workspace:GetServerTimeNow() >= endsAt then
					orderIndex = orderIndex % #ORDER + 1
					-- Chain from the previous end time so ticks cannot accumulate drift.
					enterPhase(ORDER[orderIndex], endsAt)
				end
			end
		end
	end)
end

function PhaseService.Stop()
	running = false
	runToken += 1
	current = nil
end

function PhaseService.GetPhase(): Types.PhaseState?
	return current
end

function PhaseService.GetTimeRemaining(): number
	local phase = current
	if not phase then
		return 0
	end
	return math.max(0, phase.startedAt + phase.duration - workspace:GetServerTimeNow())
end

function PhaseService.IsRaidActive(): boolean
	local phase = current
	return phase ~= nil and phase.name == "RaidActive"
end

-- Sends the current phase to one player (late join / controller start).
function PhaseService.SendSnapshot(player: Player)
	local phase = current
	if phase then
		phaseRemote:FireClient(player, phase)
	end
end

return PhaseService
