--!strict
-- ModerationService (L10, GDD Phase 2 Bab 12, 7.3, 15.5): player reports and the admin tools.
--
-- 1. REPORTS. Any player can report another player in the same server with ReportPlayer(targetUserId, category). The category
--    comes from ModerationConfig (cheating, griefing, inappropriate name): there is NO free text, so nothing needs a text filter.
--    A report is a log entry with the reporter, the target, the session id and the time (GDD 12), a Telemetry line and a signal.
--    Limits (GameConfig.Moderation): rate limit, a cooldown, a cap per session and one report per reporter / target / category.
--    When ReportAlertReporters DIFFERENT players report the same target in one session, the online admins get one notice.
--    A report NEVER punishes anybody by itself: false reports must not be able to kick or ban an innocent player.
--
-- 2. ADMIN TOOLS (kick, ban, unban, leaderboard exclusion, grant / revoke Coins and XP, read the logs). Rules (do not weaken):
--    * ADMIN LIST, SERVER SIDE. Only the accounts in Systems/AdminList.luau (server only, never replicated) may use any Admin*
--      remote. The check is the first thing after the rate limit; everybody else is ignored without an answer, so the remotes
--      reveal nothing, and the client only builds the panel after the server sent AdminState (admins only). In Studio,
--      GameConfig.Dev.StudioAdmin makes every test player an admin.
--    * NO FREE TEXT. An admin picks a reason code and a duration code (ModerationConfig); the player sees the fixed Display text.
--      (Players:BanAsync filters DisplayReason and fails the ban when it is filtered, so typed reasons would be a risk.)
--    * ADMINS ARE PROTECTED. An account in AdminList can not be kicked or banned through the panel, and nobody can target themselves.
--    * ONE LADDER for every remote: types -> rate limit -> admin check -> rules -> execute. Every executed action (also a failed
--      one) is a log entry: who, what, whom, when, session, ok. Entries are saved in DataStore Moderation_v1 key "Log"
--      (reports in batches, admin actions at once, same entry id = stored once) and printed as "[Telemetry] admin_action".
--    * BAN = Roblox's own ban system (Players:BanAsync / UnbanAsync, universe wide), so the ban holds across servers and is
--      enforced at join by Roblox. Alt accounts are only banned when GameConfig.Moderation.BanAltAccounts is true.
--    * LEADERBOARD EXCLUSION is saved in Moderation_v1 key "State" (UpdateAsync, merged with what other servers saved) and
--      applied at boot through LeaderboardService.Exclude(id, true). Exclude takes effect at once and is saved afterwards (the
--      safe side first); restore is applied only AFTER it was saved.
--    * COINS / XP only through RewardService: Grant (source "Admin", own idempotent reward id) and Revoke (Coins only, never below 0).
--      No remote writes a balance directly.
--
-- Load order: after every service it uses (see Main.server). Nothing calls this service; it listens to remotes and commands others.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local StoreName = require(ServerScriptService.Systems.StoreName)
local ModerationConfig = require(ReplicatedStorage.Shared.ModerationConfig)
local ModerationMath = require(ReplicatedStorage.Shared.ModerationMath)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local AdminList = require(ServerScriptService.Systems.AdminList)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local Services = ServerScriptService.Services
local LeaderboardService = require(Services.LeaderboardService)
local ProgressionService = require(Services.ProgressionService)
local RewardService = require(Services.RewardService)
local SessionService = require(Services.SessionService)
local ShopService = require(Services.ShopService)
local TelemetryService = require(Services.TelemetryService)

export type Entry = ModerationMath.Entry

local CONFIG = GameConfig.Moderation
local REPORT_SETTINGS: ModerationMath.ReportSettings = {
	CooldownSeconds = CONFIG.ReportCooldownSeconds,
	MaxPerSession = CONFIG.ReportMaxPerSession,
	AlertReporters = CONFIG.ReportAlertReporters,
}
local MAX_GRANT = math.min(CONFIG.MaxAdminGrant, GameConfig.Rewards.MaxSingleGrant)

