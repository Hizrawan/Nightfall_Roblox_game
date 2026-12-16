--!strict
-- LiveOpsMath + LiveOpsConfig tests (L11). Pure logic, no Roblox APIs. Run from the project root:
--   lune run tests/liveops_math
-- Covers: WIB date conversion (checked against known epochs, leap day, bad dates), weekday / day rollover at 00:00 WIB,
-- event validation, dated + recurring windows, "largest event wins, never stacks", the multiplier ceiling, Sanitize of an
-- untrusted record (bad numbers, unknown tunables, duplicate ids, event cap), the shipped config, and the metric helpers.

local GameConfig = require("../src/shared/GameConfig")
local LiveOpsConfig = require("../src/shared/LiveOpsConfig")
local LiveOpsMath = require("../src/shared/LiveOpsMath")

local passed, failed = 0, 0
local function check(name: string, condition: boolean)
	if condition then
		passed += 1
	else
		failed += 1
		print("FAIL: " .. name)
	end
end

local RULES: LiveOpsMath.Rules = {
	Kinds = LiveOpsConfig.Kinds,
	MultiplierSources = LiveOpsConfig.MultiplierSources,
	Tunables = LiveOpsConfig.Tunables,
	MaxMultiplier = GameConfig.LiveOps.MaxMultiplier,
	MaxEvents = GameConfig.LiveOps.MaxEvents,
}

-- Reference values computed independently with Python (datetime, UTC+7).
local SAT_00 = 1797613200 -- 2026-12-19 00:00 WIB, Saturday
local SUN_2359 = 1797785940 -- 2026-12-20 23:59 WIB, Sunday
local MON_00 = 1797786000 -- 2026-12-21 00:00 WIB, Monday

-- Dates -----------------------------------------------------------------------------------------------------------
check("Sat 00:00 WIB epoch", LiveOpsMath.WibToEpoch({ 2026, 12, 19, 0, 0 }) == SAT_00)
check("Sun 23:59 WIB epoch", LiveOpsMath.WibToEpoch({ 2026, 12, 20, 23, 59 }) == SUN_2359)
check("Mon 00:00 WIB epoch", LiveOpsMath.WibToEpoch({ 2026, 12, 21, 0, 0 }) == MON_00)
check("leap day", LiveOpsMath.WibToEpoch({ 2024, 2, 29, 12, 0 }) == 1709182800)
check("Feb 29 of a non-leap year is invalid", LiveOpsMath.WibToEpoch({ 2026, 2, 29, 0, 0 }) == nil)
check("month 13 invalid", LiveOpsMath.WibToEpoch({ 2026, 13, 1, 0, 0 }) == nil)
check("hour 24 invalid", LiveOpsMath.WibToEpoch({ 2026, 1, 1, 24, 0 }) == nil)
check("fraction invalid", LiveOpsMath.WibToEpoch({ 2026, 1, 1.5, 0, 0 }) == nil)
check("nan invalid", LiveOpsMath.WibToEpoch({ 2026, 1, 0 / 0, 0, 0 }) == nil)
check("short table invalid", LiveOpsMath.WibToEpoch({ 2026, 1, 1 }) == nil)
check("non-table invalid", LiveOpsMath.WibToEpoch("2026-01-01") == nil)

check("weekday Saturday", LiveOpsMath.WibWeekday(SAT_00) == 6)
check("weekday Sunday 23:59", LiveOpsMath.WibWeekday(SUN_2359) == 7)
check("weekday Monday 00:00", LiveOpsMath.WibWeekday(MON_00) == 1)
check("one second before midnight is still Friday", LiveOpsMath.WibWeekday(SAT_00 - 1) == 5)
check("epoch 0 is a Thursday", LiveOpsMath.WibWeekday(0) == 4)
check(
	"WibDay changes at 00:00 WIB",
	LiveOpsMath.WibDay(SAT_00) == LiveOpsMath.WibDay(SAT_00 - 1) + 1
)

-- Validation ------------------------------------------------------------------------------------------------------
local function event(overrides: any?): any
	local e: any = {
		Id = "TestEvent",
		Kind = "XpMultiplier",
		Multiplier = 2,
		Sources = { "XpNight", "XpMonster" },
		Window = { Weekdays = { 6, 7 } },
	}
	for key, value in overrides or {} do
		e[key] = value
	end
	return e
