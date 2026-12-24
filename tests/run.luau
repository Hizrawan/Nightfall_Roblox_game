--!strict
-- Pure-logic tests (M18). No Roblox APIs: run outside Studio with Lune from the project root:
--   lune run tests/run
-- Add a test with `check(name, condition)`. Exit code 1 on any failure.

local MonsterMath = require("../src/shared/MonsterMath")
local SurvivalMath = require("../src/shared/SurvivalMath")
local CombatMath = require("../src/shared/CombatMath")
local ProgressionData = require("../src/shared/ProgressionData")
local RewardMath = require("../src/shared/RewardMath")
local LobbyPick = require("../src/shared/LobbyPick")
local LootMath = require("../src/shared/LootMath")
local ResourceConfig = require("../src/shared/ResourceConfig")

local passed, failed = 0, 0
local function check(name: string, condition: boolean)
	if condition then
		passed += 1
	else
		failed += 1
		print("FAIL: " .. name)
	end
end

-- ResourceConfig: a better tool is faster, never slower
for nodeType, hits in { Tree = { 8, 4, 2 }, Rock = { 10, 5, 3 } } do
	for tier, expected in hits do
		check(
			`{nodeType} takes {expected} hits at tier {tier}`,
			ResourceConfig.HitsFor(nodeType, tier) == expected
		)
	end
end
for nodeType, spec in ResourceConfig.Nodes do
	check(`{nodeType} gives something`, spec.Yield >= 1 and spec.BreakSeconds > 0)
end

-- MonsterMath
check("day has no hostiles", MonsterMath.HostileFraction("Day", 0.5, 0.4) == 0)
check(
	"prep ramps",
	math.abs(MonsterMath.HostileFraction("NightPreparation", 0.5, 0.4) - 0.2) < 1e-9
)
check("raid is full", MonsterMath.HostileFraction("RaidActive", 0, 0.4) == 1)
check("ending fades", math.abs(MonsterMath.HostileFraction("NightEnding", 0.25, 0.4) - 0.75) < 1e-9)
check("no players no hostiles", MonsterMath.HostileTarget(1, 0, 1, 2, 0.1, 30) == 0)
check("budget caps hostiles", MonsterMath.HostileTarget(1, 50, 1, 2, 0.1, 30) == 30)
check("night 1 has no growth", MonsterMath.HostileTarget(1, 2, 1, 2, 0.5, 30) == 4)
check("night 3 grows", MonsterMath.HostileTarget(1, 2, 3, 2, 0.5, 30) == 8)
-- Wildlife stays through the night (thinned out), and only shelters once Night Ending starts.
check("animals thin out at night", MonsterMath.AnimalTarget("RaidActive", 4, 2, 1, 12) == 2)
check("animals half during prep", MonsterMath.AnimalTarget("NightPreparation", 4, 2, 1, 12) == 3)
check("animals shelter at night ending", MonsterMath.AnimalTarget("NightEnding", 4, 2, 1, 12) == 0)
check("animals capped", MonsterMath.AnimalTarget("Day", 20, 2, 1, 12) == 12)
check("threat pulls target", MonsterMath.TargetScore(30, 10, 2) < MonsterMath.TargetScore(20, 0, 2))
check("weighted all zero", MonsterMath.PickWeighted({ 0, 0 }, 0.5) == nil)
check("weighted first", MonsterMath.PickWeighted({ 1, 3 }, 0.1) == 1)
check("weighted second", MonsterMath.PickWeighted({ 1, 3 }, 0.9) == 2)
check("weighted roll 1 stays in range", MonsterMath.PickWeighted({ 1, 3 }, 1) == 2)
check("weighted skips trailing zero", MonsterMath.PickWeighted({ 1, 0 }, 1) == 1)
local two = { "A", "B" }
do
	local function due(plan: MonsterMath.BossPlan, night: number)
		return MonsterMath.BossDue(plan, night, two)
	end
	local plan = MonsterMath.NewBossPlan(2, 4)
	check("boss: none before the first boss night", due(plan, 0) == nil and due(plan, 1) == nil)
	check("boss: the first comes on night 2", due(plan, 2) == "A")
	check("boss: a missed boss night is made up", due(plan, 3) == "A")
	MonsterMath.BossAppeared(plan, "A", 2)
	check("boss: once per night", due(plan, 2) == nil)
	MonsterMath.BossLeft(plan, 250.7)
	check(
		"boss: a survivor waits for the next boss night",
		due(plan, 3) == nil and due(plan, 5) == nil
	)
	check("boss: a survivor returns, wounded", due(plan, 6) == "A" and plan.hp == 250)
	MonsterMath.BossAppeared(plan, "A", 6)
	MonsterMath.BossKilled(plan)
	check("boss: a kill forgets the wounds", plan.hp == nil and plan.kills == 1)
	check("boss: pause after a kill", due(plan, 7) == nil and due(plan, 9) == nil)
	check("boss: then the next kind", due(plan, 10) == "B")
	MonsterMath.BossAppeared(plan, "B", 10)
	MonsterMath.BossKilled(plan)
	check("boss: roster wraps", due(plan, 14) == "A")
	MonsterMath.BossLeft(plan, 10)
	check("boss: leaving after a kill changes nothing", plan.hp == nil)
	check("boss: first night 0 is off", due(MonsterMath.NewBossPlan(0, 4), 400) == nil)
	check("boss: empty roster", MonsterMath.BossDue(MonsterMath.NewBossPlan(2, 4), 2, {}) == nil)
	check("boss hp: the first has the normal HP", MonsterMath.BossHealth(1500, 0.5, 0) == 1500)
	check(
		"boss hp: every kill makes the next stronger",
		MonsterMath.BossHealth(1500, 0.5, 2) == 3000
	)
