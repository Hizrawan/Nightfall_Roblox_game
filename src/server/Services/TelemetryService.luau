--!strict
-- TelemetryService (M18, GDD 24.3): server log, plus the playtest events in Roblox Analytics (Creator Hub > Analytics):
-- Join, MatchStart, FirstCraft, Night1Done, Down, MatchEnd. In Studio they are only printed.
-- Observer only: it listens to signals and never changes gameplay. Every line is one
-- "[Telemetry] <json>" print so it can be grepped from the server log.
--   * performance sample every `SampleSeconds`: Heartbeat avg/max (ms), Instance count, memory (MB),
--     player count, average ping (ms)
--   * phase changes, deaths with cause (PvP / Monster / Environment), session start/end timestamps
-- Loads after SessionService. Turn it off with GameConfig.Telemetry.Enabled = false.

local AnalyticsService = game:GetService("AnalyticsService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local Stats = game:GetService("Stats")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Types = require(ReplicatedStorage.Shared.Types)
local Services = ServerScriptService.Services
local CombatService = require(Services.CombatService)
local CraftingService = require(Services.CraftingService)
local GroupService = require(Services.GroupService)
local PhaseService = require(Services.PhaseService)
local SessionService = require(Services.SessionService)

local CONFIG = GameConfig.Telemetry

local TelemetryService = {}

local frameSum = 0
local frameMax = 0
local frameCount = 0

local function log(event: string, fields: { [string]: any }?)
	if not CONFIG.Enabled then
		return
	end
	local line: { [string]: any } = {
		event = event,
		t = math.floor(workspace:GetServerTimeNow()),
		session = SessionService.GetSessionId(),
		version = GameConfig.Release.Version,
	}
	if fields then
		for key, value in fields do
			line[key] = value
		end
	end
	local ok, encoded = pcall(HttpService.JSONEncode, HttpService, line)
	if ok then
		print("[Telemetry] " .. encoded)
	end
end

-- Public so other services can log sensitive actions later (GDD Bab 21: kill, pickup, extraction).
function TelemetryService.Log(event: string, fields: { [string]: any }?)
	log(event, fields)
end

local function sample()
	local ping = 0
	local players = Players:GetPlayers()
	for _, player in players do
		ping += player:GetNetworkPing() * 1000
	end
	local avgFrame = if frameCount > 0 then frameSum / frameCount else 0
	log("perf", {
		heartbeatAvgMs = math.floor(avgFrame * 10000) / 10,
		heartbeatMaxMs = math.floor(frameMax * 10000) / 10,
		instances = Stats.InstanceCount,
		memoryMB = math.floor(Stats:GetTotalMemoryUsageMb()),
		players = #players,
		pingAvgMs = if #players > 0 then math.floor(ping / #players) else 0,
	})
	frameSum, frameMax, frameCount = 0, 0, 0
end

-- The first four are also steps of the new-player funnel (each counted once per player by Roblox).
local FUNNEL: { [string]: number } = { Join = 1, MatchStart = 2, FirstCraft = 3, Night1Done = 4 }

local function track(player: Player, event: string, value: number?, detail: string?)
	log("analytics", { name = event, player = player.UserId, value = value, detail = detail })
	if RunService:IsStudio() then
		return
	end
	local ok, err = pcall(function()
		local fields = if detail
			then { [Enum.AnalyticsCustomFieldKeys.CustomField01.Name] = detail }
			else nil
		AnalyticsService:LogCustomEvent(player, event, value or 1, fields)
		local step = FUNNEL[event]
		if step then
			AnalyticsService:LogOnboardingFunnelStepEvent(player, step, event)
		end
	end)
	if not ok then
		warn(`[TelemetryService] analytics {event}: {tostring(err)}`)
	end
end

local function trackPlaytest()
	local playing: { [Player]: number } = {} -- when their match started
	local crafted: { [Player]: boolean } = {}

	local function joined(player: Player)
		-- Coming from another server of this place (lobby <-> match) is not a new visit.
		if player:GetJoinData().SourcePlaceId ~= game.PlaceId then
			track(player, "Join")
		end
	end
	Players.PlayerAdded:Connect(joined)
	for _, player in Players:GetPlayers() do
		task.spawn(joined, player)
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		local since = playing[player]
		if since then
			track(player, "MatchEnd", math.floor(os.clock() - since), "Left")
		end
		playing[player] = nil
		crafted[player] = nil
	end)

	local function finish(player: Player, result: string)
		local since = playing[player]
		if since then
			playing[player] = nil
			track(player, "MatchEnd", math.floor(os.clock() - since), result)
		end
	end
	SessionService.StateChanged:Connect(function(state: string)
		if state == "InSession" then
			table.clear(crafted)
			for _, player in Players:GetPlayers() do
				local group = GroupService.GetGroupOf(player)
				if group then
					playing[player] = os.clock()
					track(player, "MatchStart", #group.members, group.kind)
				end
			end
		end
	end)
	SessionService.Eliminated:Connect(function(player: Player)
		finish(player, "Defeated")
	end)
	SessionService.Ended:Connect(function(reason: string)
		for player in table.clone(playing) do
			finish(player, reason)
		end
	end)
	CraftingService.Crafted:Connect(function(player: Player, recipeId: string)
		if not crafted[player] then
			crafted[player] = true
			track(player, "FirstCraft", 1, recipeId)
		end
	end)
	-- Dawn after night 1, for everybody still in the match (also a player who is down at that moment).
	PhaseService.PhaseChanged:Connect(function(phase: Types.PhaseState)
		if phase.name == "Day" and phase.night == 1 then
			for player in playing do
				track(
					player,
					"Night1Done",
					1,
					if player:GetAttribute("Downed") == true then "Down" else "Standing"
				)
			end
		end
	end)
	CombatService.PlayerKilled:Connect(function(victim: Player, _killer: Player?, cause: string)
		track(victim, "Down", 1, cause)
	end)
end

function TelemetryService.Init() end

function TelemetryService.Start()
	if not CONFIG.Enabled then
		return
	end

	trackPlaytest()

	RunService.Heartbeat:Connect(function(dt: number)
		frameSum += dt
		frameCount += 1
		if dt > frameMax then
			frameMax = dt
		end
	end)

	PhaseService.PhaseChanged:Connect(function(phase: Types.PhaseState)
		log("phase", { name = phase.name, night = phase.night, day = phase.day })
	end)

	CombatService.PlayerKilled:Connect(function(victim: Player, killer: Player?, cause: string)
		log("death", {
			victim = victim.UserId,
			killer = if killer then killer.UserId else nil,
			cause = cause,
		})
	end)

	while true do
		task.wait(CONFIG.SampleSeconds)
		local ok, err = pcall(sample)
		if not ok then
			warn("[TelemetryService] sample error: " .. tostring(err))
		end
	end
end

return TelemetryService
