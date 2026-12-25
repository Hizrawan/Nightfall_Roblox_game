--!nocheck
-- DailyRewardService scenario tests (L13 / GDD Phase 3 P3-14). Runs the REAL DailyRewardService on
-- top of the REAL RewardService and ProgressionService with a fake DataStore; SessionService,
-- GroupService and TelemetryService are small mocks. The clock is controlled through
-- server.clock. Run from the project root:   lune run tests/daily_reward_service
-- Covers the P3-14 acceptance criteria: 00:00 WIB reset, one claim per WIB day, explicit claim,
-- streak reset after a missed day and wrap after day 7, idempotent double tap / retry after a
-- failed streak save, unavailable progression, disabled mode, rejoining consistency and rate limit.

local process = require("@lune/process")
local task = require("@lune/task")
local Harness = require("./support/ServiceHarness")

local waitFor = Harness.waitFor
local newBackend = Harness.newBackend
local signalMock = Harness.signalMock

local DailyRewardConfig = require("../src/shared/DailyRewardConfig")
local DailyRewardMath = require("../src/shared/DailyRewardMath")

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
local DAY = 86400
local MIDNIGHT_WIB = 1797181200 -- 2026-12-14 00:00 WIB
local START = MIDNIGHT_WIB + 3600 -- 01:00 WIB
local DAY_KEY = 20801

local function rewardFor(day: number): (number, number)
	local def = DailyRewardConfig.ByDay[day]
	return def.Coins or 0, def.Xp or 0
end

local function makeServer(jobId: string, backend, startTime: number?, extraDaily: any?)
	local daily = { RolloverCheckSeconds = 999 }
	for key, value in extraDaily or {} do
		daily[key] = value
	end
	local session =
		{ id = "S1", Ended = signalMock(), Eliminated = signalMock(), StateChanged = signalMock() }
	function session.GetSessionId()
		return session.id
	end
	local group = {}
	function group.GetGroupOf(player)
		if player.inGroup then
			return { id = "g" .. player.UserId }
		end
		return nil
	end
	local telemetry = { lines = {} }
	function telemetry.Log(event, fields)
		table.insert(telemetry.lines, { event = event, fields = fields })
	end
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
			DailyReward = daily,
		},
		services = { "ProgressionService", "RewardService", "DailyRewardService" },
		mocks = { SessionService = session, GroupService = group, TelemetryService = telemetry },
	})
	server.clock.now = startTime or START
	server.session = session
	server.telemetry = telemetry
	server.progression = server.services.ProgressionService
	server.reward = server.services.RewardService
	server.daily = server.services.DailyRewardService
	return server
end

local function countRemote(server, player, remote: string): number
	local total = 0
	for _, push in server.pushes do
		if push.player == player and push.remote == remote then
			total += 1
		end
	end
	return total
end

local function dailyPush(server, player)
	for index = #server.pushes, 1, -1 do
		local push = server.pushes[index]
		if push.player == player and push.remote == "DailyRewardUpdated" then
			return push.payload
		end
	end
	return nil
end

local function latestResult(server, player)
	for index = #server.pushes, 1, -1 do
		local push = server.pushes[index]
		if push.player == player and push.remote == "DailyRewardResult" then
			return push.payload
		end
	end
	return nil
end

local function joined(server, userId: number, extra)
	local player = server.join(userId, extra)
	waitFor(function()
		return server.progression.IsAvailable(player)
	end)
	waitFor(function()
		return dailyPush(server, player) ~= nil
	end)
	return player
end

local function request(server, player)
	local before = countRemote(server, player, "DailyRewardUpdated")
	server.remotes.RequestDailyReward.OnServerEvent:Fire(player)
	waitFor(function()
		return countRemote(server, player, "DailyRewardUpdated") > before
	end, 0.5)
	return dailyPush(server, player)
end

local function claim(server, player)
	local before = countRemote(server, player, "DailyRewardResult")
	server.remotes.DailyRewardClaim.OnServerEvent:Fire(player)
	waitFor(function()
		return countRemote(server, player, "DailyRewardResult") > before
	end, 0.5)
	return latestResult(server, player)