local ModerationService = {}

-- Fires (reporter: Player, targetUserId: number, category: string) after a report was accepted. L11 analytics can listen.
ModerationService.ReportFiled = Signal.new()
-- Fires (entry: Entry) after an admin action was executed (ok or failed).
ModerationService.ActionTaken = Signal.new()

local reportRemote: RemoteEvent
local reportResultRemote: RemoteEvent
local requestAdminRemote: RemoteEvent
local adminStateRemote: RemoteEvent
local kickRemote: RemoteEvent
local banRemote: RemoteEvent
local unbanRemote: RemoteEvent
local leaderboardRemote: RemoteEvent
local grantRemote: RemoteEvent
local revokeRemote: RemoteEvent
local logRequestRemote: RemoteEvent
local logDataRemote: RemoteEvent
local adminResultRemote: RemoteEvent

local reportLimiter = RateLimiter.new(CONFIG.ReportRateLimit.Max, CONFIG.ReportRateLimit.Window)
local adminLimiter = RateLimiter.new(CONFIG.AdminRateLimit.Max, CONFIG.AdminRateLimit.Window)

local adminSet: { [number]: boolean } = {}
for _, id in AdminList.UserIds do
	if ModerationMath.IsUserId(id) then
		adminSet[id] = true
	end
end

local reportState = ModerationMath.NewReportState()
local busy: { [number]: boolean } = {} -- a slow action (ban, restore, grant...) is running for this target
local deniedLogged: { [number]: boolean } = {}

-- Storage ------------------------------------------------------------------------------------------------------------

local store: DataStore? = nil
local recent: { Entry } = {} -- every entry of this server (newest last), shown when the store can not be read
local pending: { Entry } = {} -- entries not saved yet
local flushing = false
local pendingWarned = false
local logCache: { at: number, entries: { Entry } }? = nil
local stateLoaded = false
local excludedIds: { [number]: boolean } = {} -- runtime exclusions (the saved list); the static config list is the leaderboard's own

local entryPrefix = (if #game.JobId > 0 then string.sub(game.JobId, 1, 8) else "local")
	.. "-"
	.. string.format("%x", os.time())
local entryCounter = 0

local function getStore(): DataStore?
	if store then
		return store
	end
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(StoreName(CONFIG.DataStoreName))
	end)
	if ok and result then
		store = result :: DataStore
	end
	return store
end

-- Runs `fn` up to Retries times with a doubling pause. Returns (true, result) or (false, nil).
local function withRetries(label: string, fn: () -> any): (boolean, any)
	local pause = CONFIG.BackoffSeconds
	for attempt = 1, CONFIG.Retries do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		if attempt < CONFIG.Retries then
			task.wait(pause)
			pause *= 2
		else
			warn(`[ModerationService] {label} failed: {tostring(result)}`)
		end
	end
	return false, nil
end

local function newEntry(kind: string, fields: { [string]: any }): Entry
	entryCounter += 1
	local entry: { [string]: any } = {
		id = `{entryPrefix}-{entryCounter}`,
		kind = kind,
		time = os.time(),
		sessionId = SessionService.GetSessionId(),
	}
	for key, value in fields do
		entry[key] = value
	end
	return entry :: any
end

local function flushLog(): boolean
	if flushing then
		return false
	end
	local count = #pending
	if count == 0 then
		return true
	end
	local activeStore = getStore()
	if not activeStore then
		return false
	end
	flushing = true
	local batch = table.move(pending, 1, count, 1, {})
	local newer = false
	local ok = withRetries("save log", function()
		return activeStore:UpdateAsync("Log", function(stored: any)
			if ModerationMath.IsNewer(stored) then
				newer = true
				return nil -- written by a newer version: never overwrite it
			end
			newer = false
			return ModerationMath.AppendLog(stored, batch, CONFIG.LogCap)
		end)
	end)
	flushing = false
	if newer then
		warn("[ModerationService] the stored log has a newer schema: entries stay in memory only")
		return false
	end
	if not ok then
		return false
	end
	local rest: { Entry } = {}
	for index = count + 1, #pending do
		table.insert(rest, pending[index])
	end
	pending = rest
	pendingWarned = false
	logCache = nil
	return true
