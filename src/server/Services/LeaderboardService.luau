--!strict
-- LeaderboardService (L6, GDD Phase 2 Bab 7): top lists in OrderedDataStores. LISTENS to core services (they never
-- call it), reads the numbers from PlayerStatsService / ProgressionService, never pays or changes anything.
--
-- Rules (do not weaken):
--   * WRITES ARE BATCHED AND SPACED (Bab 7.2, acceptance "tidak melebihi budget request"). Scores are not written
--     per event. All-time totals are checked every WriteIntervalSeconds per player and written only when they grew;
--     weekly XP is added up in memory and flushed in one job; session records are written once, at the end of the
--     session (or when the player leaves / flees). Every write goes through ONE queue with a minimum spacing and a
--     budget check, coalesced per board+player.
--   * NEVER LOWER OR REPLACE A SCORE BY ACCIDENT. All writes are UpdateAsync with a pure rule (LeaderboardMath):
--     Improve keeps the better of old/new (so a stale server can not undo a record), Add adds a delta to the week.
--     Invalid scores (NaN, negative, not a number) are dropped.
--   * READS ARE CACHED. Each board's top list is read with GetSortedAsync once per RefreshSeconds (boards spread over
--     the interval), names and team details are cached; a client request only copies the cache. The only per-request
--     DataStore call is "my score" on weekly / session boards, cached per player and board.
--   * SERVER EVENTS ONLY (Bab 7.3). No remote writes anything. Session boards only count sessions with enough
--     players (MinSessionPlayers); farm kills never reach XP (RewardService pays only validated sources);
--     Players Defeated has no board (Q-07). Excluded accounts are filtered out and removed (Exclude, for the L10 admin
--     tool; the list is also in GameConfig.Leaderboard.ExcludedUserIds).
--   * A FAILED STORE LOSES NOTHING THAT MATTERS. If the DataStore is down the boards show "unavailable", the queue
--     retries with backoff and then drops the job; all-time scores are re-checked at the next scan and weekly XP that
--     could not be added goes back into the pending total. Gameplay never waits for this service.
-- Board keys: the player's UserId (team board: the lowest member UserId; the team name and members live in the
-- entries DataStore, written only when that record became the best). Scopes: AllTime "global", Weekly "w<weekKey>"
-- (same Monday 00:00 WIB reset as the missions), Session "c<ConfigVersion>" (GDD 7.1 "versi papan").
-- Known limits: a weekly Add that failed with a timeout AFTER it was applied is counted twice (DataStore gives no
-- way to tell); OrderedDataStore has no "rank of player X", so a player below the top list sees only "outside top N".
-- Remotes: LeaderboardRequest(boardId) C->S, LeaderboardData S->C (LeaderboardMath.Payload).

local CollectionService = game:GetService("CollectionService")
local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local StoreName = require(ServerScriptService.Systems.StoreName)
local LeaderboardConfig = require(ReplicatedStorage.Shared.LeaderboardConfig)
local LeaderboardMath = require(ReplicatedStorage.Shared.LeaderboardMath)
local MissionConfig = require(ReplicatedStorage.Shared.MissionConfig)
local MissionMath = require(ReplicatedStorage.Shared.MissionMath)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local MatchMode = require(ServerScriptService.Systems.MatchMode)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local WorldText = require(ServerScriptService.Systems.WorldText)
local Services = ServerScriptService.Services
local BuildingService = require(Services.BuildingService)
local CombatService = require(Services.CombatService)
local CraftingService = require(Services.CraftingService)
local GroupService = require(Services.GroupService)
local PhaseService = require(Services.PhaseService)
local PlayerStatsService = require(Services.PlayerStatsService)
local ProgressionService = require(Services.ProgressionService)
local ResourceService = require(Services.ResourceService)
local RewardService = require(Services.RewardService)
local SessionService = require(Services.SessionService)
local VictoryService = require(Services.VictoryService)

export type Payload = LeaderboardMath.Payload

local CONFIG = GameConfig.Leaderboard
local BOARDS = LeaderboardConfig.Boards
local BY_ID = LeaderboardConfig.ById
local IS_STUDIO = RunService:IsStudio()
local MAX_ID = 32

type Board = LeaderboardConfig.Board

-- Team record details (Bab 7.1): shown on the team board; written only when the record became the best.
type Detail = {
	teamName: string,
	members: { string },
	memberIds: { number },
	night: number,
	seconds: number,
}

type Job = {
	kind: string, -- "Improve" | "Add" | "Remove"
	def: Board,
	scope: string,
	userId: number, -- key owner
	value: number,
	detail: Detail?,
	onDone: ((success: boolean, changed: boolean) -> ())?,
}

type Top = {
	scope: string,
	available: boolean,
	updatedAt: number,
	rows: { LeaderboardMath.Row },
}

type DetailEntry = { value: number, detail: Detail? }

local LeaderboardService = {}

local requestRemote: RemoteEvent
local dataRemote: RemoteEvent
local requestLimiter = RateLimiter.new(CONFIG.RequestRateLimit.Max, CONFIG.RequestRateLimit.Window)

