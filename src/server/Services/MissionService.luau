--!strict
-- MissionService (L5, GDD Phase 2 Bab 6): daily and weekly missions. LISTENS to core services (they never
-- call it), keeps the missions inside PlayerProgression.missions and pays through RewardService.
--
-- Rules (do not weaken):
--   * SERVER-SIDE PROGRESS. Progress comes only from core signals turned into events (Gather, Piece, Night...).
--     No remote carries progress; MissionClaim / MissionReroll carry only a scope and a mission id, and the
--     server re-reads everything else (target, coins, ownership of the mission) from its own data and config.
--   * IN SESSION ONLY (Bab 6.1). Events outside an active session are ignored; the one exception is the
--     "session finished" event, which fires at the moment the session ends.
--   * PER-SESSION LIMIT (Bab 6.4). A mission with SessionLimit gains at most that much from one session.
--   * IDEMPOTENT PAYMENT. The reward id is `Mission:<D|W><period>:<missionId>` (MissionMath.RewardId), so a
--     double claim, a retry or a rejoin can never pay twice. The claimed flag is saved after the payment; if
--     that save is lost the next claim answers Duplicate and just sets the flag.
--   * RESETS 00:00 WIB (Bab 6.2). `ensureCurrent` replaces unfinished missions at the first contact after a
--     reset; a finished-but-unclaimed mission stays claimable for one more period and is paid automatically
--     at the following reset (never lost). Payment happens BEFORE the list is replaced.
-- Remotes: MissionClaim(scope, missionId), MissionReroll(missionId) (C->S), MissionResult (S->C feedback).
-- The mission list itself reaches the client inside ProgressionUpdated (ClientProgression.missions).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local MissionConfig = require(ReplicatedStorage.Shared.MissionConfig)
local MissionMath = require(ReplicatedStorage.Shared.MissionMath)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Systems = ServerScriptService.Systems
local RateLimiter = require(Systems.RateLimiter)
local Services = ServerScriptService.Services
local BuildingService = require(Services.BuildingService)
local CraftingService = require(Services.CraftingService)
local GroupService = require(Services.GroupService)
local MonsterService = require(Services.MonsterService)
local NightRecordService = require(Services.NightRecordService)
local ProgressionService = require(Services.ProgressionService)
local ResourceService = require(Services.ResourceService)
local RewardService = require(Services.RewardService)
local SessionService = require(Services.SessionService)
local VictoryService = require(Services.VictoryService)

export type ResultPayload = MissionMath.ResultPayload

local SETTINGS = MissionConfig.Settings
local POOL = MissionConfig.Pool
local BY_ID = MissionConfig.ById
local MAX_ID = 64

local MissionService = {}

local resultRemote: RemoteEvent
local claimRemote: RemoteEvent
local rerollRemote: RemoteEvent
local claimLimiter = RateLimiter.new(SETTINGS.ClaimRateLimit.Max, SETTINGS.ClaimRateLimit.Window)
local rerollLimiter = RateLimiter.new(SETTINGS.RerollRateLimit.Max, SETTINGS.RerollRateLimit.Window)
local rng = Random.new()

local function roll(): number
	return rng:NextNumber()
end

-- Memory of the running session (cleared at the wipe). Keys start with the session id.
local limitUsed: { [string]: number } = {} -- session limit counters
local craftedTools: { [string]: boolean } = {} -- distinct tool crafts
local nightsSurvived: { [string]: number } = {} -- nights survived in this session, per player
local sessionCounted: { [string]: boolean } = {} -- "session finished" already counted

-- Players whose mission lists are known to be current for this day and week (avoids a data copy per event).
local currentFor: { [number]: { day: number, week: number } } = {}

local function keys(): (number, number)
	local now = os.time()
	return MissionMath.DayKey(now, SETTINGS.UtcOffsetHours),
		MissionMath.WeekKey(now, SETTINGS.UtcOffsetHours)
end

local function send(player: Player, payload: ResultPayload)
	if player.Parent ~= nil then
		resultRemote:FireClient(player, payload)
	end
