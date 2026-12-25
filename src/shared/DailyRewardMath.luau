--!strict
-- DailyRewardMath (GDD Phase 3 P3-14): the pure rules behind DailyRewardService and DailyRewardUI.
-- No Roblox APIs, so tests can exercise it with Lune.
--
-- Model [PROPOSED] (the GDD only fixes the 00:00 WIB day boundary, auto-show and explicit claim):
--   * One claim per WIB day key. The day key is floor((now + offset * 3600) / 86400), the same clock
--     the missions and the shop use (00:00 WIB).
--   * Claiming on consecutive days advances Day 1 -> Day 7; the day after Day 7 starts again at Day 1.
--   * `total` counts the days in a row and does not start again after Day 7. Every multiple of 7 pays a milestone bonus
--     on top of the card (DailyRewardConfig.Milestone).
--   * Missing a day (last claim older than yesterday) resets the track to Day 1.
--   * Nothing is claimed automatically: `Evaluate` only reports whether a claim is possible today.
-- State lives in PlayerProgression.dailyReward as { lastClaimDay, streak, lastClaimAt, total } (0 = never).

export type DailyRewardState = {
	lastClaimDay: number, -- WIB day key of the last claim, 0 = never claimed
	streak: number, -- day number (1..CycleLength) of the last claim within the cycle, 0 = none
	lastClaimAt: number, -- os.time() of the last claim, 0 = never
	total: number?, -- days claimed in a row; missing in old records = streak
}

export type Milestone = { Every: number, CoinsPerStep: number, MaxSteps: number }

export type Settings = {
	UtcOffsetHours: number,
	CycleLength: number,
	Enabled: boolean,
}

