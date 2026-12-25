--!strict
-- DailyRewardService (L13 / GDD Phase 3 P3-14): the daily login reward. LISTENS to ProgressionService.Loaded
-- and remotes; nothing calls it. The reward track lives in DailyRewardConfig (mock placeholder labels are
-- display only); the day boundary is 00:00 WIB (GameConfig.DailyReward.UtcOffsetHours), the same clock as
-- missions and the shop.
--
-- Rules (do not weaken):
--   * SERVER-VALIDATED DAY. The client sends no day key and no amount. Claim reads the player's stored
--     state from PlayerProgression.dailyReward and the server's own clock.
--   * ONE CLAIM PER WIB DAY. The payment uses RewardService.Grant with rewardId `Daily:<dayKey>` (and source
--     "Daily", uncapped), so a double tap, retry or rejoin can never pay twice: the second answer is the
--     idempotent "Duplicate" and only completes the saved state if the previous save was lost.
--   * EXPLICIT CLAIM. Nothing is paid automatically; RequestDailyReward / DailyRewardUpdated only describe state.
--   * NO DATA, NO REWARD. If PlayerProgression is unavailable nothing is paid and the payload says available=false.
--   * No new DataStore: the streak lives inside PlayerProgression (lastClaimDay, streak, lastClaimAt).
-- Remotes: RequestDailyReward (C->S, no args), DailyRewardClaim (C->S, no args) -> DailyRewardUpdated (S->C)
-- and DailyRewardResult (S->C).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local DailyRewardConfig = require(ReplicatedStorage.Shared.DailyRewardConfig)
local DailyRewardMath = require(ReplicatedStorage.Shared.DailyRewardMath)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local Services = ServerScriptService.Services
local ProgressionService = require(Services.ProgressionService)
local RewardService = require(Services.RewardService)
local TelemetryService = require(Services.TelemetryService)

local CONFIG = GameConfig.DailyReward
local TRACK = DailyRewardConfig.Track

local DailyRewardService = {}

-- Fires (player: Player, day: number, rewardId: string) after a claim was paid and its state saved.
DailyRewardService.Claimed = Signal.new()

local requestRemote: RemoteEvent
local claimRemote: RemoteEvent
local updatedRemote: RemoteEvent
local resultRemote: RemoteEvent
local requestLimiter = RateLimiter.new(CONFIG.RequestRateLimit.Max, CONFIG.RequestRateLimit.Window)
local claimLimiter = RateLimiter.new(CONFIG.RateLimit.Max, CONFIG.RateLimit.Window)
local lastDayKey = 0
local logEntries: { { [string]: any } } = {}

local function settings(): DailyRewardMath.Settings
	-- Read at call time so a config change (live override) is seen.
	return {
		UtcOffsetHours = CONFIG.UtcOffsetHours,
		CycleLength = CONFIG.CycleLength,
		Enabled = CONFIG.Enabled,
	}
end

local function fail(code: string, extra: { [string]: any }?): DailyRewardMath.ResultPayload
	local payload: any = { ok = false, code = code }
	if extra then
		for key, value in extra do
			payload[key] = value
		end
	end
	return payload :: DailyRewardMath.ResultPayload
end

-- S->C payload for a player right now (available=false while progression data is not loaded).
function DailyRewardService.GetPayload(player: Player): DailyRewardMath.Payload
	local data = ProgressionService.Get(player)
	local now = os.time()
	if not data then
		return DailyRewardMath.Payload(nil, now, settings(), false)
	end
	return DailyRewardMath.Payload(data.dailyReward, now, settings(), true)
end

local function push(player: Player)
	if player.Parent == nil or not updatedRemote then
		return
	end
	updatedRemote:FireClient(player, DailyRewardService.GetPayload(player))
end

-- Pushes the current state to everybody in this server (used at the WIB day rollover and boot).
function DailyRewardService.PushAll()
	for _, player in Players:GetPlayers() do
		push(player)
	end
end

