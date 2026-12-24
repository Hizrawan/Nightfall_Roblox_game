--!strict
-- RewardService (L2, GDD Phase 2 Bab 3.2, 15.5): the only place that pays Coins and XP.
-- There is no remote for it: other SERVER services call Grant() from events they have already
-- validated (session end, mission claim, rank-up...). Rules:
--   * SOURCE. Every grant names a source registered in GameConfig.Rewards.Sources and is logged
--     (GetLog() + one "[Telemetry]" line), so a duplicate or a strange balance can be audited.
--   * IDEMPOTENT. The rewardId goes into PlayerProgression.appliedRewardIds in the SAME commit as
--     the balance, so the id and the money are saved together or lost together: a second grant of the
--     same id (double event, retry, rejoin) pays nothing and answers "Duplicate".
--   * SOFT CAP. Capped sources (gameplay) pay at most SessionCapCoins / SessionCapXp per player per
--     session; the rest is clipped. The counters live in server memory keyed by session id, so leaving
--     and rejoining the same session does not reset them.
--   * NO DATA, NO REWARD. If the player's progression data is unavailable (failed load), nothing is
--     paid and nothing is invented: "Unavailable".
-- Built on ProgressionService.Mutate, so every payment is atomic and validated.
-- L10 adds Revoke(): the admin panel can take Coins back (same idempotency and audit rules, see the function).
-- Paid at session end (the only wired source in L2): SessionEndCoins to every participant who is
-- still connected when SessionService.Ended fires ("hadir sampai akhir"), then an immediate save.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local LiveOpsMath = require(ReplicatedStorage.Shared.LiveOpsMath)
local RewardMath = require(ReplicatedStorage.Shared.RewardMath)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local MatchMode = require(ServerScriptService.Systems.MatchMode)
local Services = ServerScriptService.Services
local GroupService = require(Services.GroupService)
local LiveOpsService = require(Services.LiveOpsService)
local ProgressionService = require(Services.ProgressionService)
local SessionService = require(Services.SessionService)
local TelemetryService = require(Services.TelemetryService)

export type GrantRequest = RewardMath.GrantRequest
export type GrantResult = RewardMath.GrantResult
export type LogEntry = RewardMath.LogEntry

local CONFIG = GameConfig.Rewards

local RewardService = {}

-- Fires (player: Player, entry: LogEntry) after a grant was paid. L3 (rank) and L4 (achievements) listen.
RewardService.Granted = Signal.new()

local logEntries: { LogEntry } = {}

-- Soft-cap usage of the running session, per player.
local usageSession: string? = nil
local usageByUser: { [number]: { coins: number, xp: number } } = {}

local function usageOf(userId: number, sessionId: string): { coins: number, xp: number }
	if usageSession ~= sessionId then
		usageSession = sessionId
		usageByUser = {}
	end
	local usage = usageByUser[userId]
	if not usage then
		usage = { coins = 0, xp = 0 }
		usageByUser[userId] = usage
	end
	return usage
end

local function result(
	status: RewardMath.GrantStatus,
	coins: number?,
	xp: number?,
	clipped: boolean?
): GrantResult
	return { status = status, coins = coins or 0, xp = xp or 0, clipped = clipped == true }
end

local function record(
	player: Player,
	request: GrantRequest,
	coins: number,
	xp: number,
	clipped: boolean
)
	local entry: LogEntry = {
		time = os.time(),
		userId = player.UserId,
		rewardId = request.rewardId,
		source = request.source,
		coins = coins,
		xp = xp,
		requestedCoins = request.coins or 0,
		requestedXp = request.xp or 0,
		clipped = clipped,
		sessionId = SessionService.GetSessionId(),
	}
	table.insert(logEntries, entry)
	while #logEntries > CONFIG.LogSize do
		table.remove(logEntries, 1)
	end
	TelemetryService.Log("reward", {
		userId = entry.userId,
		rewardId = entry.rewardId,
		source = entry.source,
		coins = entry.coins,
		xp = entry.xp,
		clipped = entry.clipped,
	})
	RewardService.Granted:Fire(player, entry)
