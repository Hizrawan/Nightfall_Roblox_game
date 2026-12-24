--!strict
-- ProgressionService (L1, GDD Phase 2 Bab 15): owner of the persistent meta-game data
-- (PlayerProgression: level, xp, coins, missions, achievements, idempotency keys).
-- DataStore "PlayerProgression_v1", key "Player_<userId>", separate from PlayerLifetimeStats.
-- L1 is only the data layer: RewardService (L2), ProgressionService rank logic (L3), missions (L5)
-- and the rest read and change the data through Get / Mutate and never touch the DataStore.
--
-- Safety rules (GDD Phase 2 Bab 15.5, 16.1):
--   * SESSION LOCK. The saved record carries { serverId, at }. A server may only write a player's
--     data while it holds the lock, so two servers can never overwrite each other (the player
--     hops servers while the old one is still saving, a crashed server leaves a lock behind...).
--     The lock is taken inside UpdateAsync at load, renewed by every autosave, released by the
--     last save on PlayerRemoving / BindToClose, and taken over only when it is older than
--     Progression.LockStaleSeconds. A server that finds its lock gone stops writing.
--   * NEVER OVERWRITE ON FAILURE. If the load fails (DataStore down, lock still held, garbled or
--     newer-schema record) the player plays with available = false: Mutate refuses, nothing is
--     saved, defaults can not replace real data. A failed first load is retried at autosave.
--   * Unknown fields of the stored record are kept; a record with a newer schemaVersion is never
--     touched.
--   * Mutations are atomic and server-only: Mutate runs your function on a COPY, rejects it if it
--     throws or breaks an invariant (negative coins, level < 1...), and only then commits it.
-- DataStore access needs "Enable Studio Access to API Services" when testing in Studio; without it
-- every player simply plays with available = false (or set GameConfig.Dev.ProgressionMemoryOnly).
-- UpdateAsync returns nil when its callback cancels, so outcomes are captured in upvalues instead
-- of being read from the return value.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local StoreName = require(ServerScriptService.Systems.StoreName)
local ProgressionData = require(ReplicatedStorage.Shared.ProgressionData)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)

local CONFIG = GameConfig.Progression
local MEMORY_ONLY = RunService:IsStudio() and GameConfig.Dev.ProgressionMemoryOnly

-- Studio reports an empty JobId; a random id per server start works everywhere.
local serverId: string = if game.JobId ~= "" then game.JobId else HttpService:GenerateGUID(false)

type LoadOutcome = "Granted" | "Held" | "NewerSchema" | "Unreadable"
type SaveOutcome = "Saved" | "LockLost" | "NewerSchema" | "Failed"

type Entry = {
	player: Player,
	data: ProgressionData.PlayerProgression, -- live copy, only meaningful while available
	available: boolean, -- loaded and the lock is ours: only then may anything be changed or saved
	loading: boolean,
	saving: boolean,
	released: boolean, -- the lock was freed; no more writes
	pendingRelease: boolean, -- the player left; the release save is still owed (retried / adopted on rejoin)
	wasLoaded: boolean, -- the load is settled (worked, or a definitive refusal); only a failed request/lock retries
	memoryOnly: boolean, -- Studio fallback: never saved
	visit: string, -- this visit's token inside the lock (a late write from an old visit is rejected)
	revision: number, -- monotonic save revision stored in the record (rejects an older snapshot)
	version: number, -- bumped by every committed Mutate
	savedVersion: number, -- the version that last reached the DataStore
	pushQueued: boolean,
}

local ProgressionService = {}

-- Fires (player: Player) when a player's data became available (first load or a late retry).
ProgressionService.Loaded = Signal.new()

local entries: { [number]: Entry } = {}
local store: DataStore? = nil
local storeTried = false
local visitCounter = 0
local updatedRemote: RemoteEvent
local requestRemote: RemoteEvent
local requestLimiter = RateLimiter.new(5, 10)

local function newVisitId(): string
	visitCounter += 1
	return serverId .. "#" .. visitCounter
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
			warn("[ProgressionService] DataStore unavailable: " .. tostring(result))
		end
	end
	return store
end

local function keyOf(userId: number): string
	return "Player_" .. userId
end

local function buildPayload(entry: Entry): ProgressionData.ProgressionPayload
	if entry.available then
		return { available = true, progression = ProgressionData.ClientView(entry.data) }
	end
	return { available = false }
end

local function push(entry: Entry)
	if entry.player.Parent == nil then
		return
	end
	updatedRemote:FireClient(entry.player, buildPayload(entry))
end

-- Several Mutate calls in one frame become one message.
local function queuePush(entry: Entry)
	if entry.pushQueued then
		return
	end
	entry.pushQueued = true
	task.delay(CONFIG.PushDebounceSeconds, function()
		entry.pushQueued = false
		push(entry)
	end)