end

local function record(entry: Entry, saveNow: boolean)
	table.insert(recent, entry)
	while #recent > CONFIG.MemoryLogSize do
		table.remove(recent, 1)
	end
	table.insert(pending, entry)
	while #pending > CONFIG.PendingCap do
		table.remove(pending, 1)
		if not pendingWarned then
			pendingWarned = true
			warn(
				"[ModerationService] the log store is unreachable: the oldest unsaved entries are being dropped"
			)
		end
	end
	if saveNow then
		task.spawn(flushLog)
	end
end

-- Waits until every entry is saved (or the timeout). BindToClose calls it.
function ModerationService.FlushAll(): boolean
	local deadline = os.clock() + CONFIG.FlushTimeoutSeconds
	while os.clock() < deadline do
		if #pending == 0 and not flushing then
			return true
		end
		if not flushing then
			flushLog()
		end
		task.wait(0.1)
	end
	return #pending == 0 and not flushing
end

-- The stored log (cached for LogCacheSeconds). Returns (entries, readable).
local function readStoredLog(): ({ Entry }, boolean)
	local cached = logCache
	if cached and os.clock() - cached.at < CONFIG.LogCacheSeconds then
		return cached.entries, true
	end
	local activeStore = getStore()
	if not activeStore then
		return {}, false
	end
	local ok, value = withRetries("read log", function()
		return activeStore:GetAsync("Log")
	end)
	if not ok then
		return {}, false
	end
	local entries = ModerationMath.MigrateLog(value).entries
	logCache = { at = os.clock(), entries = entries }
	return entries, true
end

-- Loads the saved exclusion list and hands it to the leaderboard. Returns true once it worked.
local function loadState(): boolean
	local activeStore = getStore()
	if not activeStore then
		return false
	end
	local ok, value = withRetries("load state", function()
		return activeStore:GetAsync("State")
	end)
	if not ok then
		return false
	end
	for _, id in ModerationMath.ExcludedIds(ModerationMath.MigrateState(value)) do
		excludedIds[id] = true
		LeaderboardService.Exclude(id, true) -- already removed from the stores when the admin acted
	end
	stateLoaded = true
	return true
end

-- Admin plumbing -----------------------------------------------------------------------------------------------------

local function isAdmin(player: Player): boolean
	if adminSet[player.UserId] then
		return true
	end
	return RunService:IsStudio() and GameConfig.Dev.StudioAdmin == true
end

function ModerationService.IsAdmin(player: Player): boolean
	return isAdmin(player)
end

local function reply(admin: Player, ok: boolean, action: string, reason: string?, detail: string?)
	if admin.Parent == nil then
		return
	end
	local payload: ModerationMath.AdminResultPayload =
		{ ok = ok, action = action, reason = reason, detail = detail }
	adminResultRemote:FireClient(admin, payload)
end

local function notifyAdmins(text: string)
	for _, player in Players:GetPlayers() do
		if isAdmin(player) then
			reply(player, true, "Notice", nil, text)
		end
	end
end

local function adminState(): ModerationMath.AdminStatePayload
	local reasons: { { id: string, label: string } } = {}
	for _, reason in ModerationConfig.Reasons do
		table.insert(reasons, { id = reason.Id, label = reason.Label })
	end
	local durations: { { id: string, label: string } } = {}
	for _, duration in ModerationConfig.BanDurations do
		table.insert(durations, { id = duration.Id, label = duration.Label })
	end
	return { isAdmin = true, reasons = reasons, durations = durations, maxGrant = MAX_GRANT }
