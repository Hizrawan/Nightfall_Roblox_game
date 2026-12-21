--!nocheck
-- TutorialService scenario tests (L9). Runs the REAL TutorialService on the REAL ProgressionService, RewardService and
-- CosmeticService with fake DataStores (one per store name); the core services it listens to (Resource, Crafting, Base,
-- Building, Monster, NightRecord) and Session are small mocks whose signals the tests fire. Run from the project root:
--   lune run tests/tutorial_service
-- Covers: progress only inside a session, any step order, the finishing reward paid once (Coins + kit, flag saved last),
-- skip pays nothing, a finished / skipped player never restarts or is paid again (also on another server), retry after a
-- failed payment without paying twice, wildlife does not count, the base owner gets the Claim step, bad event amounts,
-- remote abuse (arguments, spam) and the Disabled switch.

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

local FAST_PROGRESSION = {
	AutosaveSeconds = 999,
	Retries = 2,
	BackoffSeconds = 0.01,
	FlushTimeoutSeconds = 3,
	LockWaitSeconds = 0.3,
	LockRetrySeconds = 0.05,
	PushDebounceSeconds = 0.01,
}
local FAST_COSMETICS = {
	AutosaveSeconds = 999,
	Retries = 2,
	BackoffSeconds = 0.01,
	FlushTimeoutSeconds = 3,
	LockWaitSeconds = 0.3,
	LockRetrySeconds = 0.05,
	PushDebounceSeconds = 0.01,
	EntitlementDelaySeconds = 0.02,
}
local REWARD_COINS = 100

local function makeServer(jobId: string, backend, tutorial, liveops)
	local control = { inSession = true, completed = {} }
	local session = {
		Ended = signalMock(),
		Wiped = signalMock(),
		StateChanged = signalMock(),
		GetState = function()
			return "Lobby"
		end,
		IsSpectator = function()
			return false
		end,
		GetSessionId = function()
			return "S1"
		end,
		IsInSession = function()
			return control.inSession
		end,
	}
	local mocks = {
		SessionService = session,
		GroupService = {
			GetGroupOf = function(player)
				return { id = "g" .. player.UserId }
			end,
		},
		TelemetryService = {
			Log = function(event, fields)
				table.insert(control.completed, { event = event, fields = fields })
			end,
		},
		ResourceService = { Gathered = signalMock() },
		CraftingService = { Crafted = signalMock() },
		BaseService = { Claimed = signalMock() },
		BuildingService = { PiecePlaced = signalMock() },
		MonsterService = { MonsterKilled = signalMock() },
		NightRecordService = { NightSurvived = signalMock() },
	}
	if liveops then
		local tunables = liveops.tunables or {}
		mocks.LiveOpsService = {
			GetMultiplier = function()
				return 1
			end,
			GetTunable = function(path, fallback)
				local value = tunables[path]
				if type(value) == "number" then
					return value
				end
				return fallback
			end,
		}
	end
	backend.separate = true
	local tutorialConfig = {
		CompletionRetrySeconds = 0.05,
		CompletionRetries = 3,
		RequestRateLimit = { Max = 100, Window = 5 },
		SkipRateLimit = { Max = 100, Window = 5 },
	}
	for key, value in tutorial or {} do
		tutorialConfig[key] = value
	end
	-- MonsterConfig uses Roblox types that Lune does not have; the service only reads `Get(id).Kind`.
	-- (The real ids and kinds were checked against src/shared/MonsterConfig.luau when this test was written.)
	local monsterDefs = {
		WildBoar = { Id = "WildBoar", Kind = "Animal" },
		NightStalker = { Id = "NightStalker", Kind = "Monster" },
	}
	local server = Harness.newServer(jobId, backend, {
		sharedModules = {
			MonsterConfig = {
				Get = function(id)
					return monsterDefs[id]
				end,
			},
		},
		config = {
			Progression = FAST_PROGRESSION,
			Cosmetics = FAST_COSMETICS,
			Tutorial = tutorialConfig,
		},
		services = { "ProgressionService", "RewardService", "CosmeticService", "TutorialService" },
		mocks = mocks,
	})
	server.control = control
	server.mocks = mocks
	server.progression = server.services.ProgressionService
	server.cosmetics = server.services.CosmeticService
	server.tutorial = server.services.TutorialService
	server.completedEvents = {}
	server.tutorial.Completed:Connect(function(player, how)
		table.insert(server.completedEvents, { userId = player.UserId, how = how })
	end)
	return server