end

-- One UpdateAsync that takes (or renews) the lock and reads the data. The callback may run more
-- than once, so it resets the captured results every time.
local function tryLoad(
	dataStore: DataStore,
	userId: number,
	visit: string
): (boolean, LoadOutcome, ProgressionData.PlayerProgression?, number)
	local outcome: LoadOutcome = "Unreadable"
	local loaded: ProgressionData.PlayerProgression? = nil
	local loadedRevision = 0
	local ok, err = pcall(function()
		dataStore:UpdateAsync(keyOf(userId), function(old: any)
			outcome = "Unreadable"
			loaded = nil
			loadedRevision = 0
			if old ~= nil and type(old) ~= "table" then
				return nil -- garbled: never replace it
			end
			if type(old) == "table" then
				local stored = old.schemaVersion
				if type(stored) == "number" and stored > ProgressionData.SchemaVersion then
					outcome = "NewerSchema"
					return nil -- written by a newer build: leave it alone
				end
			end
			local now = os.time()
			local state = ProgressionData.CheckLock(
				if type(old) == "table" then old.lock else nil,
				serverId,
				now,
				CONFIG.LockStaleSeconds
			)
			if state == "Held" then
				outcome = "Held"
				return nil
			end
			local data = ProgressionData.Migrate(old) -- nil = a new player: starts from defaults
			local oldRevision = if type(old) == "table"
					and type(old.revision) == "number"
					and old.revision >= 0
					and old.revision == math.floor(old.revision)
				then old.revision
				else 0
			loadedRevision = oldRevision + 1
			loaded = data
			outcome = "Granted"
			return ProgressionData.Encode(
				old,
				data,
				ProgressionData.NewLock(serverId, now, visit),
				now,
				loadedRevision
			)
		end)
	end)
	if not ok then
		warn(`[ProgressionService] load request failed for {userId}: {tostring(err)}`)
	end
	return ok, outcome, loaded, loadedRevision
end

local save: (number, Entry, boolean, boolean) -> boolean

local function load(userId: number, entry: Entry)
	local dataStore = if CONFIG.Enabled then getStore() else nil
	if dataStore then
		local lockDeadline = os.clock() + CONFIG.LockWaitSeconds
		local failures = 0
		while true do
			local ok, outcome, data, revision = tryLoad(dataStore, userId, entry.visit)
			if ok and outcome == "Granted" and data then
				entry.data = data
				entry.available = true
				entry.wasLoaded = true
				entry.revision = revision
				entry.savedVersion = entry.version
				break
			elseif ok and (outcome == "NewerSchema" or outcome == "Unreadable") then
				warn(
					`[ProgressionService] record of {userId} is {outcome}; playing without progression, nothing will be saved`
				)
				entry.wasLoaded = true -- definitive answer: never retried as a fresh load
				break
			elseif ok then -- Held: the previous server is still saving or the player is on another server
				if os.clock() >= lockDeadline then
					warn(
						`[ProgressionService] data of {userId} is locked by another server; playing without progression (retried at autosave)`
					)
					break
				end
				task.wait(CONFIG.LockRetrySeconds)
			else -- the request itself failed
				failures += 1
				if failures >= CONFIG.Retries then
					break
				end
				task.wait(CONFIG.BackoffSeconds * 2 ^ (failures - 1))
			end
		end
	end
	if not entry.available and MEMORY_ONLY then
		warn(`[ProgressionService] Studio memory-only data for {userId}: NOTHING will be saved`)
		entry.data = ProgressionData.Default()
		entry.available = true
		entry.memoryOnly = true
	end
	entry.loading = false
	if entry.available then
		ProgressionService.Loaded:Fire(entry.player)
	end
	push(entry)
	if entry.pendingRelease and entries[userId] == entry then
		-- The player left while the load was still running: release the lock we just took.
		task.spawn(function()
			if entries[userId] ~= entry or not entry.pendingRelease then
				return -- already adopted by a rejoin or replaced
			end
			save(userId, entry, true, true)
			if entries[userId] == entry and (entry.released or not entry.available) then
				entries[userId] = nil
			end
		end)
	end
end