end

local function sendAdminState(player: Player)
	if player.Parent ~= nil and isAdmin(player) then
		adminStateRemote:FireClient(player, adminState())
	end
end

-- Steps 2 and 3 of the ladder. False = stop, silently: a non-admin gets no answer at all (the first denial per player
-- is logged for the developer). Admins get "Disabled" when the whole system is switched off.
local function begin(player: Player, action: string): boolean
	if not adminLimiter:check(player) then
		return false
	end
	if not isAdmin(player) then
		if not deniedLogged[player.UserId] then
			deniedLogged[player.UserId] = true
			TelemetryService.Log("admin_denied", { userId = player.UserId, action = action })
		end
		return false
	end
	if not CONFIG.Enabled then
		reply(player, false, action, "Disabled")
		return false
	end
	return true
end

-- A name for the log: the online player, else a one-shot lookup that may fail (then the id alone is logged).
local function nameOf(userId: number): string?
	local online = Players:GetPlayerByUserId(userId)
	if online then
		return online.Name
	end
	local ok, name = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	if ok and type(name) == "string" then
		return name
	end
	return nil
end

-- Writes the audit entry (saved at once), the Telemetry line and the signal, then answers the admin.
local function finish(
	admin: Player,
	action: string,
	targetId: number?,
	ok: boolean,
	reason: string?,
	answer: string?,
	logDetail: string?
)
	local entry = newEntry("Action", {
		actorId = admin.UserId,
		actorName = admin.Name,
		targetId = targetId,
		targetName = if targetId then nameOf(targetId) else nil,
		action = action,
		detail = logDetail,
		ok = ok,
	})
	record(entry, true)
	TelemetryService.Log("admin_action", {
		admin = admin.UserId,
		action = action,
		target = targetId,
		ok = ok,
		detail = logDetail,
		reason = reason,
	})
	ModerationService.ActionTaken:Fire(entry)
	reply(admin, ok, action, reason, answer)
end

-- Reports -------------------------------------------------------------------------------------------------------------

local function replyReport(player: Player, ok: boolean, reason: string?)
	if player.Parent ~= nil then
		local payload: ModerationMath.ReportResultPayload = { ok = ok, reason = reason }
		reportResultRemote:FireClient(player, payload)
	end
end

local function onReport(player: Player, targetUserId: any, category: any)
	-- 1. types
	if type(targetUserId) ~= "number" or type(category) ~= "string" then
		return
	end
	-- 2. rate limit
	if not reportLimiter:check(player) then
		replyReport(player, false, "RateLimited")
		return
	end
	-- 3. state
	if not CONFIG.Enabled or not CONFIG.ReportEnabled then
		replyReport(player, false, "Disabled")
		return
	end
	-- 4. rules
	if not ModerationMath.IsUserId(targetUserId) then
		replyReport(player, false, "BadTarget")
		return
	end
	if targetUserId == player.UserId then
		replyReport(player, false, "Self")
		return
	end
	if not ModerationMath.FindById(ModerationConfig.ReportCategories :: { any }, category) then
		replyReport(player, false, "BadCategory")
		return
	end
	local target = Players:GetPlayerByUserId(targetUserId)
	if not target then
		replyReport(player, false, "NotInServer")
		return
	end
	local bucket = SessionService.GetSessionId() or "Lobby"
	local status, distinct, alert = ModerationMath.TryReport(
		reportState,
		bucket,
		player.UserId,
		targetUserId,
		category,
		os.clock(),
		REPORT_SETTINGS
	)
	if status ~= "Ok" then
		replyReport(player, false, status)
		return
	end
	-- 5. execute (no yield from here to the last line)
	record(
		newEntry("Report", {
			actorId = player.UserId,
			actorName = player.Name,
			targetId = targetUserId,
			targetName = target.Name,
			category = category,
		}),
		false
	)
	TelemetryService.Log("report", {
		reporter = player.UserId,
		target = targetUserId,
		category = category,
		distinctReporters = distinct,
	})
	ModerationService.ReportFiled:Fire(player, targetUserId, category)
	replyReport(player, true, nil)
	if alert then
		local detail = `{distinct} pelapor berbeda`
		record(
			newEntry(
				"Alert",
				{ targetId = targetUserId, targetName = target.Name, detail = detail }
			),
			true
		)
		TelemetryService.Log(
			"report_alert",
			{ target = targetUserId, distinctReporters = distinct }
		)
		notifyAdmins(`{target.Name} ({targetUserId}): {detail} di sesi ini`)
	end
