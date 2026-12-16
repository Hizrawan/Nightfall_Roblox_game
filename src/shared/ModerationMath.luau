--!strict
-- ModerationMath (L10, GDD Phase 2 Bab 12): the pure rules behind ModerationService. No Roblox APIs, so tests/moderation_math.luau
-- can run it under Lune. The types live here for the same reason as in ProgressionData / RewardMath. Server and client both use it.
--
-- What is in here:
--   * validation of user ids, targets, amounts and of the ModerationConfig lists;
--   * the report limiter (cooldown, per-session cap, duplicate, "N different reporters" alert);
--   * the stored shapes (State = leaderboard exclusions, Log = reports + admin actions) with Migrate / Apply* helpers that
--     NEVER throw and are IDEMPOTENT, because DataStore UpdateAsync may run a callback twice or apply a write that looked failed;
--   * one-line descriptions of log entries for the admin panel.

export type Entry = {
	id: string, -- unique per server and counter ("<job>-<n>"): a batch that is written twice is only stored once
	kind: string, -- "Report" | "Alert" | "Action"
	time: number, -- os.time()
	sessionId: string?,
	actorId: number?, -- reporter / admin
	actorName: string?,
	targetId: number?,
	targetName: string?,
	category: string?, -- Report: ModerationConfig.ReportCategories id
	action: string?, -- Action: Kick | Ban | Unban | Exclude | Include | Grant | Revoke
	detail: string?, -- codes only (reason id, duration id, amount), never free text
	ok: boolean?, -- Action: did it work
}

export type Exclusion = { at: number, by: number }
export type State = {
	schemaVersion: number,
	excluded: { [string]: Exclusion }, -- UserId (as text) -> who and when
}
export type Log = { schemaVersion: number, entries: { Entry } }

export type ReportSettings = {
	CooldownSeconds: number,
	MaxPerSession: number,
	AlertReporters: number,
}
type Reporter = { count: number, lastAt: number, sent: { [string]: boolean } }
export type ReportState = {
	bucket: string?,
	reporters: { [number]: Reporter },
	targets: { [number]: { [number]: boolean } }, -- target -> set of reporters
	alerted: { [number]: boolean },
}

-- S->C payloads (remotes ReportResult, AdminState, AdminResult, AdminLogData).
export type ReportResultPayload = { ok: boolean, reason: string? }
export type AdminStatePayload = {
	isAdmin: boolean,
	reasons: { { id: string, label: string } },
	durations: { { id: string, label: string } },
	maxGrant: number,
}
export type AdminResultPayload = { ok: boolean, action: string, reason: string?, detail: string? }
export type LogPayload = { kind: string, rows: { string }, partial: boolean }

local ModerationMath = {}

ModerationMath.SchemaVersion = 1
ModerationMath.MaxUserId = 9007199254740991 -- 2^53 - 1: the largest integer a Luau number holds exactly

-- Validation ---------------------------------------------------------------------------------------------------------

function ModerationMath.IsUserId(value: any): boolean
	return type(value) == "number"
		and value == value
		and value >= 1
		and value <= ModerationMath.MaxUserId
		and value == math.floor(value)
end

-- A whole number between 1 and `max` (admin grant / revoke amounts).
function ModerationMath.IsAmount(value: any, max: number): boolean
	return type(value) == "number"
		and value == value
		and value >= 1
		and value <= max
		and value == math.floor(value)
end

function ModerationMath.FindById(list: { any }, id: any): any?
	if type(id) ~= "string" then
		return nil
	end
	for _, item in list do
		if item.Id == id then
			return item
		end
	end
	return nil
end

-- Why `targetId` can not be the target of a kick / ban / grant, or nil when it can. `isProtected` says whether the
-- account is in the admin list (admins can not be kicked or banned through the panel).
function ModerationMath.ValidateTarget(
	targetId: any,
	selfId: number,
	isProtected: (number) -> boolean
): string?
	if not ModerationMath.IsUserId(targetId) then
		return "BadTarget"
	end
	if targetId == selfId then
		return "Self"
	end
	if isProtected(targetId :: number) then
		return "TargetIsAdmin"
	end
	return nil
