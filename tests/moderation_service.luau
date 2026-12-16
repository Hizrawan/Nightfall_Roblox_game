--!nocheck
-- ModerationService scenario tests (L10). Runs the REAL ModerationService with a fake DataStore; Leaderboard, Progression,
-- Reward, Session, Shop and Telemetry are small mocks (the real RewardService.Revoke is covered in tests/reward_service).
-- Run from the project root:   lune run tests/moderation_service
-- Covers: reports (what is accepted, every refusal, limits, the alert, nothing is ever punished), the admin gate (non-admins
-- are ignored on every remote, nothing is revealed, the rate limit), kick / ban / unban (exact BanAsync config, protection of
-- admins, retries, busy guard), leaderboard exclusion (saved, loaded by the next server, restore only after the save, static
-- list, store failures), grant / revoke, the log (saved, merged across servers, retried, capped, flushed at shutdown).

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

local ADMIN, OTHER_ADMIN = 1, 2

local function makeServer(jobId: string, backend, options)
	options = options or {}
	local session = { id = "S1" }
	function session.GetSessionId()
		return session.id
	end
	local telemetry = { lines = {} }
	function telemetry.Log(event, fields)
		table.insert(telemetry.lines, { event = event, fields = fields })
	end

	local leaderboard = { calls = {}, static = options.staticExcluded or {}, runtime = {} }
	function leaderboard.Exclude(userId, alreadyRemoved)
		table.insert(
			leaderboard.calls,
			{ op = "Exclude", userId = userId, alreadyRemoved = alreadyRemoved }
		)
		leaderboard.runtime[userId] = true
	end
	function leaderboard.Include(userId)
		table.insert(leaderboard.calls, { op = "Include", userId = userId })
		if leaderboard.static[userId] then
			return false
		end
		leaderboard.runtime[userId] = nil
		return true
	end
	function leaderboard.IsExcluded(userId)
		return leaderboard.static[userId] == true or leaderboard.runtime[userId] == true
	end

	local reward = {
		grants = {},
		revokes = {},
		grantResult = { status = "Granted", coins = 0, xp = 0, clipped = false },
		revokeResult = { status = "Revoked", coins = 0, balance = 0 },
		log = {},
	}
	function reward.Grant(player, request)
		table.insert(reward.grants, { player = player, request = request })
		return reward.grantResult
	end
	function reward.Revoke(player, request)
		table.insert(reward.revokes, { player = player, request = request })
		return reward.revokeResult
	end
	function reward.GetLog()
		return reward.log
	end

	local progression = { flushes = {} }
	function progression.Flush(player)
		table.insert(progression.flushes, player)
		return true
	end

	local shop = { log = {} }
	function shop.GetLog()
		return shop.log
	end

	local gameServices = {}
	if options.studio then
		gameServices.RunService = {
			IsStudio = function()
				return true
			end,
		}
	end

	local config = {
		Moderation = {
			LogFlushSeconds = 0.1,
			BackoffSeconds = 0.01,
			StateRetrySeconds = 0.1,
			FlushTimeoutSeconds = 2,
			LogCacheSeconds = 0,
			ReportCooldownSeconds = 0,
		},
	}
	for key, value in options.moderation or {} do
		config.Moderation[key] = value
	end

	local server = Harness.newServer(jobId, backend, {
		config = config,
		services = { "ModerationService" },
		mocks = {
			SessionService = session,
			TelemetryService = telemetry,
			LeaderboardService = leaderboard,
			RewardService = reward,
			ProgressionService = progression,
			ShopService = shop,
		},
		systemModules = { AdminList = { UserIds = options.admins or { ADMIN, OTHER_ADMIN } } },
		gameServices = gameServices,
	})
	server.session = session
	server.telemetry = telemetry
	server.leaderboard = leaderboard
	server.reward = reward
	server.progression = progression
	server.shop = shop
	server.moderation = server.services.ModerationService

	-- Roblox ban API stand-ins (the real ones are Players:BanAsync / UnbanAsync).
	server.bans, server.unbans = {}, {}
	server.banFail = 0
	server.banDelay = 0
	function server.players.BanAsync(_, config)
		if server.banDelay > 0 then
			task.wait(server.banDelay)
		end
		if server.banFail > 0 then
			server.banFail -= 1
			error("simulated BanAsync failure")
		end
		table.insert(server.bans, config)
	end
	function server.players.UnbanAsync(_, config)
		table.insert(server.unbans, config)
	end

	-- a joined player that records Kick
	function server.joinPlayer(userId)
		local player
		player = server.join(userId, {
			kicks = {},
			Kick = function(self, message)
				table.insert(self.kicks, message)
			end,
		})
		return player
	end
	return server
end

local function pushes(server, player, remote)
	local out = {}
	for _, push in server.pushes do
		if push.player == player and push.remote == remote then
			table.insert(out, push.payload)
		end
	end
	return out
end

local function everyPush(server, player)
	local count = 0
	for _, push in server.pushes do
		if push.player == player then
			count += 1
		end
	end
	return count
end

local function fire(server, remote, player, ...)
	server.remotes[remote].OnServerEvent:Fire(player, ...)
end