end

-- Admin actions -------------------------------------------------------------------------------------------------------

local function isProtected(userId: number): boolean
	return adminSet[userId] == true
end

-- Shared opening of the target actions: busy guard. Returns false (and answers) when the target is already being handled.
local function claim(admin: Player, action: string, userId: number): boolean
	if busy[userId] then
		reply(admin, false, action, "Busy")
		return false
	end
	busy[userId] = true
	return true
end

local function onKick(admin: Player, userId: any, reasonId: any)
	if type(userId) ~= "number" or type(reasonId) ~= "string" then
		return
	end
	if not begin(admin, "Kick") then
		return
	end
	local refusal = ModerationMath.ValidateTarget(userId, admin.UserId, isProtected)
	if refusal then
		reply(admin, false, "Kick", refusal)
		return
	end
	local reason = ModerationMath.FindById(ModerationConfig.Reasons :: { any }, reasonId)
	if not reason then
		reply(admin, false, "Kick", "BadReason")
		return
	end
	local target = Players:GetPlayerByUserId(userId)
	if not target then
		reply(admin, false, "Kick", "NotInServer")
		return
	end
	local ok = pcall(function()
		target:Kick(reason.Display)
	end)
	finish(
		admin,
		"Kick",
		userId,
		ok,
		if ok then nil else "Failed",
		if ok then `{target.Name} dikeluarkan` else nil,
		reasonId
	)
end

local function onBan(admin: Player, userId: any, reasonId: any, durationId: any)
	if type(userId) ~= "number" or type(reasonId) ~= "string" or type(durationId) ~= "string" then
		return
	end
	if not begin(admin, "Ban") then
		return
	end
	local refusal = ModerationMath.ValidateTarget(userId, admin.UserId, isProtected)
	if refusal then
		reply(admin, false, "Ban", refusal)
		return
	end
	local reason = ModerationMath.FindById(ModerationConfig.Reasons :: { any }, reasonId)
	if not reason then
		reply(admin, false, "Ban", "BadReason")
		return
	end
	local duration = ModerationMath.FindById(ModerationConfig.BanDurations :: { any }, durationId)
	if not duration then
		reply(admin, false, "Ban", "BadDuration")
		return
	end
	if not claim(admin, "Ban", userId) then
		return
	end
	local config = {
		UserIds = { userId },
		ApplyToUniverse = true, -- the ban holds in every place of the experience and on every server
		Duration = duration.Seconds, -- -1 = permanent
		DisplayReason = reason.Display, -- fixed text: BanAsync fails when a DisplayReason gets filtered
		PrivateReason = `{reasonId} | admin {admin.UserId} | {ModerationMath.FormatTime(os.time())} UTC`,
		ExcludeAltAccounts = not CONFIG.BanAltAccounts,
	}
	local ok = withRetries("BanAsync", function()
		return Players:BanAsync(config)
	end)
	if ok then
		-- BanAsync removes a player who is in this server; kick as well in case it did not (the ban itself is already saved).
		local target = Players:GetPlayerByUserId(userId)
		if target then
			pcall(function()
				target:Kick(reason.Display)
			end)
		end
	end
	busy[userId] = nil
	finish(
		admin,
		"Ban",
		userId,
		ok,
		if ok then nil else "Failed",
		if ok then `Diblokir {duration.Label}` else nil,
		`{reasonId},{durationId}`
	)
