--!strict
-- DailyRewardMath + DailyRewardConfig tests (L13 / GDD Phase 3 P3-14). Pure logic, no Roblox APIs.
-- Run from the project root:   lune run tests/daily_reward_math
-- Covers: WIB day key and reset countdown, state normalisation, claim eligibility (today, next day,
-- missed day, cycle wrap, future stamp), Claim idempotency, reward lookup, payload shape, and the
-- 7-day mock track (data only, each card pays Coins and/or XP).

local DailyRewardConfig = require("../src/shared/DailyRewardConfig")
local DailyRewardMath = require("../src/shared/DailyRewardMath")

local passed, failed = 0, 0
local function check(name: string, condition: boolean)
	if condition then
		passed += 1
	else
		failed += 1
		print("FAIL: " .. name)
	end
end

local OFFSET = 7
local DAY = 86400
-- 2026-12-14 00:00 WIB = 2026-12-13 17:00 UTC (epoch seconds, no time-zone dependence).
local MIDNIGHT_WIB = 1797181200
local DAY_KEY = 20801

-- Day boundary (00:00 WIB)
check("midnight WIB is the new day", DailyRewardMath.DayKey(MIDNIGHT_WIB, OFFSET) == DAY_KEY)
check(
	"one second before midnight is the old day",
	DailyRewardMath.DayKey(MIDNIGHT_WIB - 1, OFFSET) == DAY_KEY - 1
)
check(
	"one hour after midnight is the same day",
	DailyRewardMath.DayKey(MIDNIGHT_WIB + 3600, OFFSET) == DAY_KEY
)
check(
	"seconds to reset at midnight is a full day",
	DailyRewardMath.SecondsToDayReset(MIDNIGHT_WIB, OFFSET) == DAY
)
check(
	"seconds to reset one second before midnight is one",
	DailyRewardMath.SecondsToDayReset(MIDNIGHT_WIB - 1, OFFSET) == 1
)
check(
	"seconds to reset an hour after midnight",
	DailyRewardMath.SecondsToDayReset(MIDNIGHT_WIB + 3600, OFFSET) == DAY - 3600
)
check(
	"zero offset uses UTC day",
	DailyRewardMath.DayKey(MIDNIGHT_WIB + 18 * 3600, 0) == DAY_KEY + 18 * 3600 // DAY
)

-- NormalizeState never throws and always returns clean non-negative integers
do
	local zero = DailyRewardMath.NormalizeState(nil)
	check(
		"nil state is zeroed",
		zero.lastClaimDay == 0 and zero.streak == 0 and zero.lastClaimAt == 0
	)
	local junk = DailyRewardMath.NormalizeState("junk")
	check(
		"string state is zeroed",
		junk.lastClaimDay == 0 and junk.streak == 0 and junk.lastClaimAt == 0
	)
	local valid =
		DailyRewardMath.NormalizeState({ lastClaimDay = DAY_KEY, streak = 3, lastClaimAt = 500 })
	check(
		"valid state survives",
		valid.lastClaimDay == DAY_KEY and valid.streak == 3 and valid.lastClaimAt == 500
	)
	local floors =
		DailyRewardMath.NormalizeState({ lastClaimDay = 20801.9, streak = 2.7, lastClaimAt = 99.2 })
	check(
		"fractions are floored",
		floors.lastClaimDay == 20801 and floors.streak == 2 and floors.lastClaimAt == 99
	)
	local bad = DailyRewardMath.NormalizeState({
		lastClaimDay = -5,
		streak = 0 / 0,
		lastClaimAt = "soon",
	})
	check(
		"negatives clamp and NaN/strings default to 0",
		bad.lastClaimDay == 0 and bad.streak == 0 and bad.lastClaimAt == 0
	)
end

