--!strict
-- PlayerStatsService (M16, GDD 15.2-15.3, 19.3.20): permanent per-player statistics in DataStore
-- "PlayerLifetimeStats_v1", key "Player_<userId>". Only the server changes them, from validated
-- events (NightRecordService is the one caller of Increment); no remote writes stats.
-- Safety rules (GDD 15.3, 21):
--   * Counters are additive. A session keeps `delta` (what happened since the last save) apart from
--     `base` (what was loaded), and a save is UpdateAsync(old + delta), so two servers or a double
--     save can never overwrite each other with a stale total.
--   * Load runs in pcall with retry + backoff. If it fails the player plays with `available = false`:
--     nothing is ever saved for them, so default values cannot overwrite real data.
--   * Saves happen on PlayerRemoving, every AutosaveSeconds, at session end (FlushAll) and in
--     BindToClose. One save per player at a time; a failed save keeps its delta for the next try.
-- DataStore access needs "Enable Studio Access to API Services" when testing in Studio; without it
-- every player simply plays with stats "not saved".

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local StoreName = require(game:GetService("ServerScriptService").Systems.StoreName)
local Types = require(ReplicatedStorage.Shared.Types)

local CONFIG = GameConfig.Stats
local SCHEMA_VERSION = 1
local FIELDS: { string } = {
	"nightsSurvived",
	"successfulEscapes",
	"ctfVictories",
	"surrenderVictories",
	"playersDefeated",
	"timesSurrendered",
	"totalDeaths",
	"totalResourcesGathered",
	"monstersKilled",
	"dragonsKilled",
}
local VALID: { [string]: boolean } = {}
for _, field in FIELDS do
	VALID[field] = true
end

type Counts = { [string]: number }
type Entry = {
	available: boolean, -- loaded successfully: only then may anything be saved or shown
	loading: boolean,
	base: Counts,
	delta: Counts,
	saving: boolean,
	pendingRelease: boolean, -- the player left; the last save is still owed (retried / adopted on rejoin)
	wasLoaded: boolean, -- a load succeeded at some point
	visit: string, -- this visit's token (tags each write in the record)
	writeSeq: number, -- bumped for each save batch
}

local PlayerStatsService = {}

local entries: { [number]: Entry } = {}
local store: DataStore? = nil
local storeTried = false
local serverId: string = if game.JobId ~= "" then game.JobId else HttpService:GenerateGUID(false)
local visitCounter = 0

local function newVisitId(): string
	visitCounter += 1
	return serverId .. "#" .. visitCounter
end

local function emptyCounts(): Counts
	local counts: Counts = { schemaVersion = SCHEMA_VERSION }
	for _, field in FIELDS do
		counts[field] = 0
	end
	return counts
end

-- Any stored shape (nil, older schema, garbage in a field) becomes a valid current-schema table.
local function migrate(raw: any): Counts
	local counts = emptyCounts()
	if type(raw) == "table" then
		for _, field in FIELDS do
			local value = raw[field]
			if type(value) == "number" and value == value and value >= 0 then
				counts[field] = value
			end
		end
	end
	return counts
end

local function getStore(): DataStore?
	if not storeTried then
		storeTried = true
		local ok, result = pcall(function()
			return DataStoreService:GetDataStore(StoreName(CONFIG.DataStoreName))
		end)
		if ok then
			store = result
		else
			warn("[PlayerStatsService] DataStore unavailable: " .. tostring(result))
		end
	end
	return store
end

local function keyOf(userId: number): string
	return "Player_" .. userId
end

local save: (number, Entry) -> boolean