end

local function onUnban(admin: Player, userId: any)
	if type(userId) ~= "number" then
		return
	end
	if not begin(admin, "Unban") then
		return
	end
	if not ModerationMath.IsUserId(userId) then
		reply(admin, false, "Unban", "BadTarget")
		return
	end
	if not claim(admin, "Unban", userId) then
		return
	end
	local ok = withRetries("UnbanAsync", function()
		return Players:UnbanAsync({ UserIds = { userId }, ApplyToUniverse = true })
	end)
	busy[userId] = nil
	finish(
		admin,
		"Unban",
		userId,
		ok,
		if ok then nil else "Failed",
		if ok then "Blokir dicabut" else nil,
		nil
	)
end

local function onLeaderboard(admin: Player, userId: any, exclude: any)
	if type(userId) ~= "number" or type(exclude) ~= "boolean" then
		return
	end
	local action = if exclude then "Exclude" else "Include"
	if not begin(admin, action) then
		return
	end
	if not ModerationMath.IsUserId(userId) then
		reply(admin, false, action, "BadTarget")
		return
	end
	local activeStore = getStore()
	if not activeStore then
		reply(admin, false, action, "StoreDown")
		return
	end
	if not exclude then
		if not stateLoaded then
			reply(admin, false, action, "NotLoaded") -- restoring needs the saved list; excluding never does
			return
		end
		if not excludedIds[userId] and LeaderboardService.IsExcluded(userId) then
			reply(admin, false, action, "StaticList") -- excluded by GameConfig.Leaderboard.ExcludedUserIds: a code change
			return
		end
	end
	if not claim(admin, action, userId) then
		return
	end
	if exclude then
		excludedIds[userId] = true
		LeaderboardService.Exclude(userId) -- at once: the safe direction needs no save first
	end
	local newer = false
	local ok = withRetries("save exclusion", function()
		return activeStore:UpdateAsync("State", function(stored: any)
			newer = false
			if ModerationMath.IsNewer(stored) then
				newer = true
				return nil
			end
			local updated: ModerationMath.State?
			if exclude then
				updated = ModerationMath.ApplyExclude(stored, userId, admin.UserId, os.time())
			else
				updated = ModerationMath.ApplyInclude(stored, userId)
			end
			return updated -- nil = nothing to change (already in that state): the write is skipped
		end)
	end)
	local saved = ok and not newer
	if saved and not exclude then
		excludedIds[userId] = nil
		LeaderboardService.Include(userId) -- only after the saved list no longer has it
	end
	busy[userId] = nil
	if exclude then
		finish(
			admin,
			action,
			userId,
			true,
			nil,
			if saved
				then "Dikeluarkan dari semua papan"
				else "Berlaku di server ini, TIDAK tersimpan: ulangi",
			if saved then nil else "unsaved"
		)
	else
		finish(
			admin,
			action,
			userId,
			saved,
			if saved then nil else "Failed",
			if saved then "Dikembalikan ke papan" else nil,
			nil
		)
	end
end

local rewardCounter = 0
local function adminRewardId(admin: Player, prefix: string): string
	rewardCounter += 1
	return `{prefix}:{admin.UserId}:{os.time()}:{rewardCounter}` -- <= 64 characters, unique per admin action
end