local stores: { [string]: OrderedDataStore? } = {}
local entriesStore: DataStore? = nil
local entriesTried = false

local tops: { [string]: Top } = {} -- board id -> cached list
local monumentUpdateBoard: (boardId: string) -> () = function(_boardId: string) end -- assigned beside the monument code below
local refreshing: { [string]: boolean } = {}
local nameCache: { [number]: { name: string, at: number } } = {}
local detailCache: { [string]: DetailEntry } = {} -- entry key -> details loaded for that score
local mineCache: { [string]: { value: number?, at: number } } = {}

local excluded: { [number]: boolean } = {}
local staticExcluded: { [number]: boolean } = {} -- GameConfig list: only a code change can undo it (Include refuses)
for _, id in CONFIG.ExcludedUserIds :: { number } do
	excluded[id] = true
	staticExcluded[id] = true
end

-- Write queue --------------------------------------------------------------------------------------------------
local queue: { Job } = {}
local queued: { [string]: Job } = {}
local inFlight = 0
local flushMode = false
local workerStarted = false

-- All-time bookkeeping: the last value known to be stored (or not worth storing) per board and player.
local lastWritten: { [string]: { [number]: number } } = {}
local nextScanAt: { [number]: number } = {}
-- Weekly XP waiting to be added: user -> weekKey -> xp.
local pendingWeekly: { [number]: { [number]: number } } = {}

-- Session tracking (cleared at the wipe).
local sessionStart: number? = nil
local eligible = false
local trackers: { [number]: LeaderboardMath.Survival } = {}
local fled: { [number]: boolean } = {}
local nights: { [number]: number } = {} -- nights each player lasted in this match
local lastDawn = 0

local warned: { [string]: number } = {}

local function warnOnce(key: string, message: string)
	-- Failures repeat every few seconds when a store is down: one line per key and minute is enough.
	local now = os.time()
	local last = warned[key]
	if last == nil or now - last >= 60 then
		warned[key] = now
		warn("[LeaderboardService] " .. message)
	end
end

local function weekKey(): number
	return MissionMath.WeekKey(os.time(), MissionConfig.Settings.UtcOffsetHours)
end

local function scopeOf(def: Board): string
	return LeaderboardMath.ScopeFor(def.Kind, weekKey(), CONFIG.ConfigVersion)
end

local function minSessionPlayers(): number
	if IS_STUDIO then
		return GameConfig.Dev.MinPlayers
	end
	return CONFIG.MinSessionPlayers
end

local function getStore(def: Board, scope: string): OrderedDataStore?
	local key = def.StoreName .. "|" .. scope
	if stores[key] == nil then
		local ok, result = pcall(function()
			return DataStoreService:GetOrderedDataStore(StoreName(def.StoreName), scope)
		end)
		if ok then
			stores[key] = result
		else
			warnOnce(
				"store" .. key,
				`OrderedDataStore {def.StoreName} unavailable: {tostring(result)}`
			)
			return nil
		end
	end
	return stores[key]
end

local function getEntriesStore(): DataStore?
	if not entriesTried then
		entriesTried = true
		local ok, result = pcall(function()
			return DataStoreService:GetDataStore(StoreName(CONFIG.EntriesStoreName))
		end)
		if ok then
			entriesStore = result
		else
			warn("[LeaderboardService] entries DataStore unavailable: " .. tostring(result))
		end
	end
	return entriesStore
end

local function entryKey(def: Board, scope: string, userId: number): string
	return `{def.Id}_{scope}_{userId}`
end

-- Team details come from a DataStore: never trust their shape.
local function cleanDetail(raw: any): Detail?
	if type(raw) ~= "table" then
		return nil
	end
	local name = raw.teamName
	local members = raw.members
	local ids = raw.memberIds
	if type(name) ~= "string" or type(members) ~= "table" or type(ids) ~= "table" then
		return nil
	end
	local cleanMembers: { string } = {}
	for _, member in members do
		if type(member) == "string" and #cleanMembers < 8 then
			table.insert(cleanMembers, string.sub(member, 1, 40))
		end
	end
	local cleanIds: { number } = {}
	for _, id in ids do
		if type(id) == "number" and id >= 1 and #cleanIds < 8 then
			table.insert(cleanIds, id)
		end
	end
	return {
		teamName = string.sub(name, 1, 60),
		members = cleanMembers,
		memberIds = cleanIds,
		night = if type(raw.night) == "number" then raw.night else 0,
		seconds = if type(raw.seconds) == "number" then raw.seconds else 0,
	}
end

-- Write queue ----------------------------------------------------------------------------------------------------

local function chain(
	first: ((boolean, boolean) -> ())?,
	second: ((boolean, boolean) -> ())?
): ((boolean, boolean) -> ())?
	if first == nil then
		return second
	end
	if second == nil then
		return first
	end
	return function(success: boolean, changed: boolean)
		first(success, changed)
		second(success, changed)
	end
end

local function jobKey(job: Job): string
	return `{job.def.Id}|{job.scope}|{job.userId}|{job.kind}`