-- Writes the live data. Returns true when the DataStore holds everything (or, with memory-only
-- data, when there is nothing to write). `release` also frees the lock (last save of a visit);
-- `force` writes even when nothing changed (autosave: it renews the lock).
save = function(userId: number, entry: Entry, release: boolean, force: boolean): boolean
	-- Single-flight: wait for any in-flight load or save, then give up (return false) instead of
	-- starting a second writer. Two overlapping writers could apply an older snapshot last.
	local waited = 0
	while (entry.loading or entry.saving) and waited < CONFIG.FlushTimeoutSeconds do
		task.wait(0.2)
		waited += 0.2
	end
	if entry.loading or entry.saving then
		return false -- still busy: caller/autosave retries later
	end
	if entry.released then
		return true
	end
	if entry.memoryOnly then
		return true
	end
	if not entry.available then
		return false
	end
	if not release and not force and entry.version == entry.savedVersion then
		return true
	end
	local dataStore = getStore()
	if not dataStore then
		return false
	end

	entry.saving = true
	local snapshotVersion = entry.version
	local snapshot = ProgressionData.Clone(entry.data)
	snapshot.appliedRewardIds =
		ProgressionData.PruneRewardIds(snapshot.appliedRewardIds, CONFIG.MaxAppliedRewardIds)
	local snapshotRevision = entry.revision + 1

	local result: SaveOutcome = "Failed"
	for attempt = 1, CONFIG.Retries do
		local outcome: SaveOutcome = "Failed"
		local ok, err = pcall(function()
			dataStore:UpdateAsync(keyOf(userId), function(old: any)
				outcome = "Failed"
				if type(old) ~= "table" then
					outcome = "LockLost" -- the record vanished or is garbled: never recreate it blindly
					return nil
				end
				local stored = old.schemaVersion
				if type(stored) == "number" and stored > ProgressionData.SchemaVersion then
					outcome = "NewerSchema"
					return nil
				end
				local now = os.time()
				if not ProgressionData.OwnsLock(old.lock, serverId, entry.visit) then
					outcome = "LockLost" -- another server or a later visit owns it: never overwrite
					return nil
				end
				local storedRevision = if type(old.revision) == "number"
						and old.revision >= 0
					then old.revision
					else 0
				if storedRevision > snapshotRevision then
					outcome = "LockLost" -- a newer snapshot was already saved: never write an older one
					return nil
				elseif storedRevision == snapshotRevision then
					-- An earlier attempt of this same save committed but its reply was lost (timeout):
					-- the exact snapshot is already stored under this visit's lock. Report Saved, write nothing.
					outcome = "Saved"
					return old
				end
				outcome = "Saved"
				local lock = if release
					then nil
					else ProgressionData.NewLock(serverId, now, entry.visit)
				return ProgressionData.Encode(old, snapshot, lock, now, snapshotRevision)
			end)
		end)
		if ok then
			result = outcome
			if outcome ~= "Failed" then
				break -- Saved, or a final answer that retrying cannot change
			end
		else
			warn(
				`[ProgressionService] save failed for {userId} (attempt {attempt}): {tostring(err)}`
			)
		end
		if attempt < CONFIG.Retries then
			task.wait(CONFIG.BackoffSeconds * 2 ^ (attempt - 1))
		end
	end
	entry.saving = false

	if result == "Saved" then
		entry.savedVersion = snapshotVersion
		entry.revision = snapshotRevision
		if release then
			entry.released = true
			entry.pendingRelease = false
			entry.available = false
		end
		return entry.version == snapshotVersion
	end
	if result == "LockLost" or result == "NewerSchema" then
		warn(
			`[ProgressionService] lost write access for {userId} ({result}); this visit's changes are NOT saved`
		)
		entry.available = false
		if not release then
			push(entry)
		end
	end
	return false -- a failed request keeps the data in memory; the next autosave tries again
end

