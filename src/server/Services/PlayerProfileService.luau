--!strict
-- PlayerProfileService (lobby hub): the persistent, non-session data of a player: owned cosmetics,
-- equipped items, processed purchase ids, mission stars and today's daily-mission progress.
-- DataStore "PlayerProfile_v1", key "Player_<userId>". Cosmetics live here, never in the session
-- inventory, so they cannot drop on death or be wiped (GDD 17).
-- Safety rules (same spirit as PlayerStatsService, GDD 15.3 / 21):
--   * Load = pcall + retry/backoff. On failure `available = false`: nothing is saved for that
--     player, so an empty profile can never overwrite real data, and the shop is switched off.
--   * Saves are UpdateAsync merges, not overwrites: owned = union, purchases = union (trimmed),
--     stars = stored + delta, mission progress = max per mission for the same UTC day (a newer
--     day wins, an older one loses), equipped = what this server holds.
--   * `Save` is durable-or-false so ShopService can answer ProcessReceipt correctly.
-- Studio only (GameConfig.Profile.StudioMemoryFallback): when the DataStore cannot be reached the
-- profile runs in memory so the UI is testable; saves then "succeed" without persisting.
-- Fires Loaded(player) after a load attempt and Saved(userId, stars) after a durable save.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local CONFIG = GameConfig.Profile
local SCHEMA_VERSION = 1

export type Profile = {
	owned: { [string]: boolean },
	equipped: { [string]: string }, -- slot ("Title" / "Trail") -> item id
	purchases: { [string]: number }, -- PurchaseId -> os.time()
	stars: number, -- stored total (the unsaved part is `starsDelta`)
	missionDate: string, -- "YYYY-MM-DD" (UTC) the progress below belongs to
	missionProgress: { [string]: number },
	missionDone: { [string]: boolean },
}

type Entry = {
	available: boolean,
	volatile: boolean, -- Studio memory fallback: never persisted
	loading: boolean,
	profile: Profile,
	starsDelta: number,
	dirty: boolean,
	saving: boolean,
}

local PlayerProfileService = {}

-- Fires (player: Player) once the load attempt finished (successful or not).
PlayerProfileService.Loaded = Signal.new()
-- Fires (userId: number, stars: number) after a durable save.
PlayerProfileService.Saved = Signal.new()

local entries: { [number]: Entry } = {}
local store: DataStore? = nil
local storeTried = false

local function newProfile(): Profile
	return {
		owned = {},
		equipped = {},
		purchases = {},
		stars = 0,
		missionDate = "",
		missionProgress = {},
		missionDone = {},
	}
end

-- Any stored shape (nil, older schema, garbage) becomes a valid profile.
local function migrate(raw: any): Profile
	local profile = newProfile()
	if type(raw) ~= "table" then
		return profile
	end
	if type(raw.owned) == "table" then
		for id, value in raw.owned do
			if type(id) == "string" and value == true then
				profile.owned[id] = true
			end
		end
	end
	if type(raw.equipped) == "table" then
		for slot, id in raw.equipped do
			if type(slot) == "string" and type(id) == "string" then
				profile.equipped[slot] = id
			end
		end
	end
	if type(raw.purchases) == "table" then
		for id, at in raw.purchases do
			if type(id) == "string" and type(at) == "number" then
				profile.purchases[id] = at
			end
		end
	end
	if type(raw.stars) == "number" and raw.stars == raw.stars and raw.stars >= 0 then
		profile.stars = raw.stars
	end
	if type(raw.missionDate) == "string" then
		profile.missionDate = raw.missionDate
	end
	if type(raw.missionProgress) == "table" then
		for id, n in raw.missionProgress do
			if type(id) == "string" and type(n) == "number" and n >= 0 then
				profile.missionProgress[id] = n
			end
		end
	end
	if type(raw.missionDone) == "table" then
		for id, value in raw.missionDone do
			if type(id) == "string" and value == true then
				profile.missionDone[id] = true
			end
		end
	end
	return profile
end

local function trimPurchases(purchases: { [string]: number })
	local list: { { id: string, at: number } } = {}
	for id, at in purchases do
		table.insert(list, { id = id, at = at })
	end
	if #list <= CONFIG.MaxPurchaseHistory then
		return
	end
	table.sort(list, function(a, b)
		return a.at > b.at
	end)
	for index = CONFIG.MaxPurchaseHistory + 1, #list do
		purchases[list[index].id] = nil
	end
