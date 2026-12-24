--!nocheck
-- LiveOpsService scenario tests (L11). Runs the REAL LiveOpsService with the REAL RewardService and ProgressionService on a
-- fake DataStore (one store per name) and a fake MessagingService; Session / Group / Telemetry are small mocks. Run from the
-- project root:   lune run tests/liveops_service
-- Covers: the built-in weekend double XP (WIB clock, only gameplay income, session cap grows with it, the audit log keeps the
-- requested amount), a remote record (overrides apply and are restored when removed, events add), safety (garbled / newer /
-- unreadable records keep the current state, bad entries are dropped while good ones apply, out-of-range numbers never
-- apply), Publish (validates, writes once, pings other servers, never overwrites a newer record), the MessagingService
-- refresh, and the disabled switch.

local process = require("@lune/process")
local task = require("@lune/task")
local Harness = require("./support/ServiceHarness")

local waitFor = Harness.waitFor
local newBackend = Harness.newBackend

local passed, failed = 0, 0
local function check(name: string, condition: boolean)
	if condition then
		passed += 1
	else
		failed += 1
		print("FAIL: " .. name)
	end
end

-- Reference epochs (python, UTC+7): Saturday 2026-12-19 00:00 WIB and Monday 2026-12-21 00:00 WIB.
local SAT = 1797613200 + 3600 -- Saturday 01:00 WIB
local MON = 1797786000 + 3600 -- Monday 01:00 WIB

local function makeServer(jobId: string, backend, liveops)
	local session = {
		id = "S1",
		Ended = Harness.signalMock(),
		Eliminated = Harness.signalMock(),
		StateChanged = Harness.signalMock(),
	}
	function session.GetSessionId()
		return session.id
	end
	local telemetry = { lines = {} }
	function telemetry.Log(event, fields)
		table.insert(telemetry.lines, { event = event, fields = fields })
	end
	local messaging = { published = {}, subscribers = {} }
	function messaging:SubscribeAsync(topic, callback)
		messaging.subscribers[topic] = callback
	end
	function messaging:PublishAsync(topic, message)
		table.insert(messaging.published, { topic = topic, message = message })
	end
	backend.separate = true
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
		LiveOps = {
			RefreshSeconds = 999, -- tests call Refresh() themselves
			Retries = 2,
			BackoffSeconds = 0.01,
		},
	}
	for key, value in liveops or {} do
		config.LiveOps[key] = value
	end
	local server = Harness.newServer(jobId, backend, {
		config = config,
		services = { "LiveOpsService", "ProgressionService", "RewardService" },
		mocks = {
			SessionService = session,
			GroupService = {
				GetGroupOf = function(player)
					return { id = "g" .. player.UserId }
				end,
			},
			TelemetryService = telemetry,
		},
		gameServices = { MessagingService = messaging },
	})
	server.session = session
	server.telemetry = telemetry
	server.messaging = messaging
	server.liveops = server.services.LiveOpsService
	server.progression = server.services.ProgressionService
	server.reward = server.services.RewardService
	server.clock.now = SAT
	return server
end

local function joined(server, userId: number)
	local player = server.join(userId)
	waitFor(function()
		return server.progression.IsAvailable(player)
	end)
	return player
end

local function liveopsStore(backend)
	return backend.named("LiveOps_v1")
end

local function warned(server, text: string): boolean
	for _, line in server.warnings do
		if string.find(line, text, 1, true) then
			return true
		end
	end
	return false
end

local function logLine(server, event: string)
	for index = #server.telemetry.lines, 1, -1 do
		if server.telemetry.lines[index].event == event then
			return server.telemetry.lines[index].fields
		end
	end
	return nil
end

-- GameConfig is deep-frozen: live overrides are read through LiveOpsService.GetTunable, never by
-- mutating the config table. These helpers assert that the shipped value stays untouched.
local function endCoins(server)
	return server.liveops.GetTunable(
		"Rewards.SessionEndCoins",
		server.config.Rewards.SessionEndCoins
	)
end
local function tutorialCoins(server)
	return server.liveops.GetTunable("Tutorial.RewardCoins", server.config.Tutorial.RewardCoins)
end

