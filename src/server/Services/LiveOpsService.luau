--!strict
-- LiveOpsService (L11, GDD Phase 2 Bab 13): scheduled events and a small remote config.
-- Reads LiveOpsConfig (built-in schedule) plus an optional record in DataStore `LiveOps_v1` (key "Config") that you edit
-- without publishing a new version. It never writes player data and nothing on the client can reach it.
--
-- What it does:
--   * EVENTS. `GetMultiplier("Xp" | "Coins", source)` answers the reward multiplier for NOW (WIB clock). RewardService asks it
--     on every grant. Events never stack (the largest wins) and only gameplay-income sources can be multiplied.
--   * OVERRIDES. A whitelist of GameConfig numbers (LiveOpsConfig.Tunables) can be changed live, each inside a fixed range.
--     Removing an override restores the value this build shipped with.
--   * SAFE BY DEFAULT. A failed read, a garbled record or a newer schema keeps the CURRENT state (built-in schedule + the last
--     good config); an invalid entry is dropped and logged, the valid rest still applies. Nothing a typo can do exceeds
--     `MaxMultiplier` or the tunable ranges.
--   * REFRESH. Every `RefreshSeconds`, and at once when another server publishes (MessagingService topic; the message
--     carries no data, the record is always re-read from the DataStore).
-- Publish(overrides, events) is for the server command bar / a trusted tool: it validates, writes with UpdateAsync, then pings
-- the other servers. Studio needs "Enable Studio Access to API Services".