local function load(userId: number, entry: Entry)
	local dataStore = if CONFIG.Enabled then getStore() else nil
	if dataStore then
		for attempt = 1, CONFIG.Retries do
			local ok, result = pcall(function()
				return dataStore:GetAsync(keyOf(userId))
			end)
			if ok then
				entry.base = migrate(result) -- nil = a new player: starts from zero, and may save
				entry.available = true
				entry.wasLoaded = true
				break
			end
			warn(
				`[PlayerStatsService] load failed for {userId} (attempt {attempt}): {tostring(
					result
				)}`
			)
			if attempt < CONFIG.Retries then
				task.wait(CONFIG.BackoffSeconds * 2 ^ (attempt - 1))
			end
		end
	end
	entry.loading = false
	if entry.pendingRelease and entries[userId] == entry then
		-- The player left while the load was still running: save and forget the entry now.
		task.spawn(function()
			if entries[userId] ~= entry or not entry.pendingRelease then
				return -- already adopted by a rejoin or replaced
			end
			local saved = save(userId, entry)
			if entries[userId] ~= entry then
				return
			end
			if saved or (not entry.available and not entry.loading) then
				entries[userId] = nil
			end
		end)
	end
end

-- Adds the pending delta to the stored value. Returns true when nothing is left to save.
local function restoreDelta(entry: Entry, snapshot: Counts)
	for field, amount in snapshot do
		entry.delta[field] = (entry.delta[field] or 0) + amount
	end
end

save = function(userId: number, entry: Entry): boolean
	-- Single-flight: never start a second writer while one is in flight.
	local waited = 0
	while (entry.loading or entry.saving) and waited < CONFIG.FlushTimeoutSeconds do
		task.wait(0.2)
		waited += 0.2
	end
	if entry.loading or entry.saving then
		return false -- busy: caller/autosave retries later
	end
	if not entry.available then
		return false
	end
	-- Move the pending delta out BEFORE yielding. Any Increment that happens during the yield
	-- lands in the fresh `delta`; on failure the snapshot is added back, never double-counted.
	local snapshot: Counts = {}
	local any = false
	for field, amount in entry.delta do
		if amount > 0 then
			snapshot[field] = amount
			entry.delta[field] = 0
			any = true
		end
	end
	if not any then
		return true
	end
	local dataStore = getStore()
	if not dataStore then
		restoreDelta(entry, snapshot)
		return false
	end

	entry.saving = true
	entry.writeSeq += 1
	local writeId = entry.visit .. ":" .. tostring(entry.writeSeq)
	local merged: Counts? = nil
	for attempt = 1, CONFIG.Retries do
		local ok, result = pcall(function()
			return dataStore:UpdateAsync(keyOf(userId), function(old: any)
				-- Cancel (return nil) instead of overwriting data this server does not understand.
				if old ~= nil and type(old) ~= "table" then
					return nil
				end
				if type(old) == "table" then
					local stored = old.schemaVersion
					if type(stored) == "number" and stored > SCHEMA_VERSION then
						return nil
					end
					-- This exact batch already landed (an earlier attempt errored after committing):
					-- never add the same delta twice.
					if old.lastWrite == writeId then
						return old
					end
				end
				-- Keep unknown fields of the stored record; only the known counters are touched.
				local counts: Counts = if type(old) == "table" then table.clone(old) else {}
				for field, value in migrate(old) do
					counts[field] = value
				end
				for field, amount in snapshot do
					counts[field] = (counts[field] or 0) + amount
				end
				(counts :: any).lastWrite = writeId
				return counts
			end)
		end)
		if ok and type(result) == "table" then
			merged = migrate(result)
			break
		end
		warn(
			`[PlayerStatsService] save failed for {userId} (attempt {attempt}): {tostring(result)}`
		)
		if attempt < CONFIG.Retries then
			task.wait(CONFIG.BackoffSeconds * 2 ^ (attempt - 1))
		end
	end
	entry.saving = false

	if not merged then
		restoreDelta(entry, snapshot) -- keep the counters for the next try
		return false
	end
	entry.base = merged
	return true
end

local function newEntry(): Entry
	return {
		available = false,
		loading = true,
		base = emptyCounts(),
		delta = {},
		saving = false,
		pendingRelease = false,
		wasLoaded = false,
		visit = newVisitId(),
		writeSeq = 0,
	}
end