-- 1. Built-in weekend double XP, through the real RewardService.
do
	local backend = newBackend()
	local server = makeServer("A", backend)
	local p = joined(server, 1)
	check(
		"Saturday: Xp x2 for a gameplay source",
		server.liveops.GetMultiplier("Xp", "XpNight") == 2
	)
	check(
		"Saturday: coins are not multiplied",
		server.liveops.GetMultiplier("Coins", "SessionEnd") == 1
	)
	check(
		"Saturday: missions are never multiplied",
		server.liveops.GetMultiplier("Xp", "Mission") == 1
	)
	local active = server.liveops.GetActiveEvents()
	check("active events lists the weekend", #active == 1 and active[1].Id == "WeekendDoubleXp")

	local granted = server.reward.Grant(p, { rewardId = "x1", source = "XpNight", xp = 100 })
	check("a weekend grant pays double", granted.status == "Granted" and granted.xp == 200)
	check("the balance holds the doubled XP", server.progression.Get(p).xp == 200)
	check(
		"the audit log keeps what was requested",
		server.reward.GetLog(1)[1].requestedXp == 100 and server.reward.GetLog(1)[1].xp == 200
	)

	local mission =
		server.reward.Grant(p, { rewardId = "m1", source = "Mission", xp = 100, coins = 10 })
	check("a Mission grant is not multiplied", mission.xp == 100 and mission.coins == 10)
	local coins = server.reward.Grant(p, { rewardId = "c1", source = "SessionEnd", coins = 50 })
	check("session-end coins are not multiplied by an XP event", coins.coins == 50)

	-- The session cap grows with the multiplier (base cap 1500 XP -> 3000 during the event).
	local cap = server.config.Rewards.SessionCapXp
	local total = 200
	for index = 1, 40 do
		local result =
			server.reward.Grant(p, { rewardId = "cap" .. index, source = "XpCraft", xp = 100 })
		if result.status == "Granted" then
			total += result.xp
		end
	end
	check("the doubled cap is reached, not the normal one", total == cap * 2)
	local over = server.reward.Grant(p, { rewardId = "cap-over", source = "XpCraft", xp = 100 })
	check("nothing is paid beyond the doubled cap", over.status == "CapReached")

	-- Monday 01:00 WIB: the event is over.
	server.clock.now = MON
	check("Monday: no multiplier", server.liveops.GetMultiplier("Xp", "XpNight") == 1)
	check("Monday: no active events", #server.liveops.GetActiveEvents() == 0)
	local q = joined(server, 2)
	local monday = server.reward.Grant(q, { rewardId = "x1", source = "XpNight", xp = 100 })
	check("Monday grant pays the plain amount", monday.xp == 100)
	check(
		"a duplicate id is still a Duplicate during an event",
		(function()
			server.clock.now = SAT
			return server.reward.Grant(q, { rewardId = "x1", source = "XpNight", xp = 100 }).status
				== "Duplicate"
		end)()
	)
end

-- 2. A remote record: overrides apply, are restored when removed; events add.
do
	local backend = newBackend()
	local server = makeServer("A", backend)
	local store = liveopsStore(backend)
	check("shipped value before any record", endCoins(server) == 50)

	store.data.Config = {
		schemaVersion = 1,
		overrides = { ["Rewards.SessionEndCoins"] = 80, ["Tutorial.RewardCoins"] = 250 },
		events = {
			{
				Id = "CoinFest",
				Kind = "CoinMultiplier",
				Multiplier = 1.5,
				Sources = { "SessionEnd" },
				Window = { Weekdays = { 6 } },
			},
		},
	}
	local changed = 0
	server.liveops.Changed:Connect(function()
		changed += 1
	end)
	check("Refresh applies a good record", server.liveops.Refresh() == true)
	check(
		"override applied through GetTunable",
		endCoins(server) == 80 and tutorialCoins(server) == 250
	)
	check(
		"the frozen shipped config is untouched",
		server.config.Rewards.SessionEndCoins == 50 and server.config.Tutorial.RewardCoins == 100
	)
	check("GetOverrides lists them", server.liveops.GetOverrides()["Rewards.SessionEndCoins"] == 80)
	check(
		"the remote event runs on Saturday",
		server.liveops.GetMultiplier("Coins", "SessionEnd") == 1.5
	)
	check(
		"the built-in event still runs next to it",
		server.liveops.GetMultiplier("Xp", "XpNight") == 2
	)
	check("Changed fired once", changed == 1)
	check("a config line was logged", logLine(server, "liveops_config") ~= nil)
	server.liveops.Refresh()
	check("an unchanged record does not fire Changed again", changed == 1)

	store.data.Config.overrides = { ["Rewards.SessionEndCoins"] = 90 }
	server.liveops.Refresh()
	check("changing an override updates it", endCoins(server) == 90)
	check(
		"an override that disappeared is restored to the shipped value",
		tutorialCoins(server) == 100
	)

	store.data.Config = nil
	server.liveops.Refresh()
	check(
		"deleting the record restores everything",
		endCoins(server) == 50 and next(server.liveops.GetOverrides()) == nil
	)
	check(
		"deleting the record removes the remote events",
		server.liveops.GetMultiplier("Coins", "SessionEnd") == 1
	)
	check("the built-in schedule survives", server.liveops.GetMultiplier("Xp", "XpNight") == 2)
end

-- 3. Safety: untrusted records.
do
	local backend = newBackend()
	local server = makeServer("A", backend)
	local store = liveopsStore(backend)
	store.data.Config = {
		schemaVersion = 1,
		overrides = { ["Rewards.SessionEndCoins"] = 70 },
		events = {},
	}
	server.liveops.Refresh()
	check("baseline record applied", endCoins(server) == 70)

	store.data.Config = "garbage"
	check("a garbled record is refused", server.liveops.Refresh() == false)
	check("...and the current state stays", endCoins(server) == 70)
	check("...with a warning", warned(server, "garbled"))

	store.data.Config = { schemaVersion = 99, overrides = { ["Rewards.SessionEndCoins"] = 5 } }
	check("a newer schema is refused", server.liveops.Refresh() == false and endCoins(server) == 70)

	store.data.Config = { overrides = { ["Rewards.SessionEndCoins"] = 5 } }
	check(
		"a record without a schemaVersion is refused",
		server.liveops.Refresh() == false and endCoins(server) == 70
	)

	-- An unreadable store keeps the current state.
	store.data.Config = { schemaVersion = 1, overrides = { ["Rewards.SessionEndCoins"] = 60 } }
	local realGet = store.store.GetAsync
	store.store.GetAsync = function()
		error("simulated DataStore failure")
	end
	check("a failed read is not applied", server.liveops.Refresh() == false)
	check("...the previous value stays", endCoins(server) == 70)
	store.store.GetAsync = realGet
	server.liveops.Refresh()
	check("the next good read applies", endCoins(server) == 60)

	-- Bad entries are dropped, good ones still apply.
	store.data.Config = {
		schemaVersion = 1,
		overrides = {
			["Rewards.SessionEndCoins"] = 75,
			["Rewards.MaxSingleGrant"] = 1,
			["Rewards.SessionCapXp"] = 10 ^ 9,
			["Tutorial.RewardCoins"] = "lots",
		},
		events = {
			{
				Id = "Hack",
				Kind = "XpMultiplier",
				Multiplier = 1000,
				Sources = { "XpNight" },
				Window = { Weekdays = { 6 } },
			},
			{
				Id = "Admin",
				Kind = "XpMultiplier",
				Multiplier = 2,
				Sources = { "Admin" },
				Window = { Weekdays = { 6 } },
			},
			{
				Id = "Fine",
				Kind = "XpMultiplier",
				Multiplier = 3,
				Sources = { "XpCraft" },
				Window = { Weekdays = { 6 } },
			},
		},
	}
	server.liveops.Refresh()
	check("the valid override applied", endCoins(server) == 75)
	check("a non-whitelisted number never changes", server.config.Rewards.MaxSingleGrant == 5000)
	check(
		"an out-of-range number never changes",
		server.liveops.GetTunable("Rewards.SessionCapXp", server.config.Rewards.SessionCapXp)
			== 1500
	)
	check("a wrong type never changes", tutorialCoins(server) == 100)
	check("an absurd multiplier is dropped", server.liveops.GetMultiplier("Xp", "XpNight") == 2)
	check(
		"an event on a forbidden source is dropped",
		server.liveops.GetMultiplier("Xp", "Admin") == 1
	)
	check("the valid event still applies", server.liveops.GetMultiplier("Xp", "XpCraft") == 3)
	check("the rejects are reported", warned(server, "rejected config entries"))
end

-- 4. Publish.
do
	local backend = newBackend()
	local server = makeServer("A", backend)
	local store = liveopsStore(backend)
	local ok, problems = server.liveops.Publish({ ["Rewards.SessionEndCoins"] = 90 }, nil)
	check("a valid Publish succeeds", ok == true and #problems == 0)
	check(
		"it wrote the record",
		store.data.Config ~= nil
			and store.data.Config.overrides["Rewards.SessionEndCoins"] == 90
			and store.data.Config.schemaVersion == 1
	)
	check(
		"it pinged the other servers",
		#server.messaging.published == 1
			and server.messaging.published[1].topic == "NightfallLiveOps"
	)
	check("and applied here at once", endCoins(server) == 90)

	local writes = backend.writes
	local bad, reasons = server.liveops.Publish({ ["Rewards.SessionEndCoins"] = 90000 }, nil)
	check("an invalid Publish is refused with reasons", bad == false and #reasons > 0)
	check(
		"nothing was written",
		backend.writes == writes and store.data.Config.overrides["Rewards.SessionEndCoins"] == 90
	)
	local badEvent = server.liveops.Publish(nil, {
		{
			Id = "X",
			Kind = "XpMultiplier",
			Multiplier = 50,
			Sources = { "XpNight" },
			Window = { Weekdays = { 1 } },
		},
	})
	check("an event above the ceiling is refused", badEvent == false)

	local goodEvent = server.liveops.Publish(nil, {
		{
			Id = "Holiday",
			Kind = "XpMultiplier",
			Multiplier = 3,
			Sources = { "XpNight" },
			Window = { Start = { 2026, 12, 20, 0, 0 }, End = { 2026, 12, 22, 0, 0 } },
		},
	})
	check("a valid event publishes", goodEvent == true)
	check("it replaced the old overrides (a record is a whole)", endCoins(server) == 50)
	check("and the dated event runs", server.liveops.GetMultiplier("Xp", "XpNight") == 2) -- Saturday 01:00: before 20 Dec? it is 19 Dec, built-in x2
	server.clock.now = 1797613200 + 86400 + 3600 -- Sunday 20 Dec 01:00 WIB
	check(
		"on the 20th the x3 event wins over the weekend x2",
		server.liveops.GetMultiplier("Xp", "XpNight") == 3
	)

	store.data.Config = { schemaVersion = 7, overrides = {} }
	local refused, why = server.liveops.Publish({ ["Rewards.SessionEndCoins"] = 60 }, nil)
	check(
		"a newer record is never overwritten",
		refused == false and store.data.Config.schemaVersion == 7 and why[1] ~= nil
	)

	backend.failNext = 1
	check(
		"a failing store makes Publish return false",
		server.liveops.Publish({ ["Rewards.SessionEndCoins"] = 60 }, nil) == false
	)
end

-- 5. Another server's publish refreshes this one at once (MessagingService).
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local b = makeServer("B", backend)
	check("each server subscribed to the topic", a.messaging.subscribers["NightfallLiveOps"] ~= nil)
	liveopsStore(backend).data.Config =
		{ schemaVersion = 1, overrides = { ["Rewards.SessionEndCoins"] = 65 } }
	b.messaging.subscribers["NightfallLiveOps"]("refresh")
	check(
		"a ping makes server B re-read the record",
		waitFor(function()
			return endCoins(b) == 65
		end)
	)
	check("server A did not change until it is pinged", endCoins(a) == 50)
end

-- 6. Disabled.
do
	local backend = newBackend()
	local server = makeServer("A", backend, { Enabled = false })
	liveopsStore(backend).data.Config =
		{ schemaVersion = 1, overrides = { ["Rewards.SessionEndCoins"] = 65 } }
	check(
		"disabled: no multiplier even on a Saturday",
		server.liveops.GetMultiplier("Xp", "XpNight") == 1
	)
	check("disabled: no active events", #server.liveops.GetActiveEvents() == 0)
	check(
		"disabled: Refresh does nothing",
		server.liveops.Refresh() == false and endCoins(server) == 50
	)
	local p = joined(server, 1)
	check(
		"disabled: rewards pay the plain amount",
		server.reward.Grant(p, { rewardId = "x", source = "XpNight", xp = 100 }).xp == 100
	)
end

-- 7. An override is read at call time by the real RewardService (session-end coins).
do
	local backend = newBackend()
	local server = makeServer("A", backend)
	local store = liveopsStore(backend)
	store.data.Config = {
		schemaVersion = 1,
		overrides = { ["Rewards.SessionEndCoins"] = 80 },
	}
	check("override refresh", server.liveops.Refresh() == true)
	local p = joined(server, 1)
	server.session.Ended:Fire("Finished")
	check(
		"the real session-end payment uses the override",
		waitFor(function()
			return server.progression.Get(p).coins == 80
		end)
	)
	check(
		"the shipped config still holds its original value",
		server.config.Rewards.SessionEndCoins == 50
	)
	local paid = nil
	for _, entry in server.reward.GetLog(1) do
		if entry.source == "SessionEnd" then
			paid = entry
		end
	end
	check(
		"the audit log records the overridden amount",
		paid ~= nil and paid.coins == 80 and paid.requestedCoins == 80
	)
end

print(`liveops_service: {passed} passed, {failed} failed`)
process.exit(if failed > 0 then 1 else 0)