end

local function joined(server, userId: number)
	local player = server.join(userId, { CharacterAppearanceLoaded = signalMock() })
	waitFor(function()
		return server.progression.IsAvailable(player) and server.cosmetics.IsAvailable(player)
	end)
	waitFor(function()
		return server.tutorial.GetState(player) ~= nil
	end)
	return player
end

local function lastTutorial(server, player)
	for index = #server.pushes, 1, -1 do
		local push = server.pushes[index]
		if push.player == player and push.remote == "TutorialUpdated" then
			return push.payload
		end
	end
	return nil
end

local function tutorialPushes(server, player)
	local count = 0
	for _, push in server.pushes do
		if push.player == player and push.remote == "TutorialUpdated" then
			count += 1
		end
	end
	return count
end

local function settle()
	task.wait(0.06)
end

local function gather(server, player, amount)
	server.mocks.ResourceService.Gathered:Fire(player, "Tree", "Wood", amount)
	settle()
end
local function craft(server, player)
	server.mocks.CraftingService.Crafted:Fire(player, "StoneAxe", "StoneAxe", 1)
	settle()
end
local function claim(server, owner)
	server.mocks.BaseService.Claimed:Fire({ permissions = { [owner.UserId] = "Owner" } })
	settle()
end
local function build(server, player)
	server.mocks.BuildingService.PiecePlaced:Fire("P1", "Foundation", "B1", player)
	settle()
end
local function night(server, player)
	server.mocks.NightRecordService.NightSurvived:Fire(player, 1)
	settle()
end
local function kill(server, player, defId)
	server.mocks.MonsterService.MonsterKilled:Fire(defId, player, nil)
	settle()
end

local function finishAll(server, player)
	gather(server, player, 5)
	craft(server, player)
	claim(server, player)
	build(server, player)
	night(server, player)
end

local function waitDone(server, player)
	return waitFor(function()
		return server.tutorial.GetState(player) == "Done"
	end, 2)
end

local function eventCount(server, name)
	local count = 0
	for _, entry in server.control.completed do
		if entry.event == name then
			count += 1
		end
	end
	return count
end

local function coins(server, player)
	local data = server.progression.Get(player)
	return data and data.coins or -1
end

-- 1. Load: an Active guide, a snapshot on request --------------------------------------------------------------
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	check("new player: the guide is Active", a.tutorial.GetState(p) == "Active")
	local payload = lastTutorial(a, p)
	check("new player: snapshot pushed at load", payload ~= nil and payload.state == "Active")
	check(
		"new player: 5 steps, none done",
		payload ~= nil and #payload.steps == 5 and payload.doneCount == 0
	)
	check("new player: current step is 1", payload ~= nil and payload.current == 1)
	check("new player: firstTime flag is true", payload ~= nil and payload.firstTime == true)
	check(
		"new player: step views carry objective / pointer / target tag",
		payload ~= nil
			and #payload.steps[1].objective > 0
			and #payload.steps[1].pointer > 0
			and payload.steps[1].targetTag == "ResourceNode"
	)
	local before = tutorialPushes(a, p)
	a.remotes.RequestTutorial.OnServerEvent:Fire(p)
	settle()
	check("RequestTutorial answers with a snapshot", tutorialPushes(a, p) == before + 1)
	check("data still says tutorialDone = false", a.progression.Get(p).tutorialDone == false)

	-- firstTime is derived from Progression.firstSeenAt (no new stored field)
	local oldSeen = os.time() - 3 * 86400
	local mutated = a.progression.Mutate(p, function(data)
		data.firstSeenAt = oldSeen
		return true
	end)
	check("firstTime test: firstSeenAt mutated", mutated)
	a.remotes.RequestTutorial.OnServerEvent:Fire(p)
	settle()
	check(
		"returning player on a later WIB day: firstTime false",
		lastTutorial(a, p).firstTime == false
	)
	a.progression.Mutate(p, function(data)
		data.firstSeenAt = 0
		return true
	end)
	a.remotes.RequestTutorial.OnServerEvent:Fire(p)
	settle()
	check("unstamped firstSeenAt (0) is first-time again", lastTutorial(a, p).firstTime == true)