end

-- 1. First visit: payload, explicit claim, one payment per WIB day, audit log and telemetry.
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local claimedEvents = {}
	local connection = a.daily.Claimed:Connect(function(player, day, rewardId)
		table.insert(claimedEvents, { player = player, day = day, rewardId = rewardId })
	end)
	local p = joined(a, 1)
	local payload = dailyPush(a, p)
	check("load: payload is available", payload ~= nil and payload.available == true)
	check("load: enabled and claimable", payload.enabled == true and payload.claimable == true)
	check(
		"load: never claimed shows day 1 and streak 0",
		payload.todayDay == 1 and payload.streak == 0 and payload.claimedToday == false
	)
	check(
		"load: WIB day key comes from the server clock",
		payload.dayKey == DailyRewardMath.DayKey(START, OFFSET) and payload.dayKey == DAY_KEY
	)
	check("load: reset countdown to 00:00 WIB", payload.resetInSeconds == DAY - 3600)
	check("load: cycle length from config", payload.cycleLength == 7)
	check("load: nothing paid before claiming", a.progression.Get(p).coins == 0)

	local day1Coins, day1Xp = rewardFor(1)
	local result = claim(a, p)
	check("day 1 claim succeeds", result ~= nil and result.ok == true and result.code == "Claimed")
	check(
		"day 1 pays the configured amount",
		result.day == 1
			and result.dayKey == DAY_KEY
			and result.coins == day1Coins
			and result.xp == day1Xp
			and result.duplicate == false
	)
	local data = a.progression.Get(p)
	check("stored balance matches the grant", data.coins == day1Coins and data.xp == day1Xp)
	check(
		"state records today's claim",
		data.dailyReward.lastClaimDay == DAY_KEY
			and data.dailyReward.streak == 1
			and data.dailyReward.lastClaimAt == START
	)
	check(
		"idempotency id Daily:<dayKey> recorded",
		data.appliedRewardIds["Daily:" .. DAY_KEY] ~= nil
	)

	local afterClaim = dailyPush(a, p)
	check(
		"claim push marks today as claimed",
		afterClaim ~= nil
			and afterClaim.claimedToday == true
			and afterClaim.claimable == false
			and afterClaim.streak == 1
	)

	local second = claim(a, p)
	check(
		"same-day second claim is rejected",
		second ~= nil and second.ok == false and second.code == "AlreadyClaimed"
	)
	check(
		"second claim pays nothing",
		a.progression.Get(p).coins == day1Coins and #a.reward.GetLog(1) == 1
	)
	check("daily audit log has one claim", #a.daily.GetLog(1) == 1)
	local log = a.daily.GetLog(1)
	check(
		"log entry keeps the audit fields",
		log[1].userId == 1
			and log[1].day == 1
			and log[1].dayKey == DAY_KEY
			and log[1].rewardId == "Daily:" .. DAY_KEY
			and log[1].coins == day1Coins
			and log[1].xp == day1Xp
			and log[1].duplicate == false
	)
	check("GetLog filters by user", #a.daily.GetLog(2) == 0)
	log[1].coins = 9999
	check("GetLog returns copies", a.daily.GetLog(1)[1].coins == day1Coins)
	local rewardLog = a.reward.GetLog(1)
	check(
		"RewardService paid with source Daily",
		#rewardLog == 1
			and rewardLog[1].source == "Daily"
			and rewardLog[1].rewardId == "Daily:" .. DAY_KEY
	)
	local telemetryFound = false
	for _, line in a.telemetry.lines do
		if
			line.event == "daily_reward"
			and line.fields.userId == 1
			and line.fields.day == 1
			and line.fields.coins == day1Coins
		then
			telemetryFound = true
		end
	end
	check("a daily_reward telemetry line is logged", telemetryFound)
	task.wait(0.03)
	check(
		"Claimed signal fired once",
		#claimedEvents == 1
			and claimedEvents[1].day == 1
			and claimedEvents[1].rewardId == "Daily:" .. DAY_KEY
	)
	connection:Disconnect()

	-- 2. Next WIB day advances the streak; a missed day resets it.
	a.clock.now = START + DAY
	local nextPayload = request(a, p)
	check(
		"next WIB day: claimable again",
		nextPayload ~= nil
			and nextPayload.dayKey == DAY_KEY + 1
			and nextPayload.claimable == true
			and nextPayload.claimedToday == false
	)
	check(
		"next WIB day: today is day 2 with streak 1",
		nextPayload.todayDay == 2 and nextPayload.streak == 1
	)
	local day2Coins, day2Xp = rewardFor(2)
	local day2 = claim(a, p)
	check(
		"day 2 claim pays the day 2 reward",
		day2.ok == true
			and day2.code == "Claimed"
			and day2.day == 2
			and day2.coins == day2Coins
			and day2.xp == day2Xp
	)
	data = a.progression.Get(p)
	check(
		"day 2 adds to the balance",
		data.coins == day1Coins + day2Coins and data.xp == day1Xp + day2Xp
	)
	check("day 2 advances the stored streak", data.dailyReward.streak == 2)

	a.clock.now = START + 3 * DAY -- skipped one WIB day
	local missedPayload = request(a, p)
	check(
		"missed day: resets to day 1 with streak 0",
		missedPayload ~= nil
			and missedPayload.dayKey == DAY_KEY + 3
			and missedPayload.todayDay == 1
			and missedPayload.streak == 0
			and missedPayload.claimable == true
	)
	local afterMiss = claim(a, p)
	check(
		"after a missed day the claim is day 1 again",
		afterMiss.ok == true and afterMiss.day == 1 and afterMiss.coins == day1Coins
	)
	check(
		"after a missed day the stored streak restarts at 1",
		a.progression.Get(p).dailyReward.streak == 1
			and a.progression.Get(p).dailyReward.lastClaimDay == DAY_KEY + 3
	)
end

-- 3. Day 7 (coins + xp) wraps the cycle back to day 1 on the following day.
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	a.progression.Mutate(p, function(mutable)
		mutable.dailyReward = { lastClaimDay = DAY_KEY - 1, streak = 6, lastClaimAt = START - DAY }
		return true
	end)
	local day7Payload = request(a, p)
	check(
		"day 6 streak: today is day 7",
		day7Payload ~= nil
			and day7Payload.todayDay == 7
			and day7Payload.streak == 6
			and day7Payload.claimable
	)
	local day7Coins, day7Xp = rewardFor(7)
	local day7 = claim(a, p)
	check(
		"day 7 pays coins and xp",
		day7.ok == true
			and day7.day == 7
			and day7.bonus == 500
			and day7.days == 7
			and day7.coins == day7Coins + 500
			and day7.xp == day7Xp
			and day7Coins > 0
			and day7Xp > 0
	)
	check(
		"day 7 stored as streak 7",
		a.progression.Get(p).dailyReward.streak == 7
			and a.progression.Get(p).dailyReward.lastClaimDay == DAY_KEY
	)

	a.clock.now = START + DAY
	local wrapPayload = request(a, p)
	check(
		"after day 7: next day is day 1 again",
		wrapPayload ~= nil
			and wrapPayload.todayDay == 1
			and wrapPayload.claimable == true
			and wrapPayload.streak == 0
	)
	local wrapped = claim(a, p)
	check(
		"wrapped claim pays day 1 and resets the streak",
		wrapped.ok == true and wrapped.day == 1 and a.progression.Get(p).dailyReward.streak == 1
	)
	check(
		"total balance is day 7 + day 1",
		a.progression.Get(p).coins == day7Coins + 500 + rewardFor(1)
			and a.progression.Get(p).xp == day7Xp
	)
	check(
		"the days in a row count on after day 7",
		wrapped.days == 8 and wrapped.bonus == 0 and request(a, p).days == 8
	)
	-- the second week ends with a bigger bonus
	a.progression.Mutate(p, function(mutable)
		mutable.dailyReward =
			{ lastClaimDay = DAY_KEY + 1, streak = 6, lastClaimAt = START, total = 13 }
		return true
	end)
	a.clock.now = START + 2 * DAY
	local day14 = claim(a, p)
	check("day 14 bonus", day14.days == 14 and day14.bonus == 1000)
	a.clock.now = START + 5 * DAY
	local broken = claim(a, p)
	check("a missed day starts the count again", broken.days == 1 and broken.bonus == 0)
end

-- 4. A later server sees the saved claim (rejoin on the same WIB day) and can not pay twice.
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 9)
	local first = claim(a, p)
	check("rejoin setup: day 1 claimed", first.ok == true)
	check("rejoin setup: flush saved", a.progression.Flush(p) == true)
	a.leave(p)
	waitFor(function()
		return backend.data["Player_9"] ~= nil and backend.data["Player_9"].lock == nil
	end)

	-- A player who never claimed keeps the reward available across visits.
	local unseen = a.join(10)
	waitFor(function()
		return a.progression.IsAvailable(unseen)
	end)
	a.leave(unseen)
	waitFor(function()
		return backend.data["Player_10"] ~= nil and backend.data["Player_10"].lock == nil
	end)

	local b = makeServer("B", backend)
	local q = b.join(9)
	waitFor(function()
		return b.progression.IsAvailable(q)
	end)
	waitFor(function()
		return dailyPush(b, q) ~= nil
	end)
	local payload = dailyPush(b, q)
	check(
		"rejoin: today's claim is remembered",
		payload ~= nil
			and payload.claimedToday == true
			and payload.claimable == false
			and payload.streak == 1
			and payload.todayDay == 1
	)
	check("rejoin: balance kept", b.progression.Get(q).coins == rewardFor(1))
	local result = claim(b, q)
	check(
		"rejoin: claiming again is rejected",
		result.ok == false and result.code == "AlreadyClaimed"
	)
	check("rejoin: no second payment", b.progression.Get(q).coins == rewardFor(1))

	local r = b.join(10)
	waitFor(function()
		return b.progression.IsAvailable(r)
	end)
	waitFor(function()
		return dailyPush(b, r) ~= nil
	end)
	check(
		"unclaimed previous visit is still claimable",
		dailyPush(b, r).claimable == true and dailyPush(b, r).claimedToday == false
	)
end

-- 5. Progression unavailable: payload says so, claim is refused, nothing is written or paid.
do
	local backend = newBackend()
	backend.failNext = 3
	local a = makeServer("A", backend)
	local p = a.join(3)
	waitFor(function()
		return #a.warnings > 0
	end, 0.5)
	local payload = request(a, p)
	check(
		"unavailable: payload is available=false and not claimable",
		payload ~= nil and payload.available == false and payload.claimable == false
	)
	local result = claim(a, p)
	check(
		"unavailable: claim answers Unavailable",
		result ~= nil and result.ok == false and result.code == "Unavailable"
	)
	check("unavailable: nothing paid or logged", #a.reward.GetLog() == 0 and #a.daily.GetLog() == 0)
	check(
		"unavailable: stored data untouched",
		backend.data["Player_3"] == nil and backend.writes == 0
	)
end

-- 6. Disabled mode refuses claims; a server running with the feature enabled can claim the same data.
do
	local backend = newBackend()
	local a = makeServer("A", backend, START, { Enabled = false })
	local p = joined(a, 1)
	local payload = dailyPush(a, p)
	check(
		"disabled: payload reports enabled=false and not claimable",
		payload.enabled == false and payload.claimable == false and payload.available == true
	)
	local result = claim(a, p)
	check("disabled: claim refused", result.ok == false and result.code == "Disabled")
	check("disabled: nothing paid", a.progression.Get(p).coins == 0 and #a.reward.GetLog() == 0)
	check("disabled: shipped config is not mutated", a.config.DailyReward.Enabled == false)

	a.leave(p)
	task.wait(0.3)
	local b = makeServer("B", backend)
	local q = joined(b, 1)
	local nextPayload = request(b, q)
	check(
		"enabled server: claimable again",
		nextPayload.enabled == true and nextPayload.claimable == true
	)
	local paid = claim(b, q)
	check("enabled server: claim pays once", paid.ok == true and paid.coins == rewardFor(1))
end

-- 7. A failed streak save after the payment heals on retry without paying twice.
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	local realMutate = a.progression.Mutate
	local calls = 0
	a.progression.Mutate = function(player, change)
		calls += 1
		if calls == 2 then
			return false
		end
		return realMutate(player, change)
	end
	local failedResult = claim(a, p)
	a.progression.Mutate = realMutate
	check(
		"state failure: claim answers SaveFailed",
		failedResult.ok == false and failedResult.code == "SaveFailed"
	)
	check(
		"state failure: money was paid and logged once",
		a.progression.Get(p).coins == rewardFor(1) and #a.reward.GetLog(1) == 1
	)
	check("state failure: streak not recorded", a.progression.Get(p).dailyReward.streak == 0)
	check("state failure: daily log is empty", #a.daily.GetLog(1) == 0)

	local retry = claim(a, p)
	check(
		"retry: claim completes with duplicate=true",
		retry.ok == true and retry.code == "Claimed" and retry.duplicate == true
	)
	check(
		"retry: no second payment",
		a.progression.Get(p).coins == rewardFor(1) and #a.reward.GetLog(1) == 1
	)
	check(
		"retry: streak is recorded now",
		a.progression.Get(p).dailyReward.streak == 1
			and a.progression.Get(p).dailyReward.lastClaimDay == DAY_KEY
	)
	local log = a.daily.GetLog(1)
	check("retry: one log entry marked duplicate", #log == 1 and log[1].duplicate == true)
end

-- 8. Fixed-window rate limits drop excess requests without answering or paying.
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)

	local requestsBefore = countRemote(a, p, "DailyRewardUpdated")
	for _ = 1, 9 do
		a.remotes.RequestDailyReward.OnServerEvent:Fire(p)
	end
	waitFor(function()
		return countRemote(a, p, "DailyRewardUpdated") >= requestsBefore + 8
	end, 0.5)
	task.wait(0.05)
	check(
		"request rate limit: 8 answers out of 9",
		countRemote(a, p, "DailyRewardUpdated") - requestsBefore == 8
	)

	local resultsBefore = countRemote(a, p, "DailyRewardResult")
	for _ = 1, 5 do
		a.remotes.DailyRewardClaim.OnServerEvent:Fire(p)
	end
	waitFor(function()
		return countRemote(a, p, "DailyRewardResult") >= resultsBefore + 4
	end, 0.5)
	task.wait(0.05)
	check(
		"claim rate limit: 4 answers out of 5",
		countRemote(a, p, "DailyRewardResult") - resultsBefore == 4
	)
	check(
		"claim rate limit: only one payment",
		#a.reward.GetLog(1) == 1 and a.progression.Get(p).coins == rewardFor(1)
	)
end

-- 9. The rollover check pushes a fresh payload when the WIB day key changes.
do
	local backend = newBackend()
	local startTime = os.time()
	local a = makeServer("A", backend, startTime, { RolloverCheckSeconds = 0.05 })
	local p = joined(a, 1)
	local initial = dailyPush(a, p)
	check("rollover setup: claimable", initial ~= nil and initial.claimable == true)
	local claimed = claim(a, p)
	check("rollover setup: claimed today", claimed.ok == true)
	local before = countRemote(a, p, "DailyRewardUpdated")
	local beforeDayKey = dailyPush(a, p).dayKey
	a.clock.now = startTime + DAY
	waitFor(function()
		local payload = dailyPush(a, p)
		return countRemote(a, p, "DailyRewardUpdated") > before
			and payload ~= nil
			and payload.dayKey == beforeDayKey + 1
	end, 1.5)
	local rolled = dailyPush(a, p)
	check(
		"rollover: push announces the new WIB day",
		rolled ~= nil and rolled.dayKey == beforeDayKey + 1
	)
	check(
		"rollover: new day is claimable with the streak kept",
		rolled ~= nil
			and rolled.claimable == true
			and rolled.claimedToday == false
			and rolled.todayDay == 2
			and rolled.streak == 1
	)
end

print(`{passed} passed, {failed} failed`)
-- exit explicitly: the services' timers would keep Lune alive forever
process.exit(if failed > 0 then 1 else 0)