end

local function enqueue(job: Job)
	if excluded[job.userId] and job.kind ~= "Remove" then
		return
	end
	local key = jobKey(job)
	local existing = queued[key]
	if existing then
		if job.kind == "Add" then
			existing.value += job.value
		elseif LeaderboardMath.Better(job.def.Order, job.value, existing.value) then
			existing.value = job.value
			existing.detail = job.detail
		end
		existing.onDone = chain(existing.onDone, job.onDone)
		return
	end
	queued[key] = job
	table.insert(queue, job)
end

local function waitForBudget()
	if flushMode then
		return
	end
	local waited = 0
	while waited < 30 do
		local ok, budget = pcall(function()
			return DataStoreService:GetRequestBudgetForRequestType(
				Enum.DataStoreRequestType.OrderedWrite
			)
		end)
		if not ok or type(budget) ~= "number" or budget >= CONFIG.MinWriteBudget then
			return
		end
		task.wait(0.5)
		waited += 0.5
	end
end

local function writeDetail(job: Job, newValue: number)
	local detail = job.detail
	if not detail then
		return
	end
	local dataStore = getEntriesStore()
	if not dataStore then
		return
	end
	local key = entryKey(job.def, job.scope, job.userId)
	for attempt = 1, CONFIG.Retries do
		local ok, err = pcall(function()
			dataStore:SetAsync(key, detail)
		end)
		if ok then
			detailCache[key] = { value = newValue, detail = detail }
			return
		end
		warnOnce("detail" .. key, `could not save team details {key}: {tostring(err)}`)
		if attempt < CONFIG.Retries then
			task.wait(CONFIG.BackoffSeconds * 2 ^ (attempt - 1))
		end
	end
end

-- One DataStore round trip with retries. Returns success, changed.
local function execute(job: Job): (boolean, boolean)
	local store = getStore(job.def, job.scope)
	if not store then
		return false, false
	end
	local key = LeaderboardMath.KeyOf(job.userId)
	for attempt = 1, CONFIG.Retries do
		waitForBudget()
		local changed = false
		local stored: number? = nil
		local ok, err = pcall(function()
			if job.kind == "Remove" then
				store:RemoveAsync(key)
				return
			end
			-- Typed as any: the engine typing of OrderedDataStore:UpdateAsync does not allow returning nil (= cancel).
			(store :: any):UpdateAsync(key, function(old: any): number?
				-- The callback can run more than once: always reset what it reports.
				changed = false
				stored = nil
				local new: number?
				if job.kind == "Add" then
					new = LeaderboardMath.Add(old, job.value)
				else
					new = LeaderboardMath.Improve(job.def.Order, old, job.value)
				end
				if new == nil then
					return nil
				end
				changed = true
				stored = new
				return new
			end)
		end)
		if ok then
			if changed and stored and job.detail then
				writeDetail(job, stored)
			end
			return true, changed
		end
		warnOnce(
			"write" .. job.def.Id,
			`{job.def.Id} write failed (attempt {attempt}): {tostring(err)}`
		)
		if attempt < CONFIG.Retries then
			task.wait(CONFIG.BackoffSeconds * 2 ^ (attempt - 1))
		end
	end
	return false, false
end

local function takeNext(): Job?
	local job = table.remove(queue, 1)
	if job then
		queued[jobKey(job)] = nil
	end
	return job
end

local function process(job: Job)
	inFlight += 1
	local ok, success, changed = pcall(execute, job)
	inFlight -= 1
	if not ok then
		warn("[LeaderboardService] write error: " .. tostring(success))
		success, changed = false, false
	end
	local callback = job.onDone
	if callback then
		local called, err = pcall(callback, success :: boolean, changed :: boolean)
		if not called then
			warn("[LeaderboardService] write callback error: " .. tostring(err))
		end
	end
end

local function startWorker()
	if workerStarted then
		return
	end
	workerStarted = true
	task.spawn(function()
		while true do
			local job = takeNext()
			if job then
				process(job)
				if not flushMode then
					task.wait(CONFIG.WriteSpacingSeconds)
				end
			else
				task.wait(0.25)
			end
		end
	end)
end

-- Shutdown / session end: drain the queue as fast as the DataStore allows (a few jobs at once), bounded in time.
function LeaderboardService.FlushAll()
	flushMode = true
	local deadline = os.clock() + CONFIG.FlushTimeoutSeconds
	local drainers = 0
	for _ = 1, 4 do
		drainers += 1
		task.spawn(function()
			while os.clock() < deadline do
				local job = takeNext()
				if not job then
					break
				end
				process(job)
			end
			drainers -= 1
		end)
	end
	while (drainers > 0 or inFlight > 0) and os.clock() < deadline do
		task.wait(0.05)
	end
	flushMode = false
end

-- Scores of connected players -------------------------------------------------------------------------------------

