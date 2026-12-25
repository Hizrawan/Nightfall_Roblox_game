--!strict
-- ProgressionData (L1, GDD Phase 2 Bab 15.2-15.3): the shape of PlayerProgression_v1 and every pure
-- helper around it. No Roblox APIs here on purpose, so tests/run.luau can exercise it with Lune.
-- The types live in this file (not in Types.luau) for the same reason: Lune cannot resolve
-- ReplicatedStorage requires. Both server and client may require this module.
--
-- Rules this module enforces:
--   * Migrate() turns ANY stored value (nil, older schema, garbage in a field) into a valid
--     current-schema table. It never throws.
--   * Encode() keeps unknown top-level fields of the stored record, so a newer server's fields
--     survive a save made by an older server.
--   * The session lock is a small record inside the saved value; CheckLock() decides what a
--     server may do with it. All timestamps are os.time() (UTC seconds).

export type MissionProgress = {
	missionId: string,
	progress: number,
	target: number,
	claimed: boolean,
	-- L5: the dayKey / weekKey the mission was drawn in. It makes the reward id unique per day and tells a
	-- mission carried over a reset from a fresh one. 0 = unknown (data saved before L5 wrote it).
	period: number,
}

export type MissionState = {
	dayKey: number,
	weekKey: number,
	daily: { MissionProgress },
	weekly: { MissionProgress },
	rerollUsedDay: number?,
}

-- L13 / GDD P3-14: the daily login reward streak (same shape as DailyRewardMath.DailyRewardState).
export type DailyRewardState = {
	lastClaimDay: number, -- WIB day key of the last claim, 0 = never
	streak: number, -- day number (1..CycleLength) of the last claim, 0 = none
	lastClaimAt: number, -- os.time() of the last claim, 0 = never
	total: number, -- days claimed in a row, counts on after day 7 (milestones)
}

export type PlayerProgression = {
	schemaVersion: number,
	level: number,
	xp: number,
	coins: number,
	seasonId: number, -- GDD Bab 14: only the field exists in this phase
	tutorialDone: boolean,
	firstSeenAt: number, -- L11: os.time() of the first load of this account's data, 0 = not stamped yet (retention metrics only)
	achievements: { [string]: number }, -- id -> time earned
	badgesSeenAt: number, -- os.time() the badge panel was last opened: later badges get a red dot
	missions: MissionState,
	appliedRewardIds: { [string]: number }, -- idempotency keys (L2), pruned on save
	classes: { [string]: number }, -- L12: classId -> level 1..3 (absent = locked)
	activeClass: string?,
	classReceipts: { [string]: number }, -- L12: Robux class receipts, never pruned with the reward ids
	reviveTokens: number, -- bought Revive Now uses that are not spent yet
	reviveReceipts: { [string]: number },
	onceMissions: { [string]: number }, -- OnceMissionConfig id -> time claimed
	badgeBest: { [string]: number }, -- AchievementConfig Event -> best value in one match
	daysPlayed: number, -- different WIB days on which this player was here
	lastPlayDay: number, -- day key of the last one
	dailyReward: DailyRewardState, -- L13: last daily login reward claim and streak
	robuxSpent: number, -- total Robux of granted purchases (board TopSpender); only ShopService adds to it
}

-- What the owning client may see: everything except the idempotency bookkeeping.
export type ClientProgression = {
	level: number,
	xp: number,
	coins: number,
	seasonId: number,
	tutorialDone: boolean,
	achievements: { [string]: number },
	badgesSeenAt: number,
	missions: MissionState,
	dailyReward: DailyRewardState,
	reviveTokens: number,
	onceMissions: { [string]: number },
}

-- S->C payload (remote ProgressionUpdated). available=false: the data could not be loaded, so
-- this player plays without meta-game features and nothing of theirs is saved.
export type ProgressionPayload = {
	available: boolean,
	progression: ClientProgression?,
}

export type SessionLock = {
	serverId: string,
	at: number,
	-- Per-visit token (L1 save safety): two visits on the same server (rejoin) use different tokens,
	-- so a late write from an old visit is rejected even though its serverId still matches.
	visit: string?,
}

