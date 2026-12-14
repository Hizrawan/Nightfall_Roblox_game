--!strict
-- MissionMath + MissionConfig tests (L5). Pure logic, no Roblox APIs. Run from the project root:
--   lune run tests/mission_math
-- Covers: WIB day/week keys and reset countdowns, the draw (composition, no repeats, PvP cap), the reset
-- (unfinished replaced, finished kept for one period, then auto-claimed), event matching, progress rules,
-- the per-session limit, reroll picks and the shape of the config pool.

local MissionConfig = require("../src/shared/MissionConfig")
local MissionMath = require("../src/shared/MissionMath")

local passed, failed = 0, 0
local function check(name: string, condition: boolean)
	if condition then
		passed += 1
	else
		failed += 1
		print("FAIL: " .. name)
	end
end

local S = MissionConfig.Settings
local POOL = MissionConfig.Pool
local BY_ID = MissionConfig.ById

-- deterministic "random" numbers
local function seq(values: { number }): () -> number
	local index = 0
	return function()
		index += 1
		return values[((index - 1) % #values) + 1]
	end
end

-- 2026-12-14 00:00 WIB = 2026-12-13 17:00 UTC, a Monday in WIB (epoch seconds, so no time-zone dependence)
local MONDAY_00_WIB = 1797181200

do
	local before = MONDAY_00_WIB - 1
	local day0, day1 = MissionMath.DayKey(before, 7), MissionMath.DayKey(MONDAY_00_WIB, 7)
	check("day key changes at 00:00 WIB", day1 == day0 + 1)
	check("day key is stable inside the day", MissionMath.DayKey(MONDAY_00_WIB + 86399, 7) == day1)
	check("day key follows the offset", MissionMath.DayKey(MONDAY_00_WIB, 0) == day0)
	check(
		"countdown at 00:00 is a full day",
		MissionMath.SecondsToDayReset(MONDAY_00_WIB, 7) == 86400
	)
	check(
		"countdown one second before is 1",
		MissionMath.SecondsToDayReset(MONDAY_00_WIB - 1, 7) == 1
	)

	local week = MissionMath.WeekKey(MONDAY_00_WIB, 7)
	check("week changes on Monday 00:00 WIB", MissionMath.WeekKey(MONDAY_00_WIB - 1, 7) == week - 1)
	check(
		"Sunday 23:59 WIB is still last week",
		MissionMath.WeekKey(MONDAY_00_WIB - 60, 7) == week - 1
	)
	check(
		"week is stable through Sunday",
		MissionMath.WeekKey(MONDAY_00_WIB + 6 * 86400 + 86399, 7) == week
	)
	check(
		"next Monday starts a new week",
		MissionMath.WeekKey(MONDAY_00_WIB + 7 * 86400, 7) == week + 1
	)
	check(
		"week countdown on Monday 00:00 is 7 days",
		MissionMath.SecondsToWeekReset(MONDAY_00_WIB, 7) == 7 * 86400
	)
	check(
		"week countdown on Sunday 12:00 WIB is 12 hours",
		MissionMath.SecondsToWeekReset(MONDAY_00_WIB + 6 * 86400 + 12 * 3600, 7) == 12 * 3600
	)
end

-- Config shape
do
	local ids: { [string]: boolean } = {}
	local perDifficulty: { [string]: number } = {}
	local pvpDaily = 0
	local okShape = true
	for _, def in POOL do
		if ids[def.Id] then
			okShape = false
		end
		ids[def.Id] = true
		perDifficulty[def.Difficulty] = (perDifficulty[def.Difficulty] or 0) + 1
		if def.Pvp == true then
			pvpDaily += 1
		end
		if def.Target < 1 or def.Coins < 1 or def.Weight <= 0 or #def.Id > 30 then
			okShape = false
		end
		if (def.Scope == "Weekly") ~= (def.Difficulty == "Weekly") then
			okShape = false
		end
	end
	check("config: ids unique, targets/coins/weights sane, ids short", okShape)
	check(
		"config: reward id of the longest mission fits the 64 char limit",
		(function()
			for _, def in POOL do
				local id = MissionMath.RewardId(def.Scope, {
					missionId = def.Id,
					progress = 0,
					target = 1,
					claimed = false,
					period = 999999,
				})
				if #id > 64 then
					return false
				end
			end
			return true
		end)()
	)
	check(
		"config: every daily difficulty has at least 2 missions (reroll needs a spare)",
		(perDifficulty.Easy or 0) >= 2
			and (perDifficulty.Medium or 0) >= 2
			and (perDifficulty.Hard or 0) >= 2
	)
	check(
		"config: weekly pool is larger than the weekly count",
		(perDifficulty.Weekly or 0) > S.WeeklyCount
	)
	check("config: at least one PvP mission exists to exercise the cap", pvpDaily >= 1)
	check(
		"config: ById matches the pool",
		BY_ID.GatherWood ~= nil and BY_ID.GatherWood.Target == 100
	)
end

-- Draw
do
	local daily = MissionMath.Draw(
		POOL,
		"Daily",
		S.DailyComposition,
		S.MaxPvpPerDay,
		seq({ 0.1, 0.5, 0.9 }),
		100
	)
	check("draw: 3 daily missions", #daily == 3)
	check(
		"draw: composition Easy, Medium, Hard",
		(function()
			local order = { "Easy", "Medium", "Hard" }
			for index, mission in daily do
				if BY_ID[mission.missionId].Difficulty ~= order[index] then
					return false
				end
			end
			return true
		end)()
	)
	check(
		"draw: fresh missions start unclaimed at 0 with the period set",
		daily[1].progress == 0 and daily[1].claimed == false and daily[1].period == 100
	)

	-- every roll value must produce a legal set (no repeats, at most one PvP)
	local legal = true
	for step = 0, 99 do
		local r = step / 100
		local set = MissionMath.Draw(POOL, "Daily", S.DailyComposition, S.MaxPvpPerDay, function()
			return r
		end, 1)
		local pvp, seen = 0, {}
		for _, mission in set do
			if seen[mission.missionId] then
				legal = false
			end
			seen[mission.missionId] = true
			if BY_ID[mission.missionId].Pvp == true then
				pvp += 1
			end
		end
		if pvp > S.MaxPvpPerDay or #set ~= 3 then
			legal = false
		end
	end
	check("draw: 100 different rolls always give 3 distinct missions with at most 1 PvP", legal)

	local weekly =
		MissionMath.Draw(POOL, "Weekly", { "Weekly", "Weekly", "Weekly" }, 0, seq({ 0, 0, 0 }), 7)
	check(
		"draw: weekly gives 3 distinct missions even when every roll is 0",
		#weekly == 3
			and weekly[1].missionId ~= weekly[2].missionId
			and weekly[2].missionId ~= weekly[3].missionId
	)

	local pvpOnly: { MissionMath.Def } = {}
	for _, def in POOL do
		if def.Pvp == true then
			table.insert(pvpOnly, def)
		end
	end
	-- the real pool has one PvP mission, so build a pool with two to exercise the cap
	local pvpA = table.clone(BY_ID.DefeatOne)
	local pvpB = table.clone(BY_ID.DefeatOne)
	pvpB.Id = "DefeatTwo"
	pvpOnly = { pvpA, pvpB }
	local two = MissionMath.Draw(pvpOnly, "Daily", { "Medium", "Medium" }, 1, seq({ 0 }), 1)
	check("draw: the PvP cap stops a second PvP mission", #two == 1)
	check(
		"draw: a cap of 2 allows both",
		#MissionMath.Draw(pvpOnly, "Daily", { "Medium", "Medium" }, 2, seq({ 0 }), 1) == 2
	)
	check(
		"draw: a difficulty without candidates is skipped",
		#MissionMath.Draw(POOL, "Daily", { "Nope" }, 1, seq({ 0 }), 1) == 0
	)
	check("pick: empty list gives nil", MissionMath.PickWeighted({}, 0.5) == nil)
	check("pick: roll 1 stays in range", MissionMath.PickWeighted(POOL, 1) ~= nil)
end

-- Refresh (reset)
do
	local function stateAt(now: number): MissionMath.State
		local fresh = MissionMath.Refresh(
			{ dayKey = 0, weekKey = 0, daily = {}, weekly = {}, rerollUsedDay = nil },
			now,
			S,
			POOL,
			BY_ID,
			seq({ 0.2, 0.4, 0.6 })
		)
		return fresh
	end

	local t0 = MONDAY_00_WIB + 3600 -- Monday 01:00 WIB
	local state = stateAt(t0)
	local day0, week0 = MissionMath.DayKey(t0, 7), MissionMath.WeekKey(t0, 7)
	check(
		"refresh: a new player gets 3 daily and 3 weekly",
		#state.daily == 3 and #state.weekly == 3
	)
	check("refresh: keys are set", state.dayKey == day0 and state.weekKey == week0)
	check(
		"refresh: missions carry the period they were drawn in",
		state.daily[1].period == day0 and state.weekly[1].period == week0
	)
	check(
		"refresh: same day is not NeedsRefresh",
		not MissionMath.NeedsRefresh(state, t0 + 3600, S)
	)
	check("refresh: next day is NeedsRefresh", MissionMath.NeedsRefresh(state, t0 + 86400, S))

	local again, auto = MissionMath.Refresh(state, t0 + 7200, S, POOL, BY_ID, seq({ 0.5 }))
	check(
		"refresh: a current state comes back unchanged",
		#again.daily == 3 and #auto == 0 and again.daily[1].missionId == state.daily[1].missionId
	)
	check("refresh: input table is never mutated", again ~= state and again.daily ~= state.daily)

	-- Day 1: mission 1 finished (unclaimed), mission 2 claimed, mission 3 half done.
	state.daily[1].progress = state.daily[1].target
	state.daily[2].progress = state.daily[2].target
	state.daily[2].claimed = true
	state.daily[3].progress = 1
	local tuesday = t0 + 86400
	local day1, a1 = MissionMath.Refresh(state, tuesday, S, POOL, BY_ID, seq({ 0.3, 0.6, 0.9 }))
	check("reset: same week keeps the weekly list", #day1.weekly == 3 and day1.weekKey == week0)
	check(
		"reset: finished-unclaimed mission is carried",
		(function()
			for _, mission in day1.daily do
				if mission.missionId == state.daily[1].missionId and mission.period == day0 then
					return true
				end
			end
			return false
		end)()
	)
	check("reset: claimed and unfinished missions are replaced, 3 new ones drawn", #day1.daily == 4)
	check("reset: nothing to auto-claim after one reset", #a1 == 0)
	check(
		"reset: new ones belong to the new day",
		(function()
			local fresh = 0
			for _, mission in day1.daily do
				if mission.period == day0 + 1 then
					fresh += 1
				end
			end
			return fresh == 3
		end)()
	)

	-- Day 2: the carried one is still unclaimed -> auto-claim, then dropped.
	local wednesday = tuesday + 86400
	local day2, a2 = MissionMath.Refresh(day1, wednesday, S, POOL, BY_ID, seq({ 0.1, 0.2, 0.3 }))
	check(
		"second reset: the long-unclaimed mission is reported for payment",
		#a2 == 1 and a2[1].scope == "Daily" and a2[1].mission.missionId == state.daily[1].missionId
	)
	check(
		"second reset: it is dropped from the list",
		(function()
			for _, mission in day2.daily do
				if mission.period == day0 then
					return false
				end
			end
			return true
		end)()
	)
	check(
		"second reset: the reward id keeps the ORIGINAL period",
		MissionMath.RewardId("Daily", a2[1].mission) == `Mission:D{day0}:{state.daily[1].missionId}`
	)

	-- A player who was away for 10 days: nothing explodes, the list stays small.
	local far, aFar = MissionMath.Refresh(state, t0 + 10 * 86400, S, POOL, BY_ID, seq({ 0.4 }))
	check("away 10 days: list size stays bounded", #far.daily <= 4 and #far.weekly <= 4)
	check("away 10 days: week rolled too", far.weekKey == MissionMath.WeekKey(t0 + 10 * 86400, 7))
	check("away 10 days: only finished-unclaimed missions can be auto-claimed", #aFar == 0)

	-- Weekly reset on Monday
	local nextMonday = MONDAY_00_WIB + 7 * 86400 + 60
	state.weekly[1].progress = state.weekly[1].target
	local wk, wa = MissionMath.Refresh(state, nextMonday, S, POOL, BY_ID, seq({ 0.7 }))
	check("weekly reset: finished weekly mission is carried one week", (function()
		for _, mission in wk.weekly do
			if mission.missionId == state.weekly[1].missionId and mission.period == week0 then
				return true
			end
		end
		return false
	end)() and #wa == 0)

	-- A mission removed from the pool is dropped instead of crashing
	local ghost: MissionMath.State = {
		dayKey = day0,
		weekKey = week0,
		daily = {
			{ missionId = "GoneMission", progress = 5, target = 5, claimed = false, period = day0 },
		},
		weekly = {},
		rerollUsedDay = nil,
	}
	local cleaned, ghostAuto = MissionMath.Refresh(ghost, t0 + 86400, S, POOL, BY_ID, seq({ 0.5 }))
	check("unknown mission id is dropped on reset", #cleaned.daily == 3 and #ghostAuto == 0)

	-- period 0 (saved before the field existed) is treated as the state's own period
	local legacy: MissionMath.State = {
		dayKey = day0,
		weekKey = week0,
		daily = {
			{ missionId = "GatherWood", progress = 100, target = 100, claimed = false, period = 0 },
		},
		weekly = {},
		rerollUsedDay = nil,
	}
	local carried = MissionMath.Refresh(legacy, t0 + 86400, S, POOL, BY_ID, seq({ 0.5 }))
	check(
		"legacy period 0 is carried once with the old day as period",
		(function()
			for _, mission in carried.daily do
				if mission.missionId == "GatherWood" and mission.period == day0 then
					return true
				end
			end
			return false
		end)()
	)

	-- a clock that went backwards never wipes anything
	local past, pastAuto = MissionMath.Refresh(state, t0 - 5 * 86400, S, POOL, BY_ID, seq({ 0.5 }))
	check(
		"clock going backwards changes nothing",
		past.dayKey == state.dayKey and #past.daily == 3 and #pastAuto == 0
	)
end

-- Matching and progress
do
	local wood = BY_ID.GatherWood
	check(
		"match: kind and item",
		MissionMath.Matches(wood, { kind = "Gather", amount = 1, itemId = "Wood" })
	)
	check(
		"match: wrong item",
		not MissionMath.Matches(wood, { kind = "Gather", amount = 1, itemId = "Stone" })
	)
	check(
		"match: wrong kind",
		not MissionMath.Matches(wood, { kind = "Piece", amount = 1, itemId = "Wood" })
	)
	check(
		"match: any-resource mission takes every item",
		MissionMath.Matches(BY_ID.WeekGather, { kind = "Gather", amount = 2, itemId = "Fiber" })
	)
	check(
		"match: monster filter",
		MissionMath.Matches(
			BY_ID.HuntStalkers,
			{ kind = "Monster", amount = 1, defId = "NightStalker" }
		)
	)
	check(
		"match: other monster does not count",
		not MissionMath.Matches(
			BY_ID.HuntStalkers,
			{ kind = "Monster", amount = 1, defId = "WildBoar" }
		)
	)

	local m = MissionMath.NewMission(wood, 5)
	check("advance: adds", MissionMath.Advance(m, wood, 30) == 30)
	m.progress = 90
	check("advance: clamps at the target", MissionMath.Advance(m, wood, 50) == 100)
	check(
		"advance: ignores zero, negative and NaN",
		MissionMath.Advance(m, wood, 0) == 90
			and MissionMath.Advance(m, wood, -5) == 90
			and MissionMath.Advance(m, wood, 0 / 0) == 90
	)
	check(
		"advance: floors fractions",
		MissionMath.Advance(MissionMath.NewMission(wood, 5), wood, 2.9) == 2
	)
	local nights = BY_ID.Survive3
	local nm = MissionMath.NewMission(nights, 5)
	check("advance: Max mode sets the value", MissionMath.Advance(nm, nights, 2) == 2)
	nm.progress = 2
	check("advance: Max mode never goes down", MissionMath.Advance(nm, nights, 1) == 2)
	check("advance: Max mode clamps", MissionMath.Advance(nm, nights, 9) == 3)

	local limited = BY_ID.WeekStalkers
	check("session limit: first kills count", MissionMath.SessionAllowance(limited, 0, 5) == 5)
	check(
		"session limit: clipped to what is left",
		MissionMath.SessionAllowance(limited, 6, 5) == 2
	)
	check("session limit: nothing left", MissionMath.SessionAllowance(limited, 8, 1) == 0)
	check(
		"session limit: over-used never negative",
		MissionMath.SessionAllowance(limited, 20, 1) == 0
	)
	check(
		"session limit: no limit means no clipping",
		MissionMath.SessionAllowance(wood, 9999, 7) == 7
	)
	check(
		"session limit: Max missions are not limited",
		MissionMath.SessionAllowance(nights, 99, 3) == 3
	)
end

-- Reroll
do
	local day = 50
	local list = {
		MissionMath.NewMission(BY_ID.GatherWood, day),
		MissionMath.NewMission(BY_ID.SurviveNight, day),
		MissionMath.NewMission(BY_ID.WinAny, day),
	}
	local pick = MissionMath.RerollPick(POOL, BY_ID, list, list[1], day, S, seq({ 0.0, 0.5, 0.99 }))
	check(
		"reroll: same difficulty, a different mission",
		pick ~= nil and pick.Difficulty == "Easy" and pick.Id ~= "GatherWood"
	)
	local all = true
	for step = 0, 49 do
		local r = step / 50
		local result = MissionMath.RerollPick(POOL, BY_ID, list, list[2], day, S, function()
			return r
		end)
		if not result or result.Difficulty ~= "Medium" or result.Id == "SurviveNight" then
			all = false
		end
	end
	check("reroll: every roll gives a legal Medium replacement", all)

	-- PvP cap: swapping a Medium while another PvP mission is already present can not add a second PvP mission
	local withPvp = {
		MissionMath.NewMission(BY_ID.GatherWood, day),
		MissionMath.NewMission(BY_ID.DefeatOne, day),
		MissionMath.NewMission(BY_ID.WinAny, day),
	}
	local noPvp = true
	for step = 0, 49 do
		local r = step / 50
		local result = MissionMath.RerollPick(POOL, BY_ID, withPvp, withPvp[3], day, S, function()
			return r
		end)
		if result and result.Pvp == true then
			noPvp = false
		end
	end
	check("reroll: never creates a second PvP mission", noPvp)

	-- a Hard PvP mission added to the pool must not be offered while a PvP mission is already on the list
	local hardPvp = table.clone(BY_ID.WinAny)
	hardPvp.Id = "HardDuel"
	hardPvp.Pvp = true
	local widePool: { MissionMath.Def } = table.clone(POOL)
	table.insert(widePool, hardPvp)
	local wideById: { [string]: MissionMath.Def } = table.clone(BY_ID)
	wideById.HardDuel = hardPvp
	local offered = false
	for step = 0, 49 do
		local r = step / 50
		local result = MissionMath.RerollPick(
			widePool,
			wideById,
			withPvp,
			withPvp[3],
			day,
			S,
			function()
				return r
			end
		)
		if result and result.Id == "HardDuel" then
			offered = true
		end
	end
	check("reroll: a second PvP mission is not offered across difficulties", not offered)
	check(
		"reroll: unknown mission gives nil",
		MissionMath.RerollPick(
			POOL,
			BY_ID,
			list,
			{ missionId = "Nope", progress = 0, target = 1, claimed = false, period = day },
			day,
			S,
			seq({ 0 })
		) == nil
	)

	local onlyTwo: { MissionMath.Def } = { BY_ID.GatherWood, BY_ID.GatherStone }
	local twoList = {
		MissionMath.NewMission(BY_ID.GatherWood, day),
		MissionMath.NewMission(BY_ID.GatherStone, day),
	}
	check(
		"reroll: no spare mission gives nil",
		MissionMath.RerollPick(onlyTwo, BY_ID, twoList, twoList[1], day, S, seq({ 0 })) == nil
	)
end

print(`{passed} passed, {failed} failed`)
if failed > 0 then
	error("tests failed")
end
