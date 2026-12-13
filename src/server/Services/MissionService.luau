--!strict
-- MissionService (lobby hub): daily missions. Every UTC day has three missions - one per tier -
-- picked from ShopConfig.Missions with a seed made from the date, so every player and every server
-- sees the same ones with no shared storage. Progress comes from validated server events only
-- (gathering, monster kills, crafting, stations, surviving a night, PvP defeats, Flee, CTF) and
-- therefore only grows during a session. Finishing a mission pays its stars immediately; stars
-- unlock free titles (ShopService) and feed the "Mission stars" leaderboard.
-- Persistence is PlayerProfileService's: progress is stored per UTC date and a new day starts fresh.
-- Fires Changed(player, completedMissionId?) when progress changed or a mission was completed.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local ShopConfig = require(ReplicatedStorage.Shared.ShopConfig)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local Services = ServerScriptService.Services
local CombatService = require(Services.CombatService)
local CraftingService = require(Services.CraftingService)
local MonsterService = require(Services.MonsterService)
local NightRecordService = require(Services.NightRecordService)
local PlayerProfileService = require(Services.PlayerProfileService)
local ResourceService = require(Services.ResourceService)
local StationService = require(Services.StationService)
local VictoryService = require(Services.VictoryService)

local MissionService = {}

-- Fires (player: Player, completedMissionId: string?).
MissionService.Changed = Signal.new()

local SECONDS_PER_DAY = 86400

local function todayKey(): string
	return os.date("!%Y-%m-%d") :: string
end

-- The three missions of a UTC day ("YYYY-MM-DD"): one per tier, deterministic from the date.
function MissionService.MissionsFor(dateKey: string): { ShopConfig.MissionDef }
	local year, month, day = string.match(dateKey, "^(%d+)-(%d+)-(%d+)$")
	local seed = (tonumber(year) or 0) * 10000 + (tonumber(month) or 0) * 100 + (tonumber(day) or 0)
	local rng = Random.new(seed)
	local picked: { ShopConfig.MissionDef } = {}
	for tier = 1, 3 do
		local pool: { ShopConfig.MissionDef } = {}
		for _, mission in ShopConfig.Missions do
			if mission.Tier == tier then
				table.insert(pool, mission)
			end
		end
		if #pool > 0 then
			table.insert(picked, pool[rng:NextInteger(1, #pool)])
		end
	end
	return picked
end

function MissionService.SecondsUntilReset(): number
	return SECONDS_PER_DAY - (os.time() % SECONDS_PER_DAY)
end

-- Starts a fresh day for the player if the stored progress belongs to an earlier date.
local function ensureToday(player: Player): PlayerProfileService.Profile?
	local profile = PlayerProfileService.GetMissionState(player)
	if not profile then
		return nil
	end
	local today = todayKey()
	if profile.missionDate ~= today then
		profile.missionDate = today
		table.clear(profile.missionProgress)
		table.clear(profile.missionDone)
		PlayerProfileService.MarkDirty(player)
	end
	return profile
end

-- Today's missions with this player's progress.
function MissionService.GetMissions(player: Player): { Types.HubMission }
	local list: { Types.HubMission } = {}
	local profile = ensureToday(player)
	if not profile then
		return list
	end
	for _, mission in MissionService.MissionsFor(profile.missionDate) do
		table.insert(list, {
			id = mission.Id,
			target = mission.Target,
			progress = math.min(mission.Target, profile.missionProgress[mission.Id] or 0),
			stars = mission.Stars,
			done = profile.missionDone[mission.Id] == true,
		})
	end
	return list
end

-- Server events only. `event` is one of the ShopConfig mission events.
function MissionService.Add(player: Player, event: string, amount: number)
	if amount <= 0 then
		return
	end
	local profile = ensureToday(player)
	if not profile then
		return
	end
	local changed = false
	local completed: string? = nil
	for _, mission in MissionService.MissionsFor(profile.missionDate) do
		if mission.Event == event and not profile.missionDone[mission.Id] then
			local progress =
				math.min(mission.Target, (profile.missionProgress[mission.Id] or 0) + amount)
			profile.missionProgress[mission.Id] = progress
			changed = true
			if progress >= mission.Target then
				profile.missionDone[mission.Id] = true
				PlayerProfileService.AddStars(player, mission.Stars)
				completed = mission.Id
			end
		end
	end
	if changed then
		PlayerProfileService.MarkDirty(player)
		MissionService.Changed:Fire(player, completed)
	end
end

local function userAdd(userId: number, event: string, amount: number)
	local player = Players:GetPlayerByUserId(userId)
	if player then
		MissionService.Add(player, event, amount)
	end
end

function MissionService.Init() end

function MissionService.Start()
	ResourceService.Gathered:Connect(
		function(player: Player, _nodeType: string, _itemId: string, added: number)
			MissionService.Add(player, "Gather", added)
		end
	)
	MonsterService.MonsterKilled:Connect(function(_defId: string, killer: Player?)
		if killer then
			MissionService.Add(killer, "Monster", 1)
		end
	end)
	CraftingService.Crafted:Connect(function(player: Player)
		MissionService.Add(player, "Craft", 1)
	end)
	StationService.Placed:Connect(function(player: Player)
		MissionService.Add(player, "Station", 1)
	end)
	NightRecordService.NightSurvived:Connect(function(player: Player)
		MissionService.Add(player, "Survive", 1)
	end)
	CombatService.PlayerKilled:Connect(function(_victim: Player, killer: Player?, cause: string)
		if killer and cause == "Player" then
			MissionService.Add(killer, "Defeat", 1)
		end
	end)
	VictoryService.Recorded:Connect(function(victory: VictoryService.Victory)
		local event = if victory.type == "Flee"
			then "Flee"
			elseif victory.type == "CTF" then "CTF"
			else nil
		if event then
			for _, userId in victory.playerIds do
				userAdd(userId, event, 1)
			end
		end
	end)

	-- Midnight UTC: everybody online starts the new day (also tells their UI).
	local lastDay = todayKey()
	while true do
		task.wait(30)
		local day = todayKey()
		if day ~= lastDay then
			lastDay = day
			for _, player in Players:GetPlayers() do
				if PlayerProfileService.IsAvailable(player) then
					ensureToday(player)
					MissionService.Changed:Fire(player, nil)
				end
			end
		end
	end
end

return MissionService
