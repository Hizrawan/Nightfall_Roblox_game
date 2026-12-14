--!strict
-- MissionMath (L5, GDD Phase 2 Bab 6): the pure rules behind MissionService. No Roblox APIs, so
-- tests/run.luau can test them with Lune. Randomness is passed in as `roll: () -> number` (0 <= r < 1).
--
-- Reset rules (Bab 6.2): a new day / week replaces the missions that are NOT finished. A mission that is
-- finished but unclaimed survives ONE reset (the player can still claim it); if it is still unclaimed at
-- the following reset, Refresh reports it in `autoClaim` so the service pays it instead of losing it.

-- Same shape as MissionConfig.Def (kept identical: array and map types are invariant in Luau).
export type Def = {
	Id: string,
	Name: string,
	Text: string,
	Scope: "Daily" | "Weekly",
	Difficulty: "Easy" | "Medium" | "Hard" | "Weekly",
	Event: string,
	ItemId: string?,
	DefId: string?,
	Mode: "Add" | "Max",
	Target: number,
	Coins: number,
	Weight: number,
	Pvp: boolean?,
	SessionLimit: number?,
}

export type Settings = {
	UtcOffsetHours: number,
	DailyComposition: { string },
	WeeklyCount: number,
	MaxPvpPerDay: number,
}

export type Event = {
	kind: string,
	amount: number, -- units to add (Mode "Add") or the absolute value reached (Mode "Max")
	itemId: string?,
	defId: string?,
}

-- Same shape as ProgressionData.MissionProgress / MissionState (declared here so Lune can load this file
-- without resolving Roblox paths; Luau types are structural, so the two are interchangeable).
export type Mission = {
	missionId: string,
	progress: number,
	target: number,
	claimed: boolean,
	period: number,
}
export type State = {
	dayKey: number,
	weekKey: number,
	daily: { Mission },
	weekly: { Mission },
	rerollUsedDay: number?,
}

-- A mission that was finished but never claimed over two resets: the service pays it, then drops it.
export type AutoClaim = { scope: string, mission: Mission }

-- S->C feedback for MissionClaim / MissionReroll and for a finished mission (remote MissionResult).
export type ResultPayload = {
	action: string, -- "Claim" | "Reroll" | "Completed"
	ok: boolean,
	code: string, -- "Claimed" | "Rerolled" | "Completed" | an error code (see MissionService)
	scope: string?,
	missionId: string?,
	coins: number?,
}

local SECONDS_PER_DAY = 86400

local MissionMath = {}

-- Day number in WIB (or any offset). Changes at 00:00 local time.
function MissionMath.DayKey(now: number, offsetHours: number): number
	return math.floor((now + offsetHours * 3600) / SECONDS_PER_DAY)
end

-- Week number counted from Monday. 1970-01-01 was a Thursday, hence the +3.
function MissionMath.WeekKey(now: number, offsetHours: number): number
	return math.floor((MissionMath.DayKey(now, offsetHours) + 3) / 7)
end

function MissionMath.SecondsToDayReset(now: number, offsetHours: number): number
	local nextDay = (MissionMath.DayKey(now, offsetHours) + 1) * SECONDS_PER_DAY
	return nextDay - (now + offsetHours * 3600)
end

function MissionMath.SecondsToWeekReset(now: number, offsetHours: number): number
	local nextWeekDay = MissionMath.WeekKey(now, offsetHours) * 7 + 7 - 3
	return nextWeekDay * SECONDS_PER_DAY - (now + offsetHours * 3600)
end

function MissionMath.IsComplete(mission: Mission): boolean
	return mission.progress >= mission.target
end

function MissionMath.NewMission(def: Def, period: number): Mission
	return {
		missionId = def.Id,
		progress = 0,
		target = def.Target,
		claimed = false,
		period = period,
	}
end