end

-- Pays `request` to `player`. Never throws; the result says what happened:
--   Granted      paid (result.coins / result.xp are the amounts after the cap)
--   Duplicate    this rewardId was already paid, nothing changed
--   Unavailable  the player's progression data is not loaded
--   CapReached   the session soft cap left nothing to pay (nothing was recorded)
--   NoSession    a capped source was used outside a session
--   UnknownSource / Invalid   a bug in the caller; a warning explains it
function RewardService.Grant(player: Player, request: GrantRequest): GrantResult
	local failure: RewardMath.GrantStatus? = RewardMath.Validate(request, CONFIG)
	if failure then
		warn(`[RewardService] rejected a grant for {player.Name}: {failure}`)
		return result(failure)
	end
	if not ProgressionService.IsAvailable(player) then
		return result("Unavailable")
	end

	-- L11: a running event multiplies gameplay income (never missions, rank-ups, achievements, tutorial or admin grants:
	-- LiveOpsConfig.MultiplierSources). The session cap grows with the multiplier, otherwise a double-XP event would
	-- hit the cap twice as fast and change nothing for an active player.
	local coinMultiplier = LiveOpsService.GetMultiplier("Coins", request.source)
	local xpMultiplier = LiveOpsService.GetMultiplier("Xp", request.source)
	-- Solo Mode pays less for the same work, and its session cap is lower by the same factor.
	local share = if MatchMode.IsSolo() and CONFIG.Sources[request.source].Capped
		then GameConfig.SoloMode.RewardMultiplier
		else 1
	local wantCoins = LiveOpsMath.Scale(math.ceil((request.coins or 0) * share), coinMultiplier)
	local wantXp = LiveOpsMath.Scale(math.ceil((request.xp or 0) * share), xpMultiplier)
	local payCoins, payXp, clipped = wantCoins, wantXp, false
	local usage: { coins: number, xp: number }? = nil
	if CONFIG.Sources[request.source].Capped then
		local sessionId = SessionService.GetSessionId()
		if not sessionId then
			return result("NoSession")
		end
		local current = usageOf(player.UserId, sessionId)
		usage = current
		local capCoins =
			LiveOpsService.GetTunable("Rewards.SessionCapCoins", CONFIG.SessionCapCoins)
		local capXp = LiveOpsService.GetTunable("Rewards.SessionCapXp", CONFIG.SessionCapXp)
		payCoins, payXp, clipped = RewardMath.ApplyCap(
			wantCoins,
			wantXp,
			current.coins,
			current.xp,
			math.floor(capCoins * coinMultiplier * share),
			math.floor(capXp * xpMultiplier * share)
		)
		if payCoins == 0 and payXp == 0 then
			return result("CapReached", 0, 0, true)
		end
	end

	-- No yield between here and the counter update below, so two grants can not both fit under the cap.
	local duplicate = false
	local committed = ProgressionService.Mutate(player, function(data)
		if data.appliedRewardIds[request.rewardId] ~= nil then
			duplicate = true
			return false -- cancel: nothing changes, nothing is saved
		end
		data.coins += payCoins
		data.xp += payXp
		data.appliedRewardIds[request.rewardId] = os.time()
		return true
	end)
	if duplicate then
		return result("Duplicate")
	end
	if not committed then
		return result("Unavailable")
	end

	if usage then
		usage.coins += payCoins
		usage.xp += payXp
	end
	record(player, request, payCoins, payXp, clipped)
	return result("Granted", payCoins, payXp, clipped)
end

