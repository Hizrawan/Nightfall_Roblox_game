--!nocheck
-- RewardService scenario tests (L2). Runs the REAL RewardService on top of the REAL ProgressionService
-- with a fake DataStore; SessionService, GroupService and TelemetryService are small mocks. Run from
-- the project root:   lune run tests/reward_service
-- Covers the L2 acceptance criteria: the same reward can not be paid twice (also across leaving and
-- rejoining another server), the balance is consistent after a rejoin, the soft cap clips, plus the
-- session-end payment and the failure paths.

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

local function makeServer(jobId: string, backend, rewards, systemModules)
	local session = {
		id = nil,
		Ended = Harness.signalMock(),
		Eliminated = Harness.signalMock(),
		StateChanged = Harness.signalMock(),
	}
	function session.GetSessionId()
		return session.id
	end
	local group = {}
	function group.GetGroupOf(player)
		if player.inGroup then
			return { id = "g" }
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
				Retries = 3,
				BackoffSeconds = 0.02,
				FlushTimeoutSeconds = 3,
				LockWaitSeconds = 0.3,
				LockRetrySeconds = 0.05,
				PushDebounceSeconds = 0.02,
			},
			Rewards = rewards or {},
		},
		services = { "ProgressionService", "RewardService" },
		systemModules = systemModules,
		mocks = { SessionService = session, GroupService = group, TelemetryService = telemetry },
	})
	server.session = session
	server.telemetry = telemetry
	server.progression = server.services.ProgressionService
	server.reward = server.services.RewardService
	return server
end

local function joined(server, userId: number, extra)
	local player = server.join(userId, extra)
	waitFor(function()
		return server.progression.IsAvailable(player)
	end)
	return player
end

local KEY = "Player_1"

