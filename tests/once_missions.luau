--!nocheck
-- One-time missions and the counted play days. Real OnceMissionService / AchievementService on the real RewardService and
-- ProgressionService, fake DataStore. Run from the project root:   lune run tests/once_missions

local Harness = require("./support/ServiceHarness")
local waitFor, newBackend, signalMock = Harness.waitFor, Harness.newBackend, Harness.signalMock

local passed, failed = 0, 0
local function check(name: string, condition: boolean)
	if condition then
		passed += 1
	else
		failed += 1
		print("FAIL: " .. name)
	end
end

local START = 1797181200 + 3600 -- 2026-12-14 01:00 WIB
local DAY = 86400

local function makeServer(jobId, backend, code, links)
	backend.separate = true
	local session = { Ended = signalMock(), Eliminated = signalMock(), Wiped = signalMock() }
	function session.GetSessionId()
		return "S1"
	end
	local stats = {}
	local statsMock = { values = stats }
	function statsMock.GetLifetime(player)
		return stats[player.UserId]
			or { nightsSurvived = 0, successfulEscapes = 0, ctfVictories = 0 }
	end
	local group = { teams = {} }
	function group.GetGroupOf(player)
		return group.teams[player.UserId]
	end
	local mocks = {
		SessionService = session,
		GroupService = group,
		TelemetryService = { Log = function() end },
		PlayerStatsService = statsMock,
		AllianceService = {
			IsAllied = function()
				return false
			end,
		},
		BaseService = { GetBaseOf = function() end },
		NightRecordService = { NightSurvived = signalMock() },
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
		},
		services = {
			"ProgressionService",
			"RewardService",
			"AchievementService",
			"OnceMissionService",
		},
		mocks = mocks,
		sharedModules = { WorldConfig = { Zones = {} } },
		systemModules = { CommunityCode = code or "" },
		gameServices = {
			BadgeService = {},
			PolicyService = {
				GetPolicyInfoForPlayerAsync = function()
					return { AllowedExternalLinkReferences = links or {} }
				end,
			},
		},
	})
	server.clock.now = START
	server.mocks = mocks
	server.progression = server.services.ProgressionService
	server.once = server.services.OnceMissionService
	return server
end

local function join(server, userId, inviter, friends)
	local player = server.join(userId, {
		GetJoinData = function()
			return { ReferredByPlayerId = inviter }
		end,
		IsFriendsWithAsync = function(_, other)
			return table.find(friends or {}, other) ~= nil
		end,
	})
	waitFor(function()
		return server.progression.IsAvailable(player)
	end)
	return player
end
local function coins(server, player)
	return server.progression.Get(player).coins
end

do -- like: once per account
	local a = makeServer("A", newBackend())
	local p = join(a, 1)
	check("like pays", a.once.Claim(p, "Like") == "Claimed" and coins(a, p) == 500)
	check("like pays once", a.once.Claim(p, "Like") == "Already" and coins(a, p) == 500)
	check("unknown mission", a.once.Claim(p, "Nope") == "Unavailable")
	check("no code set: Discord is off", a.once.Claim(p, "Discord", "") == "Unavailable")
	check("nobody invited", a.once.Claim(p, "Invite") == "NotReady" and coins(a, p) == 500)
	check(
		"client sees the claim",
		a.lastPayload(p) ~= nil and a.progression.Get(p).onceMissions.Like == START
	)
	a.leave(p)
	local again = join(a, 1)
	check("still once after a rejoin", a.once.Claim(again, "Like") == "Already")
end

do -- Discord: code and policy
	local a = makeServer("A", newBackend(), "Naga77", { "Discord" })
	local p = join(a, 1)
	check("wrong code", a.once.Claim(p, "Discord", "x") == "WrongCode" and coins(a, p) == 0)
	check("no code", a.once.Claim(p, "Discord") == "WrongCode")
	check("right code", a.once.Claim(p, "Discord", " naga77 ") == "Claimed" and coins(a, p) == 500)
	local b = makeServer("B", newBackend(), "Naga77", {})
	local young = join(b, 2)
	check(
		"under 13: hidden even with the code",
		b.once.Claim(young, "Discord", "Naga77") == "Unavailable"
	)
end

do -- invites, across servers
	local backend = newBackend()
	local a = makeServer("A", backend)
	local inviter = join(a, 1)
	local b = makeServer("B", backend)
	join(b, 2, 1)
	check("inviter on another server can claim", waitFor(function()
		return a.once.Claim(inviter, "Invite") == "Claimed"
	end) and coins(a, inviter) == 1000)
	join(b, 3, 1)
	check(
		"a second invite does not pay again",
		a.once.Claim(inviter, "Invite") == "Already" and coins(a, inviter) == 1000
	)

	local c = makeServer("C", newBackend())
	local own = join(c, 5, 5)
	check("own invite does not count", c.once.Claim(own, "Invite") == "NotReady")
	-- a player who is not new
	local host = join(c, 6)
	local old = join(c, 7)
	c.progression.Mutate(old, function(data)
		data.firstSeenAt = START - 5 * DAY
		return true
	end)
	c.leave(old)
	join(c, 7, 6)
	check("an old player does not count", c.once.Claim(host, "Invite") == "NotReady")
end

do -- badges: play days, monsters, friends
	local a = makeServer("A", newBackend())
	local p = join(a, 1)
	check(
		"first day counted",
		waitFor(function()
			return a.progression.Get(p).daysPlayed == 1
		end)
	)
	a.leave(p)
	p = join(a, 1)
	check("same day counts once", a.progression.Get(p).daysPlayed == 1)
	a.progression.Mutate(p, function(data)
		data.daysPlayed = 99
		return true
	end)
	a.leave(p)
	a.clock.now = START + 3 * DAY
	a.mocks.PlayerStatsService.values[1] = {
		nightsSurvived = 0,
		successfulEscapes = 0,
		ctfVictories = 50,
		monstersKilled = 250,
		dragonsKilled = 1,
		totalResourcesGathered = 1999,
	}
	p = join(a, 1)
	local function has(id)
		return waitFor(function()
			return a.progression.Get(p).achievements[id] ~= nil
		end, 0.6)
	end
	check("100 days, gaps allowed", has("Days100"))
	check("100 and 250 monsters", has("Hunter1") and has("Hunter2"))
	check("not 500 monsters", a.progression.Get(p).achievements.Hunter3 == nil)
	check("dragon", has("DragonSlayer"))
	check("50 flags", has("Flags50"))
	check("not enough gathered", a.progression.Get(p).achievements.Gatherer == nil)

	local team = { id = "g", members = { 11, 12 } }
	a.mocks.GroupService.teams[11], a.mocks.GroupService.teams[12] = team, team
	local one, two = join(a, 11, nil, { 12 }), join(a, 12, nil, {})
	a.mocks.NightRecordService.NightSurvived:Fire(one, 1)
	a.mocks.NightRecordService.NightSurvived:Fire(two, 1)
	check(
		"night with a friend",
		waitFor(function()
			return a.progression.Get(one).achievements.Friends ~= nil
		end)
	)
	check("night with a stranger", a.progression.Get(two).achievements.Friends == nil)
end

print(`{passed} passed, {failed} failed`)
-- exit explicitly: the services' loops would keep Lune alive
require("@lune/process").exit(if failed > 0 then 1 else 0)