end

local function paidOrDuplicate(status: string): boolean
	return status == "Granted" or status == "Duplicate"
end

-- Replaces the lists when a new day / week has started. True when the player's missions are current.
-- Finished missions that were never claimed over two resets are paid first (idempotent), then dropped.
local function ensureCurrent(player: Player): boolean
	local day, week = keys()
	local known = currentFor[player.UserId]
	if known and known.day == day and known.week == week then
		return true
	end
	local data = ProgressionService.Get(player)
	if not data then
		return false
	end
	local now = os.time()
	if MissionMath.NeedsRefresh(data.missions, now, SETTINGS) then
		local _, auto = MissionMath.Refresh(data.missions, now, SETTINGS, POOL, BY_ID, roll)
		local paid: { [string]: boolean } = {}
		for _, item in auto do
			local def = BY_ID[item.mission.missionId]
			local id = MissionMath.RewardId(item.scope, item.mission)
			local result = RewardService.Grant(
				player,
				{ rewardId = id, source = "Mission", coins = def.Coins }
			)
			if not paidOrDuplicate(result.status) then
				return false -- retried at the next contact; nothing was dropped
			end
			paid[id] = true
		end
		local committed = ProgressionService.Mutate(player, function(mutable)
			local fresh, again =
				MissionMath.Refresh(mutable.missions, os.time(), SETTINGS, POOL, BY_ID, roll)
			for _, item in again do
				if not paid[MissionMath.RewardId(item.scope, item.mission)] then
					return false -- the list changed since we paid: start over next time
				end
			end
			mutable.missions = fresh
			return true
		end)
		if not committed then
			return false
		end
	end
	currentFor[player.UserId] = { day = day, week = week }
	return true
end

-- Applies one event to every open mission of the player that listens to it.
local function advance(player: Player, event: MissionMath.Event, allowOutsideSession: boolean?)
	if not allowOutsideSession and not SessionService.IsInSession() then
		return
	end
	if type(event.amount) ~= "number" or event.amount ~= event.amount or event.amount <= 0 then
		return
	end
	if not ensureCurrent(player) then
		return
	end
	local sessionId = SessionService.GetSessionId() or "-"
	local gained: { [string]: number } = {}
	local completed: { { scope: string, missionId: string } } = {}
	local committed = ProgressionService.Mutate(player, function(data)
		table.clear(gained)
		table.clear(completed)
		local changed = false
		for _, scope in { "Daily", "Weekly" } do
			local list = if scope == "Daily" then data.missions.daily else data.missions.weekly
			for _, mission in list do
				if mission.claimed or MissionMath.IsComplete(mission) then
					continue
				end
				local def = BY_ID[mission.missionId]
				if not def or not MissionMath.Matches(def, event) then
					continue
				end
				local key = `{sessionId}:{player.UserId}:{mission.missionId}:{mission.period}`
				local allowed = MissionMath.SessionAllowance(def, limitUsed[key] or 0, event.amount)
				local after = MissionMath.Advance(mission, def, allowed)
				if after ~= mission.progress then
					gained[key] = after - mission.progress
					mission.progress = after
					changed = true
					if MissionMath.IsComplete(mission) then
						table.insert(completed, { scope = scope, missionId = mission.missionId })
					end
				end
			end
		end
		return changed -- false cancels: nothing is saved when no mission cared
	end)
	if not committed then
		return
	end
	for key, amount in gained do
		limitUsed[key] = (limitUsed[key] or 0) + amount
	end
	for _, item in completed do
		send(player, {
			action = "Completed",
			ok = true,
			code = "Completed",
			scope = item.scope,
			missionId = item.missionId,
		})
	end
end

local function findMission(
	list: { MissionMath.Mission },
	missionId: string,
	wantComplete: boolean
): MissionMath.Mission?
	for _, mission in list do
		if
			mission.missionId == missionId
			and not mission.claimed
			and MissionMath.IsComplete(mission) == wantComplete
		then
			return mission
		end
	end
	return nil
end