export type Evaluation = {
	dayKey: number,
	claimable: boolean, -- a claim is possible today
	claimedToday: boolean,
	todayDay: number, -- 1..CycleLength card to highlight (today's claim or the next one)
	progress: number, -- claimed days in the current streak (for the progress bar / label)
	days: number, -- claimed days in a row, over all cycles
}

export type Payload = {
	available: boolean, -- false: progression data is not loaded, show "belum tersedia" and no claim
	enabled: boolean,
	dayKey: number,
	todayDay: number,
	streak: number, -- claimed days in the current streak (0..cycleLength)
	days: number, -- claimed days in a row, over all cycles
	claimable: boolean,
	claimedToday: boolean,
	resetInSeconds: number,
	cycleLength: number,
}

export type ResultPayload = {
	ok: boolean,
	code: string, -- Claimed | AlreadyClaimed | Disabled | Unavailable | SaveFailed | CapReached | Invalid | ...
	day: number?,
	dayKey: number?,
	coins: number?,
	xp: number?,
	bonus: number?, -- milestone Coins, already inside `coins`
	days: number?, -- days in a row after this claim
	duplicate: boolean?, -- the payment was already in appliedRewardIds (retry after a lost state save)
}

local SECONDS_PER_DAY = 86400

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function cleanInt(value: any, min: number, max: number, default: number): number
	if not isFinite(value) then
		return default
	end
	return math.clamp(math.floor(value :: number), min, max)
end

local DailyRewardMath = {}

-- Day number in WIB (or any offset). Changes at 00:00 local time.
function DailyRewardMath.DayKey(now: number, offsetHours: number): number
	return math.floor((now + offsetHours * 3600) / SECONDS_PER_DAY)
end

function DailyRewardMath.SecondsToDayReset(now: number, offsetHours: number): number
	local nextDay = (DailyRewardMath.DayKey(now, offsetHours) + 1) * SECONDS_PER_DAY
	return math.max(0, nextDay - (now + offsetHours * 3600))
end

-- Any stored / untrusted shape becomes a clean state. Never throws.
function DailyRewardMath.NormalizeState(raw: any): DailyRewardState
	if type(raw) ~= "table" then
		return { lastClaimDay = 0, streak = 0, lastClaimAt = 0, total = 0 }
	end
	local source: any = raw
	local streak = cleanInt(source.streak, 0, 2 ^ 50, 0)
	return {
		lastClaimDay = cleanInt(source.lastClaimDay, 0, 2 ^ 50, 0),
		streak = streak,
		lastClaimAt = cleanInt(source.lastClaimAt, 0, 2 ^ 50, 0),
		total = cleanInt(source.total, streak, 2 ^ 50, streak),
	}
end

-- What the state means for `dayKey`. Pure: never changes the state.
function DailyRewardMath.Evaluate(
	state: DailyRewardState?,
	dayKey: number,
	cycleLength: number
): Evaluation
	local cycle = math.max(1, math.floor(cycleLength))
	local s = DailyRewardMath.NormalizeState(state)
	local last = s.lastClaimDay
	local streak = math.clamp(s.streak, 0, cycle)
	local total = s.total or streak
	if last >= dayKey then
		-- Claimed today (a future stamp from a clock skew also counts: never pay twice for a day).
		local day = math.clamp(streak, 1, cycle)
		return {
			dayKey = dayKey,
			claimable = false,
			claimedToday = true,
			todayDay = day,
			progress = day,
			days = math.max(1, total),
		}
	end
	if last == dayKey - 1 and streak >= 1 then
		-- Consecutive day: advance one step (Day 7 -> Day 1 starts a new cycle).
		local nextDay = if streak >= cycle then 1 else streak + 1
		return {
			dayKey = dayKey,
			claimable = true,
			claimedToday = false,
			todayDay = nextDay,
			progress = if streak >= cycle then 0 else streak,
			days = total,
		}
	end
	-- First claim ever or a missed day: the track resets to Day 1.
	return {
		dayKey = dayKey,
		claimable = true,
		claimedToday = false,
		todayDay = 1,
		progress = 0,
		days = 0,
	}
end

-- The state after claiming today. Idempotent: if today is already claimed the state is returned
-- unchanged (the service still uses the idempotent reward id, so money can never be paid twice).
function DailyRewardMath.Claim(
	state: DailyRewardState?,
	dayKey: number,
	now: number,
	cycleLength: number
): DailyRewardState
	local s = DailyRewardMath.NormalizeState(state)
	if s.lastClaimDay >= dayKey then
		return s
	end
	local cycle = math.max(1, math.floor(cycleLength))
	local eval = DailyRewardMath.Evaluate(s, dayKey, cycle)
	local day = math.clamp(eval.todayDay, 1, cycle)
	return {
		lastClaimDay = dayKey,
		streak = day,
		lastClaimAt = math.max(0, math.floor(now)),
		total = eval.days + 1,
	}
end

-- Extra Coins for reaching `days` days in a row (0 = no milestone). Grows every step up to MaxSteps.
function DailyRewardMath.MilestoneBonus(days: number, milestone: Milestone): number
	if days <= 0 or days % milestone.Every ~= 0 then
		return 0
	end
	return milestone.CoinsPerStep * math.min(days // milestone.Every, milestone.MaxSteps)
end

-- The first milestone after `days` claimed days, and what it pays.
function DailyRewardMath.NextMilestone(days: number, milestone: Milestone): (number, number)
	local at = (math.max(0, days) // milestone.Every + 1) * milestone.Every
	return at, DailyRewardMath.MilestoneBonus(at, milestone)
end

-- The reward card definitions are shared data (DailyRewardConfig); this picks the one for a day.
-- Days past the end of the cycle wrap around (day 8 -> card 1); days below 1 clamp to card 1.
function DailyRewardMath.RewardForDay(track: { any }, day: number): any?
	local cycle = #track
	if cycle <= 0 or not isFinite(day) then
		return nil
	end
	local index = (math.max(1, math.floor(day)) - 1) % cycle + 1
	return track[index]
end

function DailyRewardMath.RewardId(prefix: string, dayKey: number): string
	return prefix .. tostring(dayKey)
end

-- S->C payload from the player's stored state.
function DailyRewardMath.Payload(
	state: DailyRewardState?,
	now: number,
	settings: Settings,
	available: boolean?
): Payload
	local cycle = math.max(1, math.floor(settings.CycleLength))
	local dayKey = DailyRewardMath.DayKey(now, settings.UtcOffsetHours)
	local eval = DailyRewardMath.Evaluate(state, dayKey, cycle)
	local isAvailable = available ~= false
	return {
		available = isAvailable,
		enabled = settings.Enabled ~= false,
		dayKey = dayKey,
		todayDay = eval.todayDay,
		streak = eval.progress,
		days = eval.days,
		claimable = isAvailable and settings.Enabled ~= false and eval.claimable,
		claimedToday = eval.claimedToday,
		resetInSeconds = DailyRewardMath.SecondsToDayReset(now, settings.UtcOffsetHours),
		cycleLength = cycle,
	}
end

-- Validates the (day, coins, xp) a claim would pay. Returns the cleaned numbers or nil when the
-- config entry is unusable (a bug in the track table; nothing should be paid then).
function DailyRewardMath.ValidateReward(def: any): (number?, number?)
	if type(def) ~= "table" then
		return nil, nil
	end
	local coins = def.Coins or 0
	local xp = def.Xp or 0
	if
		not isFinite(coins)
		or not isFinite(xp)
		or coins < 0
		or xp < 0
		or coins ~= math.floor(coins)
		or xp ~= math.floor(xp)
		or (coins <= 0 and xp <= 0)
	then
		return nil, nil
	end
	return coins, xp
end

return DailyRewardMath
