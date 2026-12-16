--!strict
-- ModerationMath + ModerationConfig tests (L10). Pure logic, no Roblox APIs. Run from the project root:
--   lune run tests/moderation_math
-- Covers: the shipped lists are valid (and ValidateLists catches broken ones), id / amount / target validation, the report
-- limiter (order of the refusals, cooldown, cap, duplicate, alert once, new session resets), the stored State and Log
-- (Migrate never throws, Apply* are idempotent, a batch written twice is stored once, the cap keeps the newest, a newer
-- schema is detected), the admin log view and the one-line descriptions, plus RewardMath.ValidateRevoke and the GameConfig
-- entries L10 relies on.

local GameConfig = require("../src/shared/GameConfig")
local ModerationConfig = require("../src/shared/ModerationConfig")
local ModerationMath = require("../src/shared/ModerationMath")
local RewardMath = require("../src/shared/RewardMath")

local passed, failed = 0, 0
local function check(name: string, condition: boolean)
	if condition then
		passed += 1
	else
		failed += 1
		print("FAIL: " .. name)
	end
end

local function lists()
	return ModerationConfig.ReportCategories :: { any },
		ModerationConfig.Reasons :: { any },
		ModerationConfig.BanDurations :: { any },
		ModerationConfig.LogKinds :: { any }
end