-- Validates one claim against the stored state and pays it. Never throws. The code says what happened:
--   Claimed         paid (or completed a payment whose state save was lost earlier: duplicate=true)
--   AlreadyClaimed  today's reward is already claimed (no payment)
--   Disabled        GameConfig.DailyReward.Enabled is false
--   Unavailable     progression data is not loaded / not writable
--   SaveFailed      the reward was granted but the streak state could not be saved; calling again completes it
--   Invalid         the track entry for today's day is unusable (config bug; warned)
--   + the RewardService failure status if a grant is refused (CapReached, NoSession, ...)
function DailyRewardService.Claim(player: Player): DailyRewardMath.ResultPayload
	if not CONFIG.Enabled then
		return fail("Disabled")
	end
	local data = ProgressionService.Get(player)
	if not data then
		return fail("Unavailable")
	end
	local cycle = math.max(1, math.floor(CONFIG.CycleLength))
	local now = os.time()
	local dayKey = DailyRewardMath.DayKey(now, CONFIG.UtcOffsetHours)
	local evaluation = DailyRewardMath.Evaluate(data.dailyReward, dayKey, cycle)
	if not evaluation.claimable then
		return fail("AlreadyClaimed", { day = evaluation.todayDay, dayKey = dayKey })
	end
	local day = evaluation.todayDay
	local def = DailyRewardMath.RewardForDay(TRACK, day)
	local coins, xp = DailyRewardMath.ValidateReward(def)
	if coins == nil or xp == nil then
		warn(`[DailyRewardService] reward day {day} in DailyRewardConfig is invalid; nothing paid`)
		return fail("Invalid", { day = day, dayKey = dayKey })
	end

	-- Days in a row count on after day 7; every seventh day pays a bonus in the same grant, so it is as safe as the card.
	local days = evaluation.days + 1
	local bonus = DailyRewardMath.MilestoneBonus(days, DailyRewardConfig.Milestone)
	coins += bonus

	local rewardId = DailyRewardMath.RewardId(CONFIG.RewardIdPrefix, dayKey)
	local granted = RewardService.Grant(player, {
		rewardId = rewardId,
		source = CONFIG.RewardSource,
		coins = coins,
		xp = xp,
	})
	if granted.status ~= "Granted" and granted.status ~= "Duplicate" then
		return fail(granted.status, { day = day, dayKey = dayKey })
	end

	-- Record the streak in the same progression record. If this save is lost, the next attempt
	-- gets "Duplicate" from RewardService (no second payment) and saves the state then.
	local committed = ProgressionService.Mutate(player, function(mutable)
		local current = DailyRewardMath.Evaluate(mutable.dailyReward, dayKey, cycle)
		if current.claimedToday then
			return false -- already recorded (nothing to change)
		end
		if not current.claimable or current.todayDay ~= day then
			return false -- state moved between validation and payment; next press heals it
		end
		mutable.dailyReward = DailyRewardMath.Claim(mutable.dailyReward, dayKey, now, cycle)
		return true
	end)
	if not committed then
		-- The money (if this call paid it) is already saved in appliedRewardIds; the streak is retried.
		if ProgressionService.IsAvailable(player) then
			push(player)
		end
		return fail("SaveFailed", { day = day, dayKey = dayKey })
	end

	local paidCoins = if granted.status == "Granted" then granted.coins else coins
	local paidXp = if granted.status == "Granted" then granted.xp else xp
	local entry: { [string]: any } = {
		time = now,
		userId = player.UserId,
		day = day,
		dayKey = dayKey,
		rewardId = rewardId,
		coins = paidCoins,
		xp = paidXp,
		bonus = bonus,
		days = days,
		duplicate = granted.status == "Duplicate",
	}
	table.insert(logEntries, entry)
	while #logEntries > CONFIG.LogSize do
		table.remove(logEntries, 1)
	end
	TelemetryService.Log("daily_reward", {
		userId = entry.userId,
		day = entry.day,
		dayKey = entry.dayKey,
		coins = entry.coins,
		xp = entry.xp,
		bonus = entry.bonus,
		days = entry.days,
		duplicate = entry.duplicate,
	})
	DailyRewardService.Claimed:Fire(player, day, rewardId)
	push(player)
	return {
		ok = true,
		code = "Claimed",
		day = day,
		dayKey = dayKey,
		coins = paidCoins,
		xp = paidXp,
		bonus = bonus,
		days = days,
		duplicate = granted.status == "Duplicate",
	}
end

-- Audit copy of the claims paid on this server (newest last). `userId` filters to one player.
function DailyRewardService.GetLog(userId: number?): { { [string]: any } }
	local out: { { [string]: any } } = {}
	for _, entry in logEntries do
		if userId == nil or entry.userId == userId then
			table.insert(out, table.clone(entry))
		end
	end
	return out
end

function DailyRewardService.Init()
	requestRemote = Remotes.get("RequestDailyReward")
	claimRemote = Remotes.get("DailyRewardClaim")
	updatedRemote = Remotes.get("DailyRewardUpdated")
	resultRemote = Remotes.get("DailyRewardResult")
	lastDayKey = DailyRewardMath.DayKey(os.time(), CONFIG.UtcOffsetHours)
end

function DailyRewardService.Start()
	requestRemote.OnServerEvent:Connect(function(player: Player)
		if not requestLimiter:check(player) then
			return
		end
		push(player)
	end)
	claimRemote.OnServerEvent:Connect(function(player: Player)
		if not claimLimiter:check(player) then
			return
		end
		local result = DailyRewardService.Claim(player)
		if player.Parent ~= nil then
			resultRemote:FireClient(player, result)
		end
	end)

	-- ProgressionService.Loaded fires on the first successful load (and on a late retry).
	ProgressionService.Loaded:Connect(function(player: Player)
		push(player)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		requestLimiter:clear(player)
		claimLimiter:clear(player)
	end)

	-- Players whose data was already available before this Start connected (boot order safety).
	DailyRewardService.PushAll()

	-- Day rollover: when the WIB day key changes, every client gets a fresh payload (unclaimed day,
	-- reset countdown, streak reset if yesterday was missed).
	task.spawn(function()
		while true do
			task.wait(CONFIG.RolloverCheckSeconds)
			local ok, err = pcall(function()
				local dayKey = DailyRewardMath.DayKey(os.time(), CONFIG.UtcOffsetHours)
				if dayKey ~= lastDayKey then
					lastDayKey = dayKey
					DailyRewardService.PushAll()
				end
			end)
			if not ok then
				warn("[DailyRewardService] rollover check failed: " .. tostring(err))
			end
		end
	end)
end

return DailyRewardService