-- Evaluate: today, consecutive, missed day, wrap, future stamp
do
	local first = DailyRewardMath.Evaluate(nil, DAY_KEY, 7)
	check("new player: claimable", first.claimable and not first.claimedToday)
	check("new player: day 1, no progress", first.todayDay == 1 and first.progress == 0)
	check("evaluation echoes the day key", first.dayKey == DAY_KEY)

	local claimed = DailyRewardMath.Evaluate(
		{ lastClaimDay = DAY_KEY, streak = 3, lastClaimAt = 100 },
		DAY_KEY,
		7
	)
	check("claimed today: not claimable", not claimed.claimable and claimed.claimedToday)
	check("claimed today: keeps day 3", claimed.todayDay == 3 and claimed.progress == 3)

	local nextDay = DailyRewardMath.Evaluate(
		{ lastClaimDay = DAY_KEY - 1, streak = 2, lastClaimAt = 100 },
		DAY_KEY,
		7
	)
	check("consecutive day: claimable", nextDay.claimable and not nextDay.claimedToday)
	check("consecutive day: advances to day 3", nextDay.todayDay == 3)
	check("consecutive day: progress is 2 claimed days", nextDay.progress == 2)

	local wrap = DailyRewardMath.Evaluate(
		{ lastClaimDay = DAY_KEY - 1, streak = 7, lastClaimAt = 100 },
		DAY_KEY,
		7
	)
	check("after day 7: wraps to day 1", wrap.todayDay == 1)
	check("after day 7: progress starts a new cycle", wrap.progress == 0 and wrap.claimable)

	local missed = DailyRewardMath.Evaluate(
		{ lastClaimDay = DAY_KEY - 2, streak = 4, lastClaimAt = 100 },
		DAY_KEY,
		7
	)
	check("missed day: resets to day 1", missed.todayDay == 1 and missed.progress == 0)
	check("missed day: still claimable", missed.claimable and not missed.claimedToday)

	local zeroStreak =
		DailyRewardMath.Evaluate({ lastClaimDay = DAY_KEY - 1, streak = 0 }, DAY_KEY, 7)
	check(
		"yesterday with streak 0 resets to day 1",
		zeroStreak.todayDay == 1 and zeroStreak.progress == 0
	)

	local future = DailyRewardMath.Evaluate(
		{ lastClaimDay = DAY_KEY + 4, streak = 4, lastClaimAt = 100 },
		DAY_KEY,
		7
	)
	check(
		"future stamp counts as claimed (never pays twice)",
		future.claimedToday and not future.claimable
	)
	check("future stamp shows its day", future.todayDay == 4 and future.progress == 4)

	local clamped = DailyRewardMath.Evaluate({ lastClaimDay = DAY_KEY, streak = 99 }, DAY_KEY, 7)
	check("streak above the cycle clamps to day 7", clamped.todayDay == 7 and clamped.progress == 7)

	local oneCycle =
		DailyRewardMath.Evaluate({ lastClaimDay = DAY_KEY - 1, streak = 1 }, DAY_KEY, 1)
	check("1-day cycle still wraps to day 1", oneCycle.todayDay == 1 and oneCycle.progress == 0)

	local zeroCycle = DailyRewardMath.Evaluate(nil, DAY_KEY, 0)
	check("cycle length 0 is treated as 1", zeroCycle.todayDay == 1 and zeroCycle.claimable)
end

-- Claim: advances, wraps, resets after a miss, and is idempotent for the same day
do
	local first = DailyRewardMath.Claim(nil, DAY_KEY, 1000, 7)
	check(
		"first claim records day 1",
		first.lastClaimDay == DAY_KEY and first.streak == 1 and first.lastClaimAt == 1000
	)
	local again = DailyRewardMath.Claim(first, DAY_KEY, 2000, 7)
	check(
		"same-day claim leaves the state unchanged",
		again.lastClaimDay == DAY_KEY and again.streak == 1 and again.lastClaimAt == 1000
	)
	local nextDay = DailyRewardMath.Claim(first, DAY_KEY + 1, 90000, 7)
	check("next day advances streak", nextDay.streak == 2 and nextDay.lastClaimDay == DAY_KEY + 1)
	local wrap = DailyRewardMath.Claim(
		{ lastClaimDay = DAY_KEY - 1, streak = 7, lastClaimAt = 1 },
		DAY_KEY,
		50,
		7
	)
	check("after day 7 the next claim restarts at day 1", wrap.streak == 1)
	local missed = DailyRewardMath.Claim(
		{ lastClaimDay = DAY_KEY - 3, streak = 5, lastClaimAt = 1 },
		DAY_KEY,
		50,
		7
	)
	check("missed day restarts at day 1", missed.streak == 1 and missed.lastClaimDay == DAY_KEY)
	local negativeNow = DailyRewardMath.Claim(nil, DAY_KEY, -50, 7)
	check("negative timestamp stores 0", negativeNow.lastClaimAt == 0)
	local single = DailyRewardMath.Claim({ lastClaimDay = DAY_KEY - 1, streak = 1 }, DAY_KEY, 10, 1)
	check("1-day cycle stays at day 1", single.streak == 1)