-- 1. A reward pays once; the same id again changes nothing.
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	local granted = {}
	a.reward.Granted:Connect(function(player, entry)
		table.insert(granted, entry)
	end)
	local first = a.reward.Grant(p, { rewardId = "m1", source = "Mission", coins = 30 })
	check(
		"first grant is Granted",
		first.status == "Granted" and first.coins == 30 and not first.clipped
	)
	check("balance increased", a.progression.Get(p).coins == 30)
	check("the reward id is recorded", a.progression.Get(p).appliedRewardIds.m1 ~= nil)
	local second = a.reward.Grant(p, { rewardId = "m1", source = "Mission", coins = 30 })
	check("same id is a Duplicate", second.status == "Duplicate" and second.coins == 0)
	check("duplicate changed nothing", a.progression.Get(p).coins == 30)
	check(
		"different id pays",
		a.reward.Grant(p, { rewardId = "m2", source = "Mission", coins = 10, xp = 5 }).status
			== "Granted"
	)
	check(
		"coins and xp both paid",
		a.progression.Get(p).coins == 40 and a.progression.Get(p).xp == 5
	)
	task.wait(0.05)
	check("Granted signal fired once per payment", #granted == 2 and granted[1].rewardId == "m1")
	local log = a.reward.GetLog(1)
	check("audit log has both grants", #log == 2 and log[1].source == "Mission" and log[2].xp == 5)
	check("audit log has no duplicate entry", #a.reward.GetLog() == 2)
	check(
		"telemetry line per payment",
		#a.telemetry.lines == 2 and a.telemetry.lines[1].event == "reward"
	)
	check(
		"log is a copy",
		(function()
			local copy = a.reward.GetLog(1)
			copy[1].coins = 12345
			return a.reward.GetLog(1)[1].coins == 30
		end)()
	)

	-- 2. After saving, a rejoin (here: another server) sees the balance and still rejects the id.
	a.progression.Flush(p)
	a.leave(p)
	waitFor(function()
		return backend.data[KEY].lock == nil
	end)
	local b = makeServer("B", backend)
	local q = joined(b, 1)
	check(
		"rejoin: balance is consistent",
		b.progression.Get(q).coins == 40 and b.progression.Get(q).xp == 5
	)
	check(
		"rejoin: the old id is still a Duplicate",
		b.reward.Grant(q, { rewardId = "m1", source = "Mission", coins = 30 }).status == "Duplicate"
	)
	check("rejoin: balance unchanged by the duplicate", b.progression.Get(q).coins == 40)
	check(
		"rejoin: a new id still pays",
		b.reward.Grant(q, { rewardId = "m3", source = "Mission", coins = 1 }).status == "Granted"
	)
end

-- 3. Invalid and unknown requests are refused and change nothing.
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	local function refused(request, status)
		return a.reward.Grant(p, request).status == status and a.progression.Get(p).coins == 0
	end
	check(
		"unknown source refused",
		refused({ rewardId = "x", source = "Hack", coins = 5 }, "UnknownSource")
	)
	check(
		"negative amount refused",
		refused({ rewardId = "x", source = "Mission", coins = -5 }, "Invalid")
	)
	check(
		"fractional amount refused",
		refused({ rewardId = "x", source = "Mission", coins = 2.5 }, "Invalid")
	)
	check(
		"huge amount refused",
		refused({ rewardId = "x", source = "Mission", coins = 1e9 }, "Invalid")
	)
	check("empty reward refused", refused({ rewardId = "x", source = "Mission" }, "Invalid"))
	check("missing id refused", refused({ source = "Mission", coins = 5 }, "Invalid"))
	check("garbage request refused", refused("coins please", "Invalid"))
	check("refusals were warned about", #a.warnings >= 7)
	check("refusals were not logged", #a.reward.GetLog() == 0)
	-- A refused id is not consumed: the corrected request pays.
	check(
		"a corrected request pays",
		a.reward.Grant(p, { rewardId = "x", source = "Mission", coins = 5 }).status == "Granted"
	)
end

-- 4. Soft cap: capped sources clip per session, uncapped ones do not.
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	check(
		"capped source needs a session",
		a.reward.Grant(p, { rewardId = "c0", source = "SessionEnd", coins = 5 }).status
			== "NoSession"
	)
	check(
		"uncapped source works without a session",
		a.reward.Grant(p, { rewardId = "u0", source = "Mission", coins = 5 }).status == "Granted"
	)
	a.session.id = "S1"
	local r1 = a.reward.Grant(p, { rewardId = "c1", source = "SessionEnd", coins = 500, xp = 1000 })
	check(
		"under the cap pays fully",
		r1.status == "Granted" and r1.coins == 500 and r1.xp == 1000 and not r1.clipped
	)
	local r2 = a.reward.Grant(p, { rewardId = "c2", source = "SessionEnd", coins = 200, xp = 700 })
	check(
		"over the cap is clipped",
		r2.status == "Granted" and r2.clipped and r2.coins == 100 and r2.xp == 500
	)
	check(
		"balance equals the capped total",
		a.progression.Get(p).coins == 605 and a.progression.Get(p).xp == 1500
	) -- 5 from the mission
	local r3 = a.reward.Grant(p, { rewardId = "c3", source = "SessionEnd", coins = 50, xp = 50 })
	check("cap reached pays nothing", r3.status == "CapReached" and r3.coins == 0)
	check(
		"cap reached records nothing",
		a.progression.Get(p).appliedRewardIds.c3 == nil and a.progression.Get(p).coins == 605
	)
	check(
		"uncapped sources ignore the cap",
		a.reward.Grant(p, { rewardId = "u1", source = "Mission", coins = 100, xp = 100 }).status
			== "Granted"
	)
	check(
		"the clipped payment was logged as clipped",
		a.reward.GetLog(1)[#a.reward.GetLog(1) - 1].clipped == true
	)

	-- The cap survives leaving and rejoining the same session on this server...
	a.progression.Flush(p)
	a.leave(p)
	waitFor(function()
		return backend.data[KEY].lock == nil
	end)
	local again = joined(a, 1)
	check(
		"cap is not reset by a rejoin",
		a.reward.Grant(again, { rewardId = "c4", source = "SessionEnd", coins = 50 }).status
			== "CapReached"
	)
	-- ...and starts fresh in the next session.
	a.session.id = "S2"
	check(
		"a new session starts a new allowance",
		a.reward.Grant(again, { rewardId = "c5", source = "SessionEnd", coins = 50 }).status
			== "Granted"
	)
end

-- 4b. Solo Mode: capped sources and the cap itself pay 60%, missions pay in full.
do
	local solo = {
		MatchMode = {
			IsSolo = function()
				return true
			end,
		},
	}
	local a = makeServer("A", newBackend(), nil, solo)
	local p = joined(a, 1)
	a.session.id = "S1"
	local r = a.reward.Grant(p, { rewardId = "s1", source = "SessionEnd", coins = 50, xp = 25 })
	check("solo mode pays 60%", r.status == "Granted" and r.coins == 30 and r.xp == 15)
	local tiny = a.reward.Grant(p, { rewardId = "s2", source = "SessionEnd", xp = 1 })
	check("solo mode still pays the smallest reward", tiny.status == "Granted" and tiny.xp == 1)
	local rest = a.reward.Grant(p, { rewardId = "s3", source = "SessionEnd", coins = 5000 })
	check("solo mode lowers the session cap", rest.clipped and rest.coins == 330)
	local mission = a.reward.Grant(p, { rewardId = "s4", source = "Mission", coins = 50 })
	check("solo mode pays missions in full", mission.coins == 50)
end

-- 5. Two grants right after each other can not both slip under the cap.
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	a.session.id = "S1"
	local total = 0
	for index = 1, 5 do
		total += a.reward.Grant(
			p,
			{ rewardId = "burst" .. index, source = "SessionEnd", coins = 400 }
		).coins
	end
	check("a burst pays exactly the cap", total == 600 and a.progression.Get(p).coins == 600)
end

-- 6. No data, no reward.
do
	local backend = newBackend()
	backend.data[KEY] = { schemaVersion = 1, coins = 800 }
	backend.failNext = 3
	local a = makeServer("A", backend)
	local p = a.join(1)
	waitFor(function()
		local payload = a.lastPayload(p)
		return payload ~= nil and payload.available == false
	end)
	check(
		"unavailable data pays nothing",
		a.reward.Grant(p, { rewardId = "m1", source = "Mission", coins = 30 }).status
			== "Unavailable"
	)
	check(
		"unavailable: stored data untouched",
		backend.data[KEY].coins == 800 and backend.data[KEY].appliedRewardIds == nil
	)
	check("unavailable: nothing logged", #a.reward.GetLog() == 0)
end

-- 7. Session end pays every connected participant once, then saves at once.
do
	local backend = newBackend()
	local a = makeServer("A", backend, { SessionEndCoins = 50 })
	local p1 = joined(a, 1, { inGroup = true })
	local p2 = joined(a, 2, { inGroup = true })
	local late = joined(a, 3, { inGroup = false }) -- joined after the session started: not a participant
	local gone = joined(a, 4, { inGroup = true })
	a.session.id = "SES-ONE"
	a.leave(gone) -- disconnected before the end
	waitFor(function()
		return backend.data["Player_4"].lock == nil
	end)
	a.session.Ended:Fire("Timeout")
	check(
		"participants were paid",
		waitFor(function()
			return a.progression.Get(p1).coins == 50 and a.progression.Get(p2).coins == 50
		end)
	)
	check("a non-participant is not paid", a.progression.Get(late).coins == 0)
	check(
		"a disconnected player is not paid",
		backend.data["Player_4"].coins == 0 or backend.data["Player_4"].coins == nil
	)
	check(
		"session end saves immediately",
		waitFor(function()
			return backend.data[KEY].coins == 50 and backend.data["Player_2"].coins == 50
		end)
	)
	check(
		"the payment was recorded as SessionEnd",
		a.reward.GetLog(1)[1].source == "SessionEnd"
			and a.reward.GetLog(1)[1].rewardId == "SessionEnd:SES-ONE"
	)
	a.session.Ended:Fire("Timeout") -- a second signal for the same session
	task.wait(0.2)
	check(
		"a second Ended can not pay twice",
		a.progression.Get(p1).coins == 50 and a.progression.Get(p2).coins == 50
	)
	a.session.id = "SES-TWO"
	a.session.Ended:Fire("Timeout")
	check(
		"the next session pays again",
		waitFor(function()
			return a.progression.Get(p1).coins == 100
		end)
	)
end

-- 8. A payment made just before a crash is lost together with its id (never half-saved).
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	a.reward.Grant(p, { rewardId = "m1", source = "Mission", coins = 30 })
	-- no save: the server "dies" here; the stored record must hold neither the coins nor the id
	check("unsaved payment: store has no coins", (backend.data[KEY].coins or 0) == 0)
	check(
		"unsaved payment: store has no id",
		backend.data[KEY].appliedRewardIds == nil or backend.data[KEY].appliedRewardIds.m1 == nil
	)
	local b = makeServer("B", backend)
	backend.data[KEY].lock = { serverId = "A", at = os.time() - 1000 } -- A's lock has gone stale
	local q = joined(b, 1)
	check(
		"after the crash the reward can be paid again, once",
		b.reward.Grant(q, { rewardId = "m1", source = "Mission", coins = 30 }).status == "Granted"
			and b.reward.Grant(q, { rewardId = "m1", source = "Mission", coins = 30 }).status
				== "Duplicate"
	)
	check("after the crash the balance is right", b.progression.Get(q).coins == 30)
end

-- 9. L10: RewardService.Revoke (admin takes Coins back).
do
	local backend = newBackend()
	local a = makeServer("A", backend)
	local p = joined(a, 1)
	local granted = {}
	a.reward.Granted:Connect(function(_, entry)
		table.insert(granted, entry)
	end)
	a.reward.Grant(p, { rewardId = "m1", source = "Mission", coins = 100 })
	local n = #granted
	local r = a.reward.Revoke(p, { revokeId = "rv1", source = "Admin", coins = 30 })
	check("revoke takes the coins", r.status == "Revoked" and r.coins == 30 and r.balance == 70)
	check("the balance is lower", a.progression.Get(p).coins == 70)
	check(
		"the revoke id is recorded with the balance",
		a.progression.Get(p).appliedRewardIds.rv1 ~= nil
	)
	check(
		"a repeated revoke id takes nothing",
		a.reward.Revoke(p, { revokeId = "rv1", source = "Admin", coins = 30 }).status == "Duplicate"
			and a.progression.Get(p).coins == 70
	)
	local big = a.reward.Revoke(p, { revokeId = "rv2", source = "Admin", coins = 500 })
	check(
		"it never takes more than the player has",
		big.status == "Revoked"
			and big.coins == 70
			and big.balance == 0
			and a.progression.Get(p).coins == 0
	)
	check(
		"an empty balance has nothing to revoke",
		a.reward.Revoke(p, { revokeId = "rv3", source = "Admin", coins = 5 }).status
			== "NothingToRevoke"
	)
	check(
		"a failed revoke does not use up its id",
		a.progression.Get(p).appliedRewardIds.rv3 == nil
	)
	check(
		"only a revoke source can revoke",
		a.reward.Revoke(p, { revokeId = "rv4", source = "Mission", coins = 5 }).status
			== "UnknownSource"
	)
	check(
		"bad amounts are Invalid",
		a.reward.Revoke(p, { revokeId = "rv5", source = "Admin", coins = 0 }).status == "Invalid"
			and a.reward.Revoke(p, { revokeId = "rv5", source = "Admin", coins = -1 }).status
				== "Invalid"
	)
	check(
		"revoke never fires the Granted signal",
		(function()
			task.wait(0.05)
			return #granted == n
		end)()
	)
	local log = a.reward.GetLog(1)
	check(
		"the audit log has the revoke with negative coins",
		log[2].coins == -30
			and log[2].source == "Admin"
			and log[2].rewardId == "rv1"
			and log[3].coins == -70
	)
	local lines = 0
	for _, line in a.telemetry.lines do
		if line.event == "reward_revoke" then
			lines += 1
		end
	end
	check("a Telemetry line per revoke", lines == 2)
	local other = a.reward.Revoke(
		{ UserId = 99, Name = "Nobody" },
		{ revokeId = "rv6", source = "Admin", coins = 5 }
	)
	check("no loaded data, no revoke", other.status == "Unavailable")
	-- an admin grant is a normal uncapped grant
	check(
		"Admin grants are not capped",
		a.reward.Grant(p, { rewardId = "ag1", source = "Admin", coins = 1000 }).coins == 1000
	)
end

print(`{passed} passed, {failed} failed`)
if failed > 0 then
	process.exit(1)
end
process.exit(0)