local function fail(action: string, code: string, scope: string?, missionId: string?): ResultPayload
	return { action = action, ok = false, code = code, scope = scope, missionId = missionId }
end

-- Pays a finished mission. Codes: Claimed | Unavailable | NotReady | UnknownMission | <RewardService status>.
function MissionService.Claim(player: Player, scope: string, missionId: string): ResultPayload
	if
		(scope ~= "Daily" and scope ~= "Weekly")
		or type(missionId) ~= "string"
		or #missionId == 0
		or #missionId > MAX_ID
	then
		return fail("Claim", "Invalid", nil, nil)
	end
	if not ensureCurrent(player) then
		return fail("Claim", "Unavailable", scope, missionId)
	end
	local data = ProgressionService.Get(player)
	if not data then
		return fail("Claim", "Unavailable", scope, missionId)
	end
	local def = BY_ID[missionId]
	if not def or def.Scope ~= scope then
		return fail("Claim", "UnknownMission", scope, missionId)
	end
	local list = if scope == "Daily" then data.missions.daily else data.missions.weekly
	local mission = findMission(list, missionId, true)
	if not mission then
		return fail("Claim", "NotReady", scope, missionId)
	end
	local period = mission.period
	local paid = RewardService.Grant(player, {
		rewardId = MissionMath.RewardId(scope, mission),
		source = "Mission",
		coins = def.Coins,
	})
	if not paidOrDuplicate(paid.status) then
		return fail("Claim", paid.status, scope, missionId)
	end
	ProgressionService.Mutate(player, function(mutable)
		local target = if scope == "Daily" then mutable.missions.daily else mutable.missions.weekly
		for _, item in target do
			if item.missionId == missionId and item.period == period and not item.claimed then
				item.claimed = true
				return true
			end
		end
		return false
	end)
	return {
		action = "Claim",
		ok = true,
		code = "Claimed",
		scope = scope,
		missionId = missionId,
		coins = paid.coins,
	}
end

-- Swaps one unfinished daily mission for another of the same difficulty, once per day (Q-05).
-- Codes: Rerolled | Unavailable | NoReroll | NotReady | NoCandidate | UnknownMission.
function MissionService.Reroll(player: Player, missionId: string): ResultPayload
	if type(missionId) ~= "string" or #missionId == 0 or #missionId > MAX_ID then
		return fail("Reroll", "Invalid", "Daily", nil)
	end
	if not ensureCurrent(player) then
		return fail("Reroll", "Unavailable", "Daily", missionId)
	end
	local outcome = "Unavailable"
	local committed = ProgressionService.Mutate(player, function(data)
		local state = data.missions
		if state.rerollUsedDay ~= nil and state.rerollUsedDay >= state.dayKey then
			outcome = "NoReroll"
			return false
		end
		local current = findMission(state.daily, missionId, false)
		if not current then
			outcome = "NotReady"
			return false
		end
		if current.period ~= state.dayKey then
			outcome = "NotReady"
			return false
		end
		local pick =
			MissionMath.RerollPick(POOL, BY_ID, state.daily, current, state.dayKey, SETTINGS, roll)
		if not pick then
			outcome = "NoCandidate"
			return false -- the reroll is not used up
		end
		for index, mission in state.daily do
			if mission == current then
				state.daily[index] = MissionMath.NewMission(pick, state.dayKey)
				break
			end
		end
		state.rerollUsedDay = state.dayKey
		outcome = "Rerolled"
		return true
	end)
	if not committed then
		return fail("Reroll", outcome, "Daily", missionId)
	end
	return {
		action = "Reroll",
		ok = true,
		code = "Rerolled",
		scope = "Daily",
		missionId = missionId,
	}
end

local function validText(value: any): boolean
	return type(value) == "string" and #value > 0 and #value <= MAX_ID
end

function MissionService.Init()
	resultRemote = Remotes.get("MissionResult")
	claimRemote = Remotes.get("MissionClaim")
	rerollRemote = Remotes.get("MissionReroll")
end