local function newEntry(player: Player): Entry
	return {
		player = player,
		data = ProgressionData.Default(),
		available = false,
		loading = true,
		saving = false,
		released = false,
		pendingRelease = false,
		wasLoaded = false,
		memoryOnly = false,
		visit = newVisitId(),
		revision = 0,
		version = 0,
		savedVersion = 0,
		pushQueued = false,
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
			if previous.pendingRelease and previous.available and not previous.memoryOnly then
				-- The release save failed transiently: the old visit still holds the lock and the
				-- latest unsaved data. Adopt it for the new player instead of reloading over it.
				previous.player = player
				previous.pendingRelease = false
				push(previous)
				ProgressionService.Loaded:Fire(player)
				return
			end
			entries[userId] = nil -- released, or nothing usable is left: load fresh
		end
	end
	local entry = newEntry(player)
	entries[userId] = entry
	load(userId, entry)
end

local function onPlayerRemoving(player: Player)
	local userId = player.UserId
	local entry = entries[userId]
	requestLimiter:clear(player)
	if not entry then
		return
	end
	-- Set synchronously so a rejoin that arrives before the release save finishes sees it.
	entry.pendingRelease = true
	task.spawn(function()
		if entries[userId] ~= entry or not entry.pendingRelease then
			return -- adopted by a rejoin before this task ran
		end
		save(userId, entry, true, true)
		if entries[userId] ~= entry then
			return
		end
		if entry.released or (not entry.available and not entry.loading) then
			entries[userId] = nil -- released, or the lock is gone: nothing can be saved any more
		end
		-- Otherwise (transient failure or still loading): keep the entry so the autosave retries
		-- the release or a same-server rejoin adopts the data.
	end)
end

-- True when this player's data is loaded and writable.
function ProgressionService.IsAvailable(player: Player): boolean
	local entry = entries[player.UserId]
	return entry ~= nil and entry.available
end

-- A copy of the player's data (changing it changes nothing); nil while loading or unavailable.
function ProgressionService.Get(player: Player): ProgressionData.PlayerProgression?
	local entry = entries[player.UserId]
	if not entry or not entry.available then
		return nil
	end
	return ProgressionData.Clone(entry.data)
end

-- The only way to change progression data. `change` receives a COPY and must not yield; the
-- copy replaces the live data only if `change` returns normally and the result is still valid.
-- `change` may return false to cancel on purpose (nothing is committed or marked dirty).
-- Returns false (and changes nothing) when the data is unavailable, `change` threw, cancelled or
-- broke an invariant. Callers: RewardService (coins, xp), MissionService, ShopService... never a remote.
function ProgressionService.Mutate(
	player: Player,
	change: (ProgressionData.PlayerProgression) -> boolean?
): boolean
	local entry = entries[player.UserId]
	if not entry or not entry.available then
		return false
	end
	local draft = ProgressionData.Clone(entry.data)
	local cancelled = false
	local ok, err = pcall(function()
		cancelled = change(draft) == false
	end)
	if not ok then
		warn("[ProgressionService] Mutate rejected, the function threw: " .. tostring(err))
		return false
	end
	if cancelled then
		return false
	end
	if not entry.available then
		return false -- the lock was lost while `change` ran
	end
	if not ProgressionData.IsValid(draft) then
		warn("[ProgressionService] Mutate rejected: the result broke a data invariant")
		return false
	end
	entry.data = draft
	entry.version += 1
	queuePush(entry)
	return true
end

-- Saves now (without releasing the lock). True when everything is stored.
function ProgressionService.Flush(player: Player): boolean
	local entry = entries[player.UserId]
	return entry ~= nil and save(player.UserId, entry, false, false)
end

-- Saves everybody in parallel and waits (bounded). `release` frees the locks (BindToClose).
function ProgressionService.FlushAll(release: boolean?)
	local pending = 0
	for userId, entry in entries do
		pending += 1
		task.spawn(function()
			save(userId, entry, release == true, release == true)
			pending -= 1
		end)
	end
	local deadline = os.clock() + CONFIG.FlushTimeoutSeconds
	while pending > 0 and os.clock() < deadline do
		task.wait(0.1)
	end
end

function ProgressionService.Init()
	updatedRemote = Remotes.get("ProgressionUpdated")
	requestRemote = Remotes.get("RequestProgression")
end

function ProgressionService.Start()
	requestRemote.OnServerEvent:Connect(function(player: Player)
		-- Takes no arguments, so only rate limiting is needed.
		if not requestLimiter:check(player) then
			return
		end
		local entry = entries[player.UserId]
		if entry and not entry.loading then
			push(entry)
		end -- while loading, the load pushes the result itself
	end)
	Players.PlayerAdded:Connect(function(player: Player)
		task.spawn(onPlayerAdded, player)
	end)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	game:BindToClose(function()
		ProgressionService.FlushAll(true)
	end)

	while true do
		task.wait(CONFIG.AutosaveSeconds)
		local ok, err = pcall(function()
			local list: { { userId: number, entry: Entry } } = {}
			for userId, entry in entries do
				table.insert(list, { userId = userId, entry = entry })
			end
			for _, item in list do
				local entry = item.entry
				if entries[item.userId] ~= entry or entry.released then
					continue -- gone meanwhile
				end
				if entry.pendingRelease then
					-- The player left but the release save failed earlier: try again.
					save(item.userId, entry, true, true)
					if
						entries[item.userId] == entry
						and (entry.released or not entry.available)
					then
						entries[item.userId] = nil
					end
				elseif
					not entry.available
					and not entry.loading
					and not entry.saving
					and not entry.wasLoaded
				then
					-- The first load failed: try again instead of giving up for the whole session.
					entry.loading = true
					task.spawn(load, item.userId, entry)
				elseif entry.available then
					save(item.userId, entry, false, true) -- also renews the lock
				end
				task.wait(1) -- spread the requests (DataStore budget)
			end
		end)
		if not ok then
			warn("[ProgressionService] autosave error: " .. tostring(err))
		end
	end
end

return ProgressionService