local function onGrant(admin: Player, userId: any, currency: any, amount: any)
	if type(userId) ~= "number" or type(currency) ~= "string" or type(amount) ~= "number" then
		return
	end
	if not begin(admin, "Grant") then
		return
	end
	if not ModerationMath.IsUserId(userId) then
		reply(admin, false, "Grant", "BadTarget")
		return
	end
	if currency ~= "Coins" and currency ~= "Xp" then
		reply(admin, false, "Grant", "BadCurrency")
		return
	end
	if not ModerationMath.IsAmount(amount, MAX_GRANT) then
		reply(admin, false, "Grant", "BadAmount")
		return
	end
	local target = Players:GetPlayerByUserId(userId)
	if not target then
		reply(admin, false, "Grant", "NotInServer")
		return
	end
	if not claim(admin, "Grant", userId) then
		return
	end
	local result = RewardService.Grant(target, {
		rewardId = adminRewardId(admin, "Admin"),
		source = "Admin",
		coins = if currency == "Coins" then amount else nil,
		xp = if currency == "Xp" then amount else nil,
	})
	busy[userId] = nil
	local ok = result.status == "Granted"
	if ok then
		task.spawn(ProgressionService.Flush, target) -- save at once: an admin grant should survive a crash
	end
	finish(
		admin,
		"Grant",
		userId,
		ok,
		if ok then nil else result.status,
		if ok then `+{amount} {currency} untuk {target.Name}` else nil,
		`{currency} {amount}`
	)
end

local function onRevoke(admin: Player, userId: any, amount: any)
	if type(userId) ~= "number" or type(amount) ~= "number" then
		return
	end
	if not begin(admin, "Revoke") then
		return
	end
	if not ModerationMath.IsUserId(userId) then
		reply(admin, false, "Revoke", "BadTarget")
		return
	end
	if not ModerationMath.IsAmount(amount, MAX_GRANT) then
		reply(admin, false, "Revoke", "BadAmount")
		return
	end
	local target = Players:GetPlayerByUserId(userId)
	if not target then
		reply(admin, false, "Revoke", "NotInServer")
		return
	end
	if not claim(admin, "Revoke", userId) then
		return
	end
	local result = RewardService.Revoke(target, {
		revokeId = adminRewardId(admin, "AdminRevoke"),
		source = "Admin",
		coins = amount,
	})
	busy[userId] = nil
	local ok = result.status == "Revoked"
	if ok then
		task.spawn(ProgressionService.Flush, target)
	end
	finish(
		admin,
		"Revoke",
		userId,
		ok,
		if ok then nil else result.status,
		if ok then `-{result.coins} Coins dari {target.Name} (sisa {result.balance})` else nil,
		`Coins {amount}`
	)
end

-- Logs -----------------------------------------------------------------------------------------------------------------

local function sendLog(admin: Player, kind: string)
	local rows: { string } = {}
	local partial = false
	local filter = ModerationMath.KindFilters[kind]
	if filter then
		local stored, readable = readStoredLog()
		partial = not readable
		for _, entry in ModerationMath.MergeView(stored, recent, filter, CONFIG.LogViewRows) do
			table.insert(rows, ModerationMath.DescribeEntry(entry))
		end
	else
		partial = true -- Rewards and Purchases are kept in this server's memory only (their own services log + Telemetry)
		if kind == "Rewards" then
			local log = RewardService.GetLog()
			for index = #log, math.max(1, #log - CONFIG.LogViewRows + 1), -1 do
				table.insert(rows, ModerationMath.DescribeReward(log[index]))
			end
		elseif kind == "Purchases" then
			local log = ShopService.GetLog()
			for index = #log, math.max(1, #log - CONFIG.LogViewRows + 1), -1 do
				table.insert(rows, ModerationMath.DescribePurchase(log[index]))
			end
		end
	end
	if admin.Parent ~= nil then
		local payload: ModerationMath.LogPayload = { kind = kind, rows = rows, partial = partial }
		logDataRemote:FireClient(admin, payload)
	end
end

local function onLogRequest(admin: Player, kind: any)
	if type(kind) ~= "string" then
		return
	end
	if not begin(admin, "Log") then
		return
	end
	if not table.find(ModerationConfig.LogKinds, kind) then
		reply(admin, false, "Log", "BadKind")
		return
	end
	task.spawn(function()
		local ok, err = pcall(sendLog, admin, kind)
		if not ok then
			warn(`[ModerationService] log request failed: {tostring(err)}`)
		end
	end)
