--!nocheck
-- AnalyticsService scenario tests (L11). Runs the REAL AnalyticsService on the REAL ProgressionService with a fake DataStore;
-- Reward / Shop / Tutorial / Session / Telemetry are mocks whose signals the tests fire. Run from the project root:
--   lune run tests/analytics_service
-- Covers: firstSeenAt is stamped once (never moved), the visit line labels new / d1 / d7 / other, no visit line for a player
-- without data, one visit per stay, the metrics line (sources, missions, shop funnel, level distribution), that counters reset
-- after a flush, flush at session end, the tutorial_end line, and the disabled switch. It must never touch rewards or data.

local process = require("@lune/process")
local task = require("@lune/task")
local Harness = require("./support/ServiceHarness")

local waitFor = Harness.waitFor
local newBackend = Harness.newBackend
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

local DAY = 86400
local START = 1797613200 + 3600 -- Saturday 2026-12-19 01:00 WIB

local function makeServer(jobId: string, backend, analytics, clockNow: number?)
	local telemetry = { lines = {} }
	function telemetry.Log(event, fields)
		table.insert(telemetry.lines, { event = event, fields = fields })
	end
	local mocks = {
		TelemetryService = telemetry,
		SessionService = {
			Ended = signalMock(),
			Eliminated = signalMock(),
			GetSessionId = function()
				return "S1"
			end,
			StateChanged = signalMock(),
		},
		RewardService = { Granted = signalMock() },
		ShopService = { Viewed = signalMock(), Purchased = signalMock() },
		TutorialService = { Completed = signalMock() },
	}
	local config = {
		Progression = {
			AutosaveSeconds = 999,
			Retries = 3,
			BackoffSeconds = 0.02,
			FlushTimeoutSeconds = 3,
			LockWaitSeconds = 0.3,
			LockRetrySeconds = 0.05,
			PushDebounceSeconds = 0.02,
		},
		Analytics = { FlushSeconds = 999 },
	}
	for key, value in analytics or {} do
		config.Analytics[key] = value
	end
	local server = Harness.newServer(jobId, backend, {
		config = config,
		services = { "ProgressionService", "AnalyticsService" },
		mocks = mocks,
		now = clockNow or START, -- the service reads the clock while it loads
	})
	server.clock.now = clockNow or START
	server.telemetry = telemetry
	server.mocks = mocks
	server.progression = server.services.ProgressionService
	server.analytics = server.services.AnalyticsService
	return server
end

local function joined(server, userId: number)
	local player = server.join(userId)
	waitFor(function()
		return server.progression.IsAvailable(player)
	end)
	task.wait(0.08)
	return player
end

local function lines(server, event: string)
	local out = {}
	for _, line in server.telemetry.lines do
		if line.event == event then
			table.insert(out, line.fields)
		end
	end
	return out
end

local function leaveAndSave(server, backend, player)
	server.progression.Flush(player)
	server.leave(player)
	waitFor(function()
		return backend.data["Player_" .. player.UserId] ~= nil
			and backend.data["Player_" .. player.UserId].lock == nil
	end)
end

