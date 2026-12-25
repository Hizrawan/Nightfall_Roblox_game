--!strict
-- CosmeticService (L7, GDD Phase 2 Bab 8.3, 15): ownership, loadout and application of cosmetics.
-- DataStore "PlayerCosmetics_v1", key "Player_<userId>", SEPARATE from PlayerProgression so that a failed
-- progression load can never overwrite purchased items (GDD 15.2). It uses the same safety design as
-- ProgressionService (do not weaken it):
--   * SESSION LOCK { serverId, at } inside the saved record: taken in the load UpdateAsync, renewed by every
--     autosave, released by the last save (PlayerRemoving / BindToClose), taken over only when stale.
--   * NEVER OVERWRITE ON FAILURE: a failed load (store down, lock held, garbled or newer-schema record) means
--     available = false: nothing is changed or saved and the player simply has no cosmetics this visit.
--   * Mutations run on a COPY and are committed only if they keep the invariants of CosmeticData.IsValid.
-- Cosmetics never enter the session inventory and are not touched by the Wipe or by death (GDD 8.3).
--
-- Meta service: it only LISTENS. Rank / achievement cosmetics are derived from the player's progression data
-- (CosmeticConfig.RankRewards / AchievementRewards), re-checked (debounced) after every payment and at load, so a
-- missed grant heals itself. ShopService (L8) calls Grant() with a receipt id. Loadout changes are lobby-only
-- (state Lobby, or a spectator who waits in the lobby) and arrive through the LoadoutSet remote.
-- Nothing here changes stats: appearance only (see CosmeticAppearance).

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local CosmeticConfig = require(ReplicatedStorage.Shared.CosmeticConfig)
local CosmeticData = require(ReplicatedStorage.Shared.CosmeticData)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local StoreName = require(ServerScriptService.Systems.StoreName)
local ProgressionData = require(ReplicatedStorage.Shared.ProgressionData)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local CosmeticAppearance = require(ServerScriptService.Systems.CosmeticAppearance)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local Services = ServerScriptService.Services
local ProgressionService = require(Services.ProgressionService)
local RewardService = require(Services.RewardService)
local SessionService = require(Services.SessionService)

local CONFIG = GameConfig.Cosmetics
local CATALOG: CosmeticData.Catalog = (CosmeticConfig :: any) :: CosmeticData.Catalog -- structurally compatible
local MEMORY_ONLY = RunService:IsStudio() and GameConfig.Dev.CosmeticsMemoryOnly

local serverId: string = if game.JobId ~= "" then game.JobId else HttpService:GenerateGUID(false)
local visitCounter = 0
local function newVisitId(): string
	visitCounter += 1
	return serverId .. "#" .. visitCounter
end

type LoadOutcome = "Granted" | "Held" | "NewerSchema" | "Unreadable"
type SaveOutcome = "Saved" | "LockLost" | "NewerSchema" | "Failed"

type Entry = {
	player: Player,
	data: CosmeticData.PlayerCosmetics,
	available: boolean,
	loading: boolean,
	saving: boolean,
	released: boolean,
	pendingRelease: boolean, -- the player left; the release save is still owed (retried / adopted on rejoin)
	wasLoaded: boolean, -- the load is settled (worked, or a definitive refusal); only a failed request/lock retries
	memoryOnly: boolean,
	visit: string, -- this visit's token inside the lock (a late write from an old visit is rejected)
	revision: number, -- monotonic save revision stored in the record (rejects an older snapshot)
	version: number,
	savedVersion: number,
	pushQueued: boolean,
	syncQueued: boolean,
	lastEmoteAt: number,
}

local CosmeticService = {}

-- Fires (player) when a player's cosmetics became available (first load or a late retry).
CosmeticService.Loaded = Signal.new()
-- Fires (player, itemId, source) when a NEW item was added to a player's collection.
CosmeticService.Granted = Signal.new()

