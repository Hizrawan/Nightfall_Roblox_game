--!strict
-- NightRecordService (M16, GDD 15.1, 19.3.18): the single listener of gameplay events for
-- statistics. It
--   * builds one NightRecord per night (opened at Night Preparation, closed when Night Ending
--     ends, i.e. when the Day phase starts) and sends the Night Report to every player;
--   * feeds the permanent counters of PlayerStatsService from the same validated server events.
-- A session that ends in the middle of a night sends a `partial` report and gives no
-- "Nights Survived" credit. Counters outside a night (deaths, resources, victories) still count
-- for the permanent stats; only the NightRecord is night-scoped.
-- Definitions (PROPOSED where the GDD is silent):
--   * basesRaided   = bases that lost a piece to a raid (Damage / Collapsed) tonight.
--   * basesDefended = bases that were active when Raid Active began, are still active at the end
--                     of the night and lost no piece.
--   * kills (per player) = players defeated + monsters killed.
--   * escapes = players that fled (Flee Victory) tonight.
--   * Players Defeated (permanent) counts one kill per killer-victim pair per session (GDD 8.4);
--     the NightRecord counts every valid defeat.
-- SessionService commands this service (SetOpen / Reset).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local MonsterConfig = require(ReplicatedStorage.Shared.MonsterConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Services = ServerScriptService.Services
local BaseService = require(Services.BaseService)
local BuildingService = require(Services.BuildingService)
local CombatService = require(Services.CombatService)
local GroupService = require(Services.GroupService)
local MonsterService = require(Services.MonsterService)
local PhaseService = require(Services.PhaseService)
local MatchMode = require(ServerScriptService.Systems.MatchMode)
local PlayerStatsService = require(Services.PlayerStatsService)
local ResourceService = require(Services.ResourceService)
local VictoryService = require(Services.VictoryService)

local NightRecordService = {}
NightRecordService.NightSurvived = Signal.new() -- (player, night)
NightRecordService.Defeated = Signal.new() -- (killer)

local open = false
local record: Types.NightRecord? = nil
local diedTonight: { [number]: boolean } = {}
local raidedBases: { [string]: boolean } = {}
local raidBases: { [string]: boolean } = {} -- active when Raid Active began
local activeBases: { [string]: boolean } = {}
local fled: { [number]: boolean } = {} -- whole session: a fled player never survives a night
local countedPairs: { [string]: boolean } = {}
local history: { Types.NightRecord } = {}
local remote: RemoteEvent

local function newRecord(night: number): Types.NightRecord
	return {
		nightNumber = night,
		deaths = { pvp = 0, monster = 0, environment = 0 },
		monsterKills = 0,
		basesRaided = 0,
		basesDefended = 0,
		escapes = 0,
		playersDefeated = 0,
		resourcesGathered = 0,
		perPlayer = {},
		partial = false,
	}
end

local function rowOf(
	rec: Types.NightRecord,
	userId: number
): { survived: boolean, kills: number, deaths: number }
	local row = rec.perPlayer[userId]
	if not row then
		row = { survived = false, kills = 0, deaths = 0 }
		rec.perPlayer[userId] = row
	end
	return row
end

local function alive(player: Player): boolean
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	return humanoid ~= nil and humanoid.Health > 0
end

local function count(set: { [string]: boolean }): number
	local total = 0
	for _ in set do
		total += 1
	end
	return total
end

-- Closes the open record and sends the Night Report to everybody.
local function finalize(partial: boolean)
	local rec = record
	if not rec then
		return
	end
	record = nil
	rec.partial = partial

	if not partial then
		for _, player in Players:GetPlayers() do
			if GroupService.GetGroupOf(player) and not fled[player.UserId] then
				local row = rowOf(rec, player.UserId)
				if not diedTonight[player.UserId] and alive(player) then
					row.survived = true
					PlayerStatsService.Increment(player, "nightsSurvived")
					NightRecordService.NightSurvived:Fire(player, rec.nightNumber)
				end
			end
		end
	end

	rec.basesRaided = count(raidedBases)
	local defended = 0
	for baseId in raidBases do
		if activeBases[baseId] and not raidedBases[baseId] then
			defended += 1
		end
	end
	rec.basesDefended = defended
	table.insert(history, rec)

	local summary = table.clone(rec)
	summary.perPlayer = {}
	for _, player in Players:GetPlayers() do
		local payload: Types.NightReportPayload = {
			record = summary,
			mine = rec.perPlayer[player.UserId],
			lifetime = PlayerStatsService.GetLifetime(player),
			statsAvailable = PlayerStatsService.IsAvailable(player),
		}
		remote:FireClient(player, payload)
	end
end

local function onPhaseChanged(phase: Types.PhaseState)
	if not open then
		return
	end
	if phase.name == "NightPreparation" then
		table.clear(diedTonight)
		table.clear(raidedBases)
		table.clear(raidBases)
		record = newRecord(phase.night)
	elseif phase.name == "RaidActive" then
		if record then
			raidBases = table.clone(activeBases)
		end
	elseif phase.name == "Day" then
		finalize(false)
	end
end

local function onPlayerKilled(victim: Player, killer: Player?, cause: string)
	if not open then
		return
	end
	PlayerStatsService.Increment(victim, "totalDeaths")
	local rec = record
	if rec then
		if cause == "Player" then
			rec.deaths.pvp += 1
		elseif cause == "Monster" then
			rec.deaths.monster += 1
		else
			rec.deaths.environment += 1
		end
		rowOf(rec, victim.UserId).deaths += 1
		diedTonight[victim.UserId] = true
	end
	if cause == "Player" and killer then
		if rec then
			rec.playersDefeated += 1
			rowOf(rec, killer.UserId).kills += 1
		end
		-- Farm limiter (GDD 8.4): the same killer-victim pair counts once per session.
		local pair = `{killer.UserId}:{victim.UserId}`
		if not countedPairs[pair] then
			countedPairs[pair] = true
			PlayerStatsService.Increment(killer, "playersDefeated")
			NightRecordService.Defeated:Fire(killer) -- farm-limited; L3 pays XP on it
		end
	end
end

local function onMonsterKilled(defId: string, killer: Player?)
	local def = MonsterConfig.Get(defId)
	if open and killer and def and def.Kind == "Monster" then -- animals do not count
		PlayerStatsService.Increment(killer, "monstersKilled")
		if def.Boss and def.Element then
			PlayerStatsService.Increment(killer, "dragonsKilled")
		end
	end
	local rec = record
	if not open or not rec then
		return
	end
	rec.monsterKills += 1
	if killer then
		rowOf(rec, killer.UserId).kills += 1
	end
end

local function onGathered(player: Player, _nodeType: string, _itemId: string, added: number)
	if not open or added <= 0 then
		return
	end
	PlayerStatsService.Increment(player, "totalResourcesGathered", added)
	local rec = record
	if rec then
		rec.resourcesGathered += added
	end
end

local function onVictory(victory: VictoryService.Victory)
	if not open then
		return
	end
	local field: string? = nil
	if victory.type == "Flee" then
		field = "successfulEscapes"
		local rec = record
		if rec then
			rec.escapes += #victory.playerIds
		end
	elseif victory.type == "CTF" then
		field = "ctfVictories"
	elseif victory.type == "Surrender" then
		field = "surrenderVictories"
	end
	for _, userId in victory.playerIds do
		if victory.type == "Flee" then
			fled[userId] = true
		end
		local player = Players:GetPlayerByUserId(userId)
		if player and field and not MatchMode.IsSolo() then -- winning without opponents is not a career win
			PlayerStatsService.Increment(player, field)
		end
	end
end

local function onPieceDestroyed(
	_pieceId: string,
	_pieceType: string,
	baseId: string,
	reason: string
)
	if open and record and reason ~= "Demolished" then
		raidedBases[baseId] = true
	end
end

function NightRecordService.Init()
	remote = Remotes.get("NightReport")
end

function NightRecordService.Start()
	PhaseService.PhaseChanged:Connect(onPhaseChanged)
	CombatService.PlayerKilled:Connect(onPlayerKilled)
	MonsterService.MonsterKilled:Connect(onMonsterKilled)
	ResourceService.Gathered:Connect(onGathered)
	VictoryService.Recorded:Connect(onVictory)
	BuildingService.PieceDestroyed:Connect(onPieceDestroyed)
	BaseService.Claimed:Connect(function(base: Types.BaseData)
		activeBases[base.id] = true
	end)
	BaseService.Released:Connect(function(base: Types.BaseData)
		activeBases[base.id] = nil
		raidBases[base.id] = nil
	end)
end

function NightRecordService.SetOpen(isOpen: boolean)
	if isOpen == open then
		return
	end
	if not isOpen then
		finalize(true) -- the session ended in the middle of a night
		open = false
		task.spawn(PlayerStatsService.FlushAll) -- GDD 15.3: save at the end of the session
	else
		open = true
	end
end

-- Records of this session, oldest first (the Victory Summary of M17 will read them).
function NightRecordService.GetHistory(): { Types.NightRecord }
	return history
end

-- A player's totals over the finished nights of this session (Victory Summary).
function NightRecordService.GetTotals(
	userId: number
): { nightsSurvived: number, kills: number, deaths: number }
	local totals = { nightsSurvived = 0, kills = 0, deaths = 0 }
	for _, rec in history do
		local row = rec.perPlayer[userId]
		if row then
			totals.nightsSurvived += if row.survived then 1 else 0
			totals.kills += row.kills
			totals.deaths += row.deaths
		end
	end
	return totals
end

function NightRecordService.Reset()
	open = false
	record = nil
	table.clear(diedTonight)
	table.clear(raidedBases)
	table.clear(raidBases)
	table.clear(activeBases)
	table.clear(fled)
	table.clear(countedPairs)
	table.clear(history)
end

return NightRecordService