-- Free: nobody holds it. Own: this server holds it. Stale: another server held it but stopped
-- renewing it (crash). Held: another server holds it and is still renewing it.
export type LockState = "Free" | "Own" | "Stale" | "Held"

local SCHEMA_VERSION = 1
local MAX_NUMBER = 2 ^ 50 -- still an exact integer in a double
local MAX_ID_LENGTH = 64
local MAX_MAP_ENTRIES = 1000
local MAX_MISSIONS = 12

local ProgressionData = {}

ProgressionData.SchemaVersion = SCHEMA_VERSION
ProgressionData.MaxIdLength = MAX_ID_LENGTH

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function cleanNumber(value: any, min: number, max: number, default: number): number
	if not isFinite(value) then
		return default
	end
	return math.clamp(value :: number, min, max)
end

local function cleanInt(value: any, min: number, max: number, default: number): number
	return math.floor(cleanNumber(value, min, max, default))
end

local function isId(value: any): boolean
	return type(value) == "string" and #value > 0 and #value <= MAX_ID_LENGTH
end

local function deepClone(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local out: { [any]: any } = {}
	for key, child in value :: any do
		out[key] = deepClone(child)
	end
	return out
end

-- id -> timestamp map; drops bad keys/values and caps the size.
local function cleanTimestampMap(raw: any): { [string]: number }
	local out: { [string]: number } = {}
	if type(raw) ~= "table" then
		return out
	end
	local count = 0
	for key, value in raw :: any do
		if isId(key) and isFinite(value) then
			count += 1
			if count > MAX_MAP_ENTRIES then
				break
			end
			out[key :: string] = cleanNumber(value, 0, MAX_NUMBER, 0)
		end
	end
	return out
end

local function cleanMissionList(raw: any): { MissionProgress }
	local out: { MissionProgress } = {}
	if type(raw) ~= "table" then
		return out
	end
	for index = 1, math.min(#(raw :: any), MAX_MISSIONS) do
		local item = (raw :: any)[index]
		if type(item) == "table" and isId(item.missionId) then
			table.insert(out, {
				missionId = item.missionId,
				progress = cleanInt(item.progress, 0, MAX_NUMBER, 0),
				target = cleanInt(item.target, 1, MAX_NUMBER, 1),
				claimed = item.claimed == true,
				period = cleanInt(item.period, 0, MAX_NUMBER, 0),
			})
		end
	end
	return out
end

local function cleanMissions(raw: any): MissionState
	local source: any = if type(raw) == "table" then raw else {}
	return {
		dayKey = cleanInt(source.dayKey, 0, MAX_NUMBER, 0),
		weekKey = cleanInt(source.weekKey, 0, MAX_NUMBER, 0),
		daily = cleanMissionList(source.daily),
		weekly = cleanMissionList(source.weekly),
		rerollUsedDay = if isFinite(source.rerollUsedDay)
			then cleanInt(source.rerollUsedDay, 0, MAX_NUMBER, 0)
			else nil,
	}
end

-- L12: unknown class ids are kept (a newer server may have added them).
local function cleanClasses(raw: any): { [string]: number }
	local out: { [string]: number } = {}
	if type(raw) ~= "table" then
		return out
	end
	for key, value in raw :: any do
		if isId(key) and isFinite(value) and value >= 1 then
			out[key :: string] = cleanInt(value, 1, 3, 1)
		end
	end
	return out
end

-- L13: daily login reward streak; old records default to "never claimed".
local function cleanDailyReward(raw: any): DailyRewardState
	local source: any = if type(raw) == "table" then raw else {}
	local streak = cleanInt(source.streak, 0, MAX_NUMBER, 0)
	return {
		lastClaimDay = cleanInt(source.lastClaimDay, 0, MAX_NUMBER, 0),
		streak = streak,
		lastClaimAt = cleanInt(source.lastClaimAt, 0, MAX_NUMBER, 0),
		total = cleanInt(source.total, streak, MAX_NUMBER, streak),
	}
end

-- A brand-new player (also the shape every field falls back to).
function ProgressionData.Default(): PlayerProgression
	return {
		schemaVersion = SCHEMA_VERSION,
		level = 1,
		xp = 0,
		coins = 0,
		seasonId = 0,
		tutorialDone = false,
		firstSeenAt = 0,
		achievements = {},
		badgesSeenAt = 0,
		missions = cleanMissions(nil),
		appliedRewardIds = {},
		classes = {},
		classReceipts = {},
		reviveTokens = 0,
		reviveReceipts = {},
		onceMissions = {},
		badgeBest = {},
		daysPlayed = 0,
		lastPlayDay = 0,
		dailyReward = cleanDailyReward(nil),
		robuxSpent = 0,
	}
end

-- Any stored shape becomes a valid current-schema table. nil = a new player.
function ProgressionData.Migrate(raw: any): PlayerProgression
	if type(raw) ~= "table" then
		return ProgressionData.Default()
	end
	local source: any = raw
	return {
		schemaVersion = SCHEMA_VERSION,
		level = cleanInt(source.level, 1, MAX_NUMBER, 1),
		xp = cleanInt(source.xp, 0, MAX_NUMBER, 0),
		coins = cleanInt(source.coins, 0, MAX_NUMBER, 0),
		seasonId = cleanInt(source.seasonId, 0, MAX_NUMBER, 0),
		tutorialDone = source.tutorialDone == true,
		firstSeenAt = cleanInt(source.firstSeenAt, 0, MAX_NUMBER, 0),
		achievements = cleanTimestampMap(source.achievements),
		badgesSeenAt = cleanInt(source.badgesSeenAt, 0, MAX_NUMBER, 0),
		missions = cleanMissions(source.missions),
		appliedRewardIds = cleanTimestampMap(source.appliedRewardIds),
		classes = cleanClasses(source.classes),
		activeClass = if isId(source.activeClass) then source.activeClass else nil,
		classReceipts = cleanTimestampMap(source.classReceipts),
		reviveTokens = if isFinite(source.reviveTokens)
			then math.max(0, math.floor(source.reviveTokens))
			else 0,
		reviveReceipts = cleanTimestampMap(source.reviveReceipts),
		onceMissions = cleanTimestampMap(source.onceMissions),
		badgeBest = cleanTimestampMap(source.badgeBest),
		daysPlayed = cleanInt(source.daysPlayed, 0, MAX_NUMBER, 0),
		lastPlayDay = cleanInt(source.lastPlayDay, 0, MAX_NUMBER, 0),
		dailyReward = cleanDailyReward(source.dailyReward),
		robuxSpent = cleanInt(source.robuxSpent, 0, MAX_NUMBER, 0),
	}
end

-- True when `data` still obeys the invariants Mutate() promises. Cheap; checks the scalars and
-- that the containers are tables (the containers' contents are the caller's job).
function ProgressionData.IsValid(data: any): boolean
	if type(data) ~= "table" then
		return false
	end
	local source: any = data
	if
		not isFinite(source.level)
		or source.level < 1
		or source.level ~= math.floor(source.level)
	then
		return false
	end
	for _, field in { "xp", "coins", "seasonId", "robuxSpent" } do
		local value = source[field]
		if not isFinite(value) or value < 0 or value > MAX_NUMBER or value ~= math.floor(value) then
			return false
		end
	end
	if source.level > MAX_NUMBER or type(source.tutorialDone) ~= "boolean" then
		return false
	end
	return type(source.achievements) == "table"
		and type(source.missions) == "table"
		and type(source.appliedRewardIds) == "table"
		and type(source.classes) == "table"
		and type(source.classReceipts) == "table"
		and isFinite(source.reviveTokens)
		and source.reviveTokens >= 0
		and type(source.reviveReceipts) == "table"
		and type(source.onceMissions) == "table"
		and type(source.badgeBest) == "table"
		and isFinite(source.daysPlayed)
		and type(source.dailyReward) == "table"
		and isFinite(source.dailyReward.lastClaimDay)
		and source.dailyReward.lastClaimDay >= 0
		and source.dailyReward.lastClaimDay == math.floor(source.dailyReward.lastClaimDay)
		and isFinite(source.dailyReward.streak)
		and source.dailyReward.streak >= 0
		and source.dailyReward.streak == math.floor(source.dailyReward.streak)
		and isFinite(source.dailyReward.lastClaimAt)
		and source.dailyReward.lastClaimAt >= 0
end

function ProgressionData.Clone(data: PlayerProgression): PlayerProgression
	return deepClone(data) :: PlayerProgression
end

function ProgressionData.ClientView(data: PlayerProgression): ClientProgression
	return {
		level = data.level,
		xp = data.xp,
		coins = data.coins,
		seasonId = data.seasonId,
		tutorialDone = data.tutorialDone,
		achievements = deepClone(data.achievements),
		badgesSeenAt = data.badgesSeenAt,
		missions = deepClone(data.missions),
		dailyReward = deepClone(data.dailyReward),
		reviveTokens = data.reviveTokens,
		onceMissions = deepClone(data.onceMissions),
	}
end

function ProgressionData.NewLock(serverId: string, now: number, visit: string?): SessionLock
	return { serverId = serverId, at = now, visit = visit }
end

-- True only for the exact lock this visit took: the same server AND the same visit token. A write
-- from an older visit of this server (a slow save that landed after a rejoin) fails this check.
function ProgressionData.OwnsLock(lock: any, serverId: string, visit: string): boolean
	return type(lock) == "table" and lock.serverId == serverId and lock.visit == visit
end

function ProgressionData.CheckLock(
	lock: any,
	serverId: string,
	now: number,
	staleSeconds: number
): LockState
	if type(lock) ~= "table" or type(lock.serverId) ~= "string" then
		return "Free"
	end
	if lock.serverId == serverId then
		return "Own"
	end
	if not isFinite(lock.at) then
		return "Stale"
	end
	if math.max(0, now - (lock.at :: number)) >= staleSeconds then
		return "Stale"
	end
	return "Held"
end

-- Builds the record to store: the old stored record (unknown fields kept) with every known field
-- replaced by `data`, the lock set (nil clears it) and the save time stamped.
function ProgressionData.Encode(
	old: any,
	data: PlayerProgression,
	lock: SessionLock?,
	now: number,
	revision: number?
): { [string]: any }
	local record: { [string]: any } = if type(old) == "table" then table.clone(old) else {}
	for key, value in deepClone(data) :: any do
		record[key] = value
	end
	record.schemaVersion = SCHEMA_VERSION
	record.lock = lock
	record.savedAt = now
	if type(revision) == "number" then
		record.revision = revision
	end
	return record
end

-- Reward ids that back a paid purchase or a one-time grant and must never be pruned: losing one
-- would let a crash-recovery retry charge again or pay twice (Shop Coins crash recovery, rank levels,
-- achievements, tutorial, class receipts).
local PROTECTED_PREFIXES: { string } = {
	"Shop:",
	"SR:", -- ShopService duplicate Robux purchase refund
	"CR:", -- ClassService refunded class receipt
	"Level:",
	"Ach:",
	"Tutorial",
	"Class:",
	"Once:", -- OnceMissionService
}

function ProgressionData.IsProtectedRewardId(id: string): boolean
	for _, prefix in PROTECTED_PREFIXES do
		if string.sub(id, 1, #prefix) == prefix then
			return true
		end
	end
	return false
end

-- Keeps the `maxCount` newest unprotected idempotency keys plus every protected key (purchases and
-- one-time grants). Returns the same table when nothing would be dropped.
function ProgressionData.PruneRewardIds(
	ids: { [string]: number },
	maxCount: number
): { [string]: number }
	local keys: { string } = {}
	for key in ids do
		if not ProgressionData.IsProtectedRewardId(key) then
			table.insert(keys, key)
		end
	end
	if #keys <= maxCount then
		return ids
	end
	table.sort(keys, function(a: string, b: string)
		local ta, tb = ids[a], ids[b]
		if ta ~= tb then
			return ta > tb
		end
		return a < b
	end)
	local kept: { [string]: number } = {}
	for key, value in ids do
		if ProgressionData.IsProtectedRewardId(key) then
			kept[key] = value
		end
	end
	for index = 1, math.max(0, maxCount) do
		kept[keys[index]] = ids[keys[index]]
	end
	return kept
end

return ProgressionData