local entries: { [number]: Entry } = {}
local store: DataStore? = nil
local storeTried = false
local updatedRemote: RemoteEvent
local requestRemote: RemoteEvent
local loadoutRemote: RemoteEvent
local resultRemote: RemoteEvent
local emotePlayRemote: RemoteEvent
local emotePlayedRemote: RemoteEvent
local requestLimiter = RateLimiter.new(5, 10)
local loadoutLimiter = RateLimiter.new(10, 5)
local emoteLimiter = RateLimiter.new(4, 5)

local function getStore(): DataStore?
	if not storeTried then
		storeTried = true
		local ok, result = pcall(function()
			return DataStoreService:GetDataStore(StoreName(CONFIG.DataStoreName))
		end)
		if ok then
			store = result
		else
			warn("[CosmeticService] DataStore unavailable: " .. tostring(result))
		end
	end
	return store
end

local function keyOf(userId: number): string
	return "Player_" .. userId
end

local function buildPayload(entry: Entry): CosmeticData.Payload
	if entry.available then
		return { available = true, cosmetics = CosmeticData.ClientView(entry.data) }
	end
	return { available = false }
end

local function push(entry: Entry)
	if entry.player.Parent == nil then
		return
	end
	updatedRemote:FireClient(entry.player, buildPayload(entry))
end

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

-- Puts the saved loadout on the player's current character (also called when the character appears).
local function applyAppearance(entry: Entry)
	local character = entry.player.Character
	if not character or not entry.available then
		return
	end
	local loadout = entry.data.loadout
	-- Weapon skins: every client dresses the tool in this player's hand from these (CombatAnim).
	for _, slot in CosmeticConfig.WeaponSlots do
		entry.player:SetAttribute("WeaponSkin" .. slot, (loadout :: any)[string.lower(slot)])
	end
	local resolved: CosmeticAppearance.Resolved = {
		skin = if loadout.skin then CosmeticConfig.ById[loadout.skin] else nil,
		nametag = if loadout.nametag then CosmeticConfig.ById[loadout.nametag] else nil,
		effect = if loadout.effect then CosmeticConfig.ById[loadout.effect] else nil,
	}
	local ok, err = pcall(CosmeticAppearance.Apply, character, resolved)
	if not ok then
		warn("[CosmeticService] could not apply cosmetics: " .. tostring(err))
	end
end

local function tryLoad(
	dataStore: DataStore,
	userId: number,
	visit: string
): (boolean, LoadOutcome, CosmeticData.PlayerCosmetics?, number)
	local outcome: LoadOutcome = "Unreadable"
	local loaded: CosmeticData.PlayerCosmetics? = nil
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
				if type(stored) == "number" and stored > CosmeticData.SchemaVersion then
					outcome = "NewerSchema"
					return nil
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
			local data = CosmeticData.Migrate(old, CATALOG)
			local oldRevision = if type(old) == "table"
					and type(old.revision) == "number"
					and old.revision >= 0
					and old.revision == math.floor(old.revision)
				then old.revision
				else 0
			loadedRevision = oldRevision + 1
			loaded = data
			outcome = "Granted"
			return CosmeticData.Encode(
				old,
				data,
				ProgressionData.NewLock(serverId, now, visit),
				now,
				loadedRevision
			)
		end)
	end)
	if not ok then
		warn(`[CosmeticService] load request failed for {userId}: {tostring(err)}`)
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
					`[CosmeticService] record of {userId} is {outcome}; playing without cosmetics, nothing will be saved`
				)
				entry.wasLoaded = true -- definitive answer: never retried as a fresh load
				break
			elseif ok then -- Held
				if os.clock() >= lockDeadline then
					warn(
						`[CosmeticService] data of {userId} is locked by another server; playing without cosmetics (retried at autosave)`
					)
					break
				end
				task.wait(CONFIG.LockRetrySeconds)
			else
				failures += 1
				if failures >= CONFIG.Retries then
					break
				end
				task.wait(CONFIG.BackoffSeconds * 2 ^ (failures - 1))
			end
		end
	end
	if not entry.available and MEMORY_ONLY then
		warn(`[CosmeticService] Studio memory-only cosmetics for {userId}: NOTHING will be saved`)
		entry.data = CosmeticData.Default(CATALOG)
		entry.available = true
		entry.memoryOnly = true
	end
	entry.loading = false
	if entry.available then
		applyAppearance(entry)
		CosmeticService.Loaded:Fire(entry.player)
	end
	push(entry)
	if entry.pendingRelease and entries[userId] == entry then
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
	local snapshot = CosmeticData.Clone(entry.data)
	local snapshotRevision = entry.revision + 1

	local result: SaveOutcome = "Failed"
	for attempt = 1, CONFIG.Retries do
		local outcome: SaveOutcome = "Failed"
		local ok, err = pcall(function()
			dataStore:UpdateAsync(keyOf(userId), function(old: any)
				outcome = "Failed"
				if type(old) ~= "table" then
					outcome = "LockLost" -- vanished or garbled: never recreate it blindly
					return nil
				end
				local stored = old.schemaVersion
				if type(stored) == "number" and stored > CosmeticData.SchemaVersion then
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
				return CosmeticData.Encode(old, snapshot, lock, now, snapshotRevision)
			end)
		end)
		if ok then
			result = outcome
			if outcome ~= "Failed" then
				break
			end
		else
			warn(`[CosmeticService] save failed for {userId} (attempt {attempt}): {tostring(err)}`)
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
			`[CosmeticService] lost write access for {userId} ({result}); this visit's changes are NOT saved`
		)
		entry.available = false
		if not release then
			push(entry)
		end
	end
	return false