-- Weighted pick. `roll` in [0, 1). Returns nil for an empty list or when every weight is 0.
function MissionMath.PickWeighted(candidates: { Def }, roll: number): Def?
	local total = 0
	for _, def in candidates do
		total += math.max(0, def.Weight)
	end
	if total <= 0 then
		return nil
	end
	local point = math.clamp(roll, 0, 0.999999999) * total
	local last: Def? = nil
	for _, def in candidates do
		local weight = math.max(0, def.Weight)
		if weight > 0 then
			last = def
			if point < weight then
				return def
			end
			point -= weight
		end
	end
	return last
end

-- Missions of one scope + difficulty that are not in `exclude` (a set of mission ids).
function MissionMath.Candidates(
	pool: { Def },
	scope: string,
	difficulty: string,
	exclude: { [string]: boolean },
	allowPvp: boolean
): { Def }
	local out: { Def } = {}
	for _, def in pool do
		if
			def.Scope == scope
			and def.Difficulty == difficulty
			and not exclude[def.Id]
			and (allowPvp or def.Pvp ~= true)
		then
			table.insert(out, def)
		end
	end
	return out
end

-- Draws a full set of missions for one new period (Bab 6.1): one per entry of `difficulties`,
-- no repeats, at most `maxPvp` PvP missions. A difficulty with no candidate is skipped.
function MissionMath.Draw(
	pool: { Def },
	scope: string,
	difficulties: { string },
	maxPvp: number,
	roll: () -> number,
	period: number
): { Mission }
	local out: { Mission } = {}
	local used: { [string]: boolean } = {}
	local pvp = 0
	for _, difficulty in difficulties do
		local pick = MissionMath.PickWeighted(
			MissionMath.Candidates(pool, scope, difficulty, used, pvp < maxPvp),
			roll()
		)
		if pick then
			used[pick.Id] = true
			if pick.Pvp == true then
				pvp += 1
			end
			table.insert(out, MissionMath.NewMission(pick, period))
		end
	end
	return out
end

local function weeklyDifficulties(count: number): { string }
	local list: { string } = {}
	for _ = 1, count do
		table.insert(list, "Weekly")
	end
	return list
end

-- True when the stored state belongs to an older day or week than `now`.
function MissionMath.NeedsRefresh(state: State, now: number, settings: Settings): boolean
	return MissionMath.DayKey(now, settings.UtcOffsetHours) > state.dayKey
		or MissionMath.WeekKey(now, settings.UtcOffsetHours) > state.weekKey
end