-- Shipped data ---------------------------------------------------------------------------------------------------
do
	local problems = ModerationMath.ValidateLists(lists())
	for _, problem in problems do
		print("  " .. problem)
	end
	check("shipped moderation lists are valid", #problems == 0)

	local ids = {}
	for _, category in ModerationConfig.ReportCategories do
		ids[category.Id] = true
	end
	check(
		"GDD 12 categories exist: cheating, griefing, inappropriate name",
		ids.Cheating and ids.Griefing and ids.InappropriateName
	)
	check(
		"a ban reason exists for every report category",
		(function()
			for id in ids do
				if ModerationMath.FindById(ModerationConfig.Reasons :: { any }, id) == nil then
					return false
				end
			end
			return true
		end)()
	)
	check(
		"there is a permanent ban option",
		(ModerationMath.FindById(ModerationConfig.BanDurations :: { any }, "Permanent") :: any).Seconds
			== -1
	)
	check("log kinds include the four panel tabs", #ModerationConfig.LogKinds == 4)
	for kind in ModerationMath.KindFilters do
		check(
			`KindFilters.{kind} is a real log kind`,
			table.find(ModerationConfig.LogKinds, kind) ~= nil
		)
	end
	local texts = true
	for _, reason in ModerationConfig.Reasons do
		-- BanAsync fails when DisplayReason is filtered: the shipped texts must stay short, plain and non-empty
		if #reason.Display == 0 or #reason.Display > 200 or string.find(reason.Display, "%c") then
			texts = false
		end
	end
	check("every Display text is short and plain", texts)
end

-- ValidateLists catches broken data ---------------------------------------------------------------------------------
do
	local function problemsOf(categories, reasons, durations, kinds)
		return #ModerationMath.ValidateLists(categories, reasons, durations, kinds)
	end
	local cat = { { Id = "A", Label = "a" } }
	local reason = { { Id = "A", Label = "a", Display = "x" } }
	local dur = { { Id = "P", Label = "p", Seconds = -1 } }
	local kinds = { "Reports" }
	check("a small valid set passes", problemsOf(cat, reason, dur, kinds) == 0)
	check("duplicate category id fails", problemsOf({ cat[1], cat[1] }, reason, dur, kinds) > 0)
	check("empty list fails", problemsOf({}, reason, dur, kinds) > 0)
	check(
		"empty Display fails",
		problemsOf(cat, { { Id = "A", Label = "a", Display = "" } }, dur, kinds) > 0
	)
	check(
		"too long Display fails",
		problemsOf(cat, { { Id = "A", Label = "a", Display = string.rep("x", 201) } }, dur, kinds)
			> 0
	)
	check(
		"no permanent option fails",
		problemsOf(cat, reason, { { Id = "D", Label = "d", Seconds = 60 } }, kinds) > 0
	)
	check(
		"zero seconds fails",
		problemsOf(cat, reason, { { Id = "D", Label = "d", Seconds = 0 }, dur[1] }, kinds) > 0
	)
	check("a missing Label fails", problemsOf({ { Id = "A" } }, reason, dur, kinds) > 0)
	check("duplicate log kind fails", problemsOf(cat, reason, dur, { "Reports", "Reports" }) > 0)
end

-- Ids, amounts, targets --------------------------------------------------------------------------------------------
do
	check(
		"a user id is a positive whole number",
		ModerationMath.IsUserId(1) and ModerationMath.IsUserId(123456789)
	)
	check(
		"0, negatives, fractions fail",
		not ModerationMath.IsUserId(0)
			and not ModerationMath.IsUserId(-5)
			and not ModerationMath.IsUserId(1.5)
	)
	check(
		"NaN and infinity fail",
		not ModerationMath.IsUserId(0 / 0) and not ModerationMath.IsUserId(math.huge)
	)
	check(
		"strings and tables fail",
		not ModerationMath.IsUserId("5")
			and not ModerationMath.IsUserId({})
			and not ModerationMath.IsUserId(nil)
	)
	check("above 2^53 - 1 fails", not ModerationMath.IsUserId(2 ^ 53 + 2))
	check(
		"amount 1..max works",
		ModerationMath.IsAmount(1, 1000) and ModerationMath.IsAmount(1000, 1000)
	)
	check(
		"amount 0 or above max fails",
		not ModerationMath.IsAmount(0, 1000) and not ModerationMath.IsAmount(1001, 1000)
	)
	check(
		"fractional or NaN amount fails",
		not ModerationMath.IsAmount(2.5, 1000) and not ModerationMath.IsAmount(0 / 0, 1000)
	)
	check("FindById returns nil for an unknown or non-text id", (ModerationMath.FindById(lists(), "x") :: any) == nil and (ModerationMath.FindById(lists(), 5 :: any) :: any) == nil)

	local protected = function(id: number)
		return id == 7
	end
	check("target ok", ModerationMath.ValidateTarget(50, 1, protected) == nil)
	check("target must be an id", ModerationMath.ValidateTarget("50", 1, protected) == "BadTarget")
	check("target can not be yourself", ModerationMath.ValidateTarget(1, 1, protected) == "Self")
	check(
		"an admin is protected",
		ModerationMath.ValidateTarget(7, 1, protected) == "TargetIsAdmin"
	)
	check(
		"bad id is checked before self",
		ModerationMath.ValidateTarget(-1, -1, protected) == "BadTarget"
	)
end

-- Report limiter ---------------------------------------------------------------------------------------------------
do
	local S: ModerationMath.ReportSettings =
		{ CooldownSeconds = 20, MaxPerSession = 3, AlertReporters = 3 }
	local state = ModerationMath.NewReportState()
	local status, distinct, alert = ModerationMath.TryReport(state, "s1", 1, 100, "Cheating", 0, S)
	check("first report is Ok", status == "Ok" and distinct == 1 and not alert)
	check(
		"same report again is a Duplicate",
		(ModerationMath.TryReport(state, "s1", 1, 100, "Cheating", 100, S)) == "Duplicate"
	)
	check(
		"a refused report does not start the cooldown",
		(ModerationMath.TryReport(state, "s1", 1, 101, "Cheating", 1, S)) == "Cooldown"
	)
	check(
		"cooldown ends",
		(ModerationMath.TryReport(state, "s1", 1, 101, "Cheating", 20, S)) == "Ok"
	)
	check(
		"another category on the same target is allowed",
		(ModerationMath.TryReport(state, "s1", 1, 100, "Griefing", 40, S)) == "Ok"
	)
	check(
		"the per-session cap stops the 4th",
		(ModerationMath.TryReport(state, "s1", 1, 102, "Cheating", 60, S)) == "LimitReached"
	)
	check(
		"the cap is checked before duplicate",
		(ModerationMath.TryReport(state, "s1", 1, 100, "Cheating", 61, S)) == "LimitReached"
	)
	check(
		"another reporter is not limited",
		(ModerationMath.TryReport(state, "s1", 2, 100, "Cheating", 61, S)) == "Ok"
	)
	-- alert: needs 3 DIFFERENT reporters on one target, fires once
	local _, d3, a3 = ModerationMath.TryReport(state, "s1", 3, 100, "Cheating", 62, S)
	check("third different reporter raises the alert", d3 == 3 and a3)
	local _, d4, a4 = ModerationMath.TryReport(state, "s1", 4, 100, "Cheating", 63, S)
	check("the alert fires only once per target", d4 == 4 and not a4)
	-- the same reporter reporting twice never counts as two reporters
	local s2 = ModerationMath.NewReportState()
	local loose: ModerationMath.ReportSettings =
		{ CooldownSeconds = 0, MaxPerSession = 10, AlertReporters = 2 }
	ModerationMath.TryReport(s2, "s", 1, 100, "Cheating", 0, loose)
	local _, dd, aa = ModerationMath.TryReport(s2, "s", 1, 100, "Griefing", 1, loose)
	check("one reporter, two categories = one reporter", dd == 1 and not aa)
	-- a new session id starts from zero
	check(
		"a new session resets the cap and duplicates",
		(ModerationMath.TryReport(state, "s2", 1, 100, "Cheating", 64, S)) == "Ok"
	)
	local _, dn, an = ModerationMath.TryReport(state, "s2", 2, 100, "Cheating", 64, S)
	check("a new session resets the reporter count", dn == 2 and not an)
	-- different targets are counted apart
	local s3 = ModerationMath.NewReportState()
	ModerationMath.TryReport(s3, "s", 1, 100, "Cheating", 0, loose)
	local _, dt, at = ModerationMath.TryReport(s3, "s", 2, 200, "Cheating", 1, loose)
	check("reports on different targets do not add up", dt == 1 and not at)
end

-- State (leaderboard exclusions) -----------------------------------------------------------------------------------
do
	local fresh = ModerationMath.MigrateState(nil)
	check(
		"nil becomes an empty valid state",
		fresh.schemaVersion == 1 and next(fresh.excluded) == nil
	)
	check(
		"garbage becomes an empty valid state",
		next(ModerationMath.MigrateState("x").excluded) == nil
			and next(ModerationMath.MigrateState(42).excluded) == nil
	)
	local garbled = ModerationMath.MigrateState({
		excluded = {
			["5"] = { at = 10, by = 1 },
			["abc"] = {},
			["-3"] = {},
			["7"] = "oops",
			[9] = {},
		},
	})
	check(
		"good keys survive, bad keys are dropped",
		garbled.excluded["5"] ~= nil
			and garbled.excluded["abc"] == nil
			and garbled.excluded["-3"] == nil
			and garbled.excluded[9 :: any] == nil
	)
	check(
		"a bad value becomes a zeroed record",
		garbled.excluded["7"] ~= nil and garbled.excluded["7"].at == 0
	)
	local keeps = ModerationMath.MigrateState({ extra = "kept", excluded = {} }) :: any
	check("unknown top-level fields are kept", keeps.extra == "kept")

	local added, changed = ModerationMath.ApplyExclude(nil, 55, 1, 1000)
	check(
		"exclude adds the account",
		changed
			and added ~= nil
			and (added :: any).excluded["55"].by == 1
			and (added :: any).excluded["55"].at == 1000
	)
	local again, changed2 = ModerationMath.ApplyExclude(added, 55, 2, 2000)
	check("excluding twice changes nothing (idempotent, no write)", again == nil and not changed2)
	local more = ModerationMath.ApplyExclude(added, 56, 1, 1001)
	check(
		"another account is added next to it",
		more ~= nil and (more :: any).excluded["55"] ~= nil and (more :: any).excluded["56"] ~= nil
	)
	check("a bad id is refused", select(2, ModerationMath.ApplyExclude(nil, -1, 1, 1)) == false)
	local removed, changed3 = ModerationMath.ApplyInclude(more, 55)
	check(
		"include removes it",
		changed3
			and removed ~= nil
			and (removed :: any).excluded["55"] == nil
			and (removed :: any).excluded["56"] ~= nil
	)
	check(
		"including an account that is not excluded changes nothing",
		select(2, ModerationMath.ApplyInclude(removed, 55)) == false
	)
	local ids = ModerationMath.ExcludedIds(
		ModerationMath.MigrateState({ excluded = { ["9"] = {}, ["3"] = {}, ["20"] = {} } })
	)
	check("ExcludedIds is sorted", #ids == 3 and ids[1] == 3 and ids[2] == 9 and ids[3] == 20)
	check(
		"schema detection",
		ModerationMath.IsNewer({ schemaVersion = 2 })
			and not ModerationMath.IsNewer({ schemaVersion = 1 })
			and not ModerationMath.IsNewer(nil)
	)
end

-- Log ---------------------------------------------------------------------------------------------------------------
do
	local function entry(id: string, time: number, kind: string?): ModerationMath.Entry
		return { id = id, kind = kind or "Report", time = time }
	end
	local log = ModerationMath.AppendLog(nil, { entry("a-1", 1), entry("a-2", 2) }, 10)
	check("append to nothing", #log.entries == 2 and log.schemaVersion == 1)
	local twice =
		ModerationMath.AppendLog(log, { entry("a-1", 1), entry("a-2", 2), entry("a-3", 3) }, 10)
	check(
		"a batch written twice is stored once",
		#twice.entries == 3 and twice.entries[3].id == "a-3"
	)
	local capped = ModerationMath.AppendLog(twice, { entry("b-1", 4), entry("b-2", 5) }, 3)
	check(
		"the cap keeps the newest entries",
		#capped.entries == 3 and capped.entries[1].id == "a-3" and capped.entries[3].id == "b-2"
	)
	local dirty = ModerationMath.MigrateLog({
		entries = {
			entry("ok", 1),
			{ id = 5, kind = "Report", time = 1 },
			"junk",
			{ id = "", kind = "Report", time = 1 },
			{ id = "x", time = 1 },
		},
	})
	check("malformed entries are dropped", #dirty.entries == 1 and dirty.entries[1].id == "ok")
	check(
		"garbage becomes an empty log",
		#ModerationMath.MigrateLog(nil).entries == 0 and #ModerationMath.MigrateLog(7).entries == 0
	)
	check(
		"AppendLog skips malformed new entries",
		#ModerationMath.AppendLog(nil, { { id = "x" } :: any, entry("y", 1) }, 10).entries == 1
	)
	local keeps = ModerationMath.AppendLog({ entries = {}, future = true }, {}, 10) :: any
	check("unknown log fields are kept", keeps.future == true)

	-- view
	local stored =
		{ entry("s-1", 10, "Report"), entry("s-2", 20, "Action"), entry("s-3", 30, "Alert") }
	local memory =
		{ entry("s-3", 30, "Alert"), entry("m-1", 40, "Report"), entry("m-2", 40, "Action") }
	local reports = ModerationMath.MergeView(stored, memory, ModerationMath.KindFilters.Reports, 10)
	check("reports view: reports + alerts, no actions, no duplicates", #reports == 3)
	check(
		"newest first, ties broken by id",
		reports[1].id == "m-1" and reports[2].id == "s-3" and reports[3].id == "s-1"
	)
	local actions = ModerationMath.MergeView(stored, memory, ModerationMath.KindFilters.Actions, 10)
	check("actions view", #actions == 2 and actions[1].id == "m-2" and actions[2].id == "s-2")
	check(
		"the view honours the limit",
		#ModerationMath.MergeView(stored, memory, ModerationMath.KindFilters.Reports, 2) == 2
	)
end

-- Text -------------------------------------------------------------------------------------------------------------
do
	check("time is UTC and fixed width", ModerationMath.FormatTime(0) == "1970-01-01 00:00")
	local report = ModerationMath.DescribeEntry({
		id = "1",
		kind = "Report",
		time = 0,
		actorId = 1,
		actorName = "Ann",
		targetId = 2,
		targetName = "Bob",
		category = "Cheating",
	})
	check("report line", report == "1970-01-01 00:00 LAPORAN Ann (1) -> Bob (2): Cheating")
	local alert = ModerationMath.DescribeEntry({
		id = "2",
		kind = "Alert",
		time = 0,
		targetId = 2,
		targetName = "Bob",
		detail = "3 pelapor berbeda",
	})
	check("alert line", alert == "1970-01-01 00:00 PERINGATAN Bob (2): 3 pelapor berbeda")
	local action = ModerationMath.DescribeEntry({
		id = "3",
		kind = "Action",
		time = 0,
		actorId = 1,
		actorName = "Ann",
		targetId = 2,
		action = "Ban",
		detail = "Cheating,Day7",
		ok = false,
	})
	check(
		"action line shows target, detail and failure",
		action == "1970-01-01 00:00 Ann (1) Ban ? (2) [Cheating,Day7] GAGAL"
	)
	check(
		"an unknown entry does not throw",
		#ModerationMath.DescribeEntry({ id = "4", kind = "Action", time = 5 }) > 0
	)
	check(
		"reward line signs",
		ModerationMath.DescribeReward({
			time = 0,
			userId = 9,
			coins = -30,
			xp = 0,
			source = "Admin",
			rewardId = "r",
		}) == "1970-01-01 00:00 9 -30c +0xp Admin r"
	)
	check(
		"purchase line",
		ModerationMath.DescribePurchase({
			time = 0,
			userId = 9,
			itemId = "SkinDusk",
			price = 100,
			currency = "Coins",
			source = "Coins",
			saved = false,
		}) == "1970-01-01 00:00 9 SkinDusk 100 Coins Coins BELUM-TERSIMPAN"
	)
end

-- RewardMath.ValidateRevoke + GameConfig ----------------------------------------------------------------------------
do
	local cfg = GameConfig.Rewards :: any
	check(
		"revoke ok",
		RewardMath.ValidateRevoke({ revokeId = "r1", source = "Admin", coins = 30 }, cfg) == nil
	)
	check(
		"revoke needs an id",
		RewardMath.ValidateRevoke({ revokeId = "", source = "Admin", coins = 30 }, cfg) == "Invalid"
	)
	check(
		"revoke id is length limited",
		RewardMath.ValidateRevoke(
			{ revokeId = string.rep("x", 65), source = "Admin", coins = 30 },
			cfg
		) == "Invalid"
	)
	check(
		"only a revoke source can revoke",
		RewardMath.ValidateRevoke({ revokeId = "r1", source = "Mission", coins = 30 }, cfg)
			== "UnknownSource"
	)
	check(
		"a normal reward source is not a revoke source",
		RewardMath.ValidateRevoke({ revokeId = "r1", source = "SessionEnd", coins = 5 }, cfg)
			== "UnknownSource"
	)
	check(
		"no RevokeSources at all means nobody can",
		RewardMath.ValidateRevoke(
			{ revokeId = "r1", source = "Admin", coins = 30 },
			{ SessionCapCoins = 1, SessionCapXp = 1, MaxSingleGrant = 5000, Sources = {} } :: any
		) == "UnknownSource"
	)
	check(
		"revoke amount must be positive",
		RewardMath.ValidateRevoke({ revokeId = "r1", source = "Admin", coins = 0 }, cfg)
				== "Invalid"
			and RewardMath.ValidateRevoke(
					{ revokeId = "r1", source = "Admin", coins = -5 },
					cfg
				)
				== "Invalid"
	)
	check(
		"revoke amount must be whole and bounded",
		RewardMath.ValidateRevoke({ revokeId = "r1", source = "Admin", coins = 1.5 }, cfg)
				== "Invalid"
			and RewardMath.ValidateRevoke(
					{ revokeId = "r1", source = "Admin", coins = 5001 },
					cfg
				)
				== "Invalid"
	)
	check("a non-table request is Invalid", RewardMath.ValidateRevoke(nil, cfg) == "Invalid")

	local rewards = GameConfig.Rewards :: any
	check(
		"Admin is a registered, uncapped reward source",
		rewards.Sources.Admin ~= nil and rewards.Sources.Admin.Capped == false
	)
	check("Admin may revoke", rewards.RevokeSources.Admin == true)
	check(
		"the admin grant limit stays within the single grant limit",
		GameConfig.Moderation.MaxAdminGrant <= rewards.MaxSingleGrant
	)
	check(
		"a reward id of the admin panel fits the id limit",
		#`Admin:{2 ^ 53}:{os.time()}:{999999}` <= RewardMath.MaxIdLength
	)
	check(
		"a revoke id of the admin panel fits the id limit",
		#`AdminRevoke:{2 ^ 53}:{os.time()}:{999999}` <= RewardMath.MaxIdLength
	)
	local moderation = GameConfig.Moderation
	check(
		"the moderation store is versioned",
		string.match(moderation.DataStoreName, "_v%d+$") ~= nil
	)
	check("the alert needs at least 2 reporters", moderation.ReportAlertReporters >= 2)
	check(
		"the pending cap is not below the stored cap's batch use",
		moderation.PendingCap >= 1 and moderation.LogCap >= moderation.PendingCap
	)
end

print(`{passed} passed, {failed} failed`)
require("@lune/process").exit(if failed > 0 then 1 else 0)