local function liveValue(player: Player, def: Board): number?
	local source = def.Source
	if not source then
		return nil
	end
	if source.From == "Progression" then
		local data = ProgressionService.Get(player)
		return if data then (data :: any)[source.Field] else nil
	elseif source.From == "Stats" then
		local stats = PlayerStatsService.GetLifetime(player)
		return if stats then (stats :: any)[source.Field] else nil
	end
	return nil
end

local function enqueueAllTime(player: Player)
	for _, def in BOARDS do
		if def.Kind ~= "AllTime" then
			continue
		end
		local score = LeaderboardMath.ToScore(liveValue(player, def))
		if score == nil or score <= 0 then
			continue
		end
		local written = lastWritten[def.Id]
		if not written then
			written = {}
			lastWritten[def.Id] = written
		end
		local userId = player.UserId
		if score <= (written[userId] or 0) then
			continue
		end
		enqueue({
			kind = "Improve",
			def = def,
			scope = "global",
			userId = userId,
			value = score,
			onDone = function(success: boolean)
				if success then
					written[userId] = math.max(written[userId] or 0, score)
				end
			end,
		})
	end
end

local function flushWeekly(userId: number)
	local weeks = pendingWeekly[userId]
	if not weeks then
		return
	end
	local def = BY_ID.WeeklyXp
	for key, amount in weeks do
		if amount <= 0 then
			continue
		end
		weeks[key] = nil
		enqueue({
			kind = "Add",
			def = def,
			scope = LeaderboardMath.ScopeFor("Weekly", key, CONFIG.ConfigVersion),
			userId = userId,
			value = amount,
			onDone = function(success: boolean)
				if not success then
					-- Put it back so the next flush retries.
					local current = pendingWeekly[userId]
					if not current then
						current = {}
						pendingWeekly[userId] = current
					end
					current[key] = (current[key] or 0) + amount
				else
					mineCache[`{def.Id}|{userId}`] = nil
				end
			end,
		})
	end
end

local function scanPlayer(player: Player)
	enqueueAllTime(player)
	flushWeekly(player.UserId)
end

-- Session boards ---------------------------------------------------------------------------------------------------

local function submitSession(def: Board, userId: number, seconds: number, detail: Detail?)
	if not eligible or excluded[userId] then
		return
	end
	local score = LeaderboardMath.ToScore(seconds)
	if score == nil or def.Unit == "seconds" and score < CONFIG.MinRecordSeconds then
		return
	end
	local scope = LeaderboardMath.ScopeFor("Session", 0, CONFIG.ConfigVersion)
	enqueue({
		kind = "Improve",
		def = def,
		scope = scope,
		userId = userId,
		value = score,
		detail = detail,
		onDone = function(success: boolean, changed: boolean)
			if success and changed then
				mineCache[`{def.Id}|{userId}`] = nil
			end
		end,
	})
end

local function trackerOf(player: Player): LeaderboardMath.Survival?
	if
		GroupService.GetGroupOf(player) == nil
		or SessionService.IsSpectator(player)
		or fled[player.UserId]
	then
		return nil
	end
	local tracker = trackers[player.UserId]
	if not tracker then
		tracker = LeaderboardMath.NewSurvival()
		trackers[player.UserId] = tracker
	end
	return tracker
end

local function touch(player: Player)
	if not SessionService.IsInSession() then
		return
	end
	local tracker = trackerOf(player)
	if tracker then
		LeaderboardMath.SurvivalActivity(tracker, workspace:GetServerTimeNow())
	end
end

local function survivalTick()
	if not SessionService.IsInSession() then
		return
	end
	local now = workspace:GetServerTimeNow()
	for _, player in Players:GetPlayers() do
		local tracker = trackerOf(player)
		if tracker then
			LeaderboardMath.SurvivalTick(
				tracker,
				now,
				true, -- being down does not end the stay; losing the match does
				CONFIG.ActiveWindowSeconds,
				CONFIG.MaxTickGapSeconds
			)
		end
	end
end

local function submitSurvival(userId: number)
	local tracker = trackers[userId]
	if tracker then
		local def = if MatchMode.IsSolo() then BY_ID.SoloSurvival else BY_ID.LongestSurvival
		submitSession(def, userId, LeaderboardMath.SurvivalBest(tracker), nil)
	end
end

-- Most Nights: a night counts at dawn for everybody still in the match, down or not, who did something since the dawn
-- before (no idle accounts). Written every dawn, so a crash loses nothing.
local function onPhase(phase: { name: string, night: number })
	if phase.name ~= "Day" or phase.night <= 0 or not sessionStart or MatchMode.IsSolo() then
		return
	end
	local since = lastDawn
	lastDawn = workspace:GetServerTimeNow()
	for _, player in Players:GetPlayers() do
		local tracker = trackerOf(player)
		if tracker and tracker.lastActivity and tracker.lastActivity >= since then
			local count = (nights[player.UserId] or 0) + 1
			nights[player.UserId] = count
			submitSession(BY_ID.MostNights, player.UserId, count, nil)
		end
	end
end