end

-- The only way to change cosmetics data. `change` gets a COPY and must not yield; return false to cancel.
local function mutate(entry: Entry, change: (CosmeticData.PlayerCosmetics) -> boolean?): boolean
	if not entry.available then
		return false
	end
	local draft = CosmeticData.Clone(entry.data)
	local cancelled = false
	local ok, err = pcall(function()
		cancelled = change(draft) == false
	end)
	if not ok then
		warn("[CosmeticService] mutation rejected, the function threw: " .. tostring(err))
		return false
	end
	if cancelled or not entry.available then
		return false
	end
	if not CosmeticData.IsValid(draft, CATALOG) then
		warn("[CosmeticService] mutation rejected: the result broke a data invariant")
		return false
	end
	entry.data = draft
	entry.version += 1
	queuePush(entry)
	return true
end

-- Adds every rank / achievement cosmetic the player's progression already qualifies for.
local function syncEntitlements(entry: Entry)
	if not entry.available then
		return
	end
	local progression = ProgressionService.Get(entry.player)
	if not progression then
		return
	end
	local wanted: { string } = {}
	for _, reward in CosmeticConfig.RankRewards do
		if progression.level >= reward.Level then
			table.insert(wanted, reward.Item)
		end
	end
	for achievementId, itemId in CosmeticConfig.AchievementRewards do
		if progression.achievements[achievementId] then
			table.insert(wanted, itemId)
		end
	end
	local added: { string } = {}
	local committed = mutate(entry, function(data)
		table.clear(added)
		local now = os.time()
		for _, itemId in wanted do
			if CosmeticData.AddOwned(data, itemId, now, CATALOG) == "Granted" then
				table.insert(added, itemId)
			end
		end
		return #added > 0 -- false = nothing to commit
	end)
	if committed then
		for _, itemId in added do
			CosmeticService.Granted:Fire(entry.player, itemId, "Entitlement")
		end
	end
end

local function scheduleSync(player: Player)
	local entry = entries[player.UserId]
	if not entry or entry.syncQueued then
		return
	end
	entry.syncQueued = true
	task.delay(CONFIG.EntitlementDelaySeconds, function()
		entry.syncQueued = false
		if entries[player.UserId] == entry then
			syncEntitlements(entry)
		end
	end)
end

-- Loadout changes are lobby-only (GDD 8.3): the session is in the Lobby state, or the player waits in the lobby as a
-- spectator (late join, or fled).
local function canEditLoadout(player: Player): boolean
	return SessionService.GetState() == "Lobby" or SessionService.IsSpectator(player)