function MissionService.Start()
	claimRemote.OnServerEvent:Connect(function(player: Player, scope: any, missionId: any)
		if not claimLimiter:check(player) then
			return
		end
		if not validText(scope) or not validText(missionId) then
			return
		end
		send(player, MissionService.Claim(player, scope :: string, missionId :: string))
	end)
	rerollRemote.OnServerEvent:Connect(function(player: Player, missionId: any)
		if not rerollLimiter:check(player) then
			return
		end
		if not validText(missionId) then
			return
		end
		send(player, MissionService.Reroll(player, missionId :: string))
	end)

	ProgressionService.Loaded:Connect(function(player: Player)
		ensureCurrent(player)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		claimLimiter:clear(player)
		rerollLimiter:clear(player)
		currentFor[player.UserId] = nil
	end)

	ResourceService.Gathered:Connect(
		function(player: Player, _nodeType: string, itemId: string, added: number)
			advance(player, { kind = "Gather", amount = added, itemId = itemId })
		end
	)
	CraftingService.Crafted:Connect(
		function(player: Player, _recipeId: string, itemId: string, _qty: number)
			local item = ItemConfig.Get(itemId)
			if not item or (item.Kind ~= "Tool" and item.Kind ~= "Weapon") then
				return
			end
			local key = `{SessionService.GetSessionId() or "-"}:{player.UserId}:{itemId}`
			if craftedTools[key] then
				return -- only the first craft of each kind in a session counts
			end
			craftedTools[key] = true
			advance(player, { kind = "CraftNewTool", amount = 1, itemId = itemId })
		end
	)
	-- The builder is the 4th argument (added in L5); older callers that do not pass it count for nobody.
	BuildingService.PiecePlaced:Connect(
		function(_pieceId: string, _pieceType: string, _baseId: string, builder: Player?)
			if builder then
				advance(builder, { kind = "Piece", amount = 1 })
			end
		end
	)
	MonsterService.MonsterKilled:Connect(function(defId: string, killer: Player?)
		if killer then
			advance(killer, { kind = "Monster", amount = 1, defId = defId })
		end
	end)
	NightRecordService.NightSurvived:Connect(function(player: Player)
		advance(player, { kind = "Night", amount = 1 })
		local key = `{SessionService.GetSessionId() or "-"}:{player.UserId}`
		nightsSurvived[key] = (nightsSurvived[key] or 0) + 1
		advance(player, { kind = "SessionNights", amount = nightsSurvived[key] })
	end)
	NightRecordService.Defeated:Connect(function(killer: Player)
		advance(killer, { kind = "Defeat", amount = 1 })
	end)
	VictoryService.Recorded:Connect(function(victory: VictoryService.Victory)
		for _, userId in victory.playerIds do
			local player = Players:GetPlayerByUserId(userId)
			if player then
				advance(player, { kind = "Victory", amount = 1 })
			end
		end
	end)
	local function countSession(player: Player)
		local sessionId = SessionService.GetSessionId()
		local key = `{sessionId}:{player.UserId}`
		if sessionId and GroupService.GetGroupOf(player) and not sessionCounted[key] then
			sessionCounted[key] = true
			advance(player, { kind = "Session", amount = 1 }, true)
		end
	end
	SessionService.Eliminated:Connect(countSession)
	SessionService.Ended:Connect(function()
		if not SessionService.GetSessionId() then
			return
		end
		for _, player in Players:GetPlayers() do
			countSession(player)
		end
		-- RewardService / RankService save right after this signal too, but our handler runs in its own thread: save
		-- again so the "session finished" progress is stored now, not at the next autosave (2 min).
		task.spawn(ProgressionService.FlushAll, false)
	end)
	SessionService.Wiped:Connect(function()
		table.clear(limitUsed)
		table.clear(craftedTools)
		table.clear(nightsSurvived)
		table.clear(sessionCounted)
	end)

	-- A server that stays up across midnight still rolls the missions over.
	task.spawn(function()
		while true do
			task.wait(SETTINGS.CheckSeconds)
			for _, player in Players:GetPlayers() do
				ensureCurrent(player)
			end
		end
	end)
end

return MissionService