local function beginSession()
	trackers = {}
	fled = {}
	nights = {}
	sessionStart = workspace:GetServerTimeNow()
	lastDawn = workspace:GetServerTimeNow()
	local participants = 0
	for _, player in Players:GetPlayers() do
		if GroupService.GetGroupOf(player) then
			participants += 1
		end
	end
	eligible = LeaderboardMath.SessionEligible(
		participants,
		if MatchMode.IsSolo() then 1 else minSessionPlayers()
	)
end

local function onVictory(victory: VictoryService.Victory)
	if victory.type ~= "Flee" then
		return
	end
	local started = sessionStart
	if not started then
		return
	end
	local ids = victory.playerIds
	local seconds = victory.sessionTime - started
	-- Fled players stop counting as survivors: bank their life now.
	for _, userId in ids do
		submitSurvival(userId)
		fled[userId] = true
	end
	if MatchMode.IsSolo() then
		return -- the fastest escapes are for matches with opponents
	end
	local boardId = LeaderboardMath.FleeBoardId(#ids, 2)
	local def = BY_ID[boardId]
	if boardId == "FastestSoloFlee" then
		local userId = ids[1]
		if userId then
			submitSession(def, userId, seconds, nil)
		end
	else
		local key = LeaderboardMath.TeamKey(ids)
		if key then
			submitSession(def, key, seconds, {
				teamName = victory.winnerName,
				members = victory.playerNames,
				memberIds = ids,
				night = victory.night,
				seconds = math.floor(seconds),
			})
		end
	end
end

local function onSessionEnded()
	for userId in trackers do
		submitSurvival(userId)
	end
	task.delay(CONFIG.EndFlushDelaySeconds, function()
		for _, player in Players:GetPlayers() do
			scanPlayer(player)
		end
	end)
end

-- Reading the lists ------------------------------------------------------------------------------------------------

-- Username for a UserId; nil when it is not cached and the time budget of this refresh is used up.
local function nameOf(userId: number, deadline: number): string?
	local online = Players:GetPlayerByUserId(userId)
	if online then
		return online.Name
	end
	local cached = nameCache[userId]
	if cached and os.clock() - cached.at < CONFIG.NameCacheSeconds then
		return cached.name
	end
	if os.clock() > deadline then
		return cached and cached.name or nil
	end
	local ok, name = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	task.wait(CONFIG.ReadSpacingSeconds)
	if ok and type(name) == "string" then
		nameCache[userId] = { name = name, at = os.clock() }
		return name
	end
	nameCache[userId] = { name = "?", at = os.clock() - CONFIG.NameCacheSeconds + 300 } -- retry in 5 minutes
	return "?"
end

local function detailOf(
	def: Board,
	scope: string,
	row: LeaderboardMath.Row,
	deadline: number
): Detail?
	local key = entryKey(def, scope, row.userId)
	local cached = detailCache[key]
	if cached and cached.value == row.value then
		return cached.detail
	end
	if os.clock() > deadline then
		return if cached then cached.detail else nil
	end
	local dataStore = getEntriesStore()
	if not dataStore then
		return nil
	end
	local ok, raw = pcall(function()
		return dataStore:GetAsync(key)
	end)
	task.wait(CONFIG.ReadSpacingSeconds)
	if not ok then
		return nil
	end
	local detail = cleanDetail(raw)
	if detail and detail.seconds == row.value then
		detailCache[key] = { value = row.value, detail = detail }
	end
	return detail
end

-- Reads one board's top list and replaces the cache. Yields; one refresh per board at a time.
function LeaderboardService.Refresh(boardId: string): boolean
	local def = BY_ID[boardId]
	if not def or refreshing[boardId] or not CONFIG.Enabled then
		return false
	end
	refreshing[boardId] = true
	local scope = scopeOf(def)
	local previous = tops[boardId]
	local store = getStore(def, scope)
	local success = false
	if store then
		local ok, pagesOrError = pcall(function()
			return store:GetSortedAsync(def.Order == "Asc", math.min(100, CONFIG.TopSize + 10), 1)
		end)
		if ok then
			local pageOk, items = pcall(function()
				return (pagesOrError :: any):GetCurrentPage()
			end)
			if pageOk and type(items) == "table" then
				local rows =
					LeaderboardMath.BuildRows(items :: any, def.Order, excluded, CONFIG.TopSize)
				local deadline = os.clock() + CONFIG.NameLookupSeconds
				for _, row in rows do
					if def.Team then
						local detail = detailOf(def, scope, row, deadline)
						if detail then
							row.name = detail.teamName
							row.members = detail.members
							row.memberIds = detail.memberIds
						else
							row.name = "Tim " .. (nameOf(row.userId, deadline) or "?")
						end
					else
						row.name = nameOf(row.userId, deadline) or "Pemain"
					end
				end
				if def.Team then
					-- A team with an excluded member is dropped as well (details are only known now).
					local kept: { LeaderboardMath.Row } = {}
					for _, row in rows do
						local banned = false
						for _, id in row.memberIds or {} do
							banned = banned or excluded[id] == true
						end
						if not banned then
							table.insert(kept, row)
						end
					end
					for index, row in kept do
						row.rank = index
					end
					rows = kept
				end
				tops[boardId] =
					{ scope = scope, available = true, updatedAt = os.time(), rows = rows }
				success = true
			end
		else
			warnOnce(
				"read" .. boardId,
				`{boardId} list could not be read: {tostring(pagesOrError)}`
			)
		end
	end
	if not success and not previous then
		tops[boardId] = { scope = scope, available = false, updatedAt = 0, rows = {} }
	end
	refreshing[boardId] = false
	monumentUpdateBoard(boardId) -- keep the west-terrace board for this category fresh
	return success
end

-- "My score" on boards that are not derived from live data: one cached GetAsync.
local function storedScore(player: Player, def: Board, scope: string): number?
	local cacheKey = `{def.Id}|{player.UserId}`
	local cached = mineCache[cacheKey]
	if cached and os.clock() - cached.at < CONFIG.MineCacheSeconds then
		return cached.value
	end
	local store = getStore(def, scope)
	if not store then
		return nil
	end
	local ok, value = pcall(function()
		return store:GetAsync(LeaderboardMath.KeyOf(player.UserId))
	end)
	if not ok then
		mineCache[cacheKey] = { value = nil, at = os.clock() - CONFIG.MineCacheSeconds + 30 } -- retry in 30 s
		return nil
	end
	local score = LeaderboardMath.ToScore(value)
	mineCache[cacheKey] = { value = score, at = os.clock() }
	return score
end

local function mineOf(player: Player, def: Board, top: Top): LeaderboardMath.Mine
	local rank = LeaderboardMath.FindRank(top.rows, player.UserId)
	local value: number? = nil
	if def.Kind == "AllTime" then
		value = LeaderboardMath.ToScore(liveValue(player, def))
	elseif def.Team then
		for _, row in top.rows do
			if row.rank == rank then
				value = row.value
			end
		end
	else
		value = storedScore(player, def, top.scope)
		if def.Kind == "Weekly" then
			local pending = (pendingWeekly[player.UserId] or {})[weekKey()] or 0
			if pending > 0 then
				value = (value or 0) + pending
			end
		end
	end
	return { value = value, rank = rank }
end

local function copyRows(rows: { LeaderboardMath.Row }): { LeaderboardMath.Row }
	local out: { LeaderboardMath.Row } = {}
	for _, row in rows do
		table.insert(out, table.clone(row))
	end
	return out
end

-- The answer to a LeaderboardRequest. Yields at most for one GetAsync (my score on weekly / session boards).
function LeaderboardService.GetPayload(player: Player, boardId: string): Payload
	local def = BY_ID[boardId]
	if not def or not CONFIG.Enabled then
		return { boardId = boardId, available = false, updatedAt = 0, rows = {} }
	end
	local top = tops[boardId]
	local scope = scopeOf(def)
	if top and top.scope ~= scope then
		-- A new week began: never show last week's list as this week's.
		top = { scope = scope, available = top.available, updatedAt = 0, rows = {} }
		task.spawn(LeaderboardService.Refresh, boardId)
	end
	if not top then
		top = { scope = scope, available = false, updatedAt = 0, rows = {} }
		task.spawn(LeaderboardService.Refresh, boardId)
	end
	return {
		boardId = boardId,
		available = top.available,
		updatedAt = top.updatedAt,
		rows = copyRows(top.rows),
		mine = mineOf(player, def, top),
	}
end

function LeaderboardService.GetTop(boardId: string): { LeaderboardMath.Row }
	local top = tops[boardId]
	return if top then copyRows(top.rows) else {}
end

-- L10: take an account off every board now. The static list is GameConfig.Leaderboard.ExcludedUserIds; the runtime list
-- is owned and SAVED by ModerationService (store Moderation_v1), which calls this when an admin excludes an account and
-- again at boot for every saved id with `alreadyRemoved = true`: the scores were removed from the stores when the admin
-- acted, so a boot must not queue 8 removals per excluded account on every server start.
function LeaderboardService.Exclude(userId: number, alreadyRemoved: boolean?)
	if type(userId) ~= "number" or userId < 1 then
		return
	end
	excluded[userId] = true
	nextScanAt[userId] = nil
	pendingWeekly[userId] = nil
	if alreadyRemoved ~= true then
		for _, def in BOARDS do
			enqueue({
				kind = "Remove",
				def = def,
				scope = scopeOf(def),
				userId = userId,
				value = 0,
			})
		end
	end
	for boardId, top in tops do
		local kept: { LeaderboardMath.Row } = {}
		for _, row in top.rows do
			local banned = row.userId == userId or table.find(row.memberIds or {}, userId) ~= nil
			if not banned then
				table.insert(kept, row)
			end
		end
		for index, row in kept do
			row.rank = index
		end
		top.rows = kept
		tops[boardId] = top
	end
	for _, def in BOARDS do
		monumentUpdateBoard(def.Id) -- the excluded account leaves the stone boards at once too
	end
end

function LeaderboardService.IsExcluded(userId: number): boolean
	return excluded[userId] == true
end

-- L10: lets an account back onto the boards (admin "restore"). Returns false for an id of the static config list.
-- Scores that were removed stay removed: a connected player's all-time totals are written again by the next scan (they
-- are derived from stats and rank); weekly and session records are gone.
function LeaderboardService.Include(userId: number): boolean
	if type(userId) ~= "number" or userId < 1 or staticExcluded[userId] then
		return false
	end
	excluded[userId] = nil
	if Players:GetPlayerByUserId(userId) then
		nextScanAt[userId] = os.clock() + CONFIG.FirstScanDelaySeconds
	end
	return true