-- L10: takes Coins away (admin panel). The only debit besides the shop's own atomic spend, and logged like a grant: the log
-- entry has NEGATIVE coins, there is a "reward_revoke" Telemetry line and NO Granted signal (rank / missions must not react).
-- Same safety as Grant: the revokeId goes into appliedRewardIds in the same commit as the balance, so a repeated id takes
-- nothing; never more than the player has; no loaded data = nothing changes. Never throws; the result says what happened:
--   Revoked | Duplicate | Unavailable | NothingToRevoke | UnknownSource | Invalid
function RewardService.Revoke(
	player: Player,
	request: RewardMath.RevokeRequest
): RewardMath.RevokeResult
	local function answer(
		status: RewardMath.RevokeStatus,
		coins: number?,
		balance: number?
	): RewardMath.RevokeResult
		local result: RewardMath.RevokeResult =
			{ status = status, coins = coins or 0, balance = balance or 0 }
		return result
	end
	local failure: RewardMath.RevokeStatus? = RewardMath.ValidateRevoke(request, CONFIG)
	if failure then
		warn(`[RewardService] rejected a revoke for {player.Name}: {failure}`)
		return answer(failure)
	end
	if not ProgressionService.IsAvailable(player) then
		return answer("Unavailable")
	end

	local duplicate, empty = false, false
	local taken, balance = 0, 0
	local committed = ProgressionService.Mutate(player, function(data)
		if data.appliedRewardIds[request.revokeId] ~= nil then
			duplicate = true
			return false
		end
		if data.coins <= 0 then
			empty = true
			return false
		end
		taken = math.min(request.coins, data.coins)
		data.coins -= taken
		balance = data.coins
		data.appliedRewardIds[request.revokeId] = os.time()
		return true
	end)
	if duplicate then
		return answer("Duplicate")
	end
	if empty then
		return answer("NothingToRevoke")
	end
	if not committed then
		return answer("Unavailable")
	end

	local entry: LogEntry = {
		time = os.time(),
		userId = player.UserId,
		rewardId = request.revokeId,
		source = request.source,
		coins = -taken,
		xp = 0,
		requestedCoins = -request.coins,
		requestedXp = 0,
		clipped = taken < request.coins,
		sessionId = SessionService.GetSessionId(),
	}
	table.insert(logEntries, entry)
	while #logEntries > CONFIG.LogSize do
		table.remove(logEntries, 1)
	end
	TelemetryService.Log("reward_revoke", {
		userId = entry.userId,
		revokeId = request.revokeId,
		source = request.source,
		coins = taken,
		balance = balance,
	})
	return answer("Revoked", taken, balance)
end

-- A copy of the most recent grants (oldest first), optionally only one player's. For audits and tests.
function RewardService.GetLog(userId: number?): { LogEntry }
	local out: { LogEntry } = {}
	for _, entry in logEntries do
		if userId == nil or entry.userId == userId then
			table.insert(out, table.clone(entry))
		end
	end
	return out
end

-- Paid once per session to a participant who is there when the session ends or when their team loses. The id carries the
-- session id, so a second signal for the same session can never pay twice.
local function payFinish(player: Player)
	local sessionId = SessionService.GetSessionId()
	local endCoins = LiveOpsService.GetTunable("Rewards.SessionEndCoins", CONFIG.SessionEndCoins)
	if sessionId and endCoins > 0 and GroupService.GetGroupOf(player) then
		RewardService.Grant(player, {
			rewardId = "SessionEnd:" .. sessionId,
			source = "SessionEnd",
			coins = endCoins,
		})
	end
end

local function onSessionEnded(_reason: string)
	if not SessionService.GetSessionId() then
		return
	end
	for _, player in Players:GetPlayers() do
		payFinish(player)
	end
	task.spawn(ProgressionService.FlushAll) -- GDD 15.3: save at the end of the session
end

function RewardService.Init() end

function RewardService.Start()
	SessionService.Ended:Connect(onSessionEnded)
	SessionService.Eliminated:Connect(payFinish)
end

return RewardService