end

-- 2. Progress rules --------------------------------------------------------------------------------------------
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)

	a.control.inSession = false
	gather(a, p, 50)
	craft(a, p)
	check("outside a session nothing counts", lastTutorial(a, p).doneCount == 0)

	a.control.inSession = true
	gather(a, p, 3)
	local payload = lastTutorial(a, p)
	check("gather 3: step 1 at 3/5", payload.steps[1].progress == 3 and not payload.steps[1].done)
	gather(a, p, 4)
	payload = lastTutorial(a, p)
	check(
		"gather +4: step 1 done, clamped to 5",
		payload.steps[1].done and payload.steps[1].progress == 5
	)
	check("current moves to step 2", payload.current == 2)
	local pushes = tutorialPushes(a, p)
	gather(a, p, 1)
	check("a finished step causes no new push", tutorialPushes(a, p) == pushes)

	build(a, p) -- before craft: fine
	payload = lastTutorial(a, p)
	check("build before craft counts", payload.steps[4].done and not payload.steps[2].done)

	kill(a, p, "WildBoar")
	check("a wild boar does not count", not lastTutorial(a, p).steps[5].done)
	kill(a, p, "NotAMonster")
	check("an unknown monster id does not count", not lastTutorial(a, p).steps[5].done)
	kill(a, p, "NightStalker")
	check("a night monster kill finishes the night step", lastTutorial(a, p).steps[5].done)

	check(
		"nothing paid before every step is done",
		coins(a, p) == 0 and not a.cosmetics.Owns(p, "TagRookie")
	)
end

-- 3. Finishing: Coins once, the kit, the flag, saved ------------------------------------------------------------
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	gather(a, p, 5)
	craft(a, p)
	claim(a, p)
	build(a, p)
	check("four steps: not finished", a.tutorial.GetState(p) == "Active" and coins(a, p) == 0)
	night(a, p)
	check("last step: the guide ends Done", waitDone(a, p))
	check("finish: Coins paid", coins(a, p) == REWARD_COINS)
	check("finish: kit owned (nametag)", a.cosmetics.Owns(p, "TagRookie"))
	check("finish: kit owned (skin)", a.cosmetics.Owns(p, "SkinScout"))
	check("finish: tutorialDone is true", a.progression.Get(p).tutorialDone == true)
	local payload = lastTutorial(a, p)
	check(
		"finish: final snapshot is Done with every step ticked",
		payload.state == "Done" and payload.doneCount == 5
	)
	check("finish: snapshot firstTime is cleared for non-active states", payload.firstTime == false)
	check(
		"finish: Completed signal fired once as Finished",
		#a.completedEvents == 1 and a.completedEvents[1].how == "Finished"
	)
	check(
		"finish: telemetry lines",
		eventCount(a, "tutorial_done") == 1 and eventCount(a, "tutorial_step") == 5
	)

	local progressionStore = backend.stores["PlayerProgression_v1"]
	local cosmeticStore = backend.stores["PlayerCosmetics_v1"]
	check(
		"finish: tutorialDone and Coins are in the DataStore",
		progressionStore ~= nil
			and progressionStore.data["Player_1"] ~= nil
			and progressionStore.data["Player_1"].tutorialDone == true
			and progressionStore.data["Player_1"].coins == REWARD_COINS
	)
	check(
		"finish: the kit is in the DataStore with receipts",
		cosmeticStore ~= nil
			and cosmeticStore.data["Player_1"] ~= nil
			and cosmeticStore.data["Player_1"].owned.TagRookie ~= nil
			and cosmeticStore.data["Player_1"].owned.SkinScout ~= nil
			and cosmeticStore.data["Player_1"].receipts["Tutorial:TagRookie"] == true
	)
	local stored = progressionStore.data["Player_1"].appliedRewardIds
	check("finish: the reward id is recorded", stored ~= nil and stored["Tutorial:done"] ~= nil)

	-- more events after the end change nothing
	gather(a, p, 5)
	craft(a, p)
	night(a, p)
	check(
		"after Done: events pay nothing more",
		coins(a, p) == REWARD_COINS and #a.completedEvents == 1
	)

	-- skip after Done is refused
	check("skip after Done is refused", a.tutorial.Skip(p) == false)