end

-- Lobby monument -----------------------------------------------------------------------------------------------------
-- The boards live on the stone terrace monument built by LobbyBuilder
-- (ensureLeaderboardMonument): one permanent SurfaceGui board for each category listed in
-- GameConfig.Leaderboard.MonumentBoards, tagged `LeaderboardBoard` with a BoardId attribute.
-- LobbyBuilder owns the geometry and the label skeleton; this section only writes texts into
-- it. There is no leaderboard UI panel and no leaderboard station (the old Hall of Champions
-- stall and its teleport prompt are gone); a player walks to the terrace to read the boards.

type BoardDisplay = {
	title: TextLabel?,
	hint: TextLabel?,
	footer: TextLabel?,
	rows: { { rank: TextLabel?, name: TextLabel?, value: TextLabel? } },
}

local boardDisplays: { [string]: BoardDisplay } = {}

local function collectBoards(): number
	boardDisplays = {}
	local count = 0
	for _, instance in CollectionService:GetTagged("LeaderboardBoard") do
		if instance:IsA("BasePart") then
			local boardId = instance:GetAttribute("BoardId")
			local gui = instance:FindFirstChild("Board")
			if type(boardId) == "string" and gui then
				local display: BoardDisplay = {
					title = gui:FindFirstChild("Title", true) :: TextLabel?,
					hint = gui:FindFirstChild("Hint", true) :: TextLabel?,
					footer = gui:FindFirstChild("Footer", true) :: TextLabel?,
					rows = {},
				}
				for index = 1, CONFIG.MonumentRows do
					display.rows[index] = {
						rank = gui:FindFirstChild(`Row{index}Rank`, true) :: TextLabel?,
						name = gui:FindFirstChild(`Row{index}Name`, true) :: TextLabel?,
						value = gui:FindFirstChild(`Row{index}Value`, true) :: TextLabel?,
					}
				end
				boardDisplays[boardId] = display
				count += 1
			end
		end
	end
	return count