end

-- Checks the data lists of ModerationConfig. Returns the problems found (empty = fine).
function ModerationMath.ValidateLists(
	categories: { any },
	reasons: { any },
	durations: { any },
	logKinds: { any }
): { string }
	local problems: { string } = {}
	local function unique(list: { any }, name: string)
		local seen: { [string]: boolean } = {}
		for _, item in list do
			if type(item.Id) ~= "string" or #item.Id == 0 then
				table.insert(problems, `{name}: an entry has no Id`)
			elseif seen[item.Id] then
				table.insert(problems, `{name}: duplicate Id {item.Id}`)
			else
				seen[item.Id] = true
			end
			if type(item.Label) ~= "string" or #item.Label == 0 then
				table.insert(problems, `{name}: {tostring(item.Id)} has no Label`)
			end
		end
		if #list == 0 then
			table.insert(problems, `{name}: empty`)
		end
	end
	unique(categories, "ReportCategories")
	unique(reasons, "Reasons")
	unique(durations, "BanDurations")
	for _, reason in reasons do
		if type(reason.Display) ~= "string" or #reason.Display == 0 or #reason.Display > 200 then
			table.insert(
				problems,
				`Reasons: {tostring(reason.Id)} needs a Display of 1-200 characters`
			)
		end
	end
	local permanent = false
	for _, duration in durations do
		local seconds = duration.Seconds
		if type(seconds) ~= "number" or (seconds ~= -1 and seconds <= 0) then
			table.insert(
				problems,
				`BanDurations: {tostring(duration.Id)} must be -1 or > 0 seconds`
			)
		elseif seconds == -1 then
			permanent = true
		end
	end
	if not permanent then
		table.insert(problems, "BanDurations: no permanent option (Seconds = -1)")
	end
	local kinds: { [string]: boolean } = {}
	for _, kind in logKinds do
		if type(kind) ~= "string" or kinds[kind] then
			table.insert(problems, "LogKinds: not text or duplicated")
		else
			kinds[kind] = true
		end
	end
	return problems
end

-- Report limiter ---------------------------------------------------------------------------------------------------

function ModerationMath.NewReportState(): ReportState
	return { bucket = nil, reporters = {}, targets = {}, alerted = {} }
end

-- Tries to count one report. `bucket` is the session id (or "Lobby"): a new bucket starts every counter from zero.
-- Returns (status, distinctReporters, alert):
--   status  "Ok" | "LimitReached" | "Duplicate" | "Cooldown"   (checked in that order; only "Ok" changes the state)
--   alert   true ONCE per target and bucket, when `AlertReporters` different reporters have filed against it
function ModerationMath.TryReport(
	state: ReportState,
	bucket: string,
	reporterId: number,
	targetId: number,
	category: string,
	now: number,
	settings: ReportSettings
): (string, number, boolean)
	if state.bucket ~= bucket then
		state.bucket = bucket
		state.reporters = {}
		state.targets = {}
		state.alerted = {}
	end
	local reporter = state.reporters[reporterId]
	if not reporter then
		reporter = { count = 0, lastAt = -math.huge, sent = {} }
		state.reporters[reporterId] = reporter
	end
	local key = `{targetId}|{category}`
	if reporter.count >= settings.MaxPerSession then
		return "LimitReached", 0, false
	end
	if reporter.sent[key] then
		return "Duplicate", 0, false
	end
	if now - reporter.lastAt < settings.CooldownSeconds then
		return "Cooldown", 0, false
	end
	reporter.count += 1
	reporter.lastAt = now
	reporter.sent[key] = true

	local set = state.targets[targetId]
	if not set then
		set = {}
		state.targets[targetId] = set
	end
	set[reporterId] = true
	local distinct = 0
	for _ in set do
		distinct += 1
	end
	local alert = false
	if distinct >= settings.AlertReporters and not state.alerted[targetId] then
		state.alerted[targetId] = true
		alert = true
	end
	return "Ok", distinct, alert