-- 1. First visit stamps firstSeenAt; later visits label d1 / d7 / other and never move the stamp.
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	local first = a.progression.Get(p).firstSeenAt
	check("firstSeenAt is stamped with the current time", first == START)
	local v = lines(a, "visit")
	check("one visit line", #v == 1)
	check(
		"first visit is labelled new, day 0",
		v[1].retention == "new" and v[1].dayIndex == 0 and v[1].userId == 1
	)
	check(
		"the visit carries level and tutorialDone",
		v[1].level == 1 and v[1].tutorialDone == false
	)
	leaveAndSave(a, backend, p)

	local function revisit(jobId: string, offsetDays: number)
		local server = makeServer(jobId, backend, nil, START + offsetDays * DAY)
		local player = joined(server, 1)
		local visit = lines(server, "visit")[1]
		local stamp = server.progression.Get(player).firstSeenAt
		leaveAndSave(server, backend, player)
		return visit, stamp
	end
	local d1, stamp1 = revisit("B", 1)
	check("a day later: d1", d1 ~= nil and d1.retention == "d1" and d1.dayIndex == 1)
	check("the stamp did not move", stamp1 == first)
	local d3 = revisit("C", 3)
	check("three days later: other", d3.retention == "other" and d3.dayIndex == 3)
	local d7, stamp7 = revisit("D", 7)
	check("seven days later: d7", d7.retention == "d7" and d7.dayIndex == 7 and stamp7 == first)
	local d9 = revisit("E", 9)
	check("nine days later: other", d9.retention == "other")
	check(
		"the stamp is still the first visit in the store",
		backend.data.Player_1.firstSeenAt == first
	)
	local sameDay = revisit("F", 0)
	check(
		"rejoining the same day: new again, same account",
		sameDay.retention == "new" and sameDay.dayIndex == 0
	)
end

-- 2. Late-evening first visit: "d1" means the next calendar day in WIB, not 24 hours.
do
	local backend = newBackend()
	local late = START + 22 * 3600 + 30 * 60 -- 23:30 WIB on the first day
	local a = makeServer("A", backend, nil, late)
	local p = joined(a, 5)
	leaveAndSave(a, backend, p)
	local b = makeServer("B", backend, nil, late + 40 * 60) -- 00:10 next day
	joined(b, 5)
	check("40 minutes later but past midnight WIB is d1", lines(b, "visit")[1].retention == "d1")
end

-- 3. One visit line per stay; no line without data.
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	a.progression.Loaded:Fire(p)
	a.progression.Loaded:Fire(p)
	task.wait(0.05)
	check("Loaded firing again does not add visit lines", #lines(a, "visit") == 1)
	check("and the stamp is not rewritten", a.progression.Get(p).firstSeenAt == START)

	leaveAndSave(a, backend, p)
	a.clock.now = START + DAY
	local again = joined(a, 1)
	local visits = lines(a, "visit")
	check(
		"leaving and coming back to the same server is a new visit",
		#visits == 2 and visits[2].retention == "d1" and again ~= nil
	)

	local down = newBackend()
	down.failNext = 50 -- every load attempt fails: the player has no data
	local b = makeServer("B", down)
	local q = b.join(9)
	task.wait(0.4)
	check("no data: no visit line", #lines(b, "visit") == 0)
	check("no data: nothing was saved", down.writes == 0)
	check("no data: the service did not crash", b.progression.IsAvailable(q) == false)
end

-- 4. Metrics line.
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p1 = joined(a, 1)
	local p2 = joined(a, 2)
	a.progression.Mutate(p2, function(data)
		data.level = 7
		return true
	end)
	local R = a.mocks.RewardService.Granted
	R:Fire(p1, { source = "SessionEnd", coins = 50, xp = 0 })
	R:Fire(p2, { source = "SessionEnd", coins = 50, xp = 0 })
	R:Fire(p1, { source = "XpNight", coins = 0, xp = 120 })
	R:Fire(p1, { source = "Mission", coins = 30, xp = 20 })
	R:Fire(p1, { source = "Mission", coins = 20, xp = 0 })
	R:Fire(p2, { source = "Mission", coins = 30, xp = 0 })
	R:Fire(p2, { source = "RankUp", coins = -5, xp = 0 }) -- negative never counts as income
	local S = a.mocks.ShopService
	S.Viewed:Fire(p1)
	S.Viewed:Fire(p1)
	S.Viewed:Fire(p2)
	S.Purchased:Fire(p1, "SkinDusk", "Coins", 300)
	S.Purchased:Fire(p1, "TagLoneWolf", "Coins", 200)
	S.Purchased:Fire(p2, "TrailMoon", "Robux", 99)
	task.wait(0.05)
	a.clock.now = START + 600
	a.analytics.Flush()
	local m = lines(a, "metrics")
	check("one metrics line", #m == 1)
	local x = m[1]
	check("window length", x.windowSeconds >= 0)
	check("players online", x.playersOnline == 2)
	check(
		"coins by source",
		x.coinsBySource.SessionEnd == 100
			and x.coinsBySource.Mission == 80
			and x.coinsBySource.RankUp == nil
	)
	check("xp by source", x.xpBySource.XpNight == 120 and x.xpBySource.Mission == 20)
	check("missions claimed and distinct players", x.missionsClaimed == 3 and x.missionPlayers == 2)
	check("shop viewers are distinct", x.shopViewers == 2)
	check("shop buyers are distinct", x.shopBuyers == 2)
	check(
		"purchases and spend per currency",
		x.purchases.Coins == 2
			and x.purchases.Robux == 1
			and x.spend.Coins == 500
			and x.spend.Robux == 99
	)
	check("level distribution", x.levels["1-4"] == 1 and x.levels["5-9"] == 1)

	a.analytics.Flush()
	local y = lines(a, "metrics")[2]
	check(
		"counters reset after a flush",
		next(y.coinsBySource) == nil
			and next(y.xpBySource) == nil
			and y.missionsClaimed == 0
			and y.missionPlayers == 0
	)
	check(
		"shop counters reset",
		y.shopViewers == 0
			and y.shopBuyers == 0
			and next(y.purchases) == nil
			and next(y.spend) == nil
	)
	check("the first line was not changed by the reset", x.coinsBySource.SessionEnd == 100)
	check("the level snapshot is not a counter", y.levels["5-9"] == 1)

	-- the end of a session flushes too
	R:Fire(p1, { source = "SessionEnd", coins = 50, xp = 0 })
	a.mocks.SessionService.Ended:Fire("Timeout")
	task.wait(0.05)
	local z = lines(a, "metrics")[3]
	check("session end flushes the metrics", z ~= nil and z.coinsBySource.SessionEnd == 50)
end

-- 5. Tutorial line.
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	a.mocks.TutorialService.Completed:Fire(p, "Finished")
	a.mocks.TutorialService.Completed:Fire(p, "Skipped")
	task.wait(0.03)
	local t = lines(a, "tutorial_end")
	check(
		"tutorial endings are logged",
		#t == 2 and t[1].how == "Finished" and t[2].how == "Skipped" and t[1].userId == 1
	)
end

-- 6. It never changes rewards or balances, and does not touch anything but firstSeenAt.
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	a.mocks.RewardService.Granted:Fire(p, { source = "Mission", coins = 999, xp = 999 })
	a.mocks.ShopService.Purchased:Fire(p, "SkinDusk", "Coins", 300)
	a.analytics.Flush()
	local data = a.progression.Get(p)
	check(
		"analytics did not change the balance",
		data.coins == 0 and data.xp == 0 and data.level == 1
	)
end

-- 7. Disabled.
do
	local backend = newBackend()
	local a = makeServer("A", backend, { Enabled = false })
	local p = joined(a, 1)
	a.mocks.TutorialService.Completed:Fire(p, "Finished")
	a.mocks.SessionService.Ended:Fire("Timeout")
	task.wait(0.05)
	check("disabled: no lines at all", #a.telemetry.lines == 0)
	check("disabled: no stamp", a.progression.Get(p).firstSeenAt == 0)
end

print(`analytics_service: {passed} passed, {failed} failed`)
process.exit(if failed > 0 then 1 else 0)