end

local function updateBoard(boardId: string)
	local def = BY_ID[boardId]
	local display = boardDisplays[boardId]
	if not def or not display then
		return
	end
	local rankColors = {
		Color3.fromRGB(245, 220, 164), -- 1: gold
		Color3.fromRGB(214, 219, 228), -- 2: silver
		Color3.fromRGB(224, 173, 120), -- 3: bronze
	}
	local muted = Color3.fromRGB(150, 164, 170)
	if display.title then
		WorldText.Set(display.title, `board.{boardId}.title`)
	end
	if display.hint then
		WorldText.Set(display.hint, `board.{boardId}.hint`)
	end
	local top = tops[boardId]
	local scoped = top ~= nil and top.scope == scopeOf(def)
	for index, rowLabels in display.rows do
		local data = if scoped then top.rows[index] else nil
		if rowLabels.rank then
			rowLabels.rank.Text = if data then "#" .. tostring(data.rank) else ""
			rowLabels.rank.TextColor3 = if data then (rankColors[data.rank] or muted) else muted
		end
		if rowLabels.name then
			if data then
				local name = data.name
				if type(data.members) == "table" and #data.members > 0 then
					name ..= ` ({table.concat(data.members, ", ")})`
				end
				WorldText.Plain(rowLabels.name, name)
			elseif index == 1 then
				WorldText.Set(
					rowLabels.name,
					if top and top.available then "boards.empty" else "boards.unavailable"
				)
			else
				WorldText.Plain(rowLabels.name, "")
			end
		end
		if rowLabels.value then
			rowLabels.value.Text = if data
				then LeaderboardMath.FormatValue(def.Unit, data.value)
				else ""
		end
	end
	if display.footer then
		if not (top and top.available) then
			WorldText.Set(display.footer, "boards.unavailable")
		elseif top.updatedAt > 0 then
			local minutes = math.floor(math.max(0, os.time() - top.updatedAt) / 60)
			if minutes <= 0 then
				WorldText.Set(display.footer, "boards.updatedNow")
			else
				WorldText.Set(display.footer, "boards.updatedMin", tostring(minutes))
			end
		else
			WorldText.Set(display.footer, "common.loading")
		end
	end
end

monumentUpdateBoard = updateBoard

local function updateMonument()
	collectBoards()
	for boardId in boardDisplays do
		updateBoard(boardId)
	end
end

-- Lifecycle ----------------------------------------------------------------------------------------------------------