end

check("valid recurring event", #LiveOpsMath.ValidateEvent(event(), RULES) == 0)
check(
	"valid dated event",
	#LiveOpsMath.ValidateEvent(
			event({ Window = { Start = { 2026, 12, 24, 0, 0 }, End = { 2026, 12, 26, 0, 0 } } }),
			RULES
		) == 0
)
check("not a table", #LiveOpsMath.ValidateEvent(nil, RULES) > 0)
check("empty id", #LiveOpsMath.ValidateEvent(event({ Id = "" }), RULES) > 0)
check("id too long", #LiveOpsMath.ValidateEvent(event({ Id = string.rep("x", 65) }), RULES) > 0)
check("unknown kind", #LiveOpsMath.ValidateEvent(event({ Kind = "Jackpot" }), RULES) > 0)
check("multiplier below 1", #LiveOpsMath.ValidateEvent(event({ Multiplier = 0.5 }), RULES) > 0)
check(
	"multiplier above the ceiling",
	#LiveOpsMath.ValidateEvent(event({ Multiplier = 50 }), RULES) > 0
)
check("multiplier nan", #LiveOpsMath.ValidateEvent(event({ Multiplier = 0 / 0 }), RULES) > 0)
check("multiplier inf", #LiveOpsMath.ValidateEvent(event({ Multiplier = math.huge }), RULES) > 0)
check("no sources", #LiveOpsMath.ValidateEvent(event({ Sources = {} }), RULES) > 0)
check(
	"mission source not allowed",
	#LiveOpsMath.ValidateEvent(event({ Sources = { "Mission" } }), RULES) > 0
)
check(
	"admin source not allowed",
	#LiveOpsMath.ValidateEvent(event({ Sources = { "Admin" } }), RULES) > 0
)
check("no window", #LiveOpsMath.ValidateEvent(event({ Window = false }), RULES) > 0)
check("weekday 8", #LiveOpsMath.ValidateEvent(event({ Window = { Weekdays = { 8 } } }), RULES) > 0)
check(
	"empty weekdays",
	#LiveOpsMath.ValidateEvent(event({ Window = { Weekdays = {} } }), RULES) > 0
)
check(
	"end before start",
	#LiveOpsMath.ValidateEvent(
			event({ Window = { Start = { 2026, 12, 26, 0, 0 }, End = { 2026, 12, 24, 0, 0 } } }),
			RULES
		) > 0
)
check(
	"end equals start",
	#LiveOpsMath.ValidateEvent(
			event({ Window = { Start = { 2026, 12, 24, 0, 0 }, End = { 2026, 12, 24, 0, 0 } } }),
			RULES
		) > 0
)
check("no start/end", #LiveOpsMath.ValidateEvent(event({ Window = {} }), RULES) > 0)

-- Windows and multipliers -----------------------------------------------------------------------------------------
local weekend = event({ Id = "Weekend" })
check("weekend active Saturday 00:00", LiveOpsMath.IsActive(weekend, SAT_00))
check("weekend active Sunday 23:59", LiveOpsMath.IsActive(weekend, SUN_2359))
check("weekend ends Monday 00:00", not LiveOpsMath.IsActive(weekend, MON_00))
check("weekend not active Friday 23:59", not LiveOpsMath.IsActive(weekend, SAT_00 - 1))

local dated = event({
	Id = "Xmas",
	Window = { Start = { 2026, 12, 24, 0, 0 }, End = { 2026, 12, 26, 0, 0 } },
})
local XMAS = 1798045200
check("dated window starts inclusive", LiveOpsMath.IsActive(dated, XMAS))
check("dated window not before", not LiveOpsMath.IsActive(dated, XMAS - 1))
check("dated window ends exclusive", not LiveOpsMath.IsActive(dated, 1798218000))
check("dated window last second", LiveOpsMath.IsActive(dated, 1798218000 - 1))

check("no events = x1", LiveOpsMath.Multiplier({}, "Xp", "XpNight", SAT_00, RULES) == 1)
check("matching source", LiveOpsMath.Multiplier({ weekend }, "Xp", "XpNight", SAT_00, RULES) == 2)
check(
	"other source unaffected",
	LiveOpsMath.Multiplier({ weekend }, "Xp", "XpCraft", SAT_00, RULES) == 1
)
check(
	"Mission is never multiplied",
	LiveOpsMath.Multiplier({ weekend }, "Xp", "Mission", SAT_00, RULES) == 1
)
check(
	"other resource unaffected",
	LiveOpsMath.Multiplier({ weekend }, "Coins", "XpNight", SAT_00, RULES) == 1
)
check(
	"outside window = x1",
	LiveOpsMath.Multiplier({ weekend }, "Xp", "XpNight", MON_00, RULES) == 1
)
local triple = event({ Id = "Triple", Multiplier = 3 })
check(
	"largest wins",
	LiveOpsMath.Multiplier({ weekend, triple }, "Xp", "XpNight", SAT_00, RULES) == 3
)
check(
	"largest wins whatever the order",
	LiveOpsMath.Multiplier({ triple, weekend }, "Xp", "XpNight", SAT_00, RULES) == 3
)
check(
	"events do not stack",
	LiveOpsMath.Multiplier({ weekend, weekend }, "Xp", "XpNight", SAT_00, RULES) == 2
)
local tooBig = event({ Id = "Big", Multiplier = 99 })
check(
	"ceiling applies even to a bad event",
	LiveOpsMath.Multiplier({ tooBig }, "Xp", "XpNight", SAT_00, RULES) == 3
)
local coin =
	event({ Id = "Coin", Kind = "CoinMultiplier", Multiplier = 1.5, Sources = { "SessionEnd" } })
check("coin event", LiveOpsMath.Multiplier({ coin }, "Coins", "SessionEnd", SAT_00, RULES) == 1.5)

check("Scale doubles", LiveOpsMath.Scale(40, 2) == 80)
check("Scale floors", LiveOpsMath.Scale(5, 1.5) == 7)
check("Scale x1 unchanged", LiveOpsMath.Scale(40, 1) == 40)
check("Scale of 0 stays 0", LiveOpsMath.Scale(0, 3) == 0)
check("Scale never lowers", LiveOpsMath.Scale(40, 0.5) == 40)

-- Sanitize --------------------------------------------------------------------------------------------------------
do
	local clean = LiveOpsMath.Sanitize(nil, RULES, {})
	check(
		"nil record -> empty",
		next(clean.overrides) == nil and #clean.events == 0 and #clean.rejected == 0
	)
	check("garbage record -> empty", #LiveOpsMath.Sanitize("x", RULES, {}).events == 0)

	local ok = LiveOpsMath.Sanitize({
		overrides = { ["Rewards.SessionEndCoins"] = 80, ["Tutorial.RewardCoins"] = 150 },
		events = { event({ Id = "A" }), event({ Id = "B", Multiplier = 3 }) },
	}, RULES, {})
	check(
		"valid overrides kept",
		ok.overrides["Rewards.SessionEndCoins"] == 80
			and ok.overrides["Tutorial.RewardCoins"] == 150
	)
	check("valid events kept", #ok.events == 2 and #ok.rejected == 0)

	local bad = LiveOpsMath.Sanitize({
		overrides = {
			["Rewards.SessionEndCoins"] = 99999, -- out of range
			["Rewards.MaxSingleGrant"] = 1, -- not whitelisted
			["Tutorial.RewardCoins"] = 12.5, -- not an integer
			["Rewards.SessionCapXp"] = 0 / 0, -- nan
			["Rewards.SessionCapCoins"] = "900", -- wrong type
			[5] = 1, -- non-string key
		},
		events = {
			event({ Id = "Good" }),
			event({ Id = "Good" }), -- duplicate
			event({ Id = "Weekend" }), -- clashes with a built-in id
			event({ Id = "Bad", Multiplier = 10 }),
			"nope",
		},
	}, RULES, { Weekend = true })
	check("bad overrides all dropped", next(bad.overrides) == nil)
	check("only the good event survives", #bad.events == 1 and bad.events[1].Id == "Good")
	check("every problem is reported", #bad.rejected == 6 + 4)

	local mixed = LiveOpsMath.Sanitize({
		overrides = { ["Rewards.SessionEndCoins"] = 80, ["Nope.Thing"] = 1 },
	}, RULES, {})
	check(
		"one bad override does not block the good one",
		mixed.overrides["Rewards.SessionEndCoins"] == 80
	)

	local many = {}
	for index = 1, RULES.MaxEvents + 5 do
		table.insert(many, event({ Id = "E" .. index }))
	end
	local capped = LiveOpsMath.Sanitize({ events = many }, RULES, {})
	check("event count is capped", #capped.events == RULES.MaxEvents and #capped.rejected == 1)
end

-- Shipped config ---------------------------------------------------------------------------------------------------
do
	local seen: { [string]: boolean } = {}
	for _, e in LiveOpsConfig.Events do
		check("shipped event valid: " .. e.Id, #LiveOpsMath.ValidateEvent(e, RULES) == 0)
		check("shipped event id unique: " .. e.Id, not seen[e.Id])
		seen[e.Id] = true
	end
	local weekendEvent = LiveOpsConfig.Events[1]
	check(
		"built-in weekend double XP exists",
		weekendEvent ~= nil
			and weekendEvent.Id == "WeekendDoubleXp"
			and weekendEvent.Multiplier == 2
	)
	for path, tunable in LiveOpsConfig.Tunables do
		local group, key = string.match(path, "^([%w_]+)%.([%w_]+)$")
		local current = if group then (GameConfig :: any)[group][key] else nil
		check("tunable exists in GameConfig: " .. path, type(current) == "number")
		check("tunable range is sane: " .. path, tunable.Min <= tunable.Max)
		check(
			"shipped value inside range: " .. path,
			type(current) == "number" and current >= tunable.Min and current <= tunable.Max
		)
	end
	for source in LiveOpsConfig.MultiplierSources do
		local entry = GameConfig.Rewards.Sources[source]
		check("multiplier source is a real reward source: " .. source, entry ~= nil)
		check(
			"multiplier source is capped income: " .. source,
			entry ~= nil and entry.Capped == true
		)
	end
	check(
		"Tutorial.RewardCoins stays below the single-grant limit",
		LiveOpsConfig.Tunables["Tutorial.RewardCoins"].Max <= GameConfig.Rewards.MaxSingleGrant
	)
	check(
		"a multiplied grant stays below the sanity limit",
		GameConfig.Rewards.SessionEndCoins * GameConfig.LiveOps.MaxMultiplier
			<= GameConfig.Rewards.MaxSingleGrant
	)
end

-- Metrics helpers --------------------------------------------------------------------------------------------------
do
	local first = LiveOpsMath.WibToEpoch({ 2026, 12, 10, 23, 30 }) :: number
	local nextDayEarly = LiveOpsMath.WibToEpoch({ 2026, 12, 11, 0, 5 }) :: number
	check("same day = 0", LiveOpsMath.DayIndex(first, first + 60) == 0)
	check(
		"35 minutes later but past midnight = day 1",
		LiveOpsMath.DayIndex(first, nextDayEarly) == 1
	)
	check("seven days later", LiveOpsMath.DayIndex(first, first + 7 * 86400) == 7)
	check("unknown first visit", LiveOpsMath.DayIndex(0, first) == nil)
	check("clock before first visit", LiveOpsMath.DayIndex(first, first - 5) == nil)
	check("label new", LiveOpsMath.RetentionLabel(0) == "new")
	check("label d1", LiveOpsMath.RetentionLabel(1) == "d1")
	check("label d7", LiveOpsMath.RetentionLabel(7) == "d7")
	check(
		"label other",
		LiveOpsMath.RetentionLabel(3) == "other" and LiveOpsMath.RetentionLabel(8) == "other"
	)
	check("label unknown", LiveOpsMath.RetentionLabel(nil) == "unknown")

	local edges = { 5, 10, 20 }
	check("bucket 1", LiveOpsMath.LevelBucket(1, edges) == "1-4")
	check("bucket edge 5", LiveOpsMath.LevelBucket(5, edges) == "5-9")
	check("bucket 19", LiveOpsMath.LevelBucket(19, edges) == "10-19")
	check(
		"bucket open end",
		LiveOpsMath.LevelBucket(20, edges) == "20+" and LiveOpsMath.LevelBucket(99, edges) == "20+"
	)

	local tally: { [string]: number } = {}
	LiveOpsMath.Tally(tally, "A", 2)
	LiveOpsMath.Tally(tally, "A", 3)
	LiveOpsMath.Tally(tally, "B", 1)
	check("tally adds", tally.A == 5 and tally.B == 1)
end

print(`liveops_math: {passed} passed, {failed} failed`)
if failed > 0 then
	require("@lune/process").exit(1)
end
