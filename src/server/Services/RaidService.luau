--!strict
-- RaidService (M11, GDD 12.3): announces the raid window and boss events to every player.
-- Damage rules stay in BuildingService.DamagePiece; this module only reads the phase.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local MonsterService = require(ServerScriptService.Services.MonsterService)
local PhaseService = require(ServerScriptService.Services.PhaseService)

local RaidService = {}

local function announce(event: string)
	for _, player in Players:GetPlayers() do
		Remotes.get("RaidAlert"):FireClient(player, event)
	end
end

function RaidService.Start()
	MonsterService.BossEvent:Connect(function(event: string, defId: string, teamName: string?)
		Remotes.get("BossAlert"):FireAllClients(event, defId, teamName)
	end)
	PhaseService.PhaseChanged:Connect(function()
		local phase = PhaseService.GetPhase()
		if not phase then
			return
		end
		if phase.name == "NightPreparation" then
			local startedAt = phase.startedAt
			local delay = phase.duration - GameConfig.Raid.WarningLeadSeconds
			task.delay(math.max(0, delay), function()
				local now = PhaseService.GetPhase()
				-- Skip if the session ended or the phase moved on meanwhile.
				if now and now.startedAt == startedAt then
					announce("Soon")
				end
			end)
		elseif phase.name == "RaidActive" then
			announce("Started")
		elseif phase.name == "NightEnding" then
			announce("Ended")
		end
	end)
end

return RaidService
