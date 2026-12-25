--!nocheck
-- LeaderboardService scenario tests (L6). Runs the REAL LeaderboardService with fake OrderedDataStores; the core
-- services it listens to are small mocks whose signals the tests fire. From the project root:
--   lune run tests/leaderboard_service
-- Covers the L6 acceptance ("top list filled, cached, within the request budget") plus: scores never lowered,
-- unchanged scores not rewritten, weekly XP added once (also after a failed write), session boards only for
-- eligible sessions, Longest Survival rules, fastest Flee (group / solo, team details), exclusion, store failures,
-- request validation and rate limit.

local task = require("@lune/task")
local Harness = require("./support/ServiceHarness")
local MissionMath = require("../src/shared/MissionMath")

local waitFor = Harness.waitFor
local signalMock = Harness.signalMock

local passed, failed = 0, 0
local function check(name: string, condition: boolean)
	if condition then
		passed += 1
	else
		failed += 1
		print("FAIL: " .. name)
	end
end

local MONDAY = 1797181200 + 3600 -- Monday 2026-12-14 01:00 WIB
local WEEK = MissionMath.WeekKey(MONDAY, 7)

local function makeServer(jobId: string, backend, overrides, systemModules)
	local session = {
		StateChanged = signalMock(),
		Ended = signalMock(),
		Eliminated = signalMock(),
		Wiped = signalMock(),
		inSession = true,
	}
	function session.IsInSession()
		return session.inSession
	end
	function session.IsSpectator()
		return false
	end
	function session.GetSessionId()
		return "S1"
	end
	local stats, xps = {}, {}
	local mocks = {
		SessionService = session,
		GroupService = {
			GetGroupOf = function(player)
				if player.inGroup ~= false then
					return { id = "g" .. player.UserId }
				end
				return nil
			end,
		},
		PlayerStatsService = {
			GetLifetime = function(player)
				return stats[player.UserId]
			end,
		},
		ProgressionService = {
			Get = function(player)
				local xp = xps[player.UserId]
				return if xp then { xp = xp, robuxSpent = xp // 10 } else nil
			end,
		},
		RewardService = { Granted = signalMock() },
		ResourceService = { Gathered = signalMock() },
		CraftingService = { Crafted = signalMock() },
		BuildingService = { PiecePlaced = signalMock() },
		CombatService = { DamageDealt = signalMock() },
		VictoryService = { Recorded = signalMock() },
		PhaseService = { PhaseChanged = signalMock() },
	}
	local leaderboard = {
		ScanTickSeconds = 0.03,
		FirstScanDelaySeconds = 0.05,
		WriteIntervalSeconds = 0.2,
		WriteSpacingSeconds = 0.005,
		ReadSpacingSeconds = 0,
		BackoffSeconds = 0.005,
		FlushTimeoutSeconds = 3,
		EndFlushDelaySeconds = 0.05,
		SurvivalTickSeconds = 0.02,
		MaxTickGapSeconds = 100000,
		ActiveWindowSeconds = 100000,
		RefreshSeconds = 9999,
		NameLookupSeconds = 5,
	}
	for key, value in overrides or {} do
		leaderboard[key] = value
	end
	local server = Harness.newServer(jobId, backend, {
		config = { Leaderboard = leaderboard },
		services = { "LeaderboardService" },
		systemModules = systemModules,
		mocks = mocks,
	})
	server.clock.now = MONDAY
	server.session = session
	server.stats = stats
	server.xps = xps
	server.mocks = mocks
	server.board = server.services.LeaderboardService
	return server
end

local function addPlayer(server, userId: number, name: string?)
	local player = server.join(userId)
	player.Name = name or ("P" .. userId)
	player.hp = 100
	player.Character = {
		FindFirstChildOfClass = function()
			return { Health = player.hp }
		end,
	}
	return player
end

local function bucket(backend, store: string, scope: string)
	return backend.ordered[store .. "|" .. scope] or {}
end

local function startSession(server)
	server.session.StateChanged:Fire("InSession", "Starting")
	task.wait(0.1) -- beginSession ran and the first survival ticks saw everybody alive
end

local function endSession(server)
	server.session.Ended:Fire("Timeout")
	task.wait(0.15)
	server.board.FlushAll()
end

local function advance(server, seconds: number)
	server.serverTime += seconds
	task.wait(0.1) -- at least one survival tick
end

local function lastPush(server, player)
	return server.lastPayload(player)
end

-- 1. All-time boards ------------------------------------------------------------------------------------------------
do
	local backend = Harness.newBackend()
	local server = makeServer("A", backend)
	local a, b = addPlayer(server, 1001, "Alpha"), addPlayer(server, 1002, "Bravo")
	server.stats[1001] = { nightsSurvived = 3, successfulEscapes = 0, ctfVictories = 0 }
	server.stats[1002] = { nightsSurvived = 9, successfulEscapes = 1, ctfVictories = 0 }
	server.xps[1001] = 500
	server.xps[1002] = 1200
	local xpStore = "Leaderboard_RankXP_v1"
	local nightsStore = "Leaderboard_NightsSurvived_v1"

	check(
		"all-time: scores are written after the first scan",
		waitFor(function()
			return bucket(backend, xpStore, "global")["1001"] == 500
				and bucket(backend, nightsStore, "global")["1002"] == 9
		end)
	)
	check(
		"all-time: zero scores are not written",
		bucket(backend, "Leaderboard_CtfVictories_v1", "global")["1001"] == nil
	)
	check(
		"all-time: a 0 escapes player is not on the board, 1 escape is",
		waitFor(function()
			return bucket(backend, "Leaderboard_SuccessfulEscapes_v1", "global")["1001"] == nil
				and bucket(backend, "Leaderboard_SuccessfulEscapes_v1", "global")["1002"] == 1
		end)
	)

	-- unchanged scores cost nothing
	task.wait(0.2)
	local writes = backend.orderedWrites
	task.wait(0.6)
	check("all-time: unchanged scores are not written again", backend.orderedWrites == writes)

	-- growth is written; a lower number never overwrites
	server.xps[1001] = 800
	check(
		"all-time: growth is written",
		waitFor(function()
			return bucket(backend, xpStore, "global")["1001"] == 800
		end)
	)
	server.xps[1001] = 100 -- e.g. a bug or a stale read
	task.wait(0.5)
	check(
		"all-time: a lower score never replaces the record",
		bucket(backend, xpStore, "global")["1001"] == 800
	)

	-- a record written by another server that is higher stays
	bucket(backend, xpStore, "global")["1002"] = 5000
	server.xps[1002] = 1300
	task.wait(0.5)
	check(
		"all-time: a higher stored record is kept",
		bucket(backend, xpStore, "global")["1002"] == 5000
	)
	bucket(backend, xpStore, "global")["1002"] = 1200

	-- invalid numbers are ignored
	server.xps[1001] = 0 / 0
	task.wait(0.4)
	check("all-time: NaN is ignored", bucket(backend, xpStore, "global")["1001"] == 800)
	server.xps[1001] = 800

	-- top list: sorted, named, cached
	check("top: refresh works", server.board.Refresh("RankXp"))
	local payload = server.board.GetPayload(a, "RankXp")
	check("top: payload is available", payload.available and payload.updatedAt > 0)
	check("top: two rows", #payload.rows == 2)
	check(
		"top: sorted descending",
		payload.rows[1].userId == 1002 and payload.rows[2].userId == 1001
	)
	check("top: ranks and names", payload.rows[1].rank == 1 and payload.rows[1].name == "Bravo")
	check("top: my position", payload.mine.rank == 2 and payload.mine.value == 800)

	local requests = backend.orderedRequests
	for _ = 1, 20 do
		server.board.GetPayload(a, "RankXp")
		server.board.GetPayload(b, "NightsSurvived")
	end
	check(
		"cache: requests for all-time boards cost no DataStore calls",
		backend.orderedRequests == requests
	)

	-- unknown ids and garbage never reach the store
	local bad = server.board.GetPayload(a, "Nope")
	check("payload: unknown board is unavailable", not bad.available and #bad.rows == 0)

	check(
		"top spender: the saved Robux total is written",
		bucket(backend, "Leaderboard_TopSpender_v1", "global")["1001"] == 80
	)

	-- a player below the page still sees their own number
	server.stats[1001].nightsSurvived = 4
	check(
		"mine: live value for an all-time board",
		server.board.GetPayload(a, "NightsSurvived").mine.value == 4
	)

	-- remote handler
	local remote = server.remotes.LeaderboardRequest
	local before = #server.pushes
	remote.OnServerEvent:Fire(a, "RankXp")
	check(
		"remote: a valid request is answered",
		waitFor(function()
			return #server.pushes > before
		end)
	)
	local answer = lastPush(server, a)
	check("remote: answer carries the board", answer.boardId == "RankXp" and #answer.rows == 2)
	local count = #server.pushes
	remote.OnServerEvent:Fire(a, 123)
	remote.OnServerEvent:Fire(a, "Nope")
	remote.OnServerEvent:Fire(a, string.rep("x", 100))
	remote.OnServerEvent:Fire(a, { "RankXp" })
	task.wait(0.15)
	check("remote: wrong types and unknown boards are ignored", #server.pushes == count)
	for _ = 1, 10 do
		remote.OnServerEvent:Fire(b, "RankXp")
	end
	task.wait(0.3)
	local answers = 0
	for _, push in server.pushes do
		if push.player == b then
			answers += 1
		end
	end
	check("remote: requests are rate limited", answers <= 6 and answers >= 1)

	-- exclusion
	server.board.Exclude(1002)
	check("exclude: marks the account", server.board.IsExcluded(1002))
	check(
		"exclude: the account disappears from the store",
		waitFor(function()
			return bucket(backend, xpStore, "global")["1002"] == nil
		end)
	)
	local after = server.board.GetPayload(a, "RankXp")
	check(
		"exclude: rows are filtered at once and re-ranked",
		#after.rows == 1 and after.rows[1].userId == 1001 and after.rows[1].rank == 1
	)
	server.xps[1002] = 99999
	task.wait(0.5)
	check(
		"exclude: nothing is written for them again",
		bucket(backend, xpStore, "global")["1002"] == nil
	)
end

-- 2. Weekly XP ------------------------------------------------------------------------------------------------------
do
	local backend = Harness.newBackend()
	local server = makeServer("B", backend)
	local a = addPlayer(server, 2001, "Weekly")
	local store = "Leaderboard_WeeklyXP_v1"
	local scope = "w" .. WEEK
	server.mocks.RewardService.Granted:Fire(a, { xp = 40, coins = 0 })
	server.mocks.RewardService.Granted:Fire(a, { xp = 40, coins = 0 })
	server.mocks.RewardService.Granted:Fire(a, { xp = 0, coins = 50 }) -- coins only: no XP, no weekly score
	check(
		"weekly: XP is added up into the week scope",
		waitFor(function()
			return bucket(backend, store, scope)["2001"] == 80
		end)
	)
	task.wait(0.5)
	check("weekly: flushed once, not again and again", bucket(backend, store, scope)["2001"] == 80)

	-- more XP adds on top
	server.mocks.RewardService.Granted:Fire(a, { xp = 20, coins = 0 })
	check(
		"weekly: later XP adds to the same week",
		waitFor(function()
			return bucket(backend, store, scope)["2001"] == 100
		end)
	)

	-- a failed write is retried and counted exactly once
	backend.orderedFail = 3 -- all attempts of one job
	server.mocks.RewardService.Granted:Fire(a, { xp = 7, coins = 0 })
	check(
		"weekly: after a failed write the XP is still added, once",
		waitFor(function()
			return bucket(backend, store, scope)["2001"] == 107
		end, 4)
	)
	task.wait(0.5)
	check("weekly: no double count after the retry", bucket(backend, store, scope)["2001"] == 107)

	-- leaving flushes the rest
	server.mocks.RewardService.Granted:Fire(a, { xp = 3, coins = 0 })
	server.leave(a)
	check(
		"weekly: leaving flushes the pending XP",
		waitFor(function()
			return bucket(backend, store, scope)["2001"] == 110
		end)
	)

	-- a new week uses a new scope and starts at zero
	server.clock.now = MONDAY + 7 * 86400
	local b = addPlayer(server, 2002, "Next")
	server.mocks.RewardService.Granted:Fire(b, { xp = 15, coins = 0 })
	check("weekly: next week is a fresh scope, last week stays", waitFor(function()
		return bucket(backend, store, "w" .. (WEEK + 1))["2002"] == 15
	end) and bucket(backend, store, scope)["2001"] == 110)
	local payload = server.board.GetPayload(b, "WeeklyXp")
	check("weekly: a stale list is never shown as the new week", #payload.rows == 0)
	check("weekly: my weekly score", payload.mine.value == 15)
end

-- 3. Session boards -------------------------------------------------------------------------------------------------
do
	local backend = Harness.newBackend()
	local server = makeServer("C", backend)
	local players = {}
	for index = 1, 4 do
		players[index] = addPlayer(server, 3000 + index, "S" .. index)
	end
	local a, b, c, d = players[1], players[2], players[3], players[4]
	local survival = "Leaderboard_LongestSurvival_v1"
	local group = "Leaderboard_FastestGroupFlee_v1"
	local solo = "Leaderboard_FastestSoloFlee_v1"
	startSession(server)
	local started = server.serverTime

	-- a idles (nothing to count), b gathers, c builds, d fights
	server.mocks.ResourceService.Gathered:Fire(b, "Tree", "Wood", 1)
	server.mocks.BuildingService.PiecePlaced:Fire("p1", "Wall", "base1", c)
	server.mocks.CombatService.DamageDealt:Fire(d)
	advance(server, 120)
	-- c dies and respawns
	c.hp = 0
	advance(server, 1)
	c.hp = 100
	advance(server, 1)
	server.mocks.BuildingService.PiecePlaced:Fire("p2", "Wall", "base1", c)
	advance(server, 30)

	-- b flees as a solo
	server.mocks.VictoryService.Recorded:Fire({
		type = "Flee",
		playerIds = { 3002 },
		sessionTime = started + 700,
		night = 1,
		winnerName = "S2",
		playerNames = { "S2" },
	})
	-- a and d flee as a team
	server.mocks.VictoryService.Recorded:Fire({
		type = "Flee",
		playerIds = { 3004, 3001 },
		sessionTime = started + 900,
		night = 2,
		winnerName = "Tim Alfa",
		playerNames = { "S4", "S1" },
	})
	-- a slower team record afterwards must not replace the faster one
	server.mocks.VictoryService.Recorded:Fire({
		type = "Flee",
		playerIds = { 3004, 3001 },
		sessionTime = started + 1500,
		night = 4,
		winnerName = "Tim Lambat",
		playerNames = { "S4", "S1" },
	})
	task.wait(0.2)
	endSession(server)

	check("survival: an idle player gets no record", bucket(backend, survival, "c1")["3001"] == nil)
	check("survival: gathering counts as activity", bucket(backend, survival, "c1")["3002"] == 152)
	check(
		"survival: hitting something counts as activity",
		bucket(backend, survival, "c1")["3004"] == 152
	)
	check(
		"survival: being down does not end the stay",
		bucket(backend, survival, "c1")["3003"] == 152
	)
	check("flee: solo record goes to the solo board", bucket(backend, solo, "c1")["3002"] == 700)
	check(
		"flee: group record is keyed by the lowest member id",
		bucket(backend, group, "c1")["3001"] == 900
	)
	check(
		"flee: the group record is not on the solo board",
		bucket(backend, solo, "c1")["3001"] == nil
	)
	local detail = backend.entries["FastestGroupFlee_c1_3001"]
	check("flee: team details are saved with the record", detail and detail.teamName == "Tim Alfa")
	check(
		"flee: the slower record changed nothing",
		detail and detail.seconds == 900 and detail.night == 2
	)

	-- boards show the team
	server.board.Refresh("FastestGroupFlee")
	local payload = server.board.GetPayload(a, "FastestGroupFlee")
	check(
		"team board: one row with the team name",
		#payload.rows == 1 and payload.rows[1].name == "Tim Alfa"
	)
	check(
		"team board: members are listed",
		payload.rows[1].members and #payload.rows[1].members == 2
	)
	check(
		"team board: every member finds their rank",
		payload.mine.rank == 1 and payload.mine.value == 900
	)
	check(
		"team board: another member too",
		server.board.GetPayload(d, "FastestGroupFlee").mine.rank == 1
	)
	check(
		"team board: a non-member has no rank",
		server.board.GetPayload(c, "FastestGroupFlee").mine.rank == nil
	)
	check(
		"fastest board orders ascending",
		(function()
			bucket(backend, group, "c1")["3002"] = 800
			backend.entries["FastestGroupFlee_c1_3002"] = nil
			server.board.Refresh("FastestGroupFlee")
			local rows = server.board.GetTop("FastestGroupFlee")
			return rows[1].userId == 3002 and rows[2].userId == 3001
		end)()
	)
	check(
		"team board: missing details fall back to a name",
		server.board.GetTop("FastestGroupFlee")[1].name ~= ""
	)

	-- solo board and "mine" for a session board come from one cached GetAsync
	server.board.Refresh("FastestSoloFlee")
	local soloPayload = server.board.GetPayload(b, "FastestSoloFlee")
	check("solo board: the row", #soloPayload.rows == 1 and soloPayload.rows[1].value == 700)
	local requests = backend.orderedRequests
	for _ = 1, 10 do
		server.board.GetPayload(b, "LongestSurvival")
	end
	check(
		"mine: a session board costs one lookup, then the cache",
		backend.orderedRequests - requests <= 1
	)

	-- the next session on another config version starts empty
	check(
		"config version: records live in their own scope",
		bucket(backend, survival, "c2")["3002"] == nil
	)
end

-- 4. Short and ineligible sessions ----------------------------------------------------------------------------------
do
	local backend = Harness.newBackend()
	local server = makeServer("D", backend)
	local a = addPlayer(server, 4001)
	local b = addPlayer(server, 4002)
	local c = addPlayer(server, 4003) -- three players: below the minimum of four
	startSession(server)
	local started = server.serverTime
	server.mocks.ResourceService.Gathered:Fire(a, "Tree", "Wood", 1)
	advance(server, 300)
	server.mocks.VictoryService.Recorded:Fire({
		type = "Flee",
		playerIds = { 4002 },
		sessionTime = started + 700,
		night = 1,
		winnerName = "x",
		playerNames = { "x" },
	})
	endSession(server)
	check(
		"ineligible: a session below the minimum writes no records",
		next(bucket(backend, "Leaderboard_LongestSurvival_v1", "c1")) == nil
			and next(bucket(backend, "Leaderboard_FastestSoloFlee_v1", "c1")) == nil
	)
end

do
	local backend = Harness.newBackend()
	local server = makeServer("E", backend)
	local players = {}
	for index = 1, 4 do
		players[index] = addPlayer(server, 5000 + index)
	end
	startSession(server)
	server.mocks.ResourceService.Gathered:Fire(players[1], "Tree", "Wood", 1)
	advance(server, 30) -- under MinRecordSeconds (60)
	server.mocks.ResourceService.Gathered:Fire(players[2], "Tree", "Wood", 1)
	advance(server, 100)
	-- player 2 leaves in the middle: the run so far counts
	server.leave(players[2])
	task.wait(0.2)
	endSession(server)
	check(
		"short run: nothing under the minimum is written",
		bucket(backend, "Leaderboard_LongestSurvival_v1", "c1")["5001"] == 130
	)
	check(
		"short run: ... (100 s run of the second player)",
		bucket(backend, "Leaderboard_LongestSurvival_v1", "c1")["5002"] == 100
	)
end

do
	-- fled players stop accruing; spectators and players without a group are never tracked
	local backend = Harness.newBackend()
	local server = makeServer("F", backend)
	local players = {}
	for index = 1, 4 do
		players[index] = addPlayer(server, 6000 + index)
	end
	local lobbyGuy = addPlayer(server, 6099)
	lobbyGuy.inGroup = false
	startSession(server)
	server.mocks.ResourceService.Gathered:Fire(players[1], "Tree", "Wood", 1)
	server.mocks.ResourceService.Gathered:Fire(lobbyGuy, "Tree", "Wood", 1)
	advance(server, 100)
	server.mocks.VictoryService.Recorded:Fire({
		type = "Flee",
		playerIds = { 6001 },
		sessionTime = server.serverTime,
		night = 1,
		winnerName = "x",
		playerNames = { "x" },
	})
	server.mocks.ResourceService.Gathered:Fire(players[1], "Tree", "Wood", 1)
	advance(server, 500)
	endSession(server)
	local survival = bucket(backend, "Leaderboard_LongestSurvival_v1", "c1")
	check("flee: a fled player's survival stops at the flee", survival["6001"] == 100)
	check("lobby: players without a group are not tracked", survival["6099"] == nil)
end

-- 5. Store failures, budget ----------------------------------------------------------------------------------------
do
	local backend = Harness.newBackend()
	backend.orderedFail = 1000 -- the store is down from the start
	local server = makeServer("G", backend)
	local a = addPlayer(server, 7001)
	server.xps[7001] = 300
	task.wait(0.3)
	local payload = server.board.GetPayload(a, "RankXp")
	check(
		"down: the board reports unavailable and nothing throws",
		payload.available == false and #payload.rows == 0
	)
	check(
		"down: no data was written",
		next(bucket(backend, "Leaderboard_RankXP_v1", "global")) == nil
	)
	backend.orderedFail = 0
	check(
		"down: the score is written once the store is back",
		waitFor(function()
			return bucket(backend, "Leaderboard_RankXP_v1", "global")["7001"] == 300
		end, 4)
	)
	check("down: refresh recovers", server.board.Refresh("RankXp"))
	check("down: list is available again", server.board.GetPayload(a, "RankXp").available)

	-- a failed refresh keeps the old list
	backend.orderedFail = 1
	check("down: a failed refresh returns false", server.board.Refresh("RankXp") == false)
	check("down: ... and keeps the previous rows", #server.board.GetPayload(a, "RankXp").rows == 1)
end

do
	local backend = Harness.newBackend()
	local server = makeServer("H", backend)
	local a = addPlayer(server, 8001)
	backend.budget = 0 -- no write budget
	server.xps[8001] = 10
	task.wait(0.4)
	check(
		"budget: the queue waits while the write budget is empty",
		next(bucket(backend, "Leaderboard_RankXP_v1", "global")) == nil
	)
	backend.budget = 100
	check(
		"budget: ... and writes when it is back",
		waitFor(function()
			return bucket(backend, "Leaderboard_RankXP_v1", "global")["8001"] == 10
		end, 3)
	)
end

do
	-- many players: writes stay one per board and player, never one per event
	local backend = Harness.newBackend()
	local server = makeServer("I", backend)
	local a = addPlayer(server, 9001)
	for xp = 1, 200 do
		server.xps[9001] = xp
	end
	for _ = 1, 100 do
		server.mocks.RewardService.Granted:Fire(a, { xp = 1, coins = 0 })
	end
	task.wait(0.8)
	check("budget: 100 XP events become a few writes, not 100", backend.orderedWrites <= 6)
	check(
		"budget: and the numbers are right",
		bucket(backend, "Leaderboard_WeeklyXP_v1", "w" .. WEEK)["9001"] == 100
	)
end

-- Most Nights: one per dawn for everybody still in the match who did something.
do
	local backend = Harness.newBackend()
	local server = makeServer("N", backend)
	local p = {}
	for index = 1, 4 do
		p[index] = addPlayer(server, 9200 + index)
	end
	startSession(server)
	local function dawn(night: number)
		advance(server, 500)
		server.mocks.PhaseService.PhaseChanged:Fire({ name = "Day", night = night })
		advance(server, 1)
	end
	server.mocks.PhaseService.PhaseChanged:Fire({ name = "Day", night = 0 })
	advance(server, 1)
	for _, player in p do
		server.mocks.ResourceService.Gathered:Fire(player)
	end
	dawn(1)
	advance(server, 5)
	server.mocks.ResourceService.Gathered:Fire(p[1])
	server.mocks.ResourceService.Gathered:Fire(p[2])
	server.session.Eliminated:Fire(p[2]) -- its team lost during night 2
	dawn(2)
	task.wait(0.3)
	local best = bucket(backend, "Leaderboard_MostNights_v1", "c1")
	check("nights: two dawns = 2", best["9201"] == 2)
	check("nights: a beaten player keeps the nights before", best["9202"] == 1)
	check("nights: an idle night does not count", best["9203"] == 1)
	endSession(server)
end

-- Solo Mode: one player is enough, but only for its own board.
do
	local backend = Harness.newBackend()
	local server = makeServer("Solo", backend, { MinSessionPlayers = 4 }, {
		MatchMode = {
			IsSolo = function()
				return true
			end,
		},
	})
	local a = addPlayer(server, 9101)
	startSession(server)
	server.mocks.ResourceService.Gathered:Fire(a)
	advance(server, 300)
	server.mocks.VictoryService.Recorded:Fire({
		type = "Flee",
		playerIds = { 9101 },
		playerNames = { "P9101" },
		sessionTime = server.serverTime,
		night = 3,
		winnerName = "P9101",
	})
	endSession(server)
	local best = bucket(backend, "Leaderboard_SoloSurvival_v1", "c1")["9101"]
	check("solo mode: the stay is on the solo board", best ~= nil and best >= 299)
	check(
		"solo mode: nothing on the main boards",
		next(bucket(backend, "Leaderboard_LongestSurvival_v1", "c1")) == nil
			and next(bucket(backend, "Leaderboard_FastestSoloFlee_v1", "c1")) == nil
	)
end

print(`{passed} passed, {failed} failed`)
-- exit explicitly: the service loops would keep Lune alive forever
require("@lune/process").exit(if failed > 0 then 1 else 0)