end

local function onRequestAdmin(player: Player)
	if not adminLimiter:check(player) then
		return
	end
	if isAdmin(player) then
		sendAdminState(player)
	end
end

-- Public helpers (audits and tests) -----------------------------------------------------------------------------------

-- A copy of this server's entries (oldest first).
function ModerationService.GetRecent(): { Entry }
	local out: { Entry } = {}
	for _, entry in recent do
		table.insert(out, table.clone(entry))
	end
	return out
end

-- True when the account is on the saved exclusion list (the static config list is the leaderboard's own).
function ModerationService.IsExcluded(userId: number): boolean
	return excludedIds[userId] == true
end

function ModerationService.Init()
	reportRemote = Remotes.get("ReportPlayer")
	reportResultRemote = Remotes.get("ReportResult")
	requestAdminRemote = Remotes.get("RequestAdmin")
	adminStateRemote = Remotes.get("AdminState")
	kickRemote = Remotes.get("AdminKick")
	banRemote = Remotes.get("AdminBan")
	unbanRemote = Remotes.get("AdminUnban")
	leaderboardRemote = Remotes.get("AdminLeaderboard")
	grantRemote = Remotes.get("AdminGrant")
	revokeRemote = Remotes.get("AdminRevoke")
	logRequestRemote = Remotes.get("AdminLogRequest")
	logDataRemote = Remotes.get("AdminLogData")
	adminResultRemote = Remotes.get("AdminResult")

	local problems = ModerationMath.ValidateLists(
		ModerationConfig.ReportCategories :: { any },
		ModerationConfig.Reasons :: { any },
		ModerationConfig.BanDurations :: { any },
		ModerationConfig.LogKinds :: { any }
	)
	for _, problem in problems do
		warn(`[ModerationService] ModerationConfig: {problem}`)
	end
end

function ModerationService.Start()
	if
		next(adminSet) == nil and not (RunService:IsStudio() and GameConfig.Dev.StudioAdmin == true)
	then
		warn(
			"[ModerationService] no admin accounts configured (src/server/Systems/AdminList.luau): the admin panel is closed"
		)
	end

	reportRemote.OnServerEvent:Connect(onReport)
	requestAdminRemote.OnServerEvent:Connect(onRequestAdmin)
	kickRemote.OnServerEvent:Connect(onKick)
	banRemote.OnServerEvent:Connect(onBan)
	unbanRemote.OnServerEvent:Connect(onUnban)
	leaderboardRemote.OnServerEvent:Connect(onLeaderboard)
	grantRemote.OnServerEvent:Connect(onGrant)
	revokeRemote.OnServerEvent:Connect(onRevoke)
	logRequestRemote.OnServerEvent:Connect(onLogRequest)

	Players.PlayerAdded:Connect(function(player: Player)
		task.defer(sendAdminState, player)
	end)
	for _, player in Players:GetPlayers() do
		task.defer(sendAdminState, player)
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		reportLimiter:clear(player)
		adminLimiter:clear(player)
		deniedLogged[player.UserId] = nil
	end)
	game:BindToClose(function()
		ModerationService.FlushAll()
	end)

	-- Saved exclusions: loaded at boot, retried until it works (a failed load only means the leaderboard starts without them
	-- for a while; nothing is ever overwritten because every save merges through UpdateAsync).
	task.spawn(function()
		while not loadState() do
			task.wait(CONFIG.StateRetrySeconds)
		end
	end)
	-- Reports are saved in batches.
	task.spawn(function()
		while true do
			task.wait(CONFIG.LogFlushSeconds)
			local ok, err = pcall(flushLog)
			if not ok then
				warn(`[ModerationService] log flush failed: {tostring(err)}`)
			end
		end
	end)
end

return ModerationService