end
check("mix: tie broken by roll", MonsterMath.PickMix({ 1, 1 }, { 0, 0 }, 0.9) == 2)
check("mix: fills the missing kind", MonsterMath.PickMix({ 1, 1 }, { 1, 0 }, 0) == 2)
check("mix: weight decides the share", MonsterMath.PickMix({ 3, 1 }, { 1, 0 }, 0.9) == 1)
check("mix: zero weight never picked", MonsterMath.PickMix({ 0, 1 }, { 0, 9 }, 0) == 2)
check("mix: all zero", MonsterMath.PickMix({ 0, 0 }, {}, 0) == nil)
check("solo mode: night 1 is normal strength", MonsterMath.NightPower(1, 0.15, 2.5) == 1)
check("solo mode: night 3 is stronger", math.abs(MonsterMath.NightPower(3, 0.15, 2.5) - 1.3) < 1e-9)
check("solo mode: the strength has a ceiling", MonsterMath.NightPower(99, 0.15, 2.5) == 2.5)
check("flat distance", MonsterMath.FlatDistance(0, 0, 3, 4) == 5)

-- SurvivalMath
check("decay", math.abs(SurvivalMath.Decay(10, 30, 15) - 8) < 1e-9)
check("decay floors at 0", SurvivalMath.Decay(1, 1000, 1) == 0)
check("regen needs both above", SurvivalMath.CanRegen(80, 100, 80, 100, 0.5))
check("regen blocked by thirst", not SurvivalMath.CanRegen(80, 100, 50, 100, 0.5))

