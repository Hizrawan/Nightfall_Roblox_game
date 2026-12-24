--!nocheck
-- MissionService scenario tests (L5). Runs the REAL MissionService on the REAL RewardService and
-- ProgressionService with a fake DataStore; the core services it listens to (Resource, Crafting, Building,
-- Monster, NightRecord, Victory, Session, Group) are small mocks whose signals the tests fire. The clock is
-- controlled through server.clock. Run from the project root:   lune run tests/mission_service
-- Covers the L5 acceptance criteria: reset at 00:00 WIB, double claim rejected, no progress outside a
-- session, plus the per-session limit, distinct crafts, reroll rules, carry-over and auto-claim at the
-- following reset, rejoin consistency and the failure paths.

local task = require("@lune/task")
local Harness = require("./support/ServiceHarness")
local MissionMath = require("../src/shared/MissionMath")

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

local OFFSET = 7
-- Monday 2026-12-14 01:00 WIB
local MONDAY_01_WIB = 1797181200 + 3600
local DAY = 86400

local function makeServer(jobId: string, backend, startTime: number?, rewards)
	local session = {
		id = "S1",
		inSession = true,
		Ended = signalMock(),
		Eliminated = signalMock(),
		Wiped = signalMock(),
		StateChanged = signalMock(),
	}
	function session.GetSessionId()
		return session.id
	end
	function session.IsInSession()
		return session.inSession
	end
	local group = {}
	function group.GetGroupOf(player)
		if player.inGroup ~= false then
			return { id = "g" .. player.UserId }
		end
		return nil
	end
	local telemetry = { Log = function() end }
	local mocks = {
		SessionService = session,
		GroupService = group,
		TelemetryService = telemetry,
		ResourceService = { Gathered = signalMock() },
		CraftingService = { Crafted = signalMock() },
		BuildingService = { PiecePlaced = signalMock() },
		MonsterService = { MonsterKilled = signalMock() },
		NightRecordService = { NightSurvived = signalMock(), Defeated = signalMock() },
		VictoryService = { Recorded = signalMock() },
	}
	local server = Harness.newServer(jobId, backend, {
		config = {
			Progression = {
				AutosaveSeconds = 999,
				Retries = 2,
				BackoffSeconds = 0.01,
				FlushTimeoutSeconds = 3,
				LockWaitSeconds = 0.3,
				LockRetrySeconds = 0.05,
				PushDebounceSeconds = 0.01,
			},
			Rewards = rewards or {},
		},
		services = { "ProgressionService", "RewardService", "MissionService" },
		mocks = mocks,
	})
	server.clock.now = startTime or MONDAY_01_WIB
	server.session = session
	server.mocks = mocks
	server.progression = server.services.ProgressionService
	server.mission = server.services.MissionService
	return server
end

local function joined(server, userId: number, extra)
	local player = server.join(userId, extra)
	waitFor(function()
		return server.progression.IsAvailable(player)
	end)
	-- the Loaded handler drew the missions
	waitFor(function()
		local data = server.progression.Get(player)
		return data ~= nil and #data.missions.daily > 0
	end)
	return player
end

local function keys(server)
	local now = server.clock.now
	return MissionMath.DayKey(now, OFFSET), MissionMath.WeekKey(now, OFFSET)
end

-- Replaces the player's missions with a known set (the real draw is random).
local function setMissions(server, player, dailyIds: { string }, weeklyIds: { string }?)
	local config = require("../src/shared/MissionConfig")
	local day, week = keys(server)
	server.progression.Mutate(player, function(data)
		data.missions.dayKey = day
		data.missions.weekKey = week
		data.missions.daily = {}
		data.missions.weekly = {}
		for _, id in dailyIds do
			table.insert(data.missions.daily, MissionMath.NewMission(config.ById[id], day))
		end
		for _, id in weeklyIds or {} do
			table.insert(data.missions.weekly, MissionMath.NewMission(config.ById[id], week))
		end
		return true
	end)
end

local function find(list, id: string, period: number?)
	for _, mission in list do
		if mission.missionId == id and (period == nil or mission.period == period) then
			return mission
		end
	end
	return nil
end

local function settle()
	task.wait(0.06)
end

