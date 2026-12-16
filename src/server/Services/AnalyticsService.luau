--!strict
-- AnalyticsService (L11, GDD Phase 2 Bab 13): the extra metrics, as plain "[Telemetry]" log lines (GDD: "mulai dari log
-- server sederhana"). Observer only: it LISTENS to other services and never changes gameplay, rewards or saved progress,
-- except for stamping `firstSeenAt` once (needed for day-1 / day-7 retention).
--
-- Lines (all through TelemetryService.Log, so they carry session id and build version):
--   visit         one per player per join: userId, retention label (new / d1 / d7 / other), dayIndex, level, tutorialDone.
--                 Day-1 / day-7 retention = players with a "d1" / "d7" visit divided by players that had a "new" visit that many
--                 days earlier (join the lines offline; one account counts once per day).
--   metrics       one per `Analytics.FlushSeconds` and at the end of a session: coins / xp paid per reward source (the "main Coins
--                 sources" metric), missions claimed (+ distinct players: average missions per player per day), the shop funnel
--                 (distinct viewers, distinct buyers, purchases and spend per currency) and the level distribution of the
--                 players online. Counters reset after each line, so lines can be summed.
--   tutorial_end  how the beginner guide ended (Finished / Skipped).
-- Nothing here stores a player's data in memory beyond small per-interval tallies (no names, only UserIds).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local LiveOpsMath = require(ReplicatedStorage.Shared.LiveOpsMath)
local Services = ServerScriptService.Services
local ProgressionService = require(Services.ProgressionService)
local RewardService = require(Services.RewardService)
local SessionService = require(Services.SessionService)
local ShopService = require(Services.ShopService)
local TelemetryService = require(Services.TelemetryService)
local TutorialService = require(Services.TutorialService)

local CONFIG = GameConfig.Analytics

local AnalyticsService = {}

local coinsBySource: { [string]: number } = {}
local xpBySource: { [string]: number } = {}
local missionsClaimed = 0
local missionPlayers: { [number]: boolean } = {}
local shopViewers: { [number]: boolean } = {}
local shopBuyers: { [number]: boolean } = {}
local purchases: { [string]: number } = {} -- currency -> count
local spend: { [string]: number } = {} -- currency -> amount
local windowStart = os.time()
local visited: { [number]: boolean } = {} -- one visit line per player per server stay

local function count(set: { [number]: boolean }): number
	local n = 0
	for _ in set do
		n += 1
	end
	return n
end

-- Stamps firstSeenAt once and returns the day index of this visit (0 = the first day).
local function stampFirstSeen(player: Player): number?
	local now = os.time()
	local stamped = false
	local ok = ProgressionService.Mutate(player, function(data)
		if data.firstSeenAt ~= 0 then
			return false
		end
		data.firstSeenAt = now
		stamped = true
		return true
	end)
	if not ok and not stamped then
		-- Either the data is unavailable or it was already stamped (Mutate answers false when we cancel).
		local data = ProgressionService.Get(player)
		if not data then
			return nil
		end
		return LiveOpsMath.DayIndex(data.firstSeenAt, now)
	end
	return 0
end

local function onPlayerReady(player: Player)
	if visited[player.UserId] or not ProgressionService.IsAvailable(player) then
		return
	end
	visited[player.UserId] = true
	local dayIndex = stampFirstSeen(player)
	local data = ProgressionService.Get(player)
	TelemetryService.Log("visit", {
		userId = player.UserId,
		retention = LiveOpsMath.RetentionLabel(dayIndex),
		dayIndex = dayIndex,
		level = if data then data.level else nil,
		tutorialDone = if data then data.tutorialDone else nil,
	})
end

function AnalyticsService.Flush()
	local now = os.time()
	local levels: { [string]: number } = {}
	local online = 0
	for _, player in Players:GetPlayers() do
		online += 1
		local data = ProgressionService.Get(player)
		if data then
			LiveOpsMath.Tally(levels, LiveOpsMath.LevelBucket(data.level, CONFIG.LevelEdges), 1)
		end
	end
	local viewers, buyers = count(shopViewers), count(shopBuyers)
	TelemetryService.Log("metrics", {
		windowSeconds = now - windowStart,
		playersOnline = online,
		coinsBySource = coinsBySource,
		xpBySource = xpBySource,
		missionsClaimed = missionsClaimed,
		missionPlayers = count(missionPlayers),
		shopViewers = viewers,
		shopBuyers = buyers,
		purchases = purchases,
		spend = spend,
		levels = levels,
	})
	coinsBySource, xpBySource, purchases, spend = {}, {}, {}, {}
	missionsClaimed = 0
	missionPlayers, shopViewers, shopBuyers = {}, {}, {}
	windowStart = now
end

function AnalyticsService.Init() end

function AnalyticsService.Start()
	if not CONFIG.Enabled then
		return
	end

	ProgressionService.Loaded:Connect(onPlayerReady)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerReady, player) -- data that loaded before this service started
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		visited[player.UserId] = nil
	end)

	RewardService.Granted:Connect(function(player: Player, entry)
		if entry.coins > 0 then
			LiveOpsMath.Tally(coinsBySource, entry.source, entry.coins)
		end
		if entry.xp > 0 then
			LiveOpsMath.Tally(xpBySource, entry.source, entry.xp)
		end
		if entry.source == "Mission" then
			missionsClaimed += 1
			missionPlayers[player.UserId] = true
		end
	end)

	ShopService.Viewed:Connect(function(player: Player)
		shopViewers[player.UserId] = true
	end)
	ShopService.Purchased:Connect(
		function(player: Player, _itemId: string, currency: string, price: number)
			shopBuyers[player.UserId] = true
			LiveOpsMath.Tally(purchases, currency, 1)
			LiveOpsMath.Tally(spend, currency, price)
		end
	)

	TutorialService.Completed:Connect(function(player: Player, how: string)
		TelemetryService.Log("tutorial_end", { userId = player.UserId, how = how })
	end)

	SessionService.Ended:Connect(function()
		AnalyticsService.Flush()
	end)

	while true do
		task.wait(CONFIG.FlushSeconds)
		local ok, err = pcall(AnalyticsService.Flush)
		if not ok then
			warn("[AnalyticsService] flush error: " .. tostring(err))
		end
	end
end

return AnalyticsService