end

-- Stored shapes ----------------------------------------------------------------------------------------------------

-- True when the stored record was written by a NEWER schema. A server must not write over it (it would drop fields it
-- does not know); the caller cancels its UpdateAsync instead.
function ModerationMath.IsNewer(stored: any): boolean
	return type(stored) == "table"
		and type((stored :: any).schemaVersion) == "number"
		and (stored :: any).schemaVersion > ModerationMath.SchemaVersion
end

local function copyUnknown(stored: any, out: { [string]: any }, known: { [string]: boolean })
	if type(stored) ~= "table" then
		return
	end
	for key, value in stored do
		if type(key) == "string" and not known[key] and out[key] == nil then
			out[key] = value
		end
	end
end

-- Any stored value (nil, garbage, older shape) -> a valid State. Never throws; unknown top-level fields are kept.
function ModerationMath.MigrateState(stored: any): State
	local excluded: { [string]: Exclusion } = {}
	if type(stored) == "table" and type((stored :: any).excluded) == "table" then
		for key, value in (stored :: any).excluded do
			local id = if type(key) == "string" then tonumber(key) else nil
			if id and ModerationMath.IsUserId(id) and tostring(id) == key then
				local at, by = 0, 0
				if type(value) == "table" then
					if type(value.at) == "number" then
						at = value.at
					end
					if type(value.by) == "number" then
						by = value.by
					end
				end
				excluded[key] = { at = at, by = by }
			end
		end
	end
	local out: any = { schemaVersion = ModerationMath.SchemaVersion, excluded = excluded }
	copyUnknown(stored, out, { schemaVersion = true, excluded = true })
	return out :: State
end

-- Adds `userId` to the exclusions. Returns (newState, true), or (nil, false) when it was already there / the id is bad
-- (nothing to write: the UpdateAsync callback returns nil).
function ModerationMath.ApplyExclude(
	stored: any,
	userId: number,
	by: number,
	now: number
): (State?, boolean)
	if not ModerationMath.IsUserId(userId) then
		return nil, false
	end
	local state = ModerationMath.MigrateState(stored)
	local key = tostring(userId)
	if state.excluded[key] ~= nil then
		return nil, false
	end
	state.excluded[key] = { at = now, by = by }
	return state, true
end

function ModerationMath.ApplyInclude(stored: any, userId: number): (State?, boolean)
	if not ModerationMath.IsUserId(userId) then
		return nil, false
	end
	local state = ModerationMath.MigrateState(stored)
	local key = tostring(userId)
	if state.excluded[key] == nil then
		return nil, false
	end
	state.excluded[key] = nil
	return state, true
end

-- The excluded user ids of a State, ascending.
function ModerationMath.ExcludedIds(state: State): { number }
	local ids: { number } = {}
	for key in state.excluded do
		local id = tonumber(key)
		if id then
			table.insert(ids, id)
		end
	end
	table.sort(ids)
	return ids
end

local function isEntry(value: any): boolean
	return type(value) == "table"
		and type(value.id) == "string"
		and #value.id > 0
		and type(value.kind) == "string"
		and type(value.time) == "number"
end

-- Any stored value -> a valid Log (entries that are not well formed are dropped). Never throws.
function ModerationMath.MigrateLog(stored: any): Log
	local entries: { Entry } = {}
	if type(stored) == "table" and type((stored :: any).entries) == "table" then
		for _, value in (stored :: any).entries do
			if isEntry(value) then
				table.insert(entries, value :: Entry)
			end
		end
	end
	local out: any = { schemaVersion = ModerationMath.SchemaVersion, entries = entries }
	copyUnknown(stored, out, { schemaVersion = true, entries = true })
	return out :: Log
end