local DataStoreService = game:GetService("DataStoreService")
local MessagingService = game:GetService("MessagingService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local StoreName = require(ServerScriptService.Systems.StoreName)
local LiveOpsConfig = require(ReplicatedStorage.Shared.LiveOpsConfig)
local LiveOpsMath = require(ReplicatedStorage.Shared.LiveOpsMath)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local TelemetryService = require(ServerScriptService.Services.TelemetryService)

local CONFIG = GameConfig.LiveOps
local SCHEMA_VERSION = 1

local RULES: LiveOpsMath.Rules = {
	Kinds = LiveOpsConfig.Kinds,
	MultiplierSources = LiveOpsConfig.MultiplierSources,
	Tunables = LiveOpsConfig.Tunables,
	MaxMultiplier = CONFIG.MaxMultiplier,
	MaxEvents = CONFIG.MaxEvents,
}

local LiveOpsService = {}

-- Fires after a refresh changed the active remote events or overrides.
LiveOpsService.Changed = Signal.new()

local builtinEvents: { LiveOpsMath.Event } = {}
local builtinIds: { [string]: boolean } = {}
local remoteEvents: { LiveOpsMath.Event } = {}
local appliedOverrides: { [string]: number } = {}
local store: DataStore? = nil
local refreshing = false
local function clock(): number
	return os.time()
end

local function splitPath(path: string): (string, string)
	local group, key = string.match(path, "^([%w_]+)%.([%w_]+)$")
	return group :: string, key :: string
end

local function readTunable(path: string): number?
	local group, key = splitPath(path)
	local table_ = (GameConfig :: any)[group]
	if type(table_) ~= "table" then
		return nil
	end
	local value = table_[key]
	return if type(value) == "number" then value else nil
end

-- Makes `overrides` the active set. The shipped GameConfig is never modified (it is deep-frozen
-- and shared by every service): readers ask LiveOpsService.GetTunable(path, fallback), so removing
-- an override restores the shipped value.
local function applyOverrides(overrides: { [string]: number }): boolean
	local changed = false
	local nextApplied: { [string]: number } = {}
	for path in appliedOverrides do
		if overrides[path] == nil then
			changed = true
		end
	end
	for path, value in overrides do
		local current = readTunable(path)
		if current == nil then
			warn(`[LiveOpsService] tunable {path} does not exist in GameConfig, skipped`)
		else
			if appliedOverrides[path] ~= value then
				changed = true
			end
			nextApplied[path] = value
		end
	end
	appliedOverrides = nextApplied
	return changed
end

local function sameEvents(a: { LiveOpsMath.Event }, b: { LiveOpsMath.Event }): boolean
	if #a ~= #b then
		return false
	end
	for index, event in a do
		local other = b[index]
		if
			event.Id ~= other.Id
			or event.Multiplier ~= other.Multiplier
			or event.Kind ~= other.Kind
		then
			return false
		end
	end
	return true
end

-- Applies a stored record. Returns false (and changes nothing) when the record can not be trusted as a whole.
local function applyRecord(raw: any): boolean
	if raw == nil then
		-- No record yet: the shipped state stands (and a record that was deleted removes old overrides).
		local changed = applyOverrides({})
		if #remoteEvents > 0 then
			remoteEvents = {}
			changed = true
		end
		if changed then
			LiveOpsService.Changed:Fire()
		end
		return true
	end
	if type(raw) ~= "table" or type((raw :: any).schemaVersion) ~= "number" then
		warn("[LiveOpsService] config record is garbled, keeping the current state")
		return false
	end
	if (raw :: any).schemaVersion > SCHEMA_VERSION then
		warn("[LiveOpsService] config record is from a newer build, keeping the current state")
		return false
	end
	local clean = LiveOpsMath.Sanitize(raw, RULES, builtinIds)
	local changed = applyOverrides(clean.overrides)
	if not sameEvents(remoteEvents, clean.events) then
		remoteEvents = clean.events
		changed = true
	end
	if #clean.rejected > 0 then
		warn("[LiveOpsService] rejected config entries: " .. table.concat(clean.rejected, "; "))
	end
	if changed then
		local ids: { string } = {}
		for _, event in remoteEvents do
			table.insert(ids, event.Id)
		end
		TelemetryService.Log("liveops_config", {
			overrides = appliedOverrides,
			events = ids,
			rejected = #clean.rejected,
		})
		LiveOpsService.Changed:Fire()
	end
	return true
end

local function readWithRetry(): (boolean, any)
	local dataStore = store
	if not dataStore then
		return false, nil
	end
	local delay = CONFIG.BackoffSeconds
	for attempt = 1, CONFIG.Retries do
		local ok, value = pcall(function()
			return dataStore:GetAsync(CONFIG.ConfigKey)
		end)
		if ok then
			return true, value
		end
		if attempt < CONFIG.Retries then
			task.wait(delay)
			delay *= 2
		end
	end
	return false, nil
end

-- Re-reads the record. A failed read keeps the current state. Never throws, never runs twice at once.
function LiveOpsService.Refresh(): boolean
	if refreshing or not store then
		return false
	end
	refreshing = true
	local ok, value = readWithRetry()
	local applied = false
	if ok then
		local applyOk, result = pcall(applyRecord, value)
		applied = applyOk and result == true
		if not applyOk then
			warn("[LiveOpsService] applying the config failed: " .. tostring(result))
		end
	else
		warn("[LiveOpsService] could not read the config, keeping the current state")
	end
	refreshing = false
	return applied
end

-- Validates and stores a new remote config, then tells the other servers. `overrides` = { ["Rewards.SessionEndCoins"] = 80 },
-- `events` = a list shaped like LiveOpsConfig.Events. Nothing is written when anything is invalid.
function LiveOpsService.Publish(
	overrides: { [string]: number }?,
	events: { LiveOpsMath.Event }?
): (boolean, { string })
	local dataStore = store
	if not dataStore then
		return false, { "store not available" }
	end
	local record =
		{ schemaVersion = SCHEMA_VERSION, overrides = overrides or {}, events = events or {} }
	local clean = LiveOpsMath.Sanitize(record, RULES, builtinIds)
	if #clean.rejected > 0 then
		return false, clean.rejected
	end
	local written = false
	local ok, err = pcall(function()
		dataStore:UpdateAsync(CONFIG.ConfigKey, function(old: any)
			if
				type(old) == "table"
				and type(old.schemaVersion) == "number"
				and old.schemaVersion > SCHEMA_VERSION
			then
				return nil -- a newer build wrote it: never overwrite
			end
			written = true
			return {
				schemaVersion = SCHEMA_VERSION,
				overrides = clean.overrides,
				events = clean.events,
				updatedAt = clock(),
			}
		end)
	end)
	if not ok then
		return false, { tostring(err) }
	end
	if not written then
		return false, { "the stored config is from a newer build, not overwritten" }
	end
	pcall(function()
		MessagingService:PublishAsync(CONFIG.MessagingTopic, "refresh")
	end)
	LiveOpsService.Refresh()
	return true, {}
end

local function allEvents(): { LiveOpsMath.Event }
	if #remoteEvents == 0 then
		return builtinEvents
	end
	local merged = table.clone(builtinEvents)
	for _, event in remoteEvents do
		table.insert(merged, event)
	end
	return merged
end

-- "Xp" | "Coins" for a RewardService source, right now. 1 when no event applies (or the service is disabled).
function LiveOpsService.GetMultiplier(resource: string, source: string): number
	if not CONFIG.Enabled then
		return 1
	end
	return LiveOpsMath.Multiplier(allEvents(), resource, source, clock(), RULES)
end

-- The events running right now (copies, for logs and future UI).
function LiveOpsService.GetActiveEvents(): { { Id: string, Kind: string, Multiplier: number } }
	local out = {}
	if not CONFIG.Enabled then
		return out
	end
	local now = clock()
	for _, event in allEvents() do
		if LiveOpsMath.IsActive(event, now) then
			table.insert(out, { Id = event.Id, Kind = event.Kind, Multiplier = event.Multiplier })
		end
	end
	return out
end

function LiveOpsService.GetOverrides(): { [string]: number }
	return table.clone(appliedOverrides)
end

-- The live value of a whitelisted GameConfig tunable: the active override if an enabled remote
-- record set one, otherwise the shipped `fallback` (GameConfig itself is never modified).
function LiveOpsService.GetTunable(path: string, fallback: number): number
	if not CONFIG.Enabled then
		return fallback
	end
	local value = appliedOverrides[path]
	if type(value) == "number" then
		return value
	end
	return fallback
end

function LiveOpsService.Init()
	-- The shipped schedule must be valid: a broken built-in event is a bug, so it is dropped with a loud warning.
	for _, event in LiveOpsConfig.Events do
		local problems = LiveOpsMath.ValidateEvent(event, RULES)
		if #problems > 0 then
			warn(`[LiveOpsService] built-in event {event.Id} is invalid ({problems[1]}), skipped`)
		else
			table.insert(builtinEvents, event)
			builtinIds[event.Id] = true
		end
	end
	if CONFIG.Enabled then
		local ok, result = pcall(function()
			return DataStoreService:GetDataStore(StoreName(CONFIG.DataStoreName))
		end)
		if ok then
			store = result :: DataStore
		end
	end
end

function LiveOpsService.Start()
	if not CONFIG.Enabled or not store then
		return
	end
	pcall(function()
		MessagingService:SubscribeAsync(CONFIG.MessagingTopic, function()
			task.spawn(LiveOpsService.Refresh)
		end)
	end)
	while true do
		LiveOpsService.Refresh()
		task.wait(CONFIG.RefreshSeconds)
	end
end

return LiveOpsService