end

-- Reward lookup, reward id and payload validation
do
	local track = DailyRewardConfig.Track
	check("track has 7 days", #track == 7)
	check("day 1 is card 1", DailyRewardMath.RewardForDay(track, 1).Day == 1)
	check("day 7 is card 7", DailyRewardMath.RewardForDay(track, 7).Day == 7)
	check("day 8 wraps to card 1", DailyRewardMath.RewardForDay(track, 8).Day == 1)
	check("day 0 clamps to card 1", DailyRewardMath.RewardForDay(track, 0).Day == 1)
	check("empty track returns nil", DailyRewardMath.RewardForDay({}, 1) == nil)

	check("reward id format", DailyRewardMath.RewardId("Daily:", DAY_KEY) == "Daily:20801")
	check("custom prefix", DailyRewardMath.RewardId("X-", 5) == "X-5")

	local c1, x1 = DailyRewardMath.ValidateReward({ Coins = 200 })
	check("coins-only reward validates", c1 == 200 and x1 == 0)
	local c2, x2 = DailyRewardMath.ValidateReward({ Xp = 250 })
	check("xp-only reward validates", c2 == 0 and x2 == 250)
	local c3, x3 = DailyRewardMath.ValidateReward({ Coins = 1000, Xp = 750 })
	check("coins and xp reward validates", c3 == 1000 and x3 == 750)
	check("nil reward is invalid", DailyRewardMath.ValidateReward(nil) == nil)
	local cEmpty, xEmpty = DailyRewardMath.ValidateReward({})
	check("empty reward is invalid", cEmpty == nil or xEmpty == nil)
	local cNeg, xNeg = DailyRewardMath.ValidateReward({ Coins = -5 })
	check("negative coins invalid", cNeg == nil or xNeg == nil)
	local cFrac, xFrac = DailyRewardMath.ValidateReward({ Xp = 2.5 })
	check("fractional xp invalid", cFrac == nil or xFrac == nil)
	local cNan, xNan = DailyRewardMath.ValidateReward({ Coins = 0 / 0 })
	check("NaN coins invalid", cNan == nil or xNan == nil)
	local cHuge, xHuge = DailyRewardMath.ValidateReward({ Coins = math.huge })
	check("infinite coins invalid", cHuge == nil or xHuge == nil)
end

-- Payload from stored state (what DailyRewardService pushes)
do
	local settings = { UtcOffsetHours = 7, CycleLength = 7, Enabled = true }
	local now = MIDNIGHT_WIB + 3600
	local fresh = DailyRewardMath.Payload(nil, now, settings)
	check("payload: available by default", fresh.available)
	check("payload: enabled", fresh.enabled)
	check("payload: day key and day 1", fresh.dayKey == DAY_KEY and fresh.todayDay == 1)
	check(
		"payload: streak 0 and claimable",
		fresh.streak == 0 and fresh.claimable and not fresh.claimedToday
	)
	check("payload: reset countdown", fresh.resetInSeconds == DAY - 3600)
	check("payload: cycle length", fresh.cycleLength == 7)

	local claimed = DailyRewardMath.Payload(
		{ lastClaimDay = DAY_KEY, streak = 2, lastClaimAt = now },
		now,
		settings
	)
	check("payload: claimed today is not claimable", claimed.claimedToday and not claimed.claimable)
	check("payload: streak follows progress", claimed.streak == 2 and claimed.todayDay == 2)

	local unavailable =
		DailyRewardMath.Payload({ lastClaimDay = DAY_KEY - 1, streak = 2 }, now, settings, false)
	check(
		"payload: unavailable hides claimability",
		not unavailable.available and not unavailable.claimable
	)
	check("payload: unavailable still reports today", unavailable.todayDay == 3)

	local disabled =
		DailyRewardMath.Payload(nil, now, { UtcOffsetHours = 7, CycleLength = 7, Enabled = false })
	check("payload: disabled is not claimable", not disabled.enabled and not disabled.claimable)

	local zeroCycle =
		DailyRewardMath.Payload(nil, now, { UtcOffsetHours = 7, CycleLength = 0, Enabled = true })
	check(
		"payload: invalid cycle clamps to 1",
		zeroCycle.cycleLength == 1 and zeroCycle.todayDay == 1
	)
end

-- Config: 7-day [PROPOSED] mock track, every day has a positive Coins and/or XP amount
do
	local track = DailyRewardConfig.Track
	local icons: { [string]: boolean } = {
		Gold = true,
		Shard = true,
		Key = true,
		Potion = true,
		Ore = true,
		Banner = true,
		Chest = true,
	}
	local rarities: { [string]: boolean } = {
		Common = true,
		Uncommon = true,
		Rare = true,
		Epic = true,
		Legendary = true,
	}
	local coinsOnly, xpOnly, both = 0, 0, 0
	local maxXp = 0
	for index, def in track do
		check(`track day {index} is numbered {index}`, def.Day == index)
		check(`track day {index} is in ByDay`, DailyRewardConfig.ByDay[index] == def)
		local coins, xp = DailyRewardMath.ValidateReward(def)
		check(`track day {index} pays a valid amount`, coins ~= nil and xp ~= nil)
		if coins and xp then
			if coins > 0 and xp > 0 then
				both += 1
			elseif coins > 0 then
				coinsOnly += 1
			elseif xp > 0 then
				xpOnly += 1
			end
			maxXp = math.max(maxXp, xp)
		end
		check(`track day {index} has a name`, type(def.ItemName) == "string" and #def.ItemName > 0)
		check(`track day {index} has a known icon`, icons[def.Icon] == true)
		check(`track day {index} has a known rarity`, rarities[def.ItemRarity] == true)
		check(
			`track day {index} is only grand prize on day 7`,
			(def.GrandPrize == true) == (index == 7)
		)
	end
	check("track mixes coins-only, xp-only and both", coinsOnly > 0 and xpOnly > 0 and both > 0)
	check(
		"day 7 is the grand prize with coins and xp",
		track[7].Coins == 1000 and track[7].Xp == 750
	)
	check("config MaxXp mirrors the track", DailyRewardConfig.MaxXp == maxXp and maxXp == 750)
end

-- Days in a row and milestones
do
	local milestone = DailyRewardConfig.Milestone
	local state = nil
	for day = 1, 30 do
		state = DailyRewardMath.Claim(state, DAY_KEY + day, day, 7)
		check(`day {day}: total`, state.total == day)
		check(`day {day}: card`, state.streak == (day - 1) % 7 + 1)
	end
	check("missed day: total restarts", DailyRewardMath.Claim(state, DAY_KEY + 40, 1, 7).total == 1)
	check(
		"old record without total keeps its streak",
		DailyRewardMath.Evaluate({ lastClaimDay = DAY_KEY - 1, streak = 5 }, DAY_KEY, 7).days == 5
	)
	for day, coins in
		{ [1] = 0, [6] = 0, [7] = 500, [8] = 0, [14] = 1000, [21] = 1500, [28] = 1500, [35] = 1500 }
	do
		check(`bonus of day {day}`, DailyRewardMath.MilestoneBonus(day, milestone) == coins)
	end
	local at, coins = DailyRewardMath.NextMilestone(0, milestone)
	check("first milestone", at == 7 and coins == 500)
	at, coins = DailyRewardMath.NextMilestone(7, milestone)
	check("next milestone after day 7", at == 14 and coins == 1000)
end

print(`{passed} passed, {failed} failed`)
if failed > 0 then
	error("tests failed")
end