end

-- Merges this server's view into the stored profile (runs inside UpdateAsync).
local function merge(old: any, mine: Profile, starsDelta: number): Profile
	local base = migrate(old)
	for id in mine.owned do
		base.owned[id] = true
	end
	base.equipped = table.clone(mine.equipped)
	for id, at in mine.purchases do
		base.purchases[id] = at
	end
	trimPurchases(base.purchases)
	base.stars += starsDelta
	if mine.missionDate == base.missionDate then
		for id, n in mine.missionProgress do
			base.missionProgress[id] = math.max(base.missionProgress[id] or 0, n)
		end
		for id in mine.missionDone do
			base.missionDone[id] = true
		end
	elseif mine.missionDate > base.missionDate then
		base.missionDate = mine.missionDate
		base.missionProgress = table.clone(mine.missionProgress)
		base.missionDone = table.clone(mine.missionDone)
	end
	return base
end

local function deepCopy(profile: Profile): Profile
	return {
		owned = table.clone(profile.owned),
		equipped = table.clone(profile.equipped),
		purchases = table.clone(profile.purchases),
		stars = profile.stars,
		missionDate = profile.missionDate,
		missionProgress = table.clone(profile.missionProgress),
		missionDone = table.clone(profile.missionDone),
	}
end

local function getStore(): DataStore?
	if not storeTried then
		storeTried = true
		local ok, result = pcall(function()
			return DataStoreService:GetDataStore(CONFIG.DataStoreName)
		end)
		if ok then
			store = result
		else
			warn("[PlayerProfileService] DataStore unavailable: " .. tostring(result))
		end
	end
	return store
end

local function keyOf(userId: number): string
	return "Player_" .. userId
end

local function load(userId: number, entry: Entry)
	local dataStore = getStore()
	if dataStore then
		for attempt = 1, CONFIG.Retries do
			local ok, result = pcall(function()
				return dataStore:GetAsync(keyOf(userId))
			end)
			if ok then
				entry.profile = migrate(result) -- nil = new player: starts empty and may save
				entry.available = true
				break
			end
			warn(
				`[PlayerProfileService] load failed for {userId} (attempt {attempt}): {tostring(
					result
				)}`
			)
			if attempt < CONFIG.Retries then
				task.wait(CONFIG.BackoffSeconds * 2 ^ (attempt - 1))
			end
		end
	end
	if not entry.available and RunService:IsStudio() and CONFIG.StudioMemoryFallback then
		entry.available = true
		entry.volatile = true
	end
	entry.loading = false
end

-- Adopts the stored result after a save without losing changes made while the save was running.
local function adopt(entry: Entry, merged: Profile, snapshotDelta: number)
	local mine = entry.profile
	for id in mine.owned do
		merged.owned[id] = true
	end
	merged.equipped = table.clone(mine.equipped)
	for id, at in mine.purchases do
		merged.purchases[id] = at
	end
	if mine.missionDate == merged.missionDate then
		for id, n in mine.missionProgress do
			merged.missionProgress[id] = math.max(merged.missionProgress[id] or 0, n)
		end
		for id in mine.missionDone do
			merged.missionDone[id] = true
		end
	elseif mine.missionDate > merged.missionDate then
		merged.missionDate = mine.missionDate
		merged.missionProgress = table.clone(mine.missionProgress)
		merged.missionDone = table.clone(mine.missionDone)
	end
	entry.profile = merged
	entry.starsDelta = math.max(0, entry.starsDelta - snapshotDelta)
end

-- Durable save. Returns true when everything of this server is stored (or nothing is pending).
local function save(userId: number, entry: Entry): boolean
	local waited = 0
	while (entry.loading or entry.saving) and waited < CONFIG.FlushTimeoutSeconds do
		task.wait(0.2)
		waited += 0.2
	end
	if not entry.available then
		return false
	end
	if entry.volatile then
		entry.dirty = false
		return true
	end
	if not entry.dirty and entry.starsDelta == 0 then
		return true
	end
	local dataStore = getStore()
	if not dataStore then
		return false
	end

	local snapshot = deepCopy(entry.profile)
	local snapshotDelta = entry.starsDelta
	entry.dirty = false
	entry.saving = true
	local merged: Profile? = nil
	for attempt = 1, CONFIG.Retries do
		local ok, result = pcall(function()
			return dataStore:UpdateAsync(keyOf(userId), function(old: any)
				return merge(old, snapshot, snapshotDelta)
			end)
		end)
		if ok and type(result) == "table" then
			merged = migrate(result)
			break
		end
		warn(
			`[PlayerProfileService] save failed for {userId} (attempt {attempt}): {tostring(result)}`
		)
		if attempt < CONFIG.Retries then
			task.wait(CONFIG.BackoffSeconds * 2 ^ (attempt - 1))
		end
	end
	entry.saving = false

	if not merged then
		entry.dirty = true -- try again at the next autosave
		return false
	end
	adopt(entry, merged, snapshotDelta)
	PlayerProfileService.Saved:Fire(userId, entry.profile.stars)
	return true
