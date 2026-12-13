--!strict
-- TelemetryService (M18, GDD 24.3): simple server log first, no AnalyticsService yet.
-- Observer only: it listens to signals and never changes gameplay. Every line is one
-- "[Telemetry] <json>" print so it can be grepped from the server log.
--   * performance sample every `SampleSeconds`: Heartbeat avg/max (ms), Instance count, memory (MB),
--     player count, average ping (ms)
--   * phase changes, deaths with cause (PvP / Monster / Environment), session start/end timestamps
-- Loads after SessionService. Turn it off with GameConfig.Telemetry.Enabled = false.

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

function TelemetryService.Init() end

function TelemetryService.Start()
	if not CONFIG.Enabled then
		return
	end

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