-- CombatMath
check("arc straight ahead", CombatMath.InArc(0, 1, 0, 5, 90))
check("arc behind", not CombatMath.InArc(0, 1, 0, -5, 90))
check("arc edge outside", not CombatMath.InArc(0, 1, 5, 4, 60))
check("arc point blank always hits", CombatMath.InArc(0, 1, 0, -1, 10))
check("arc zero look vector", not CombatMath.InArc(0, 0, 0, 5, 90))
check("combo first hit is 1", CombatMath.NextCombo(0, 0, 10, 1.05, 3) == 1)
check("combo chains inside window", CombatMath.NextCombo(1, 10, 10.8, 1.05, 3) == 2)
check("combo wraps after finisher", CombatMath.NextCombo(3, 11, 11.5, 1.05, 3) == 1)
check("combo restarts after window", CombatMath.NextCombo(2, 10, 11.2, 1.05, 3) == 1)
check("combo rejects invalid step", CombatMath.NextCombo(9, 10, 10.2, 1.05, 3) == 1)
check("combo single step wraps", CombatMath.NextCombo(1, 10, 10.2, 1.05, 1) == 1)
check("draw charge zero at start", CombatMath.DrawCharge(0, 0.75) == 0)
check("draw charge half", math.abs(CombatMath.DrawCharge(0.375, 0.75) - 0.5) < 1e-6)
check("draw charge clamps at full", CombatMath.DrawCharge(5, 0.75) == 1)
check("draw charge NaN is zero", CombatMath.DrawCharge(0 / 0, 0.75) == 0)
check(
	"bow damage multiplier min",
	math.abs(CombatMath.BowDamageMultiplier(0, 0.55, 1.35) - 0.55) < 1e-6
)
check(
	"bow damage multiplier max",
	math.abs(CombatMath.BowDamageMultiplier(1, 0.55, 1.35) - 1.35) < 1e-6
)
check("bow speed linear", math.abs(CombatMath.BowSpeed(0.5, 78, 145) - 111.5) < 1e-6)
do
	local x0, y0 = CombatMath.BowSpread(0, 0.5, 0.5, 0.6, 5.5)
	check("bow spread centre is zero", x0 == 0 and y0 == 0)
	local _, maxY = CombatMath.BowSpread(0, 0.5, 1, 0.6, 5.5)
	local _, tightY = CombatMath.BowSpread(1, 0.5, 1, 0.6, 5.5)
	check("bow spread wide at zero charge", math.abs(maxY - math.rad(5.5)) < 1e-6)
	check("bow spread tight at full charge", math.abs(tightY - math.rad(0.6)) < 1e-6)
end