local function results(server, player)
	local out = {}
	for _, push in server.pushes do
		if push.player == player and push.payload.action ~= nil then
			table.insert(out, push.payload)
		end
	end
	return out
end

local function claim(server, player, scope, id)
	local before = #results(server, player)
	server.remotes.MissionClaim.OnServerEvent:Fire(player, scope, id)
	waitFor(function()
		return #results(server, player) > before
	end, 0.5)
	local all = results(server, player)
	return all[#all]
end

local function gather(server, player, itemId, amount)
	server.mocks.ResourceService.Gathered:Fire(player, "Tree", itemId, amount)
	settle()
end

-- 1. Loading draws 3 daily + 3 weekly missions for the current day and week.
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	local data = a.progression.Get(p)
	local day, week = keys(a)
	check("load: 3 daily missions", #data.missions.daily == 3)
	check("load: 3 weekly missions", #data.missions.weekly == 3)
	check(
		"load: keys are the WIB day and week",
		data.missions.dayKey == day and data.missions.weekKey == week
	)
	check(
		"load: missions belong to the period",
		data.missions.daily[1].period == day and data.missions.weekly[1].period == week
	)
	check(
		"load: the client payload carries the missions",
		(function()
			local payload = a.lastPayload(p)
			return payload ~= nil
				and payload.progression ~= nil
				and #payload.progression.missions.daily == 3
		end)()
	)
end

-- 2. Progress rules.
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	setMissions(
		a,
		p,
		{ "GatherWood", "SurviveNight", "WinAny" },
		{ "WeekGather", "WeekSessions", "WeekWins" }
	)

	a.session.inSession = false
	gather(a, p, "Wood", 50)
	check(
		"outside a session: no progress",
		find(a.progression.Get(p).missions.daily, "GatherWood").progress == 0
	)

	a.session.inSession = true
	gather(a, p, "Wood", 40)
	check(
		"in session: progress counts",
		find(a.progression.Get(p).missions.daily, "GatherWood").progress == 40
	)
	gather(a, p, "Stone", 30)
	check(
		"other items do not count for a Wood mission",
		find(a.progression.Get(p).missions.daily, "GatherWood").progress == 40
	)
	check(
		"the any-resource weekly mission counted both",
		find(a.progression.Get(p).missions.weekly, "WeekGather").progress == 70
	)
	gather(a, p, "Wood", 500)
	check(
		"progress is clamped at the target",
		find(a.progression.Get(p).missions.daily, "GatherWood").progress == 100
	)
	check(
		"a finished mission is announced once",
		#results(a, p) == 1
			and results(a, p)[1].code == "Completed"
			and results(a, p)[1].missionId == "GatherWood"
	)
	gather(a, p, "Wood", 5)
	check("a finished mission is not announced again", #results(a, p) == 1)
	local weeklyBefore = find(a.progression.Get(p).missions.weekly, "WeekGather").progress
	a.mocks.ResourceService.Gathered:Fire(p, "Tree", "Stone", 0 / 0)
	a.mocks.ResourceService.Gathered:Fire(p, "Tree", "Stone", -5)
	a.mocks.ResourceService.Gathered:Fire(p, "Tree", "Stone", 0)
	settle()
	check(
		"NaN, negative and zero amounts are ignored",
		find(a.progression.Get(p).missions.weekly, "WeekGather").progress == weeklyBefore
	)
end

-- 3. Weekly per-session limit, distinct crafts, nights, pieces, victories, sessions.
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	setMissions(
		a,
		p,
		{ "CraftTools", "Survive3", "Build10" },
		{ "WeekStalkers", "WeekSessions", "WeekWins" }
	)

	local function kill(def)
		a.mocks.MonsterService.MonsterKilled:Fire(def, p, nil)
	end
	for _ = 1, 12 do
		kill("FeralLynx")
	end
	settle()
	check(
		"session limit: 12 kills in one session count 8",
		find(a.progression.Get(p).missions.weekly, "WeekStalkers").progress == 8
	)
	a.session.id = "S2"
	for _ = 1, 12 do
		kill("FeralLynx")
	end
	settle()
	check(
		"session limit: a new session gives 8 more (up to the target 15)",
		find(a.progression.Get(p).missions.weekly, "WeekStalkers").progress == 15
	)
	kill("WildBoar")
	a.mocks.MonsterService.MonsterKilled:Fire("FeralLynx", nil, nil)
	settle()
	check(
		"a kill with no player and the wrong monster change nothing",
		find(a.progression.Get(p).missions.weekly, "WeekStalkers").progress == 15
	)

	local function craft(itemId)
		a.mocks.CraftingService.Crafted:Fire(p, "r", itemId, 1)
		settle()
	end
	craft("StoneAxe")
	craft("StoneAxe")
	check(
		"distinct crafts: the same tool twice counts once",
		find(a.progression.Get(p).missions.daily, "CraftTools").progress == 1
	)
	craft("Wood")
	craft("Campfire")
	check(
		"distinct crafts: resources and placeables do not count",
		find(a.progression.Get(p).missions.daily, "CraftTools").progress == 1
	)
	craft("StonePickaxe")
	craft("Machete")
	check(
		"distinct crafts: 3 different tools/weapons finish it",
		find(a.progression.Get(p).missions.daily, "CraftTools").progress == 3
	)
	a.session.id = "S3"
	craft("StoneAxe")
	check(
		"distinct crafts: a finished mission does not move",
		find(a.progression.Get(p).missions.daily, "CraftTools").progress == 3
	)

	for night = 1, 2 do
		a.mocks.NightRecordService.NightSurvived:Fire(p, night)
		settle()
	end
	check(
		"nights in one session: 2 so far",
		find(a.progression.Get(p).missions.daily, "Survive3").progress == 2
	)
	a.session.id = "S4"
	a.mocks.NightRecordService.NightSurvived:Fire(p, 1)
	settle()
	check(
		"nights in one session: a new session starts counting again",
		find(a.progression.Get(p).missions.daily, "Survive3").progress == 2
	)
	a.mocks.NightRecordService.NightSurvived:Fire(p, 2)
	a.mocks.NightRecordService.NightSurvived:Fire(p, 3)
	settle()
	check(
		"nights in one session: 3 in the same session finish it",
		find(a.progression.Get(p).missions.daily, "Survive3").progress == 3
	)

	a.mocks.BuildingService.PiecePlaced:Fire("P1", "Wall", "B1", p)
	a.mocks.BuildingService.PiecePlaced:Fire("P2", "Wall", "B1", nil)
	settle()
	check(
		"pieces: counted for the builder only",
		find(a.progression.Get(p).missions.daily, "Build10").progress == 1
	)

	local q = joined(a, 2)
	setMissions(a, q, { "WinAny" }, { "WeekWins", "WeekSessions" })
	a.mocks.VictoryService.Recorded:Fire({ type = "Flee", playerIds = { 1, 2, 999 } })
	settle()
	check(
		"victory: every winner online progresses",
		find(a.progression.Get(q).missions.daily, "WinAny").progress == 1
			and find(a.progression.Get(q).missions.weekly, "WeekWins").progress == 1
	)

	a.session.inSession = false -- the session is over when Ended fires
	a.mocks.SessionService.Ended:Fire("TimeUp")
	settle()
	a.mocks.SessionService.Ended:Fire("TimeUp")
	settle()
	check(
		"session finished: counted once even if Ended fires twice",
		find(a.progression.Get(q).missions.weekly, "WeekSessions").progress == 1
	)
	check(
		"session finished: the progress is saved at once, without an explicit Flush",
		waitFor(function()
			local record = backend.data["Player_2"]
			if not record then
				return false
			end
			for _, mission in record.missions.weekly do
				if mission.missionId == "WeekSessions" then
					return mission.progress == 1
				end
			end
			return false
		end, 1)
	)
	local lurker = joined(a, 3, { inGroup = false })
	setMissions(a, lurker, { "WinAny" }, { "WeekSessions" })
	a.session.id = "S5"
	a.mocks.SessionService.Ended:Fire("TimeUp")
	settle()
	check(
		"session finished: a player who never joined a group is not counted",
		find(a.progression.Get(lurker).missions.weekly, "WeekSessions").progress == 0
	)

	-- the wipe forgets the per-session counters: the same session id gets a fresh limit
	setMissions(
		a,
		p,
		{ "GatherWood", "SurviveNight", "WinAny" },
		{ "WeekStalkers", "WeekSessions", "WeekWins" }
	)
	a.session.id = "S9"
	a.session.inSession = true
	for _ = 1, 10 do
		kill("FeralLynx")
	end
	settle()
	check(
		"limit before the wipe: 8",
		find(a.progression.Get(p).missions.weekly, "WeekStalkers").progress == 8
	)
	a.mocks.SessionService.Wiped:Fire()
	settle()
	for _ = 1, 10 do
		kill("FeralLynx")
	end
	settle()
	check(
		"wipe clears the per-session memory",
		find(a.progression.Get(p).missions.weekly, "WeekStalkers").progress == 15
	)
end

-- 4. Claiming.
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	setMissions(
		a,
		p,
		{ "GatherWood", "SurviveNight", "WinAny" },
		{ "WeekSessions", "WeekWins", "WeekNights" }
	)

	local early = claim(a, p, "Daily", "GatherWood")
	check("claim: an unfinished mission is refused", not early.ok and early.code == "NotReady")
	check("claim: nothing was paid", a.progression.Get(p).coins == 0)

	gather(a, p, "Wood", 100)
	local before = a.progression.Get(p).coins
	local ok = claim(a, p, "Daily", "GatherWood")
	check("claim: a finished mission pays", ok.ok and ok.code == "Claimed" and ok.coins == 30)
	check("claim: balance rose by the mission's coins", a.progression.Get(p).coins == before + 30)
	check(
		"claim: the mission is marked claimed",
		find(a.progression.Get(p).missions.daily, "GatherWood").claimed == true
	)
	local again = claim(a, p, "Daily", "GatherWood")
	check("claim: a second claim is refused", not again.ok)
	check("claim: a second claim paid nothing", a.progression.Get(p).coins == before + 30)

	-- two claims in the same instant
	setMissions(a, p, { "GatherStone", "SurviveNight", "WinAny" })
	gather(a, p, "Stone", 60)
	local base = a.progression.Get(p).coins
	a.remotes.MissionClaim.OnServerEvent:Fire(p, "Daily", "GatherStone")
	a.remotes.MissionClaim.OnServerEvent:Fire(p, "Daily", "GatherStone")
	a.remotes.MissionClaim.OnServerEvent:Fire(p, "Daily", "GatherStone")
	settle()
	check("claim: three simultaneous claims pay once", a.progression.Get(p).coins == base + 30)

	-- (the claim limiter is per player, 6 per 5 s, so each scenario below uses its own player)
	-- the claimed flag was lost but the money was paid: the next claim does not pay again
	local p2 = joined(a, 2)
	setMissions(a, p2, { "GatherStone", "SurviveNight", "WinAny" })
	gather(a, p2, "Stone", 60)
	check("heal: first claim pays", claim(a, p2, "Daily", "GatherStone").coins == 30)
	local paid2 = a.progression.Get(p2).coins
	a.progression.Mutate(p2, function(data)
		find(data.missions.daily, "GatherStone").claimed = false
		return true
	end)
	local healed = claim(a, p2, "Daily", "GatherStone")
	check(
		"claim: lost claimed flag is healed without paying twice",
		healed.ok and healed.coins == 0 and a.progression.Get(p2).coins == paid2
	)
	check(
		"claim: and the flag is set again",
		find(a.progression.Get(p2).missions.daily, "GatherStone").claimed == true
	)

	-- wrong scope / unknown id / garbage
	local p3 = joined(a, 3)
	setMissions(a, p3, { "GatherStone", "SurviveNight", "WinAny" })
	check(
		"claim: wrong scope for a mission",
		claim(a, p3, "Weekly", "GatherStone").code == "UnknownMission"
	)
	check("claim: unknown mission", claim(a, p3, "Daily", "NoSuchMission").code == "UnknownMission")
	local count = #results(a, p3)
	a.remotes.MissionClaim.OnServerEvent:Fire(p3, 5, 6)
	a.remotes.MissionClaim.OnServerEvent:Fire(p3, nil, nil)
	settle()
	check("claim: garbage arguments are ignored silently", #results(a, p3) == count)
	local p4 = joined(a, 4)
	local before = #results(a, p4)
	for _ = 1, 20 do
		a.remotes.MissionClaim.OnServerEvent:Fire(p4, "Daily", "NoSuchMission")
	end
	settle()
	check("claim: spam is rate limited (6 answers at most)", #results(a, p4) - before == 6)
	local p5 = joined(a, 5)
	local count5 = #results(a, p5)
	a.remotes.MissionClaim.OnServerEvent:Fire(p5, "Daily", string.rep("x", 500))
	a.remotes.MissionClaim.OnServerEvent:Fire(p5, { "Daily" }, { "GatherWood" })
	a.remotes.MissionClaim.OnServerEvent:Fire(p5, "Daily", "")
	settle()
	check("claim: oversized, table and empty arguments are ignored", #results(a, p5) == count5)

	-- Weekly claim
	local p6 = joined(a, 6)
	setMissions(
		a,
		p6,
		{ "GatherWood", "SurviveNight", "WinAny" },
		{ "WeekSessions", "WeekWins", "WeekNights" }
	)
	a.session.inSession = false
	for index = 1, 3 do
		a.session.id = "X" .. index
		a.mocks.SessionService.Ended:Fire("TimeUp")
		settle()
	end
	a.session.inSession = true
	local weekly = claim(a, p6, "Weekly", "WeekSessions")
	check("weekly claim pays 250", weekly.ok and weekly.coins == 250)
	check(
		"weekly claim: the 3 sessions were counted once each",
		find(a.progression.Get(p6).missions.weekly, "WeekSessions").progress == 3
	)

	-- a claim made right after a rejoin on another server: balance is consistent, claimed stays claimed
	a.progression.Flush(p6)
	local coins = a.progression.Get(p6).coins
	a.leave(p6)
	waitFor(function()
		return backend.data["Player_6"].lock == nil
	end)
	local b = makeServer("B", backend)
	local q = joined(b, 6)
	check("rejoin: coins are consistent", b.progression.Get(q).coins == coins)
	check(
		"rejoin: the claimed mission is still claimed",
		find(b.progression.Get(q).missions.weekly, "WeekSessions").claimed == true
	)
	check(
		"rejoin: claiming again pays nothing",
		not claim(b, q, "Weekly", "WeekSessions").ok and b.progression.Get(q).coins == coins
	)
	check(
		"rejoin: missions were not redrawn",
		find(b.progression.Get(q).missions.weekly, "WeekWins") ~= nil
	)
end

-- 5. Resets at 00:00 WIB.
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	setMissions(
		a,
		p,
		{ "GatherWood", "SurviveNight", "WinAny" },
		{ "WeekSessions", "WeekWins", "WeekNights" }
	)
	local day0, week0 = keys(a)
	gather(a, p, "Wood", 100) -- finished, unclaimed
	gather(a, p, "Stone", 5)

	-- 23:59 WIB the same day: nothing changes
	a.clock.now = MONDAY_01_WIB + 22 * 3600 + 58 * 60 + 30
	gather(a, p, "Wood", 1)
	check(
		"23:58 WIB: same lists, same day",
		a.progression.Get(p).missions.dayKey == day0 and #a.progression.Get(p).missions.daily == 3
	)

	-- 00:00:05 WIB next day
	a.clock.now = MONDAY_01_WIB - 3600 + DAY + 5 -- Tuesday 00:00:05 WIB
	check(
		"test clock is right after the day change",
		MissionMath.DayKey(a.clock.now, OFFSET) == day0 + 1
	)
	gather(a, p, "Stone", 1) -- any event triggers the roll-over
	local data = a.progression.Get(p)
	check("reset: dayKey moved to the new day", data.missions.dayKey == day0 + 1)
	check("reset: the week did not change on a Tuesday", data.missions.weekKey == week0)
	check(
		"reset: the finished unclaimed mission is kept",
		find(data.missions.daily, "GatherWood", day0) ~= nil
	)
	check(
		"reset: unfinished missions were replaced",
		find(data.missions.daily, "SurviveNight", day0) == nil
			and find(data.missions.daily, "WinAny", day0) == nil
	)
	check(
		"reset: 3 fresh missions",
		(function()
			local n = 0
			for _, mission in data.missions.daily do
				if mission.period == day0 + 1 then
					n += 1
				end
			end
			return n == 3
		end)()
	)
	check(
		"reset: the weekly list is untouched",
		#data.missions.weekly == 3 and data.missions.weekly[1].period == week0
	)

	local late = claim(a, p, "Daily", "GatherWood")
	check("reset: the carried mission can still be claimed", late.ok and late.coins == 30)
	local coinsAfter = a.progression.Get(p).coins
	check(
		"reset: the old mission is paid under its ORIGINAL period id",
		a.progression.Get(p).appliedRewardIds[`Mission:D{day0}:GatherWood`] ~= nil
	)

	-- a mission that stays unclaimed over TWO resets is paid automatically, once
	setMissions(
		a,
		p,
		{ "GatherStone", "SurviveNight", "WinAny" },
		{ "WeekSessions", "WeekWins", "WeekNights" }
	)
	local dayNow = MissionMath.DayKey(a.clock.now, OFFSET)
	gather(a, p, "Stone", 60) -- GatherStone finished, never claimed
	a.clock.now += DAY -- Wednesday
	gather(a, p, "Fiber", 1)
	check(
		"two resets: kept after the first",
		find(a.progression.Get(p).missions.daily, "GatherStone", dayNow) ~= nil
	)
	check("two resets: not paid yet", a.progression.Get(p).coins == coinsAfter)
	a.clock.now += DAY -- Thursday
	gather(a, p, "Fiber", 1)
	check(
		"two resets: paid automatically after the second",
		a.progression.Get(p).coins == coinsAfter + 30
	)
	check(
		"two resets: and gone from the list",
		find(a.progression.Get(p).missions.daily, "GatherStone", dayNow) == nil
	)
	gather(a, p, "Fiber", 1)
	check("two resets: never paid twice", a.progression.Get(p).coins == coinsAfter + 30)

	-- Monday 00:00 WIB: the weekly list rolls
	a.clock.now = MONDAY_01_WIB - 3600 + 7 * DAY + 10
	gather(a, p, "Fiber", 1)
	check("weekly reset on Monday 00:00 WIB", a.progression.Get(p).missions.weekKey == week0 + 1)
	check(
		"weekly reset: 3 fresh weekly missions",
		(function()
			local n = 0
			for _, mission in a.progression.Get(p).missions.weekly do
				if mission.period == week0 + 1 then
					n += 1
				end
			end
			return n == 3
		end)()
	)

	-- Sunday 23:59 WIB is still last week
	local b = makeServer("B", newBackend(), MONDAY_01_WIB - 3600 + 6 * DAY + 23 * 3600 + 59 * 60)
	local q = joined(b, 7)
	local weekB = MissionMath.WeekKey(b.clock.now, OFFSET)
	check(
		"Sunday 23:59 WIB belongs to the old week",
		b.progression.Get(q).missions.weekKey == weekB and weekB == week0
	)

	-- a player who comes back after a long absence
	local c = makeServer("C", backend, MONDAY_01_WIB + 20 * DAY)
	a.progression.Flush(p)
	a.leave(p)
	waitFor(function()
		return backend.data["Player_1"].lock == nil
	end)
	local back = joined(c, 1)
	check(
		"after 20 days away the lists are fresh and small",
		#c.progression.Get(back).missions.daily <= 4
			and #c.progression.Get(back).missions.weekly <= 4
	)
	check(
		"after 20 days away the day key is current",
		c.progression.Get(back).missions.dayKey == MissionMath.DayKey(c.clock.now, OFFSET)
	)
end

-- 5b. An auto-claim that can not be paid must not drop the mission.
do
	local backend = newBackend()
	local a = makeServer("A", backend, nil, { MaxSingleGrant = 10 }) -- every 30-coin payment is refused as Invalid
	local p = joined(a, 1)
	setMissions(a, p, { "GatherStone", "SurviveNight", "WinAny" })
	local day0 = keys(a)
	gather(a, p, "Stone", 60)
	a.clock.now += DAY
	gather(a, p, "Fiber", 1)
	a.clock.now += DAY
	gather(a, p, "Fiber", 1)
	local data = a.progression.Get(p)
	check(
		"unpayable auto-claim: the finished mission is still in the list",
		find(data.missions.daily, "GatherStone", day0) ~= nil
	)
	check(
		"unpayable auto-claim: the day was not rolled over",
		data.missions.dayKey < MissionMath.DayKey(a.clock.now, OFFSET)
	)
	check("unpayable auto-claim: nothing was paid", data.coins == 0)
end

-- 6. Reroll.
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	setMissions(a, p, { "GatherWood", "SurviveNight", "WinAny" })
	local day = keys(a)

	local function reroll(id)
		local before = #results(a, p)
		a.remotes.MissionReroll.OnServerEvent:Fire(p, id)
		waitFor(function()
			return #results(a, p) > before
		end, 0.5)
		local all = results(a, p)
		return all[#all]
	end

	gather(a, p, "Wood", 30)
	local r1 = reroll("GatherWood")
	check("reroll: works on an unfinished daily mission", r1.ok and r1.code == "Rerolled")
	local daily = a.progression.Get(p).missions.daily
	check(
		"reroll: the mission is gone and the list still has 3",
		find(daily, "GatherWood") == nil and #daily == 3
	)
	check(
		"reroll: the replacement is Easy and fresh",
		(function()
			local config = require("../src/shared/MissionConfig")
			for _, mission in daily do
				local def = config.ById[mission.missionId]
				if def.Difficulty == "Easy" then
					return mission.progress == 0
						and mission.period == day
						and mission.missionId ~= "GatherWood"
				end
			end
			return false
		end)()
	)
	check("reroll: the day is marked used", a.progression.Get(p).missions.rerollUsedDay == day)
	local r2 = reroll("SurviveNight")
	check("reroll: only once per day", not r2.ok and r2.code == "NoReroll")
	check(
		"reroll: the second request changed nothing",
		find(a.progression.Get(p).missions.daily, "SurviveNight") ~= nil
	)

	a.clock.now += DAY
	gather(a, p, "Fiber", 1)
	local mid = a.progression.Get(p).missions.daily
	local target
	for _, mission in mid do
		if mission.period == day + 1 and mission.progress < mission.target then
			target = mission.missionId
			break
		end
	end
	check("reroll: allowed again the next day", reroll(target).ok)

	-- finished missions can not be rerolled; unknown ids are refused (a second player: the limiter is per player)
	local p2 = joined(a, 2)
	setMissions(a, p2, { "GatherWood", "SurviveNight", "WinAny" })
	gather(a, p2, "Wood", 100)
	local function reroll2(id)
		local before = #results(a, p2)
		a.remotes.MissionReroll.OnServerEvent:Fire(p2, id)
		waitFor(function()
			return #results(a, p2) > before
		end, 0.5)
		local all = results(a, p2)
		return all[#all]
	end
	check("reroll: a finished mission is refused", reroll2("GatherWood").code == "NotReady")
	check(
		"reroll: a refused reroll does not use the day",
		a.progression.Get(p2).missions.rerollUsedDay == nil
	)
	check("reroll: an unknown mission is refused", not reroll2("Nope").ok)
	local p3 = joined(a, 3)
	local seen = #results(a, p3)
	a.remotes.MissionReroll.OnServerEvent:Fire(p3, 12)
	a.remotes.MissionReroll.OnServerEvent:Fire(p3, string.rep("y", 400))
	a.remotes.MissionReroll.OnServerEvent:Fire(p3, nil)
	settle()
	check("reroll: garbage arguments are ignored", #results(a, p3) == seen)
end

-- 7. Failure paths: progression not available.
do
	local backend = newBackend()
	backend.failNext = 50
	local a = makeServer("A", backend)
	local p = a.join(9)
	waitFor(function()
		return false
	end, 0.4)
	check("failure: data did not load", not a.progression.IsAvailable(p))
	gather(a, p, "Wood", 10)
	local result = claim(a, p, "Daily", "GatherWood")
	check(
		"failure: claim answers Unavailable and nothing throws",
		not result.ok and result.code == "Unavailable"
	)
	check(
		"failure: no warnings from MissionService",
		(function()
			for _, text in a.warnings do
				if string.find(text, "MissionService") then
					return false
				end
			end
			return true
		end)()
	)
	check("failure: nothing was written to the store", backend.data["Player_9"] == nil)
end

print(`{passed} passed, {failed} failed`)
-- exit explicitly: the services' autosave loops would keep Lune alive forever
require("@lune/process").exit(if failed > 0 then 1 else 0)
