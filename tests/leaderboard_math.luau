--!strict
-- L6 pure-logic tests (LeaderboardMath, LeaderboardConfig). No Roblox APIs. From the project root:
--   lune run tests/leaderboard_math
local LeaderboardConfig = require("../src/shared/LeaderboardConfig")
local LeaderboardMath = require("../src/shared/LeaderboardMath")

local passed, failed = 0, 0
local function check(name: string, condition: boolean)
	if condition then
		passed += 1
	else
		failed += 1
		print("FAIL: " .. name)
	end
end

local M = LeaderboardMath

-- ToScore ---------------------------------------------------------------------------------------------------------
check("score floors", M.ToScore(12.9) == 12)
check("score zero is valid", M.ToScore(0) == 0)
check("score rejects negative", M.ToScore(-1) == nil)
check("score rejects NaN", M.ToScore(0 / 0) == nil)
check("score rejects inf", M.ToScore(math.huge) == nil)
check("score rejects -inf", M.ToScore(-math.huge) == nil)
check("score rejects string", M.ToScore("5") == nil)
check("score rejects nil", M.ToScore(nil) == nil)
check("score rejects table", M.ToScore({}) == nil)
check("score is capped", M.ToScore(1e15) == M.MaxScore)

-- Scopes and keys -------------------------------------------------------------------------------------------------
check("all-time scope", M.ScopeFor("AllTime", 2956, 3) == "global")
check("weekly scope carries the week", M.ScopeFor("Weekly", 2956, 3) == "w2956")
check("session scope carries the config version", M.ScopeFor("Session", 2956, 3) == "c3")
check("scope fits 50 chars", #M.ScopeFor("Weekly", 99999999, 99999999) <= 50)
check("key of user id", M.KeyOf(123456789) == "123456789")
check("user id of key", M.UserIdOf("123456789") == 123456789)
check("user id rejects zero", M.UserIdOf("0") == nil)
check("user id rejects junk", M.UserIdOf("abc") == nil)
check("user id rejects fraction", M.UserIdOf("1.5") == nil)
check("user id rejects negative", M.UserIdOf("-4") == nil)

-- Better / Improve / Add --------------------------------------------------------------------------------------------
check("desc: bigger is better", M.Better("Desc", 10, 5))
check("desc: smaller is not better", not M.Better("Desc", 5, 10))
check("desc: equal is not better", not M.Better("Desc", 5, 5))
check("asc: smaller is better", M.Better("Asc", 5, 10))
check("asc: bigger is not better", not M.Better("Asc", 10, 5))
check("anything beats nothing", M.Better("Asc", 999, nil))
check("improve stores first score", M.Improve("Desc", nil, 7) == 7)
check("improve keeps the old record (desc)", M.Improve("Desc", 10, 7) == nil)
check("improve replaces a worse record (desc)", M.Improve("Desc", 5, 7) == 7)
check("improve replaces a slower time (asc)", M.Improve("Asc", 900, 800) == 800)
check("improve keeps a faster time (asc)", M.Improve("Asc", 800, 900) == nil)
check("improve drops an invalid candidate", M.Improve("Desc", 5, -3) == nil)
check("improve drops NaN", M.Improve("Desc", 5, 0 / 0) == nil)
check("improve ignores a garbled old value", M.Improve("Desc", "junk", 4) == 4)
check("improve floors the candidate", M.Improve("Desc", nil, 4.8) == 4)
check("add to nothing", M.Add(nil, 50) == 50)
check("add accumulates", M.Add(100, 50) == 150)
check("add ignores a zero delta", M.Add(100, 0) == nil)
check("add ignores a negative delta", M.Add(100, -5) == nil)
check("add ignores a garbled old value", M.Add("junk", 5) == 5)
check("add is capped", M.Add(M.MaxScore, 10) == M.MaxScore)

-- BuildRows ---------------------------------------------------------------------------------------------------------
do
	local items = {
		{ key = "30", value = 50 },
		{ key = "10", value = 90 },
		{ key = "20", value = 90 },
		{ key = "bad", value = 99 },
		{ key = "40", value = -5 },
		{ key = "50", value = "x" },
		{ key = "60", value = 10 },
	}
	local rows = M.BuildRows(items, "Desc", {}, 50)
	check("rows drop invalid keys and scores", #rows == 4)
	check("rows sort desc", rows[1].value == 90 and rows[4].value == 10)
	check("ties: lower user id first", rows[1].userId == 10 and rows[2].userId == 20)
	check("ranks run 1..n", rows[1].rank == 1 and rows[2].rank == 2 and rows[4].rank == 4)

	local limited = M.BuildRows(items, "Desc", {}, 2)
	check("limit keeps the best rows", #limited == 2 and limited[2].userId == 20)

	local filtered = M.BuildRows(items, "Desc", { [10] = true }, 50)
	check("excluded accounts are dropped", #filtered == 3 and filtered[1].userId == 20)
	check("ranks are recomputed after exclusion", filtered[1].rank == 1 and filtered[3].rank == 3)

	local asc = M.BuildRows(items, "Asc", {}, 50)
	check("asc puts the smallest first", asc[1].userId == 60 and asc[1].rank == 1)

	check("empty page", #M.BuildRows({}, "Desc", {}, 50) == 0)
end

-- FindRank / TeamKey / Flee board ----------------------------------------------------------------------------------
do
	local rows = M.BuildRows({ { key = "5", value = 3 }, { key = "9", value = 2 } }, "Desc", {}, 50)
	check("find rank of a listed player", M.FindRank(rows, 9) == 2)
	check("find rank of an unlisted player", M.FindRank(rows, 77) == nil)
	rows[1].memberIds = { 5, 6, 7 }
	check("find rank through team members", M.FindRank(rows, 7) == 1)
end
check("team key is the lowest id", M.TeamKey({ 50, 12, 99 }) == 12)
check("team key of nobody", M.TeamKey({}) == nil)
check("team key ignores junk", M.TeamKey({ -1, 0 }) == nil)
check("two players is a group flee", M.FleeBoardId(2, 2) == "FastestGroupFlee")
check("four players is a group flee", M.FleeBoardId(4, 2) == "FastestGroupFlee")
check("one player is a solo flee", M.FleeBoardId(1, 2) == "FastestSoloFlee")
check("session needs enough players", not M.SessionEligible(3, 4) and M.SessionEligible(4, 4))

-- Longest Survival --------------------------------------------------------------------------------------------------
do
	local WINDOW, GAP = 90, 5
	-- run `seconds` of ticks (1 s apart), starting after `from`
	local function run(state, from: number, seconds: number, alive: boolean)
		for t = from + 1, from + seconds do
			M.SurvivalTick(state, t, alive, WINDOW, GAP)
		end
		return from + seconds
	end

	-- active player: spawn credits nothing, then every active second counts
	local s = M.NewSurvival()
	M.SurvivalTick(s, 0, true, WINDOW, GAP) -- appears
	M.SurvivalActivity(s, 0)
	run(s, 0, 60, true)
	check("active seconds count", M.SurvivalBest(s) == 60)

	-- AFK: the credit stops WINDOW seconds after the last activity
	local afk = M.NewSurvival()
	M.SurvivalTick(afk, 0, true, WINDOW, GAP)
	M.SurvivalActivity(afk, 0)
	run(afk, 0, 600, true)
	check("afk time is not credited beyond the window", M.SurvivalBest(afk) == WINDOW)

	-- never active: nothing counts at all
	local idle = M.NewSurvival()
	M.SurvivalTick(idle, 0, true, WINDOW, GAP)
	run(idle, 0, 300, true)
	check("a player who never did anything gets nothing", M.SurvivalBest(idle) == 0)

	-- new activity restarts the clock of the window, not the streak
	local keep = M.NewSurvival()
	M.SurvivalTick(keep, 0, true, WINDOW, GAP)
	M.SurvivalActivity(keep, 0)
	local t = run(keep, 0, 80, true)
	M.SurvivalActivity(keep, t)
	t = run(keep, t, 80, true)
	check("regular activity keeps the streak going", M.SurvivalBest(keep) == 160)

	-- dying ends the life; the best life is kept, the next one starts at 0
	local mortal = M.NewSurvival()
	M.SurvivalTick(mortal, 0, true, WINDOW, GAP)
	M.SurvivalActivity(mortal, 0)
	t = run(mortal, 0, 50, true)
	M.SurvivalTick(mortal, t + 1, false, WINDOW, GAP) -- dead
	check("a death banks the life", mortal.best == 50 and mortal.streak == 0)
	t = t + 1
	M.SurvivalTick(mortal, t + 1, true, WINDOW, GAP) -- respawned: no credit for this tick
	M.SurvivalActivity(mortal, t + 1)
	t = run(mortal, t + 1, 20, true)
	check("the next life starts from zero", mortal.streak == 20)
	check("best is the better of both lives", M.SurvivalBest(mortal) == 50)
	t = run(mortal, t, 60, true)
	check("best follows a longer second life", M.SurvivalBest(mortal) == 80)

	-- a stalled server does not credit a huge gap
	local stall = M.NewSurvival()
	M.SurvivalTick(stall, 0, true, WINDOW, GAP)
	M.SurvivalActivity(stall, 0)
	M.SurvivalTick(stall, 1, true, WINDOW, GAP)
	M.SurvivalTick(stall, 61, true, WINDOW, GAP) -- 60 s hole
	check("a stalled tick credits at most the max gap", M.SurvivalBest(stall) == 1 + GAP)

	-- time going backwards credits nothing
	local back = M.NewSurvival()
	M.SurvivalTick(back, 100, true, WINDOW, GAP)
	M.SurvivalActivity(back, 100)
	M.SurvivalTick(back, 101, true, WINDOW, GAP)
	M.SurvivalTick(back, 90, true, WINDOW, GAP)
	check("a clock step backwards credits nothing", M.SurvivalBest(back) == 1)
end

-- Formatting --------------------------------------------------------------------------------------------------------
check("group digits small", M.GroupDigits(999) == "999")
check("group digits thousand", M.GroupDigits(1000) == "1.000")
check("group digits million", M.GroupDigits(1234567) == "1.234.567")
check("group digits zero", M.GroupDigits(0) == "0")
check("group digits negative is zero", M.GroupDigits(-5) == "0")
check("seconds under an hour", M.FormatSeconds(754) == "12:34")
check("seconds with hours", M.FormatSeconds(3725) == "1:02:05")
check("seconds zero", M.FormatSeconds(0) == "0:00")
check("xp format", M.FormatValue("xp", 12500) == "12.500 XP")
check("number format", M.FormatValue("number", 42) == "42")
check("seconds format", M.FormatValue("seconds", 61) == "1:01")

-- Board definitions -------------------------------------------------------------------------------------------------
do
	local ids: { [string]: boolean } = {}
	local stores: { [string]: boolean } = {}
	local ok = true
	for _, board in LeaderboardConfig.Boards do
		ok = ok and not ids[board.Id] and not stores[board.StoreName]
		ids[board.Id] = true
		stores[board.StoreName] = true
		check(`{board.Id}: store name is versioned`, string.match(board.StoreName, "_v%d+$") ~= nil)
		check(`{board.Id}: store name fits 50 chars`, #board.StoreName <= 50)
		check(
			`{board.Id}: kind is known`,
			board.Kind == "AllTime" or board.Kind == "Weekly" or board.Kind == "Session"
		)
		check(`{board.Id}: order is known`, board.Order == "Desc" or board.Order == "Asc")
		check(
			`{board.Id}: all-time boards have a source`,
			board.Kind ~= "AllTime" or board.Source ~= nil
		)
		check(`{board.Id}: ById finds it`, LeaderboardConfig.ById[board.Id] == board)
	end
	check("board ids and store names are unique", ok)
	check(
		"eight boards as in GDD 7.1, plus Solo Mode, Most Nights and Top Spender",
		#LeaderboardConfig.Boards == 11
	)
	check("robux format", LeaderboardMath.FormatValue("robux", 12345) == "R$ 12.345")
	check("no Players Defeated board (Q-07)", LeaderboardConfig.ById.PlayersDefeated == nil)
	check("fastest flee boards ascend", LeaderboardConfig.ById.FastestGroupFlee.Order == "Asc")
	check("longest survival descends", LeaderboardConfig.ById.LongestSurvival.Order == "Desc")
	check(
		"only the group flee board is a team board",
		LeaderboardConfig.ById.FastestGroupFlee.Team == true
	)
end

print(`{passed} passed, {failed} failed`)
require("@lune/process").exit(if failed > 0 then 1 else 0)