end

local function entryOf(player: Player): Entry?
	local entry = entries[player.UserId]
	if entry and entry.available then
		return entry
	end
	return nil
end

local function onPlayerAdded(player: Player)
	local entry: Entry = {
		available = false,
		volatile = false,
		loading = true,
		profile = newProfile(),
		starsDelta = 0,
		dirty = false,
		saving = false,
	}
	entries[player.UserId] = entry
	load(player.UserId, entry)
	if player.Parent then
		PlayerProfileService.Loaded:Fire(player)
	end
end

local function onPlayerRemoving(player: Player)
	local userId = player.UserId
	local entry = entries[userId]
	if not entry then
		return
	end
	task.spawn(function()
		save(userId, entry)
		if entries[userId] == entry then
			entries[userId] = nil
		end
	end)
end

function PlayerProfileService.IsAvailable(player: Player): boolean
	return entryOf(player) ~= nil
end

function PlayerProfileService.Owns(player: Player, itemId: string): boolean
	local entry = entryOf(player)
	return entry ~= nil and entry.profile.owned[itemId] == true
end

function PlayerProfileService.GetEquipped(player: Player): { [string]: string }
	local entry = entryOf(player)
	return if entry then entry.profile.equipped else {}
end

function PlayerProfileService.GetStars(player: Player): number
	local entry = entryOf(player)
	return if entry then entry.profile.stars + entry.starsDelta else 0
end

-- Marks an item as owned (and remembers the purchase id so a retried receipt is idempotent).
function PlayerProfileService.Grant(player: Player, itemId: string, purchaseId: string?): boolean
	local entry = entryOf(player)
	if not entry then
		return false
	end
	entry.profile.owned[itemId] = true
	if purchaseId then
		entry.profile.purchases[purchaseId] = os.time()
	end
	entry.dirty = true
	return true
end

-- True when this purchase id is already stored (a durable save happened before).
function PlayerProfileService.IsPurchaseStored(player: Player, purchaseId: string): boolean
	local entry = entryOf(player)
	return entry ~= nil and entry.profile.purchases[purchaseId] ~= nil and not entry.dirty
end

function PlayerProfileService.SetEquipped(player: Player, slot: string, itemId: string?)
	local entry = entryOf(player)
	if entry then
		if itemId then
			entry.profile.equipped[slot] = itemId
		else
			entry.profile.equipped[slot] = nil
		end
		entry.dirty = true
	end
end

function PlayerProfileService.AddStars(player: Player, amount: number)
	local entry = entryOf(player)
	if entry and amount > 0 then
		entry.starsDelta += amount
		entry.dirty = true
	end
end

-- Live mission tables (MissionService mutates them, then calls MarkDirty).
function PlayerProfileService.GetMissionState(player: Player): Profile?
	local entry = entryOf(player)
	return if entry then entry.profile else nil
end

function PlayerProfileService.MarkDirty(player: Player)
	local entry = entryOf(player)
	if entry then
		entry.dirty = true
	end
end

function PlayerProfileService.Save(player: Player): boolean
	local entry = entries[player.UserId]
	return entry ~= nil and save(player.UserId, entry)
end

function PlayerProfileService.FlushAll()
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

function PlayerProfileService.Init() end

function PlayerProfileService.Start()
	Players.PlayerAdded:Connect(function(player: Player)
		task.spawn(onPlayerAdded, player)
	end)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	game:BindToClose(PlayerProfileService.FlushAll)

	while true do
		task.wait(CONFIG.AutosaveSeconds)
		local list: { { userId: number, entry: Entry } } = {}
		for userId, entry in entries do
			table.insert(list, { userId = userId, entry = entry })
		end
		for _, item in list do
			save(item.userId, item.entry)
			task.wait(1)
		end
	end
end

return PlayerProfileService