end

local function newEntry(player: Player): Entry
	return {
		player = player,
		data = CosmeticData.Default(CATALOG),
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
		syncQueued = false,
		lastEmoteAt = 0,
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
				-- The release save failed transiently: adopt the data and the lock for the new player.
				previous.player = player
				previous.pendingRelease = false
				player.CharacterAppearanceLoaded:Connect(function()
					applyAppearance(previous)
				end)
				applyAppearance(previous)
				push(previous)
				CosmeticService.Loaded:Fire(player)
				return
			end
			entries[userId] = nil -- released, or nothing usable is left: load fresh
		end
	end
	local entry = newEntry(player)
	entries[userId] = entry
	player.CharacterAppearanceLoaded:Connect(function()
		applyAppearance(entry)
	end)
	load(userId, entry)
end

local function onPlayerRemoving(player: Player)
	local userId = player.UserId
	local entry = entries[userId]
	requestLimiter:clear(player)
	loadoutLimiter:clear(player)
	emoteLimiter:clear(player)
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
	end)
end

function CosmeticService.IsAvailable(player: Player): boolean
	local entry = entries[player.UserId]
	return entry ~= nil and entry.available
end

-- A copy of the player's cosmetics, nil while loading or unavailable.
function CosmeticService.Get(player: Player): CosmeticData.PlayerCosmetics?
	local entry = entries[player.UserId]
	if not entry or not entry.available then
		return nil
	end
	return CosmeticData.Clone(entry.data)
end

-- True when the player may use the item (Starter items included). False while unavailable.
function CosmeticService.Owns(player: Player, itemId: string): boolean
	local entry = entries[player.UserId]
	return entry ~= nil and entry.available and CosmeticData.Owns(entry.data, itemId, CATALOG)
end

-- True when this player's receipt id is already recorded (a replayed Robux purchase).
function CosmeticService.HasReceipt(player: Player, receiptId: string): boolean
	local entry = entries[player.UserId]
	return entry ~= nil and entry.available and entry.data.receipts[receiptId] == true
end