function LeaderboardService.Init()
	requestRemote = Remotes.get("LeaderboardRequest")
	dataRemote = Remotes.get("LeaderboardData")
end

local function safeLoop(name: string, step: () -> ())
	local ok, err = pcall(step)
	if not ok then
		warn(`[LeaderboardService] {name} error: {tostring(err)}`)
	end
end

function LeaderboardService.Start()
	if not CONFIG.Enabled then
		return
	end

	requestRemote.OnServerEvent:Connect(function(player: Player, boardId: any)
		if not requestLimiter:check(player) then
			return
		end
		if type(boardId) ~= "string" or #boardId > MAX_ID or BY_ID[boardId] == nil then
			return
		end
		task.spawn(function()
			local ok, payload = pcall(LeaderboardService.GetPayload, player, boardId)
			if ok and player.Parent ~= nil then
				dataRemote:FireClient(player, payload)
			elseif not ok then
				warn("[LeaderboardService] request error: " .. tostring(payload))
			end
		end)
	end)

	startWorker()

	-- Activity for Longest Survival: only things that need real play (gather, craft, build, hit).
	ResourceService.Gathered:Connect(function(player: Player)
		touch(player)
	end)
	CraftingService.Crafted:Connect(function(player: Player)
		touch(player)
	end)
	BuildingService.PiecePlaced:Connect(
		function(_pieceId: string, _type: string, _base: string, builder: Player?)
			if builder then
				touch(builder)
			end
		end
	)
	CombatService.DamageDealt:Connect(function(attacker: Player)
		touch(attacker)
	end)

	RewardService.Granted:Connect(function(player: Player, entry: RewardService.LogEntry)
		if entry.xp > 0 and not excluded[player.UserId] then
			local weeks = pendingWeekly[player.UserId]
			if not weeks then
				weeks = {}
				pendingWeekly[player.UserId] = weeks
			end
			local key = weekKey()
			weeks[key] = (weeks[key] or 0) + entry.xp
		end
	end)

	SessionService.StateChanged:Connect(function(newState: string)
		if newState == "InSession" then
			beginSession()
		end
	end)
	PhaseService.PhaseChanged:Connect(onPhase)
	VictoryService.Recorded:Connect(onVictory)
	SessionService.Ended:Connect(onSessionEnded)
	SessionService.Eliminated:Connect(function(player: Player)
		submitSurvival(player.UserId)
		fled[player.UserId] = true
	end)
	SessionService.Wiped:Connect(function()
		trackers = {}
		fled = {}
		sessionStart = nil
		eligible = false
	end)

	Players.PlayerAdded:Connect(function(player: Player)
		nextScanAt[player.UserId] = os.clock() + CONFIG.FirstScanDelaySeconds
	end)
	for _, player in Players:GetPlayers() do
		nextScanAt[player.UserId] = os.clock() + CONFIG.FirstScanDelaySeconds
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		requestLimiter:clear(player)
		local userId = player.UserId
		if sessionStart and eligible and trackers[userId] then
			submitSurvival(userId) -- leaving ends the run; the best life so far still counts
		end
		scanPlayer(player)
		nextScanAt[userId] = nil
		trackers[userId] = nil
		for key in mineCache do
			if string.find(key, "|" .. userId, 1, true) then
				mineCache[key] = nil
			end
		end
	end)
	game:BindToClose(LeaderboardService.FlushAll)

	-- Survival ticks.
	task.spawn(function()
		while true do
			task.wait(CONFIG.SurvivalTickSeconds)
			safeLoop("survival tick", survivalTick)
		end
	end)

	-- Writer: players that are due get their all-time scores checked and their weekly XP flushed.
	task.spawn(function()
		while true do
			task.wait(CONFIG.ScanTickSeconds)
			safeLoop("scan", function()
				local now = os.clock()
				for _, player in Players:GetPlayers() do
					local due = nextScanAt[player.UserId]
					if due and now >= due then
						nextScanAt[player.UserId] = now + CONFIG.WriteIntervalSeconds
						scanPlayer(player)
					end
				end
			end)
		end
	end)

	-- Reader: every board once at start (spaced), then one board per RefreshSeconds / #BOARDS.
	task.spawn(function()
		for _, def in BOARDS do
			safeLoop("refresh", function()
				LeaderboardService.Refresh(def.Id)
			end)
			task.wait(CONFIG.ReadSpacingSeconds)
		end
		local index = 0
		while true do
			task.wait(CONFIG.RefreshSeconds / #BOARDS)
			index = index % #BOARDS + 1
			local def = BOARDS[index]
			safeLoop("refresh", function()
				LeaderboardService.Refresh(def.Id)
			end)
		end
	end)

	-- Lobby monument: wait for LobbyBuilder's boards, then keep every board's rows and footer
	-- fresh (a board also updates right after its own Refresh, see monumentUpdateBoard).
	task.spawn(function()
		for _ = 1, 60 do
			if collectBoards() > 0 then
				break
			end
			task.wait(1)
		end
		while true do
			safeLoop("monument", updateMonument)
			task.wait(30)
		end
	end)
end

return LeaderboardService