-- Handles one list at a reset. `oldKey` is the key the list was drawn for (the state's key).
local function rollList(
	list: { Mission },
	scope: string,
	oldKey: number,
	lookup: { [string]: Def },
	drawn: { Mission }
): ({ Mission }, { AutoClaim })
	local kept: { Mission } = {}
	local auto: { AutoClaim } = {}
	for _, mission in list do
		if
			lookup[mission.missionId] == nil
			or mission.claimed
			or not MissionMath.IsComplete(mission)
		then
			continue -- unfinished, claimed or removed from the pool: replaced
		end
		local period = if mission.period == 0 then oldKey else mission.period
		if period >= oldKey and oldKey > 0 then
			local carried = table.clone(mission)
			carried.period = period
			table.insert(kept, carried) -- finished in the period that just ended: still claimable
		else
			table.insert(auto, { scope = scope, mission = table.clone(mission) })
		end
	end
	for _, mission in drawn do
		table.insert(kept, mission)
	end
	return kept, auto
end

-- Brings `state` up to date for `now`. Returns the new state (the argument is not changed) and the list of
-- long-unclaimed finished missions the caller must pay (RewardService, idempotent) before committing.
-- A state that is already current is returned as an unchanged copy with no auto-claims.
function MissionMath.Refresh(
	state: State,
	now: number,
	settings: Settings,
	pool: { Def },
	lookup: { [string]: Def },
	roll: () -> number
): (State, { AutoClaim })
	local out: State = {
		dayKey = state.dayKey,
		weekKey = state.weekKey,
		daily = table.clone(state.daily),
		weekly = table.clone(state.weekly),
		rerollUsedDay = state.rerollUsedDay,
	}
	local autoClaim: { AutoClaim } = {}
	local day = MissionMath.DayKey(now, settings.UtcOffsetHours)
	local week = MissionMath.WeekKey(now, settings.UtcOffsetHours)
	if day > state.dayKey then
		local drawn = MissionMath.Draw(
			pool,
			"Daily",
			settings.DailyComposition,
			settings.MaxPvpPerDay,
			roll,
			day
		)
		local list, auto = rollList(state.daily, "Daily", state.dayKey, lookup, drawn)
		out.daily, out.dayKey = list, day
		for _, item in auto do
			table.insert(autoClaim, item)
		end
	end
	if week > state.weekKey then
		local drawn = MissionMath.Draw(
			pool,
			"Weekly",
			weeklyDifficulties(settings.WeeklyCount),
			0,
			roll,
			week
		)
		local list, auto = rollList(state.weekly, "Weekly", state.weekKey, lookup, drawn)
		out.weekly, out.weekKey = list, week
		for _, item in auto do
			table.insert(autoClaim, item)
		end
	end
	return out, autoClaim
end

-- The id used for RewardService (idempotency key). Deterministic: the same mission of the same
-- period can only ever be paid once. `period` is the mission's own period.
function MissionMath.RewardId(scope: string, mission: Mission): string
	return `Mission:{if scope == "Weekly" then "W" else "D"}{mission.period}:{mission.missionId}`
end

-- Does this event count for this mission?
function MissionMath.Matches(def: Def, event: Event): boolean
	if def.Event ~= event.kind then
		return false
	end
	if def.ItemId ~= nil and def.ItemId ~= event.itemId then
		return false
	end
	if def.DefId ~= nil and def.DefId ~= event.defId then
		return false
	end
	return true
end

-- Progress after an event (never above the target, never going down). `allowed` is the part of
-- event.amount still under the per-session limit (see SessionAllowance).
function MissionMath.Advance(mission: Mission, def: Def, amount: number): number
	if amount ~= amount or amount <= 0 then
		return mission.progress
	end
	local value = if def.Mode == "Max"
		then math.max(mission.progress, amount)
		else mission.progress + amount
	return math.min(mission.target, math.floor(value))
end

-- Per-session anti-abuse limit (Bab 6.4): how much of `amount` may still count given what this session
-- already gave this mission. No SessionLimit = no limit. "Max" missions are not limited (they can not be farmed).
function MissionMath.SessionAllowance(def: Def, usedThisSession: number, amount: number): number
	if def.Mode == "Max" or def.SessionLimit == nil then
		return amount
	end
	return math.max(0, math.min(amount, def.SessionLimit - usedThisSession))
end

-- Number of PvP missions among `missions` (only the ones of period `period`).
function MissionMath.CountPvp(
	missions: { Mission },
	lookup: { [string]: Def },
	period: number
): number
	local count = 0
	for _, mission in missions do
		local def = lookup[mission.missionId]
		if def and def.Pvp == true and (mission.period == period or mission.period == 0) then
			count += 1
		end
	end
	return count
end

-- Picks a replacement for `current` (Bab 6.1 reroll): same difficulty, not already in `list`, and the PvP cap
-- still holds after the swap. Returns nil when nothing fits.
function MissionMath.RerollPick(
	pool: { Def },
	lookup: { [string]: Def },
	list: { Mission },
	current: Mission,
	day: number,
	settings: Settings,
	roll: () -> number
): Def?
	local currentDef = lookup[current.missionId]
	if not currentDef then
		return nil
	end
	local exclude: { [string]: boolean } = {}
	for _, mission in list do
		exclude[mission.missionId] = true
	end
	local others: { Mission } = {}
	for _, mission in list do
		if mission ~= current then
			table.insert(others, mission)
		end
	end
	local allowPvp = MissionMath.CountPvp(others, lookup, day) < settings.MaxPvpPerDay
	return MissionMath.PickWeighted(
		MissionMath.Candidates(pool, "Daily", currentDef.Difficulty, exclude, allowPvp),
		roll()
	)
end

return MissionMath