-- Appends `newEntries` (oldest first) and keeps the newest `cap`. An entry whose id is already stored is skipped, so
-- writing the same batch twice (retry after a timeout that was applied anyway) stores it once.
function ModerationMath.AppendLog(stored: any, newEntries: { Entry }, cap: number): Log
	local log = ModerationMath.MigrateLog(stored)
	local seen: { [string]: boolean } = {}
	for _, entry in log.entries do
		seen[entry.id] = true
	end
	for _, entry in newEntries do
		if isEntry(entry) and not seen[entry.id] then
			seen[entry.id] = true
			table.insert(log.entries, entry)
		end
	end
	local excess = #log.entries - cap
	if excess > 0 then
		local kept: { Entry } = {}
		for index = excess + 1, #log.entries do
			table.insert(kept, log.entries[index])
		end
		log.entries = kept
	end
	return log
end

-- What the admin panel shows for each kind of log.
ModerationMath.KindFilters = {
	Reports = { Report = true, Alert = true },
	Actions = { Action = true },
} :: { [string]: { [string]: boolean } }

-- Merges the stored and the in-memory entries (an id appears once), keeps the kinds in `kinds`, newest first, at most `limit`.
function ModerationMath.MergeView(
	stored: { Entry },
	memory: { Entry },
	kinds: { [string]: boolean },
	limit: number
): { Entry }
	local seen: { [string]: boolean } = {}
	local all: { Entry } = {}
	for _, list in { stored, memory } do
		for _, entry in list do
			if not seen[entry.id] and kinds[entry.kind] then
				seen[entry.id] = true
				table.insert(all, entry)
			end
		end
	end
	table.sort(all, function(a: Entry, b: Entry): boolean
		if a.time ~= b.time then
			return a.time > b.time
		end
		return a.id > b.id
	end)
	local out: { Entry } = {}
	for index = 1, math.min(limit, #all) do
		out[index] = all[index]
	end
	return out
end

-- Text ---------------------------------------------------------------------------------------------------------------

function ModerationMath.FormatTime(time: number): string
	return os.date("!%Y-%m-%d %H:%M", math.floor(time)) :: string
end

local function who(name: string?, id: number?): string
	if id == nil then
		return "?"
	end
	return `{name or "?"} ({id})`
end
ModerationMath.Who = who

-- One line per entry for the admin panel (UTC time). Only codes and account names are used.
function ModerationMath.DescribeEntry(entry: Entry): string
	local stamp = ModerationMath.FormatTime(entry.time)
	local actor = who(entry.actorName, entry.actorId)
	local target = who(entry.targetName, entry.targetId)
	if entry.kind == "Report" then
		return `{stamp} LAPORAN {actor} -> {target}: {entry.category or "?"}`
	elseif entry.kind == "Alert" then
		return `{stamp} PERINGATAN {target}: {entry.detail or "banyak laporan"}`
	end
	local line = `{stamp} {actor} {entry.action or "?"}`
	if entry.targetId ~= nil then
		line ..= ` {target}`
	end
	if entry.detail and #entry.detail > 0 then
		line ..= ` [{entry.detail}]`
	end
	if entry.ok == false then
		line ..= " GAGAL"
	end
	return line
end

local function signed(value: number): string
	return if value >= 0 then `+{value}` else tostring(value)
end

-- RewardService.LogEntry (coins is negative for an admin revoke).
function ModerationMath.DescribeReward(entry: any): string
	local stamp = ModerationMath.FormatTime(entry.time)
	local coins = signed(entry.coins or 0)
	local xp = signed(entry.xp or 0)
	return `{stamp} {entry.userId} {coins}c {xp}xp {entry.source} {entry.rewardId}`
end

-- ShopService.LogEntry.
function ModerationMath.DescribePurchase(entry: any): string
	local stamp = ModerationMath.FormatTime(entry.time)
	local line =
		`{stamp} {entry.userId} {entry.itemId} {entry.price} {entry.currency} {entry.source}`
	if entry.saved == false then
		line ..= " BELUM-TERSIMPAN"
	end
	if entry.note then
		line ..= ` ({entry.note})`
	end
	return line
end

return ModerationMath