local function onPlayerAdded(player: Player)
	local userId = player.UserId
	local previous = entries[userId]
	if previous then
		-- A rejoin while the old visit is still here: wait for its in-flight load/save to finish.
		while previous.loading or previous.saving do
			task.wait(0.05)
		end
		if entries[userId] == previous then
			if previous.pendingRelease and previous.available then
				-- The last save failed transiently: adopt the counters instead of reloading.
				previous.pendingRelease = false
				return
			end
			entries[userId] = nil -- saved and released, or nothing usable is left
		end
	end
	local entry = newEntry()
	entries[userId] = entry
	load(userId, entry)
end

local function onPlayerRemoving(player: Player)
	local userId = player.UserId
	local entry = entries[userId]
	if not entry then
		return
	end
	-- Set synchronously so a rejoin that arrives before the last save finishes sees it.
	entry.pendingRelease = true
	task.spawn(function()
		if entries[userId] ~= entry or not entry.pendingRelease then
			return -- adopted by a rejoin before this task ran
		end
		local saved = save(userId, entry)
		if entries[userId] ~= entry then
			return
		end
		if saved or (not entry.available and not entry.loading) then
			entries[userId] = nil
		end
		-- Otherwise a transient failure: keep the entry (pendingRelease) so the autosave retries
		-- or a same-server rejoin adopts the counters.
	end)
end

-- Adds `amount` (default 1) to one counter. Server events only; unknown fields are rejected.
function PlayerStatsService.Increment(player: Player, field: string, amount: number?)
	if not VALID[field] then
		warn("[PlayerStatsService] unknown stat " .. field)
		return
	end
	local entry = entries[player.UserId]
	local add = amount or 1
	if not entry or add <= 0 or add ~= add then
		return
	end
	entry.delta[field] = (entry.delta[field] or 0) + add
end

function PlayerStatsService.IsAvailable(player: Player): boolean
	local entry = entries[player.UserId]
	return entry ~= nil and entry.available
end

-- Stored value + what happened since the last save; nil while loading or when the load failed.
function PlayerStatsService.GetLifetime(player: Player): Types.PlayerLifetimeStats?
	local entry = entries[player.UserId]
	if not entry or not entry.available then
		return nil
	end
	local counts = table.clone(entry.base)
	for field, amount in entry.delta do
		counts[field] = (counts[field] or 0) + amount
	end
	return counts :: any
end

function PlayerStatsService.Flush(player: Player): boolean
	local entry = entries[player.UserId]
	return entry ~= nil and save(player.UserId, entry)
end

-- Saves everybody in parallel and waits (bounded) for the results: session end and BindToClose.
function PlayerStatsService.FlushAll()
	local pending = 0
	for userId, entry in entries do
		pending += 1
		task.spawn(function()
			save(userId, entry)
			pending -= 1
		end)
	end
	local deadline = os.clock() + CONFIG.FlushTimeoutSeconds
	while pending > 0 and os.clock() < deadline do
		task.wait(0.1)
	end
end

function PlayerStatsService.Init() end

function PlayerStatsService.Start()
	Players.PlayerAdded:Connect(function(player: Player)
		task.spawn(onPlayerAdded, player)
	end)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	game:BindToClose(PlayerStatsService.FlushAll)

	while true do
		task.wait(CONFIG.AutosaveSeconds)
		local ok, err = pcall(function()
			local list: { { userId: number, entry: Entry } } = {}
			for userId, entry in entries do
				table.insert(list, { userId = userId, entry = entry })
			end
			for _, item in list do
				local entry = item.entry
				if entries[item.userId] ~= entry then
					continue
				end
				if entry.pendingRelease then
					local saved = save(item.userId, entry)
					if
						entries[item.userId] == entry
						and (saved or (not entry.available and not entry.loading))
					then
						entries[item.userId] = nil
					end
				elseif
					not entry.available
					and not entry.loading
					and not entry.saving
					and not entry.wasLoaded
				then
					-- The first load failed (DataStore blip): try again instead of dropping stats all session.
					entry.loading = true
					task.spawn(load, item.userId, entry)
				else
					save(item.userId, entry)
				end
				task.wait(1) -- spread the requests (DataStore budget)
			end
		end)
		if not ok then
			warn("[PlayerStatsService] autosave error: " .. tostring(err))
		end
	end
end

return PlayerStatsService