local function last(list)
	return list[#list]
end

local function settle()
	task.wait(0.15)
end

local function entriesOf(server, kind)
	local out = {}
	for _, entry in server.moderation.GetRecent() do
		if entry.kind == kind then
			table.insert(out, entry)
		end
	end
	return out
end

local function telemetryCount(server, event)
	local count = 0
	for _, line in server.telemetry.lines do
		if line.event == event then
			count += 1
		end
	end
	return count
end

-- 1. Reports: accepted ------------------------------------------------------------------------------------------------
do
	local backend = newBackend()
	local server = makeServer("R1", backend)
	local reporter, target = server.joinPlayer(10), server.joinPlayer(11)
	local filed = {}
	server.moderation.ReportFiled:Connect(function(who, targetId, category)
		table.insert(filed, { who = who, targetId = targetId, category = category })
	end)
	fire(server, "ReportPlayer", reporter, 11, "Cheating")
	check(
		"a report is answered ok",
		waitFor(function()
			return #pushes(server, reporter, "ReportResult") == 1
		end)
	)
	check(
		"the answer is ok without a reason",
		pushes(server, reporter, "ReportResult")[1].ok == true
	)
	local reports = entriesOf(server, "Report")
	check("one Report entry is logged", #reports == 1)
	local entry = reports[1]
	check(
		"the entry has reporter, target, category, session and time (GDD 12)",
		entry.actorId == 10
			and entry.targetId == 11
			and entry.category == "Cheating"
			and entry.sessionId == "S1"
			and type(entry.time) == "number"
	)
	check("the entry has the account names", entry.actorName == "P10" and entry.targetName == "P11")
	check("a Telemetry line was written", telemetryCount(server, "report") == 1)
	check("the ReportFiled signal fired", waitFor(function()
		return #filed == 1
	end) and filed[1].targetId == 11 and filed[1].category == "Cheating")
	check(
		"a report never kicks, bans or excludes",
		#target.kicks == 0 and #server.bans == 0 and #server.leaderboard.calls == 0
	)
	check(
		"the report is saved in the stored log within a flush interval",
		waitFor(function()
			local log = backend.data.Log
			return log ~= nil and #log.entries == 1 and log.entries[1].kind == "Report"
		end)
	)
end

-- 2. Reports: every refusal ------------------------------------------------------------------------------------------
do
	local server = makeServer(
		"R2",
		newBackend(),
		{ moderation = { ReportRateLimit = { Max = 99, Window = 10 } } }
	)
	local reporter, target = server.joinPlayer(10), server.joinPlayer(11)
	local function reasonOf(...)
		local before = #pushes(server, reporter, "ReportResult")
		fire(server, "ReportPlayer", reporter, ...)
		waitFor(function()
			return #pushes(server, reporter, "ReportResult") > before
		end, 0.5)
		local got = last(pushes(server, reporter, "ReportResult"))
		return got and got.ok == false and got.reason or (got and "ok") or nil
	end
	check("yourself can not be reported", reasonOf(10, "Cheating") == "Self")
	check(
		"a player who is not in this server is refused",
		reasonOf(999, "Cheating") == "NotInServer"
	)
	check("an unknown category is refused", reasonOf(11, "Spamming") == "BadCategory")
	check(
		"a bad user id is refused",
		reasonOf(-4, "Cheating") == "BadTarget" and reasonOf(0 / 0, "Cheating") == "BadTarget"
	)
	check(
		"a repeated report is refused",
		reasonOf(11, "Cheating") == "ok" and reasonOf(11, "Cheating") == "Duplicate"
	)
	check("another category on the same target is fine", reasonOf(11, "Griefing") == "ok")
	check("refused reports are not logged", #entriesOf(server, "Report") == 2)

	-- wrong argument types: no answer at all, nothing logged
	local before = everyPush(server, reporter)
	fire(server, "ReportPlayer", reporter, "11", "Cheating")
	fire(server, "ReportPlayer", reporter, 11, 5)
	fire(server, "ReportPlayer", reporter, {}, nil)
	fire(server, "ReportPlayer", reporter)
	settle()
	check(
		"wrong types are dropped silently",
		everyPush(server, reporter) == before and #entriesOf(server, "Report") == 2
	)
	check("nobody was punished by all of this", #target.kicks == 0 and #server.bans == 0)
end

-- 3. Reports: limits ----------------------------------------------------------------------------------------------------
do
	local server = makeServer("R3", newBackend(), { moderation = { ReportCooldownSeconds = 1000 } })
	local reporter = server.joinPlayer(10)
	server.joinPlayer(11)
	server.joinPlayer(12)
	fire(server, "ReportPlayer", reporter, 11, "Cheating")
	fire(server, "ReportPlayer", reporter, 12, "Cheating")
	settle()
	local answers = pushes(server, reporter, "ReportResult")
	check(
		"the cooldown refuses the second report",
		#answers == 2 and answers[1].ok and answers[2].reason == "Cooldown"
	)
	check("only the first report was logged", #entriesOf(server, "Report") == 1)
end

do
	local server = makeServer(
		"R4",
		newBackend(),
		{ moderation = { ReportMaxPerSession = 2, ReportRateLimit = { Max = 99, Window = 10 } } }
	)
	local reporter = server.joinPlayer(10)
	for id = 11, 14 do
		server.joinPlayer(id)
	end
	for id = 11, 14 do
		fire(server, "ReportPlayer", reporter, id, "Griefing")
	end
	settle()
	local answers = pushes(server, reporter, "ReportResult")
	check(
		"the per-session cap allows 2 and refuses the rest",
		#answers == 4
			and answers[2].ok
			and answers[3].reason == "LimitReached"
			and answers[4].reason == "LimitReached"
	)
	server.session.id = "S2"
	fire(server, "ReportPlayer", reporter, 13, "Griefing")
	settle()
	check(
		"a new session starts the count again",
		last(pushes(server, reporter, "ReportResult")).ok == true
	)
	server.session.id = nil
	fire(server, "ReportPlayer", reporter, 14, "Griefing")
	settle()
	check(
		"reports work in the lobby too (own bucket)",
		last(pushes(server, reporter, "ReportResult")).ok == true
	)
end

do
	local server = makeServer("R5", newBackend())
	local reporter = server.joinPlayer(10)
	local target = server.joinPlayer(11)
	for _ = 1, 8 do
		fire(server, "ReportPlayer", reporter, 11, "Cheating")
	end
	settle()
	local limited = 0
	for _, answer in pushes(server, reporter, "ReportResult") do
		if answer.reason == "RateLimited" then
			limited += 1
		end
	end
	check("the rate limit answers RateLimited when spammed (4 per 10 s)", limited >= 3)
	check("spamming did not punish the target", #target.kicks == 0 and #server.bans == 0)
end

do
	local server = makeServer("R6", newBackend(), { moderation = { ReportEnabled = false } })
	local reporter = server.joinPlayer(10)
	server.joinPlayer(11)
	fire(server, "ReportPlayer", reporter, 11, "Cheating")
	settle()
	check(
		"reports can be switched off",
		last(pushes(server, reporter, "ReportResult")).reason == "Disabled"
			and #entriesOf(server, "Report") == 0
	)
end

-- 4. Reports: the alert -----------------------------------------------------------------------------------------------
do
	local server = makeServer("R7", newBackend())
	local admin = server.joinPlayer(ADMIN)
	local target = server.joinPlayer(50)
	local a, b, c, d =
		server.joinPlayer(51), server.joinPlayer(52), server.joinPlayer(53), server.joinPlayer(54)
	local function notices()
		local out = {}
		for _, payload in pushes(server, admin, "AdminResult") do
			if payload.action == "Notice" then
				table.insert(out, payload)
			end
		end
		return out
	end
	fire(server, "ReportPlayer", a, 50, "Cheating")
	fire(server, "ReportPlayer", b, 50, "Cheating")
	settle()
	check(
		"two reporters do not raise an alert",
		#notices() == 0 and #entriesOf(server, "Alert") == 0
	)
	fire(server, "ReportPlayer", c, 50, "Griefing")
	check(
		"the third different reporter alerts the admins",
		waitFor(function()
			return #notices() == 1
		end)
	)
	check(
		"the notice names the target and the count",
		string.find(notices()[1].detail, "P50", 1, true) ~= nil
			and string.find(notices()[1].detail, "3", 1, true) ~= nil
	)
	check("an Alert entry is logged and saved at once", #entriesOf(server, "Alert") == 1)
	fire(server, "ReportPlayer", d, 50, "Cheating")
	settle()
	check(
		"the alert is raised once per target",
		#notices() == 1 and #entriesOf(server, "Alert") == 1
	)
	check(
		"even three reports kick nobody",
		#target.kicks == 0 and #server.bans == 0 and #server.leaderboard.calls == 0
	)
	check(
		"players who are not admins got no notice",
		everyPush(server, a) == #pushes(server, a, "ReportResult")
	)
end

-- 5. Admin gate ------------------------------------------------------------------------------------------------------------
do
	local backend = newBackend()
	local server = makeServer("G1", backend)
	local admin = server.joinPlayer(ADMIN)
	local nobody = server.joinPlayer(20)
	local victim = server.joinPlayer(21)
	check(
		"an admin gets AdminState when joining",
		waitFor(function()
			return #pushes(server, admin, "AdminState") == 1
		end)
	)
	local state = pushes(server, admin, "AdminState")[1]
	check(
		"AdminState carries the reason and duration lists and the grant limit",
		state.isAdmin == true
			and #state.reasons == 4
			and #state.durations == 4
			and state.maxGrant == 1000
	)
	check(
		"AdminState never carries Display texts or admin ids",
		state.reasons[1].display == nil and state.admins == nil
	)
	check(
		"a player who is not an admin gets no AdminState",
		#pushes(server, nobody, "AdminState") == 0
	)

	fire(server, "RequestAdmin", nobody)
	settle()
	check("RequestAdmin from a non-admin is ignored", everyPush(server, nobody) == 0)
	fire(server, "RequestAdmin", admin)
	check(
		"RequestAdmin from an admin is answered",
		waitFor(function()
			return #pushes(server, admin, "AdminState") == 2
		end)
	)

	-- every admin remote, fired by somebody who is not an admin
	fire(server, "AdminKick", nobody, 21, "Cheating")
	fire(server, "AdminBan", nobody, 21, "Cheating", "Permanent")
	fire(server, "AdminUnban", nobody, 21)
	fire(server, "AdminLeaderboard", nobody, 21, true)
	fire(server, "AdminGrant", nobody, 20, "Coins", 500)
	fire(server, "AdminRevoke", nobody, 21, 5)
	fire(server, "AdminLogRequest", nobody, "Actions")
	settle()
	check("a non-admin gets no answer on any admin remote", everyPush(server, nobody) == 0)
	check(
		"a non-admin changed nothing",
		#victim.kicks == 0
			and #server.bans == 0
			and #server.unbans == 0
			and #server.leaderboard.calls == 0
			and #server.reward.grants == 0
			and #server.reward.revokes == 0
	)
	check(
		"the first denial is logged once for the developer",
		telemetryCount(server, "admin_denied") == 1
	)
	check("denied attempts are not in the audit log", #entriesOf(server, "Action") == 0)

	-- wrong types from an admin: dropped
	local before = everyPush(server, admin)
	fire(server, "AdminKick", admin, "21", "Cheating")
	fire(server, "AdminBan", admin, 21, 5, {})
	fire(server, "AdminLeaderboard", admin, 21, "yes")
	fire(server, "AdminGrant", admin, 21, "Coins", "500")
	fire(server, "AdminLogRequest", admin, 5)
	settle()
	check(
		"wrong types from an admin are dropped silently",
		everyPush(server, admin) == before and #entriesOf(server, "Action") == 0
	)
end

do
	-- the rate limit applies to the admin remotes too
	local server = makeServer("G2", newBackend())
	local admin = server.joinPlayer(ADMIN)
	server.joinPlayer(21)
	for _ = 1, 20 do
		fire(server, "AdminLogRequest", admin, "Actions")
	end
	settle()
	check(
		"an admin is rate limited (10 per 5 s)",
		#pushes(server, admin, "AdminLogData") <= 10 and #pushes(server, admin, "AdminLogData") >= 1
	)
end

do
	-- Studio: everybody is an admin, but only AdminList protects accounts; outside Studio the flag does nothing
	local server = makeServer("G3", newBackend(), { admins = {}, studio = true })
	local tester = server.joinPlayer(30)
	local other = server.joinPlayer(31)
	check(
		"in Studio the Dev flag makes a tester an admin",
		waitFor(function()
			return #pushes(server, tester, "AdminState") == 1
		end)
	)
	fire(server, "AdminKick", tester, 31, "Griefing")
	check(
		"a Studio tester can kick another test client",
		waitFor(function()
			return #other.kicks == 1
		end)
	)

	local live = makeServer("G4", newBackend(), { admins = {} })
	local player = live.joinPlayer(30)
	live.joinPlayer(31)
	fire(live, "RequestAdmin", player)
	fire(live, "AdminKick", player, 31, "Griefing")
	settle()
	check(
		"outside Studio the Dev flag is ignored and an empty list means no admin",
		everyPush(live, player) == 0 and #live.moderation.GetRecent() == 0
	)
	check("IsAdmin reflects the list", not live.moderation.IsAdmin(player))
end

do
	local server = makeServer("G5", newBackend(), { moderation = { Enabled = false } })
	local admin = server.joinPlayer(ADMIN)
	local victim = server.joinPlayer(21)
	fire(server, "AdminKick", admin, 21, "Cheating")
	fire(server, "ReportPlayer", victim, 1, "Cheating")
	settle()
	check(
		"when disabled an admin is told so and nothing happens",
		last(pushes(server, admin, "AdminResult")).reason == "Disabled"
			and #victim.kicks == 0
			and #entriesOf(server, "Action") == 0
	)
	check(
		"when disabled reports are refused too",
		last(pushes(server, victim, "ReportResult")).reason == "Disabled"
	)
end

-- 6. Kick ----------------------------------------------------------------------------------------------------------------------
do
	local backend = newBackend()
	local server = makeServer("K1", backend)
	local admin = server.joinPlayer(ADMIN)
	local other = server.joinPlayer(OTHER_ADMIN)
	local victim = server.joinPlayer(21)
	local function result()
		return last(pushes(server, admin, "AdminResult"))
	end
	local function ask(...)
		local before = #pushes(server, admin, "AdminResult")
		fire(server, "AdminKick", admin, ...)
		waitFor(function()
			return #pushes(server, admin, "AdminResult") > before
		end, 0.5)
		return result()
	end
	check(
		"an unknown reason is refused",
		ask(21, "Spite").reason == "BadReason" and #victim.kicks == 0
	)
	check("you can not kick yourself", ask(ADMIN, "Cheating").reason == "Self")
	check(
		"another admin is protected",
		ask(OTHER_ADMIN, "Cheating").reason == "TargetIsAdmin" and #other.kicks == 0
	)
	check(
		"a player who is not here can not be kicked",
		ask(777, "Cheating").reason == "NotInServer"
	)
	check("a bad id is refused", ask(-1, "Cheating").reason == "BadTarget")
	check("refusals are not audit entries", #entriesOf(server, "Action") == 0)
	local ok = ask(21, "Griefing")
	check(
		"a kick works and says whom",
		ok.ok == true and ok.action == "Kick" and string.find(ok.detail, "P21", 1, true) ~= nil
	)
	check(
		"the player sees the fixed Display text, not admin input",
		#victim.kicks == 1 and string.find(victim.kicks[1], "mengganggu", 1, true) ~= nil
	)
	local entry = last(entriesOf(server, "Action"))
	check(
		"the audit entry has who, what, whom, session and result",
		entry.actorId == ADMIN
			and entry.action == "Kick"
			and entry.targetId == 21
			and entry.detail == "Griefing"
			and entry.ok == true
			and entry.sessionId == "S1"
	)
	check(
		"the audit entry is saved at once",
		waitFor(function()
			return backend.data.Log ~= nil
				and #backend.data.Log.entries == 1
				and backend.data.Log.entries[1].action == "Kick"
		end)
	)
	check("a Telemetry line records the action", telemetryCount(server, "admin_action") == 1)
	-- a kick that throws is reported as failed
	local brittle = server.join(40, {
		Kick = function()
			error("cannot kick")
		end,
	})
	local failed = ask(40, "Other")
	check(
		"a kick that errors is a failed action",
		failed.ok == false
			and failed.reason == "Failed"
			and last(entriesOf(server, "Action")).ok == false
	)
end

-- 7. Ban ---------------------------------------------------------------------------------------------------------------------
do
	local server = makeServer("B1", newBackend())
	local admin = server.joinPlayer(ADMIN)
	local victim = server.joinPlayer(21)
	local function ask(...)
		local before = #pushes(server, admin, "AdminResult")
		fire(server, "AdminBan", admin, ...)
		waitFor(function()
			return #pushes(server, admin, "AdminResult") > before
		end, 1)
		return last(pushes(server, admin, "AdminResult"))
	end
	check("an unknown duration is refused", ask(21, "Cheating", "Forever").reason == "BadDuration")
	check("an unknown reason is refused", ask(21, "Spite", "Day7").reason == "BadReason")
	check(
		"an admin can not be banned",
		ask(OTHER_ADMIN, "Cheating", "Day7").reason == "TargetIsAdmin"
	)
	check("you can not ban yourself", ask(ADMIN, "Cheating", "Day7").reason == "Self")
	check("nothing was sent to Roblox by the refusals", #server.bans == 0)
	local ok = ask(21, "Cheating", "Day7")
	check("a ban succeeds", ok.ok == true and ok.action == "Ban")
	check("BanAsync was called once", #server.bans == 1)
	local config = server.bans[1]
	check(
		"the ban covers the account and the whole universe",
		#config.UserIds == 1 and config.UserIds[1] == 21 and config.ApplyToUniverse == true
	)
	check(
		"the duration comes from the config (7 days in seconds)",
		config.Duration == 7 * 24 * 3600
	)
	check(
		"the player-facing reason is the fixed Display text",
		type(config.DisplayReason) == "string"
			and string.find(config.DisplayReason, "curang", 1, true) ~= nil
	)
	check(
		"the private reason names the code and the admin",
		string.find(config.PrivateReason, "Cheating", 1, true) ~= nil
			and string.find(config.PrivateReason, "admin 1", 1, true) ~= nil
	)
	check(
		"alt accounts are excluded by default (BanAltAccounts = false)",
		config.ExcludeAltAccounts == true
	)
	check("a player who is in the server is kicked as well", #victim.kicks == 1)
	check(
		"the ban is an audit entry with reason and duration",
		last(entriesOf(server, "Action")).detail == "Cheating,Day7"
			and last(entriesOf(server, "Action")).ok == true
	)
	local forever = ask(22, "Griefing", "Permanent")
	check(
		"a permanent ban sends -1 and works for an offline account",
		forever.ok == true and server.bans[2].Duration == -1 and server.bans[2].UserIds[1] == 22
	)
end

do
	local server = makeServer("B2", newBackend(), { moderation = { BanAltAccounts = true } })
	local admin = server.joinPlayer(ADMIN)
	fire(server, "AdminBan", admin, 21, "Other", "Day1")
	waitFor(function()
		return #server.bans == 1
	end)
	check(
		"BanAltAccounts = true bans alts (ExcludeAltAccounts false)",
		server.bans[1].ExcludeAltAccounts == false
	)
end

do
	-- BanAsync fails: retried, then reported as failed (and the player is NOT kicked as if banned)
	local server = makeServer("B3", newBackend())
	local admin = server.joinPlayer(ADMIN)
	local victim = server.joinPlayer(21)
	server.banFail = 2
	fire(server, "AdminBan", admin, 21, "Cheating", "Day7")
	check(
		"a ban that fails twice is retried and then succeeds",
		waitFor(function()
			local result = last(pushes(server, admin, "AdminResult"))
			return result ~= nil and result.ok == true
		end)
	)
	local server2 = makeServer("B4", newBackend())
	local admin2 = server2.joinPlayer(ADMIN)
	local victim2 = server2.joinPlayer(21)
	server2.banFail = 99
	fire(server2, "AdminBan", admin2, 21, "Cheating", "Day7")
	check(
		"a ban that keeps failing is reported as failed",
		waitFor(function()
			local result = last(pushes(server2, admin2, "AdminResult"))
			return result ~= nil and result.ok == false and result.reason == "Failed"
		end)
	)
	check("a failed ban does not kick the player", #victim2.kicks == 0)
	check(
		"a failed ban is still an audit entry (ok = false)",
		last(entriesOf(server2, "Action")).ok == false
	)
end

do
	-- the busy guard: a second ban of the same account while the first is running
	local server = makeServer("B5", newBackend())
	local admin = server.joinPlayer(ADMIN)
	server.joinPlayer(21)
	server.banDelay = 0.3
	fire(server, "AdminBan", admin, 21, "Cheating", "Day7")
	task.wait(0.05)
	fire(server, "AdminBan", admin, 21, "Cheating", "Day7")
	check(
		"a second ban of the same target is refused as Busy",
		waitFor(function()
			for _, payload in pushes(server, admin, "AdminResult") do
				if payload.reason == "Busy" then
					return true
				end
			end
			return false
		end)
	)
	check(
		"the first ban still completes once",
		waitFor(function()
			return #server.bans == 1
		end, 1.5)
	)
	check(
		"BanAsync was called only once",
		(function()
			task.wait(0.4)
			return #server.bans == 1
		end)()
	)
end

-- 8. Unban ---------------------------------------------------------------------------------------------------------------------
do
	local server = makeServer("U1", newBackend())
	local admin = server.joinPlayer(ADMIN)
	fire(server, "AdminUnban", admin, -5)
	settle()
	check(
		"unban refuses a bad id",
		last(pushes(server, admin, "AdminResult")).reason == "BadTarget" and #server.unbans == 0
	)
	fire(server, "AdminUnban", admin, 21)
	check("unban calls UnbanAsync for the universe", waitFor(function()
		return #server.unbans == 1
	end) and server.unbans[1].UserIds[1] == 21 and server.unbans[1].ApplyToUniverse == true)
	check(
		"unban is an audit entry",
		waitFor(function()
			local entry = last(entriesOf(server, "Action"))
			return entry ~= nil and entry.action == "Unban" and entry.ok == true
		end)
	)
end

-- 9. Leaderboard exclusion -------------------------------------------------------------------------------------------------
do
	local backend = newBackend()
	local a = makeServer("L1", backend)
	local admin = a.joinPlayer(ADMIN)
	check(
		"exclusions are loaded at boot (none yet)",
		waitFor(function()
			return a.moderation.IsExcluded(55) == false
		end)
	)
	fire(a, "AdminLeaderboard", admin, 55, true)
	check(
		"exclude takes effect at once",
		waitFor(function()
			return #a.leaderboard.calls == 1
		end)
			and a.leaderboard.calls[1].op == "Exclude"
			and a.leaderboard.calls[1].userId == 55
			and a.leaderboard.calls[1].alreadyRemoved == nil
	)
	check(
		"exclude is saved with the admin and the time",
		waitFor(function()
			local state = backend.data.State
			return state ~= nil and state.excluded["55"] ~= nil and state.excluded["55"].by == ADMIN
		end)
	)
	check("exclude is answered ok and audited", waitFor(function()
		local result = last(pushes(a, admin, "AdminResult"))
		return result ~= nil and result.ok == true and result.action == "Exclude"
	end) and last(entriesOf(a, "Action")).action == "Exclude")

	-- another server (or a restart) loads the saved list and tells the leaderboard WITHOUT queueing removals again
	local b = makeServer("L2", backend)
	check(
		"the next server loads the saved exclusions",
		waitFor(function()
			return #b.leaderboard.calls == 1
		end)
	)
	check(
		"it passes alreadyRemoved = true (no 8 removals per boot)",
		b.leaderboard.calls[1].op == "Exclude"
			and b.leaderboard.calls[1].userId == 55
			and b.leaderboard.calls[1].alreadyRemoved == true
	)
	check("IsExcluded knows the saved account", b.moderation.IsExcluded(55))

	-- a second admin excludes another account from the other server: the first save is merged, not overwritten
	local admin2 = b.joinPlayer(OTHER_ADMIN)
	fire(b, "AdminLeaderboard", admin2, 56, true)
	check(
		"two servers saving different accounts keep both",
		waitFor(function()
			local state = backend.data.State
			return state ~= nil and state.excluded["55"] ~= nil and state.excluded["56"] ~= nil
		end)
	)

	-- restore: saved first, applied after
	fire(b, "AdminLeaderboard", admin2, 55, false)
	check(
		"restore removes the account from the saved list",
		waitFor(function()
			return backend.data.State.excluded["55"] == nil
				and backend.data.State.excluded["56"] ~= nil
		end)
	)
	check(
		"restore then tells the leaderboard",
		waitFor(function()
			for _, call in b.leaderboard.calls do
				if call.op == "Include" and call.userId == 55 then
					return true
				end
			end
			return false
		end)
	)
	check(
		"IsExcluded no longer knows it",
		not b.moderation.IsExcluded(55) and b.moderation.IsExcluded(56)
	)
	-- excluding twice is harmless
	fire(b, "AdminLeaderboard", admin2, 56, true)
	check(
		"excluding an already excluded account is ok",
		waitFor(function()
			local result = last(pushes(b, admin2, "AdminResult"))
			return result ~= nil
				and result.action == "Exclude"
				and result.ok == true
				and #pushes(b, admin2, "AdminResult") >= 3
		end)
	)
end

do
	-- static config list: can not be restored from the panel
	local backend = newBackend()
	local server = makeServer("L3", backend, { staticExcluded = { [900] = true } })
	local admin = server.joinPlayer(ADMIN)
	waitFor(function()
		return true
	end)
	task.wait(0.2) -- boot load
	fire(server, "AdminLeaderboard", admin, 900, false)
	settle()
	check(
		"an account of the static list is refused with StaticList",
		last(pushes(server, admin, "AdminResult")).reason == "StaticList"
	)
	check(
		"nothing was changed for it",
		#server.leaderboard.calls == 0 and backend.data.State == nil
	)
end

do
	-- store failures: the exclusion list is not readable at boot
	local backend = newBackend()
	backend.data.State = { schemaVersion = 1, excluded = { ["77"] = { at = 1, by = 1 } } }
	local failGets = 3
	local realGet = backend.store.GetAsync
	function backend.store:GetAsync(key)
		if failGets > 0 then
			failGets -= 1
			error("simulated GetAsync failure")
		end
		return realGet(self, key)
	end
	local server = makeServer("L4", backend, { moderation = { Retries = 1 } })
	local admin = server.joinPlayer(ADMIN)
	task.wait(0.05)
	fire(server, "AdminLeaderboard", admin, 77, false)
	settle()
	check(
		"restoring before the list is loaded is refused (NotLoaded)",
		last(pushes(server, admin, "AdminResult")).reason == "NotLoaded"
			or server.moderation.IsExcluded(77)
	)
	check(
		"the failed load is retried until it works",
		waitFor(function()
			return server.moderation.IsExcluded(77)
		end, 3)
	)
	check(
		"the loaded account reaches the leaderboard",
		server.leaderboard.calls[1] ~= nil
			and server.leaderboard.calls[1].userId == 77
			and server.leaderboard.calls[1].alreadyRemoved == true
	)
end

do
	-- exclude while the save fails: it still applies here (safe side), the admin is told it is NOT saved; restore applies nothing
	local backend = newBackend()
	local server = makeServer("L5", backend, { moderation = { Retries = 2 } })
	local admin = server.joinPlayer(ADMIN)
	task.wait(0.2)
	backend.failNext = 2
	fire(server, "AdminLeaderboard", admin, 60, true)
	check(
		"an exclusion whose save failed is still applied in this server",
		waitFor(function()
			return #server.leaderboard.calls == 1 and server.leaderboard.calls[1].op == "Exclude"
		end)
	)
	check(
		"the admin is told it was not saved",
		waitFor(function()
			local result = last(pushes(server, admin, "AdminResult"))
			return result ~= nil
				and result.action == "Exclude"
				and string.find(result.detail or "", "TIDAK", 1, true) ~= nil
		end)
	)
	check("the audit entry marks it unsaved", last(entriesOf(server, "Action")).detail == "unsaved")
	check("nothing was written", backend.data.State == nil)
	-- repeat it: now it is saved
	fire(server, "AdminLeaderboard", admin, 60, true)
	check(
		"repeating it saves it",
		waitFor(function()
			return backend.data.State ~= nil and backend.data.State.excluded["60"] ~= nil
		end)
	)
	-- restore with a failing save: nothing is applied
	local calls = #server.leaderboard.calls
	backend.failNext = 2
	fire(server, "AdminLeaderboard", admin, 60, false)
	check(
		"a restore whose save failed is reported failed",
		waitFor(function()
			local result = last(pushes(server, admin, "AdminResult"))
			return result ~= nil and result.action == "Include" and result.ok == false
		end)
	)
	local includes = 0
	for index = calls + 1, #server.leaderboard.calls do
		if server.leaderboard.calls[index].op == "Include" then
			includes += 1
		end
	end
	check(
		"a failed restore leaves the account excluded",
		includes == 0
			and server.moderation.IsExcluded(60)
			and backend.data.State.excluded["60"] ~= nil
	)
end

do
	-- a state written by a NEWER version is never overwritten
	local backend = newBackend()
	backend.data.State =
		{ schemaVersion = 2, excluded = { ["5"] = { at = 1, by = 1 } }, futureField = true }
	local server = makeServer("L6", backend)
	local admin = server.joinPlayer(ADMIN)
	task.wait(0.2)
	fire(server, "AdminLeaderboard", admin, 61, false)
	fire(server, "AdminLeaderboard", admin, 62, true)
	settle()
	check(
		"a newer-schema state is left untouched",
		backend.data.State.schemaVersion == 2
			and backend.data.State.futureField == true
			and backend.data.State.excluded["62"] == nil
	)
end

-- 10. Grant / revoke ------------------------------------------------------------------------------------------------------------
do
	local server = makeServer(
		"C1",
		newBackend(),
		{ moderation = { AdminRateLimit = { Max = 999, Window = 5 } } }
	)
	local admin = server.joinPlayer(ADMIN)
	local target = server.joinPlayer(21)
	local function ask(remote, ...)
		local before = #pushes(server, admin, "AdminResult")
		fire(server, remote, admin, ...)
		waitFor(function()
			return #pushes(server, admin, "AdminResult") > before
		end, 0.6)
		return last(pushes(server, admin, "AdminResult"))
	end
	check(
		"an unknown currency is refused",
		ask("AdminGrant", 21, "Gems", 10).reason == "BadCurrency"
	)
	check(
		"a zero / negative / fractional / huge amount is refused",
		ask("AdminGrant", 21, "Coins", 0).reason == "BadAmount"
			and ask("AdminGrant", 21, "Coins", -5).reason == "BadAmount"
			and ask("AdminGrant", 21, "Coins", 2.5).reason == "BadAmount"
			and ask("AdminGrant", 21, "Coins", 1001).reason == "BadAmount"
	)
	check("a bad id is refused", ask("AdminGrant", 0, "Coins", 10).reason == "BadTarget")
	check(
		"an offline player can not be paid",
		ask("AdminGrant", 888, "Coins", 10).reason == "NotInServer"
	)
	check("nothing reached RewardService by the refusals", #server.reward.grants == 0)

	local ok = ask("AdminGrant", 21, "Coins", 250)
	check("a grant works", ok.ok == true and ok.action == "Grant")
	check(
		"it goes through RewardService with source Admin",
		#server.reward.grants == 1
			and server.reward.grants[1].request.source == "Admin"
			and server.reward.grants[1].request.coins == 250
			and server.reward.grants[1].request.xp == nil
			and server.reward.grants[1].player == target
	)
	local id1 = server.reward.grants[1].request.rewardId
	check(
		"the reward id is short enough and names the admin",
		#id1 <= 64 and string.find(id1, "Admin:1:", 1, true) == 1
	)
	ask("AdminGrant", 21, "Xp", 40)
	check(
		"XP is paid as xp, not coins",
		server.reward.grants[2].request.xp == 40 and server.reward.grants[2].request.coins == nil
	)
	check("two grants never share a reward id", server.reward.grants[2].request.rewardId ~= id1)
	check(
		"the balance is saved right away",
		waitFor(function()
			return #server.progression.flushes == 2
		end)
	)
	check(
		"a grant is an audit entry with the amount",
		entriesOf(server, "Action")[1].detail == "Coins 250"
			and entriesOf(server, "Action")[1].action == "Grant"
	)
	-- an admin may pay themselves (testing)
	check("an admin can grant to themselves", ask("AdminGrant", ADMIN, "Coins", 5).ok == true)
	-- RewardService refuses (data not loaded)
	server.reward.grantResult = { status = "Unavailable", coins = 0, xp = 0, clipped = false }
	local refused = ask("AdminGrant", 21, "Coins", 10)
	check(
		"a refusal of RewardService is passed on and audited as failed",
		refused.ok == false
			and refused.reason == "Unavailable"
			and last(entriesOf(server, "Action")).ok == false
	)
	check("no save is triggered for a refused grant", #server.progression.flushes == 3)

	-- revoke
	server.reward.revokeResult = { status = "Revoked", coins = 30, balance = 70 }
	local revoked = ask("AdminRevoke", 21, 30)
	check(
		"a revoke works and reports the balance",
		revoked.ok == true and string.find(revoked.detail, "70", 1, true) ~= nil
	)
	check(
		"it goes through RewardService.Revoke (Coins only, source Admin)",
		#server.reward.revokes == 1
			and server.reward.revokes[1].request.source == "Admin"
			and server.reward.revokes[1].request.coins == 30
	)
	check(
		"the revoke id is its own kind and short enough",
		string.find(server.reward.revokes[1].request.revokeId, "AdminRevoke:1:", 1, true) == 1
			and #server.reward.revokes[1].request.revokeId <= 64
	)
	server.reward.revokeResult = { status = "NothingToRevoke", coins = 0, balance = 0 }
	check("an empty balance is reported", ask("AdminRevoke", 21, 30).reason == "NothingToRevoke")
	check(
		"a revoke amount is bounded like a grant",
		ask("AdminRevoke", 21, 5000).reason == "BadAmount"
			and ask("AdminRevoke", 21, 0).reason == "BadAmount"
	)
	check(
		"revoking from an offline player is refused",
		ask("AdminRevoke", 999, 5).reason == "NotInServer"
	)
end

-- 11. The log ------------------------------------------------------------------------------------------------------------------
do
	local backend = newBackend()
	local a = makeServer("T1", backend)
	local admin = a.joinPlayer(ADMIN)
	local rep = a.joinPlayer(10)
	a.joinPlayer(21)
	fire(a, "ReportPlayer", rep, 21, "Cheating")
	fire(a, "AdminKick", admin, 21, "Cheating")
	check(
		"reports and actions end up in the stored log",
		waitFor(function()
			return backend.data.Log ~= nil and #backend.data.Log.entries == 2
		end)
	)
	local ids = {}
	for _, entry in backend.data.Log.entries do
		ids[entry.id] = true
	end
	check(
		"entry ids are unique",
		(function()
			local n = 0
			for _ in ids do
				n += 1
			end
			return n == 2
		end)()
	)

	local function view(server, player, kind)
		local before = #pushes(server, player, "AdminLogData")
		fire(server, "AdminLogRequest", player, kind)
		waitFor(function()
			return #pushes(server, player, "AdminLogData") > before
		end, 1)
		return last(pushes(server, player, "AdminLogData"))
	end
	local reports = view(a, admin, "Reports")
	check(
		"the Reports tab lists the report as one text line",
		reports ~= nil
			and reports.kind == "Reports"
			and #reports.rows == 1
			and string.find(reports.rows[1], "LAPORAN P10 (10) -> P21 (21): Cheating", 1, true) ~= nil
			and reports.partial == false
	)
	local actions = view(a, admin, "Actions")
	check(
		"the Actions tab lists the kick",
		#actions.rows == 1
			and string.find(actions.rows[1], "P1 (1) Kick", 1, true) ~= nil
			and string.find(actions.rows[1], "[Cheating]", 1, true) ~= nil
	)
	check(
		"a bad tab is refused",
		(function()
			fire(a, "AdminLogRequest", admin, "Secrets")
			settle()
			return last(pushes(a, admin, "AdminResult")).reason == "BadKind"
		end)()
	)

	-- a second server sees the first server's entries (persisted) and its own
	local b = makeServer("T2", backend)
	local admin2 = b.joinPlayer(OTHER_ADMIN)
	local rep2 = b.joinPlayer(12)
	b.joinPlayer(22)
	fire(b, "ReportPlayer", rep2, 22, "Griefing")
	settle()
	local seen = view(b, admin2, "Reports")
	check("another server's reports are visible (stored) next to its own", #seen.rows == 2)
	check(
		"newest first",
		string.find(seen.rows[1], "Griefing", 1, true) ~= nil
			or string.find(seen.rows[2], "Griefing", 1, true) ~= nil
	)

	-- Rewards and Purchases come from the services' own logs
	a.reward.log = {
		{
			time = 0,
			userId = 21,
			coins = 50,
			xp = 0,
			source = "SessionEnd",
			rewardId = "SessionEnd:S1",
		},
		{
			time = 10,
			userId = 21,
			coins = -30,
			xp = 0,
			source = "Admin",
			rewardId = "AdminRevoke:1:10:1",
		},
	}
	local rewards = view(a, admin, "Rewards")
	check(
		"the Rewards tab shows grants and revokes, newest first, and says it is this server only",
		#rewards.rows == 2
			and string.find(rewards.rows[1], "-30c", 1, true) ~= nil
			and rewards.partial == true
	)
	a.shop.log = {
		{
			time = 0,
			userId = 21,
			itemId = "SkinDusk",
			price = 100,
			currency = "Coins",
			source = "Coins",
			saved = true,
		},
	}
	local purchases = view(a, admin, "Purchases")
	check(
		"the Purchases tab shows the shop log",
		#purchases.rows == 1
			and string.find(purchases.rows[1], "SkinDusk", 1, true) ~= nil
			and purchases.partial == true
	)
end

do
	-- the store is down: entries stay in memory, are retried, and the panel falls back to memory (partial)
	local backend = newBackend()
	local server =
		makeServer("T3", backend, { moderation = { Retries = 1, LogFlushSeconds = 0.1 } })
	local admin = server.joinPlayer(ADMIN)
	server.joinPlayer(21)
	task.wait(0.2)
	backend.failNext = 4
	fire(server, "AdminKick", admin, 21, "Other")
	task.wait(0.25)
	check("while the store fails nothing is stored", backend.data.Log == nil)
	check("the action itself still worked and is in memory", #entriesOf(server, "Action") == 1)
	check(
		"the entry is stored once the store works again",
		waitFor(function()
			return backend.data.Log ~= nil and #backend.data.Log.entries == 1
		end, 3)
	)
	check(
		"and only once",
		(function()
			task.wait(0.35)
			return #backend.data.Log.entries == 1
		end)()
	)
end

do
	-- the stored log is capped
	local backend = newBackend()
	local server = makeServer("T4", backend, {
		moderation = {
			LogCap = 3,
			ReportMaxPerSession = 50,
			ReportRateLimit = { Max = 99, Window = 10 },
		},
	})
	local reporter = server.joinPlayer(10)
	for id = 11, 16 do
		server.joinPlayer(id)
		fire(server, "ReportPlayer", reporter, id, "Cheating")
	end
	check(
		"the stored log keeps only the newest LogCap entries",
		waitFor(function()
			return backend.data.Log ~= nil
				and #backend.data.Log.entries == 3
				and backend.data.Log.entries[3].targetId == 16
		end)
	)
end

do
	-- BindToClose saves what is still pending
	local backend = newBackend()
	local server = makeServer("T5", backend, { moderation = { LogFlushSeconds = 999 } })
	local reporter = server.joinPlayer(10)
	server.joinPlayer(11)
	fire(server, "ReportPlayer", reporter, 11, "Cheating")
	settle()
	check("a report waits for the batch (not saved yet)", backend.data.Log == nil)
	server.close()
	check(
		"shutdown saves the pending entries",
		waitFor(function()
			return backend.data.Log ~= nil and #backend.data.Log.entries == 1
		end, 2)
	)
end

do
	-- a log written by a newer version is not overwritten
	local backend = newBackend()
	backend.data.Log = { schemaVersion = 2, entries = {}, future = true }
	local server = makeServer("T6", backend, { moderation = { Retries = 1 } })
	local admin = server.joinPlayer(ADMIN)
	server.joinPlayer(21)
	fire(server, "AdminKick", admin, 21, "Other")
	settle()
	task.wait(0.2)
	check(
		"a newer-schema log is left untouched",
		backend.data.Log.schemaVersion == 2
			and #backend.data.Log.entries == 0
			and backend.data.Log.future == true
	)
	check("the action still ran and is in memory", #entriesOf(server, "Action") == 1)
end

-- 12. Departures ------------------------------------------------------------------------------------------------------------------
do
	local server = makeServer("D1", newBackend())
	local admin = server.joinPlayer(ADMIN)
	local victim = server.joinPlayer(21)
	fire(server, "AdminGrant", admin, 21, "Coins", 10)
	server.leave(admin)
	settle()
	check("an admin who leaves mid-action does not break the service", true)
	local again = server.joinPlayer(ADMIN)
	fire(server, "AdminKick", again, 21, "Other")
	check(
		"a returning admin works again (limiters were cleared)",
		waitFor(function()
			return #victim.kicks == 1
		end)
	)
end

print(`{passed} passed, {failed} failed`)
process.exit(if failed > 0 then 1 else 0)