-- ProgressionData (L1)
do
	local default = ProgressionData.Default()
	check("progression default is valid", ProgressionData.IsValid(default))
	check("progression default starts at level 1", default.level == 1 and default.coins == 0)
	check("progression nil migrates to default", ProgressionData.Migrate(nil).level == 1)
	check("progression default has no first-visit stamp", default.firstSeenAt == 0)
	check(
		"firstSeenAt survives Migrate",
		ProgressionData.Migrate({ firstSeenAt = 1797613200 }).firstSeenAt == 1797613200
	)
	check(
		"old records (no firstSeenAt) migrate to 0",
		ProgressionData.Migrate({ level = 3 }).firstSeenAt == 0
	)
	check(
		"garbled firstSeenAt migrates to 0",
		ProgressionData.Migrate({ firstSeenAt = "x" }).firstSeenAt == 0
			and ProgressionData.Migrate({ firstSeenAt = -5 }).firstSeenAt == 0
	)
	check(
		"firstSeenAt is not sent to the client",
		ProgressionData.ClientView(default).firstSeenAt == nil
	)
	check(
		"progression default has no daily reward claim",
		default.dailyReward.lastClaimDay == 0
			and default.dailyReward.streak == 0
			and default.dailyReward.lastClaimAt == 0
	)
	check(
		"old records (no dailyReward) migrate to never claimed",
		ProgressionData.Migrate({ level = 3 }).dailyReward.streak == 0
	)
	local dailyMigrated = ProgressionData.Migrate({
		dailyReward = { lastClaimDay = 20801, streak = 3, lastClaimAt = 123.9, extra = "x" },
	})
	check(
		"dailyReward survives Migrate",
		dailyMigrated.dailyReward.lastClaimDay == 20801
			and dailyMigrated.dailyReward.streak == 3
			and dailyMigrated.dailyReward.lastClaimAt == 123
	)
	check("dailyReward drops unknown fields", (dailyMigrated.dailyReward :: any).extra == nil)
	local dailyBad = ProgressionData.Migrate({
		dailyReward = { lastClaimDay = -5, streak = 0 / 0, lastClaimAt = "soon" },
	})
	check(
		"garbled dailyReward migrates to 0",
		dailyBad.dailyReward.lastClaimDay == 0
			and dailyBad.dailyReward.streak == 0
			and dailyBad.dailyReward.lastClaimAt == 0
	)
	check("progression string migrates to default", ProgressionData.Migrate("junk").coins == 0)

	local dirty = ProgressionData.Migrate({
		schemaVersion = 0,
		level = 0,
		xp = -50,
		coins = 12.7,
		seasonId = "x",
		tutorialDone = "yes",
		achievements = { Veteran = 100, [""] = 5, Bad = "no", Nan = 0 / 0 },
		appliedRewardIds = 7,
		dailyReward = { lastClaimDay = -3, streak = 2.9, lastClaimAt = "never" },
		missions = {
			dayKey = 20000,
			daily = {
				{ missionId = "WoodEasy", progress = 3.9, target = 0, claimed = 1 },
				{ progress = 1 },
			},
			weekly = "oops",
		},
	})
	check("migrate clamps level to 1", dirty.level == 1)
	check("migrate clamps negative xp", dirty.xp == 0)
	check("migrate floors coins", dirty.coins == 12)
	check("migrate resets bad seasonId", dirty.seasonId == 0)
	check("migrate needs real true for tutorialDone", dirty.tutorialDone == false)
	check("migrate keeps good achievement", dirty.achievements.Veteran == 100)
	check(
		"migrate drops bad achievements",
		dirty.achievements.Bad == nil and dirty.achievements.Nan == nil
	)
	check("migrate resets non-table reward ids", next(dirty.appliedRewardIds) == nil)
	check(
		"migrate cleans dailyReward fields",
		dirty.dailyReward.lastClaimDay == 0
			and dirty.dailyReward.streak == 2
			and dirty.dailyReward.lastClaimAt == 0
	)
	check("migrate keeps dayKey", dirty.missions.dayKey == 20000)
	check("migrate keeps only valid missions", #dirty.missions.daily == 1)
	check("migrate floors mission progress", dirty.missions.daily[1].progress == 3)
	check("migrate raises mission target to 1", dirty.missions.daily[1].target == 1)
	check("migrate needs real true for claimed", dirty.missions.daily[1].claimed == false)
	check("migrate resets non-table weekly", #dirty.missions.weekly == 0)
	check("migrated data is valid", ProgressionData.IsValid(dirty))

	local good = ProgressionData.Default()
	good.coins = 250
	good.level = 7
	good.achievements.Veteran = 55
	check("migrate keeps clean data", ProgressionData.Migrate(good).coins == 250)
	check("migrate keeps clean level", ProgressionData.Migrate(good).level == 7)

	-- Clone is deep.
	local copy = ProgressionData.Clone(good)
	copy.achievements.Veteran = 1
	copy.missions.daily = {}
	check("clone does not share tables", good.achievements.Veteran == 55)

	-- IsValid rejects what a buggy Mutate could produce.
	local bad = ProgressionData.Clone(good)
	bad.coins = -1
	check("invalid negative coins", not ProgressionData.IsValid(bad))
	bad.coins = 1.5
	check("invalid fractional coins", not ProgressionData.IsValid(bad))
	bad.coins = 0 / 0
	check("invalid NaN coins", not ProgressionData.IsValid(bad))
	bad.coins = 5
	bad.level = 0
	check("invalid level 0", not ProgressionData.IsValid(bad))
	local badDaily = ProgressionData.Clone(good)
	badDaily.dailyReward.streak = -1
	check("invalid negative daily streak", not ProgressionData.IsValid(badDaily))
	check("invalid non-table", not ProgressionData.IsValid(nil))

	-- Encode keeps unknown fields, replaces known ones, sets and clears the lock.
	local old = { futureField = "keep", coins = 999, lock = { serverId = "A", at = 1 } }
	local lock = ProgressionData.NewLock("B", 500)
	local record = ProgressionData.Encode(old, good, lock, 500)
	check("encode keeps unknown fields", record.futureField == "keep")
	check("encode overwrites known fields", record.coins == 250)
	check("encode sets lock", record.lock.serverId == "B" and record.lock.at == 500)
	check("encode stamps schema and time", record.schemaVersion == 1 and record.savedAt == 500)
	check("encode does not touch the old table", old.coins == 999 and old.lock.serverId == "A")
	check("encode releases the lock", ProgressionData.Encode(old, good, nil, 501).lock == nil)
	check(
		"encode copies data",
		ProgressionData.Encode(nil, good, nil, 1).achievements ~= good.achievements
	)
	check("encode from nil works", ProgressionData.Encode(nil, good, nil, 1).level == 7)

	-- Session lock decisions.
	local STALE = 360
	check("lock nil is free", ProgressionData.CheckLock(nil, "A", 1000, STALE) == "Free")
	check("lock garbage is free", ProgressionData.CheckLock("x", "A", 1000, STALE) == "Free")
	check(
		"lock without server id is free",
		ProgressionData.CheckLock({ at = 5 }, "A", 1000, STALE) == "Free"
	)
	check(
		"own lock stays own even when old",
		ProgressionData.CheckLock({ serverId = "A", at = 1 }, "A", 99999, STALE) == "Own"
	)
	check(
		"fresh foreign lock is held",
		ProgressionData.CheckLock({ serverId = "B", at = 900 }, "A", 1000, STALE) == "Held"
	)
	check(
		"old foreign lock is stale",
		ProgressionData.CheckLock({ serverId = "B", at = 600 }, "A", 1000, STALE) == "Stale"
	)
	check(
		"lock at the exact limit is stale",
		ProgressionData.CheckLock({ serverId = "B", at = 640 }, "A", 1000, STALE) == "Stale"
	)
	check(
		"lock one second inside the limit is held",
		ProgressionData.CheckLock({ serverId = "B", at = 641 }, "A", 1000, STALE) == "Held"
	)
	check(
		"foreign lock without time is stale",
		ProgressionData.CheckLock({ serverId = "B" }, "A", 1000, STALE) == "Stale"
	)
	check(
		"clock skew (lock in the future) is held",
		ProgressionData.CheckLock({ serverId = "B", at = 1200 }, "A", 1000, STALE) == "Held"
	)

	-- Per-visit lock token and revision stamp.
	local visitLock = ProgressionData.NewLock("A", 500, "A#1")
	check("own visit token matches", ProgressionData.OwnsLock(visitLock, "A", "A#1"))
	check("same server, newer visit rejected", not ProgressionData.OwnsLock(visitLock, "A", "A#2"))
	check("other server rejected", not ProgressionData.OwnsLock(visitLock, "B", "A#1"))
	check("missing lock rejected", not ProgressionData.OwnsLock(nil, "A", "A#1"))
	check("old lock without visit encodes nil visit", record.lock.visit == nil)
	local revRecord = ProgressionData.Encode(old, good, visitLock, 500, 7)
	check("encode stamps the revision", revRecord.revision == 7)

	-- Reward id pruning keeps the newest, and never drops a paid/one-time key.
	local ids = { a = 1, b = 5, c = 3, d = 4 }
	check(
		"prune below the cap returns the same table",
		ProgressionData.PruneRewardIds(ids, 10) == ids
	)
	local pruned = ProgressionData.PruneRewardIds(ids, 2)
	check(
		"prune keeps newest two",
		pruned.b == 5 and pruned.d == 4 and pruned.a == nil and pruned.c == nil
	)
	check("prune to zero empties", next(ProgressionData.PruneRewardIds(ids, 0)) == nil)

	local mixed = {
		["Shop:TrailMoon"] = 1,
		["SR:purchase1"] = 2,
		["CR:receipt1"] = 3,
		["Level:5"] = 4,
		["Ach:FirstNight"] = 5,
		["Tutorial:done"] = 6,
		["Class:Forager:2"] = 7,
		old = 8,
		older = 9,
		newest = 10,
		middle = 11,
	}
	for _, key in
		{
			"Shop:TrailMoon",
			"SR:purchase1",
			"CR:receipt1",
			"Level:5",
			"Ach:FirstNight",
			"Tutorial:done",
			"Class:Forager:2",
		}
	do
		check("protected reward id " .. key, ProgressionData.IsProtectedRewardId(key))
	end
	check(
		"ordinary reward id is not protected",
		not ProgressionData.IsProtectedRewardId("Mission:D1")
	)
	local mixedKept = ProgressionData.PruneRewardIds(mixed, 2)
	check(
		"prune keeps every protected key and the newest ordinary ones",
		mixedKept["Shop:TrailMoon"] == 1
			and mixedKept["SR:purchase1"] == 2
			and mixedKept["CR:receipt1"] == 3
			and mixedKept["Level:5"] == 4
			and mixedKept["Ach:FirstNight"] == 5
			and mixedKept["Tutorial:done"] == 6
			and mixedKept["Class:Forager:2"] == 7
			and mixedKept.middle == 11
			and mixedKept.newest == 10
			and mixedKept.old == nil
			and mixedKept.older == nil
	)
	check(
		"protected keys never count toward the ordinary cap",
		(function()
			for _, maxCount in { 0, 1, 2, 5 } do
				local kept = ProgressionData.PruneRewardIds(mixed, maxCount)
				if kept["Shop:TrailMoon"] == nil or kept["Tutorial:done"] == nil then
					return false
				end
			end
			return true
		end)()
	)

	-- Client view hides the idempotency keys.
	local view = ProgressionData.ClientView(good)
	check("client view keeps coins", view.coins == 250)
	check("client view hides reward ids", (view :: any).appliedRewardIds == nil)
	check("client view is a copy", view.achievements ~= good.achievements)
	check("client view carries dailyReward", view.dailyReward.streak == good.dailyReward.streak)
	check("client view dailyReward is a copy", view.dailyReward ~= good.dailyReward)
end

-- RewardMath (L2)
do
	local config = {
		SessionCapCoins = 600,
		SessionCapXp = 1500,
		MaxSingleGrant = 5000,
		Sources = { SessionEnd = { Capped = true }, Mission = { Capped = false } },
	}
	local function status(request: any): string?
		return RewardMath.Validate(request, config) or "Ok"
	end
	check(
		"reward id limit matches the data limit",
		RewardMath.MaxIdLength == ProgressionData.MaxIdLength
	)
	check("valid coins request", status({ rewardId = "a", source = "Mission", coins = 30 }) == "Ok")
	check("valid xp-only request", status({ rewardId = "a", source = "Mission", xp = 5 }) == "Ok")
	check(
		"valid coins and xp",
		status({ rewardId = "a", source = "SessionEnd", coins = 1, xp = 1 }) == "Ok"
	)
	check("non-table rejected", status("x") == "Invalid" and status(nil) == "Invalid")
	check("missing id rejected", status({ source = "Mission", coins = 1 }) == "Invalid")
	check(
		"empty id rejected",
		status({ rewardId = "", source = "Mission", coins = 1 }) == "Invalid"
	)
	check(
		"too long id rejected",
		status({ rewardId = string.rep("x", 65), source = "Mission", coins = 1 }) == "Invalid"
	)
	check(
		"64 char id accepted",
		status({ rewardId = string.rep("x", 64), source = "Mission", coins = 1 }) == "Ok"
	)
	check("missing source rejected", status({ rewardId = "a", coins = 1 }) == "Invalid")
	check(
		"unknown source",
		status({ rewardId = "a", source = "Hack", coins = 1 }) == "UnknownSource"
	)
	check(
		"zero reward rejected",
		status({ rewardId = "a", source = "Mission", coins = 0, xp = 0 }) == "Invalid"
	)
	check("empty reward rejected", status({ rewardId = "a", source = "Mission" }) == "Invalid")
	check(
		"negative coins rejected",
		status({ rewardId = "a", source = "Mission", coins = -5 }) == "Invalid"
	)
	check(
		"fractional coins rejected",
		status({ rewardId = "a", source = "Mission", coins = 1.5 }) == "Invalid"
	)
	check(
		"NaN rejected",
		status({ rewardId = "a", source = "Mission", coins = 0 / 0 }) == "Invalid"
	)
	check(
		"infinite rejected",
		status({ rewardId = "a", source = "Mission", xp = math.huge }) == "Invalid"
	)
	check(
		"string amount rejected",
		status({ rewardId = "a", source = "Mission", coins = "5" }) == "Invalid"
	)
	check(
		"over the single grant limit rejected",
		status({ rewardId = "a", source = "Mission", coins = 5001 }) == "Invalid"
	)
	check(
		"exactly the single grant limit accepted",
		status({ rewardId = "a", source = "Mission", coins = 5000 }) == "Ok"
	)

	local coins, xp, clipped = RewardMath.ApplyCap(50, 100, 0, 0, 600, 1500)
	check("cap: plenty of room pays everything", coins == 50 and xp == 100 and not clipped)
	coins, xp, clipped = RewardMath.ApplyCap(50, 100, 560, 0, 600, 1500)
	check("cap: coins clipped to what is left", coins == 40 and xp == 100 and clipped)
	coins, xp, clipped = RewardMath.ApplyCap(50, 100, 600, 1450, 600, 1500)
	check("cap: coins gone and xp clipped", coins == 0 and xp == 50 and clipped)
	coins, xp, clipped = RewardMath.ApplyCap(50, 100, 600, 1500, 600, 1500)
	check("cap: nothing left", coins == 0 and xp == 0 and clipped)
	coins, xp, clipped = RewardMath.ApplyCap(50, 100, 700, 2000, 600, 1500)
	check("cap: over the cap never goes negative", coins == 0 and xp == 0 and clipped)
	coins, xp, clipped = RewardMath.ApplyCap(0, 100, 600, 0, 600, 1500)
	check(
		"cap: a zero request is not clipped by a full other currency",
		coins == 0 and xp == 100 and not clipped
	)
	coins, xp, clipped = RewardMath.ApplyCap(50, 0, 550, 0, 600, 1500)
	check("cap: exactly fits", coins == 50 and not clipped)
end

-- Bow arc: flying the solved angle really passes through the aim point.
do
	for _, case in { { 30, 0 }, { 80, 12 }, { 120, -20 }, { 6, 2 } } do
		local distance, height = case[1], case[2]
		local pitch = CombatMath.LaunchPitch(distance, height, 150, 45)
		local landed = math.huge
		if pitch then
			local time = distance / (150 * math.cos(pitch))
			landed = 150 * math.sin(pitch) * time - 0.5 * 45 * time * time
		end
		check(`arrow arc hits {distance}/{height}`, math.abs(landed - height) < 1e-6)
	end
	check("arrow arc out of reach", CombatMath.LaunchPitch(2000, 0, 110, 45) == nil)
	check("no gravity aims straight", CombatMath.LaunchPitch(10, 0, 100, 0) == 0)
end

-- Monster group behaviour
do
	local score = MonsterMath.AggroScore
	check("closer player preferred", score(10, 0, 0.5, 45, 0, 9) < score(25, 0, 0.5, 45, 0, 9))
	check("attacker pulls", score(30, 60, 0.5, 45, 0, 9) < score(10, 0, 0.5, 45, 0, 9))
	check("threat bonus is capped", score(60, 9999, 0.5, 45, 0, 9) == 15)
	check("crowded player avoided", score(10, 0, 0.5, 45, 3, 9) > score(20, 0, 0.5, 45, 0, 9))
	local around = MonsterMath.SurroundAngle
	check("free slot kept", around(1, {}, 1) == 1 and around(0, { 2 }, 1) == 0)
	check("slot pushed away", math.abs(around(0.2, { 0 }, 1) - 1) < 1e-9)
	check("slot pushed the short way", math.abs(around(-0.2, { 0 }, 1) + 1) < 1e-9)
	check(
		"slot wraps",
		math.abs(around(math.pi - 0.1, { -math.pi + 0.1 }, 1) - (math.pi - 0.8)) < 0.21
	)
end

-- Loot
do
	local drops = {
		{ ItemId = "A", Min = 2, Max = 4, Chance = 1 },
		{ ItemId = "B", Min = 1, Max = 1, Chance = 0.5 },
	}
	local low = LootMath.Roll(drops, function()
		return 0
	end)
	check("loot low roll", #low == 2 and low[1].qty == 2 and low[2].qty == 1)
	local high = LootMath.Roll(drops, function()
		return 0.999
	end)
	check("loot high roll", #high == 1 and high[1].qty == 4)
	check("found tool worn at worst", LootMath.FoundDurability(100, 0.5, 0) == 50)
	check("found tool new at best", LootMath.FoundDurability(100, 0.5, 1) == 100)
	check("found tool never zero", LootMath.FoundDurability(1, 0, 0) == 1)

	-- Boss reward: half weapons, half trophies, spread over the teams.
	local function split(sizes, balance)
		local entries = {}
		for team, size in sizes do
			for _ = 1, size do
				local id = #entries + 1
				entries[id] =
					{ id = id, team = `T{team}`, balance = if balance then balance[id] else 0 }
			end
		end
		local weapon = LootMath.SplitReward(entries, math.random)
		local total, perTeam = 0, {}
		for _, entry in entries do
			perTeam[entry.team] = (perTeam[entry.team] or 0) + (if weapon[entry.id] then 1 else 0)
			total += if weapon[entry.id] then 1 else 0
		end
		return total, perTeam, weapon
	end
	for _ = 1, 30 do
		for _, case in
			{
				{ { 1 }, 0 },
				{ { 2 }, 1 },
				{ { 4 }, 2 },
				{ { 4, 1 }, 2 },
				{ { 4, 4, 4 }, 6 },
				{ { 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1 }, 6 },
				{ { 4, 4, 4, 4, 4, 4 }, 12 },
			}
		do
			local total, perTeam = split(case[1])
			check("reward: half get the weapon", total == case[2])
			for team, size in case[1] do
				if size == 4 then
					check("reward: a full team gets two of each", perTeam[`T{team}`] == 2)
				end
			end
		end
		local _, _, first = split({ 1, 1, 1, 1 })
		local balance = {}
		for id = 1, 4 do
			balance[id] = if first[id] then 1 else -1
		end
		local _, _, second = split({ 1, 1, 1, 1 }, balance)
		for id = 1, 4 do
			check(
				"reward: the next boss turns it around",
				(first[id] == true) ~= (second[id] == true)
			)
		end
	end
	check("reward: alone, the second boss gives the weapon", select(1, split({ 1 }, { -1 })) == 1)
	check("reward: nobody", next(LootMath.SplitReward({}, math.random)) == nil)

	-- The bases a boss attacks, in turns.
	local bases = {}
	for index = 1, 12 do
		bases[index] = { id = `B{index}`, visits = 0, distance = 100 + index }
	end
	local visited = {}
	for _ = 1, 12 do
		local id = MonsterMath.NextBossBase(bases)
		check("boss turn: no base twice before all had it", not visited[id])
		visited[id] = true
		bases[tonumber(string.sub(id, 2))].visits += 1
	end
	check("boss turn: then from the start", MonsterMath.NextBossBase(bases) == "B1")
	check("boss turn: no base", MonsterMath.NextBossBase({}) == nil)

	-- Two loot bags become one.
	local bag: { LootMath.Stack } =
		{ { id = "StoneAxe", qty = 1, durability = 5 }, { id = "Wood", qty = 3 } }
	LootMath.Merge(bag, {
		{ id = "StoneAxe", qty = 1, durability = 90 },
		{ id = "Wood", qty = 4 },
		{ id = "Stone", qty = 2 },
		{ id = "StoneAxe", qty = 1, durability = 40 },
	})
	local axes: { number } = {}
	local amounts: { [string]: number } = {}
	for _, stack in bag do
		if stack.id == "StoneAxe" then
			table.insert(axes, stack.durability or -1)
			check("merged axe is one item", stack.qty == 1)
		else
			amounts[stack.id] = (amounts[stack.id] or 0) + stack.qty
		end
	end
	check("each axe keeps its durability", table.concat(axes, ",") == "5,90,40")
	check("materials still stack", #bag == 5 and amounts.Wood == 7 and amounts.Stone == 2)
end

-- LobbyPick: friends first, then the fullest lobby, never a full one.
do
	local small = { id = "small", players = { 1, 2 }, max = 24 }
	local big = { id = "big", players = { 3, 4, 5 }, max = 24 }
	local full = { id = "full", players = { 6, 7 }, max = 2 }
	check("lobby: most players", LobbyPick.Best({ small, big }, {}) == "big")
	check("lobby: friends win", LobbyPick.Best({ small, big }, { [1] = true }) == "small")
	check(
		"lobby: more friends win",
		LobbyPick.Best({ small, big }, { [1] = true, [3] = true, [4] = true }) == "big"
	)
	check(
		"lobby: same friends, more players",
		LobbyPick.Best({ small, big }, { [1] = true, [3] = true }) == "big"
	)
	check("lobby: full is skipped", LobbyPick.Best({ full, small }, { [6] = true }) == "small")
	check("lobby: none", LobbyPick.Best({ full }, {}) == nil)
end

print(`{passed} passed, {failed} failed`)
if failed > 0 then
	error("tests failed")
end