end

-- 3b. Two events in the same instant finish the guide once (the payment yields: the second one must not run it again)
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	-- a slow DataStore: the fake one never yields, the real one does
	local realFlush = a.cosmetics.Flush
	a.cosmetics.Flush = function(...)
		task.wait(0.1)
		return realFlush(...)
	end
	gather(a, p, 5)
	craft(a, p)
	claim(a, p)
	build(a, p)
	a.mocks.NightRecordService.NightSurvived:Fire(p, 1)
	a.mocks.MonsterService.MonsterKilled:Fire("NightStalker", p, nil)
	a.mocks.ResourceService.Gathered:Fire(p, "Tree", "Wood", 1)
	check("burst: the guide ends Done", waitDone(a, p))
	settle()
	check("burst: one Completed event", #a.completedEvents == 1)
	check("burst: one tutorial_done line", eventCount(a, "tutorial_done") == 1)
	check("burst: Coins paid once", coins(a, p) == REWARD_COINS)
	a.cosmetics.Flush = realFlush
end

-- 4. A finished player on another server: no guide, no second payment ---------------------------------------------
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	finishAll(a, p)
	waitDone(a, p)
	a.progression.FlushAll(true)
	a.cosmetics.FlushAll(true)
	a.leave(p)

	local b = makeServer("B", backend)
	local q = joined(b, 1)
	check("rejoin: state is Done", b.tutorial.GetState(q) == "Done")
	check("rejoin: snapshot says Done", lastTutorial(b, q).state == "Done")
	finishAll(b, q)
	settle()
	check("rejoin: events pay nothing", coins(b, q) == REWARD_COINS)
	check("rejoin: no Completed event", #b.completedEvents == 0)
	check("rejoin: the kit is still owned", b.cosmetics.Owns(q, "TagRookie"))
end

-- 5. Skipping ----------------------------------------------------------------------------------------------------
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	gather(a, p, 2)
	a.remotes.TutorialSkip.OnServerEvent:Fire(p)
	waitFor(function()
		return a.tutorial.GetState(p) == "Skipped"
	end, 1)
	check("skip: state is Skipped", a.tutorial.GetState(p) == "Skipped")
	check("skip: tutorialDone saved as true", a.progression.Get(p).tutorialDone == true)
	check("skip: no Coins", coins(a, p) == 0)
	check(
		"skip: no kit",
		not a.cosmetics.Owns(p, "TagRookie") and not a.cosmetics.Owns(p, "SkinScout")
	)
	local payload = lastTutorial(a, p)
	check(
		"skip: snapshot Skipped, progress kept, no current step",
		payload.state == "Skipped" and payload.current == nil and payload.steps[1].progress == 2
	)
	check("skip: snapshot firstTime is false", payload.firstTime == false)
	check(
		"skip: Completed fired as Skipped",
		#a.completedEvents == 1 and a.completedEvents[1].how == "Skipped"
	)
	check("skip: telemetry line", eventCount(a, "tutorial_skip") == 1)

	-- events after skipping do not restart or pay
	finishAll(a, p)
	check(
		"skipped: finishing afterwards pays nothing",
		coins(a, p) == 0 and a.tutorial.GetState(p) == "Skipped"
	)
	check("skipped: a second skip is refused", a.tutorial.Skip(p) == false)
	a.remotes.TutorialSkip.OnServerEvent:Fire(p)
	settle()
	check("skipped: the remote twice changes nothing", #a.completedEvents == 1)

	-- the flag reaches the DataStore
	a.progression.Flush(p)
	check(
		"skip: stored in the DataStore",
		backend.stores["PlayerProgression_v1"].data["Player_1"].tutorialDone == true
	)

	-- and a new server does not start the guide again
	a.progression.FlushAll(true)
	a.leave(p)
	local b = makeServer("B", backend)
	local q = joined(b, 1)
	check("skip: next visit starts as Done", b.tutorial.GetState(q) == "Done")
end

-- 6. Claim goes to the owner only -----------------------------------------------------------------------------------
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local owner = joined(a, 1)
	local mate = joined(a, 2)
	a.mocks.BaseService.Claimed:Fire({ permissions = { [1] = "Owner", [2] = "Builder" } })
	settle()
	check("claim: the owner gets the step", lastTutorial(a, owner).steps[3].done)
	check("claim: a teammate does not", not lastTutorial(a, mate).steps[3].done)
	a.mocks.BaseService.Claimed:Fire({ permissions = { [99] = "Owner" } }) -- offline owner: ignored, no error
	settle()
	check("claim: an unknown owner does no harm", #a.warnings == 0)
end

-- 7. Failed payment: retry, never twice, never lost ------------------------------------------------------------------
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	local cosmetics = a.cosmetics
	local realGrant = cosmetics.Grant
	local failures = 1
	cosmetics.Grant = function(...)
		if failures > 0 then
			failures -= 1
			return "Unavailable"
		end
		return realGrant(...)
	end
	finishAll(a, p)
	check("hiccup: the guide completes after a retry", waitDone(a, p))
	check("hiccup: Coins were paid exactly once", coins(a, p) == REWARD_COINS)
	check("hiccup: kit owned", cosmetics.Owns(p, "TagRookie") and cosmetics.Owns(p, "SkinScout"))
	check("hiccup: one Completed event", #a.completedEvents == 1)
	cosmetics.Grant = realGrant
end
do
	local backend = newBackend()
	local a = makeServer("A", backend, { CompletionRetries = 2 })
	local p = joined(a, 1)
	local cosmetics = a.cosmetics
	local realGrant = cosmetics.Grant
	cosmetics.Grant = function()
		return "Unavailable"
	end
	finishAll(a, p)
	task.wait(0.5) -- first try + 2 retries are over
	check("outage: the guide is NOT marked done", a.tutorial.GetState(p) == "Active")
	check("outage: tutorialDone stays false", a.progression.Get(p).tutorialDone == false)
	check("outage: Coins were paid once, not once per retry", coins(a, p) == REWARD_COINS)
	check("outage: no Completed event", #a.completedEvents == 0)
	cosmetics.Grant = realGrant
	gather(a, p, 1) -- any later event tries again
	check("outage over: the next event finishes the guide", waitDone(a, p))
	check("outage over: Coins still paid once", coins(a, p) == REWARD_COINS)
	check("outage over: kit owned", cosmetics.Owns(p, "TagRookie"))
end

-- 8. Bad event amounts ---------------------------------------------------------------------------------------------------
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	for _, bad in { 0, -5, 0.5, math.huge, 0 / 0 } do
		a.mocks.ResourceService.Gathered:Fire(p, "Tree", "Wood", bad)
	end
	a.mocks.ResourceService.Gathered:Fire(p, "Tree", "Wood", "5")
	settle()
	check("bad gather amounts count for nothing", lastTutorial(a, p).steps[1].progress == 0)
end

-- 9. Remote abuse --------------------------------------------------------------------------------------------------------
do
	local backend = newBackend()
	local a = makeServer("A", backend, {
		RequestRateLimit = { Max = 2, Window = 10 },
		SkipRateLimit = { Max = 2, Window = 10 },
	})
	local p = joined(a, 1)
	local before = tutorialPushes(a, p)
	for _ = 1, 20 do
		a.remotes.RequestTutorial.OnServerEvent:Fire(p)
	end
	settle()
	check("request spam is rate limited", tutorialPushes(a, p) - before <= 2)

	-- arguments are ignored: a client cannot choose a state, a step or a reward
	a.remotes.TutorialSkip.OnServerEvent:Fire(p, "Done", { steps = 5 }, 9999)
	waitFor(function()
		return a.tutorial.GetState(p) == "Skipped"
	end, 1)
	check(
		"skip with junk arguments only skips",
		a.tutorial.GetState(p) == "Skipped" and coins(a, p) == 0
	)
end

-- 10. Disabled ------------------------------------------------------------------------------------------------------------
do
	local backend = newBackend()
	local a = makeServer("A", backend, { Enabled = false })
	local p = joined(a, 1)
	check("disabled: state is Disabled", a.tutorial.GetState(p) == "Disabled")
	finishAll(a, p)
	check("disabled: nothing is paid", coins(a, p) == 0 and a.tutorial.GetState(p) == "Disabled")
	check("disabled: skip is refused", a.tutorial.Skip(p) == false)
	check("disabled: tutorialDone untouched", a.progression.Get(p).tutorialDone == false)
end
do
	-- a finished player keeps "Done" even when the guide is switched off later
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	finishAll(a, p)
	waitDone(a, p)
	a.progression.FlushAll(true)
	a.cosmetics.FlushAll(true)
	a.leave(p)
	local b = makeServer("B", backend, { Enabled = false })
	local q = joined(b, 1)
	check("disabled later: a finished player stays Done", b.tutorial.GetState(q) == "Done")
end

-- 11. Unavailable data: no guide, no payment -----------------------------------------------------------------------------
do
	local backend = newBackend()
	backend.failNext = 50 -- every load fails
	local a = makeServer("A", backend)
	local p = a.join(1, { CharacterAppearanceLoaded = signalMock() })
	task.wait(1.2)
	check("data unavailable: no guide entry", a.tutorial.GetState(p) == nil)
	finishAll(a, p)
	check("data unavailable: nothing paid", a.progression.Get(p) == nil)
	a.remotes.RequestTutorial.OnServerEvent:Fire(p)
	settle()
	local payload = lastTutorial(a, p)
	check(
		"data unavailable: the client is told so",
		payload ~= nil and payload.state == "Unavailable" and payload.firstTime == false
	)
	check("data unavailable: skip does nothing", a.tutorial.Skip(p) == false)
end

-- 12. Leaving during the guide -------------------------------------------------------------------------------------------
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	gather(a, p, 5)
	a.leave(p)
	check("leave: the entry is dropped", a.tutorial.GetState(p) == nil)
	gather(a, p, 5) -- a late event for a gone player is ignored
	check("leave: late events are ignored without errors", #a.warnings == 0)
	local q = joined(a, 1)
	check(
		"rejoin mid-guide: a fresh run (progress is per visit)",
		lastTutorial(a, q).doneCount == 0
	)
end

-- 13. A live override changes the tutorial reward paid; the shipped config is untouched.
do
	local backend = newBackend()
	local a = makeServer("A", backend, nil, { tunables = { ["Tutorial.RewardCoins"] = 333 } })
	local p = joined(a, 1)
	finishAll(a, p)
	check("override: the guide finishes", waitDone(a, p))
	check("override: the override amount is paid", coins(a, p) == 333)
	check("override: the shipped config keeps its value", a.config.Tutorial.RewardCoins == 100)
end

print(`{passed} passed, {failed} failed`)
-- exit explicitly: the services' autosave loops would keep Lune alive forever
process.exit(if failed > 0 then 1 else 0)