-- Gives a player an item (ShopService / tutorial / admin). Idempotent: with a `receiptId` the same receipt is
-- processed once (status "Duplicate" afterwards); without one, an owned item answers "AlreadyOwned".
-- Status: Granted | AlreadyOwned | Duplicate | UnknownItem | Invalid | Unavailable. Never throws.
-- The caller (ShopService) must only report success after this returns Granted / AlreadyOwned / Duplicate AND
-- Flush() returned true (GDD 15.5: PurchaseGranted only after the data is saved).
function CosmeticService.Grant(
	player: Player,
	itemId: string,
	source: string,
	receiptId: string?
): string
	if type(itemId) ~= "string" or type(source) ~= "string" then
		return "Invalid"
	end
	if receiptId ~= nil and (type(receiptId) ~= "string" or #receiptId == 0 or #receiptId > 64) then
		return "Invalid"
	end
	if not CosmeticConfig.ById[itemId] then
		return "UnknownItem"
	end
	local entry = entries[player.UserId]
	if not entry or not entry.available then
		return "Unavailable"
	end
	local status = "Unavailable"
	local committed = mutate(entry, function(data)
		if receiptId and data.receipts[receiptId] then
			status = "Duplicate"
			return false
		end
		status = CosmeticData.AddOwned(data, itemId, os.time(), CATALOG)
		if receiptId then
			data.receipts[receiptId] = true
		elseif status ~= "Granted" then
			return false
		end
		return true
	end)
	if not committed and status ~= "Duplicate" and status ~= "AlreadyOwned" then
		return "Unavailable"
	end
	if status == "Granted" and committed then
		CosmeticService.Granted:Fire(player, itemId, source)
	end
	return status
end

function CosmeticService.Flush(player: Player): boolean
	local entry = entries[player.UserId]
	return entry ~= nil and save(player.UserId, entry, false, false)
end

function CosmeticService.FlushAll(release: boolean?)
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

local function reply(player: Player, ok: boolean, reason: string?, slot: string)
	resultRemote:FireClient(player, { ok = ok, reason = reason, slot = slot })
end

-- LoadoutSet(slot, itemId?, index?). Ladder: type -> rate limit -> state -> rules -> atomic execute.
local function onLoadoutSet(player: Player, slot: any, itemId: any, index: any)
	if type(slot) ~= "string" or #slot > 16 then
		return
	end
	if itemId ~= nil and (type(itemId) ~= "string" or #itemId > 64) then
		reply(player, false, "UnknownItem", slot)
		return
	end
	if index ~= nil and type(index) ~= "number" then
		reply(player, false, "BadIndex", slot)
		return
	end
	if not loadoutLimiter:check(player) then
		return
	end
	if not canEditLoadout(player) then
		reply(player, false, "NotInLobby", slot)
		return
	end
	local entry = entries[player.UserId]
	if not entry or not entry.available then
		reply(player, false, "Unavailable", slot)
		return
	end
	local failure: string? = nil
	local committed = mutate(entry, function(data)
		local ok, reason = CosmeticData.SetLoadout(data, slot, itemId, index, CATALOG)
		if not ok then
			failure = reason
			return false
		end
		return true
	end)
	if committed then
		applyAppearance(entry)
		reply(player, true, nil, slot)
	else
		reply(player, false, failure or "Unavailable", slot)
	end
end

-- EmotePlay(index): the server only checks that the emote is in the player's loadout and that they are alive;
-- every client then plays the animation on that character (the animation id is read from the catalog there).
local function onEmotePlay(player: Player, index: any)
	if
		type(index) ~= "number"
		or index ~= math.floor(index)
		or index < 1
		or index > CosmeticConfig.MaxEmotes
	then
		return
	end
	if not emoteLimiter:check(player) then
		return
	end
	local entry = entries[player.UserId]
	if not entry or not entry.available then
		return
	end
	local now = os.clock()
	if now - entry.lastEmoteAt < CONFIG.EmoteCooldownSeconds then
		return
	end
	local emoteId = entry.data.loadout.emotes[index]
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if not emoteId or not humanoid or humanoid.Health <= 0 then
		return
	end
	entry.lastEmoteAt = now
	emotePlayedRemote:FireAllClients(player.UserId, emoteId)
end

function CosmeticService.Init()
	updatedRemote = Remotes.get("CosmeticsUpdated")
	requestRemote = Remotes.get("RequestCosmetics")
	loadoutRemote = Remotes.get("LoadoutSet")
	resultRemote = Remotes.get("LoadoutResult")
	emotePlayRemote = Remotes.get("EmotePlay")
	emotePlayedRemote = Remotes.get("EmotePlayed")
end

function CosmeticService.Start()
	requestRemote.OnServerEvent:Connect(function(player: Player)
		if not requestLimiter:check(player) then
			return
		end
		local entry = entries[player.UserId]
		if entry and not entry.loading then
			push(entry)
		end
	end)
	loadoutRemote.OnServerEvent:Connect(onLoadoutSet)
	emotePlayRemote.OnServerEvent:Connect(onEmotePlay)

	-- Entitlements follow the progression data: at load of either store and after every payment.
	ProgressionService.Loaded:Connect(scheduleSync)
	CosmeticService.Loaded:Connect(scheduleSync)
	RewardService.Granted:Connect(scheduleSync)

	Players.PlayerAdded:Connect(function(player: Player)
		task.spawn(onPlayerAdded, player)
	end)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	game:BindToClose(function()
		CosmeticService.FlushAll(true)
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
					continue
				end
				if entry.pendingRelease then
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
					entry.loading = true
					task.spawn(load, item.userId, entry)
				elseif entry.available then
					save(item.userId, entry, false, true) -- also renews the lock
				end
				task.wait(1)
			end
		end)
		if not ok then
			warn("[CosmeticService] autosave error: " .. tostring(err))
		end
	end
end

return CosmeticService
