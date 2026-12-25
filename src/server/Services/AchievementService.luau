--!strict
-- AchievementService (L4): listens only. Saves to PlayerProgression.achievements, pays Coins through
-- RewardService and awards the Roblox Badge when one is configured.

local BadgeService = game:GetService("BadgeService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local LIST = require(ReplicatedStorage.Shared.AchievementConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local Services = ServerScriptService.Services
local AllianceService = require(Services.AllianceService)
local BaseService = require(Services.BaseService)
local GroupService = require(Services.GroupService)
local NightRecordService = require(Services.NightRecordService)
local PlayerStatsService = require(Services.PlayerStatsService)
local ProgressionService = require(Services.ProgressionService)
local RewardService = require(Services.RewardService)
local SessionService = require(Services.SessionService)
local VictoryService = require(Services.VictoryService)

local CHECK_SECONDS = 5
local WIB_OFFSET = 7 * 3600

local AchievementService = {}

local requestLimiter = RateLimiter.new(5, 10)
local seenLimiter = RateLimiter.new(5, 10)

-- Per-session memory, keyed by UserId. Cleared at the wipe.
type Track = { nights: number, zones: { [string]: boolean }, allied: boolean }
local tracks: { [number]: Track } = {}

local function trackOf(userId: number): Track
	local track = tracks[userId]
	if not track then
		track = { nights = 0, zones = {}, allied = false }
		tracks[userId] = track
	end
	return track
end

local function awardBadge(userId: number, badgeId: number)
	if badgeId > 0 then
		task.spawn(function()
			local ok, err = pcall(function()
				if not BadgeService:UserHasBadgeAsync(userId, badgeId) then
					BadgeService:AwardBadgeAsync(userId, badgeId)
				end
			end)
			if not ok then
				warn("[AchievementService] badge failed: " .. tostring(err))
			end
		end)
	end
end

local function unlock(player: Player, id: string)
	local data = ProgressionService.Get(player)
	if not data or data.achievements[id] then
		return
	end
	for _, def in LIST do
		if def.Id ~= id then
			continue
		end
		-- Pay first: the reward id makes a retry harmless.
		local paid = RewardService.Grant(
			player,
			{ rewardId = "Ach:" .. id, source = "Achievement", coins = def.Coins }
		)
		if paid.status ~= "Granted" and paid.status ~= "Duplicate" then
			return
		end
		ProgressionService.Mutate(player, function(mutable)
			mutable.achievements[id] = os.time()
			return true
		end)
		awardBadge(player.UserId, def.BadgeId)
	end
end

local best: { [Player]: { [string]: number } } = {}

-- value of an in-session event
local function progress(player: Player, event: string, value: number)
	-- The badge panel shows the best match so far.
	local known = best[player]
	if not known then
		local data = ProgressionService.Get(player)
		known = if data then data.badgeBest else {}
		if data then
			best[player] = known
		end
	end
	if value > (known[event] or 0) then
		known[event] = value
		ProgressionService.Mutate(player, function(mutable)
			mutable.badgeBest[event] = math.max(value, mutable.badgeBest[event] or 0)
			return true
		end)
	end
	for _, def in LIST do
		if def.Event == event and value >= def.Goal then
			unlock(player, def.Id)
		end
	end
end

-- Different days on which this player was here; they need not be in a row.
local dayCount: { [Player]: { day: number, total: number } } = {}
local function daysPlayed(player: Player): number
	local today = (os.time() + WIB_OFFSET) // 86400
	local known = dayCount[player]
	if known and known.day == today then
		return known.total
	end
	local total = 0
	ProgressionService.Mutate(player, function(mutable)
		total = mutable.daysPlayed
		if mutable.lastPlayDay >= today then
			return false
		end
		total += 1
		mutable.lastPlayDay = today
		mutable.daysPlayed = total
		return true
	end)
	if total > 0 and player.Parent then
		dayCount[player] = { day = today, total = total }
	end
	return total
end

local function lifetime(player: Player): any
	local stats: any = PlayerStatsService.GetLifetime(player)
	if stats then
		stats = table.clone(stats)
		stats.daysPlayed = daysPlayed(player)
	end
	return stats
end

-- A night survived in the same team as a Roblox friend.
local function checkFriends(player: Player)
	local data = ProgressionService.Get(player)
	local group = GroupService.GetGroupOf(player)
	if not group or not data or data.achievements.Friends then
		return
	end
	for _, userId in table.clone(group.members) do
		if userId ~= player.UserId and Players:GetPlayerByUserId(userId) then
			local ok, friends = pcall(function()
				return (player :: any):IsFriendsWithAsync(userId)
			end)
			if ok and friends then
				progress(player, "Friends", 1)
				return
			end
		end
	end
end

local function checkStats(player: Player)
	local stats: any = lifetime(player)
	if not stats then
		return
	end
	for _, def in LIST do
		if def.Stat and (stats[def.Stat] or 0) >= def.Goal then
			unlock(player, def.Id)
		end
	end
	if stats.successfulEscapes > 0 and stats.ctfVictories > 0 then
		unlock(player, "AllWays")
	end
end

local function poll(player: Player)
	checkStats(player) -- also covers data that loaded after the stat changed
	local group = GroupService.GetGroupOf(player)
	if not group or not SessionService.GetSessionId() then
		return
	end
	local track = trackOf(player.UserId)
	for _, other in Players:GetPlayers() do
		if other ~= player and AllianceService.IsAllied(player, other) then
			track.allied = true
		end
	end
	local base = BaseService.GetBaseOf(group)
	if base then
		progress(player, "Pieces", #base.pieceIds)
	end
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not root or not root:IsA("BasePart") then
		return
	end
	local visited = 0
	for _, zone in WorldConfig.Zones do
		if zone.Kind == "District" then
			local offset = Vector2.new(root.Position.X, root.Position.Z) - zone.Center
			if offset.Magnitude <= zone.Radius then
				track.zones[zone.Id] = true
			end
			if track.zones[zone.Id] then
				visited += 1
			end
		end
	end
	progress(player, "Explored", visited)
end

function AchievementService.Init() end

-- The badge panel shows how far a player is; only lifetime counters, the rest counts inside one match.
local function sendProgress(player: Player)
	local stats: any = lifetime(player)
	if stats and requestLimiter:check(player) then
		local values: { [string]: number } = {
			successfulEscapes = stats.successfulEscapes or 0, -- both ways
			ctfVictories = stats.ctfVictories or 0,
		}
		local data = ProgressionService.Get(player)
		local bests: { [string]: number } = if data then data.badgeBest else {}
		for _, def in LIST do
			if def.Stat then
				values[def.Stat] = stats[def.Stat] or 0
			elseif def.Event then
				values["best:" .. def.Event] = bests[def.Event] or 0
			end
		end
		Remotes.get("BadgeProgress"):FireClient(player, values)
	end
end

function AchievementService.Start()
	Remotes.get("RequestBadges").OnServerEvent:Connect(sendProgress)
	Remotes.get("BadgesSeen").OnServerEvent:Connect(function(player: Player)
		if not seenLimiter:check(player) then
			return
		end
		ProgressionService.Mutate(player, function(mutable)
			local now = os.time()
			if mutable.badgesSeenAt >= now then
				return false
			end
			mutable.badgesSeenAt = now
			return true
		end)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		requestLimiter:clear(player)
		seenLimiter:clear(player)
		dayCount[player] = nil
		best[player] = nil
	end)
	NightRecordService.NightSurvived:Connect(function(player: Player)
		local track = trackOf(player.UserId)
		track.nights += 1
		progress(player, "Nights", track.nights)
		checkStats(player)
		checkFriends(player) -- yields
	end)
	VictoryService.Recorded:Connect(function(victory: VictoryService.Victory)
		-- deferred so that the stat listeners of this signal have run first
		task.defer(function()
			for _, userId in victory.playerIds do
				local player = Players:GetPlayerByUserId(userId)
				if player then
					checkStats(player)
					if
						victory.type == "Flee"
						and #victory.playerIds >= 2
						and trackOf(userId).allied
					then
						progress(player, "Social", 1)
					end
				end
			end
		end)
	end)
	SessionService.Wiped:Connect(function()
		table.clear(tracks)
	end)
	ProgressionService.Loaded:Connect(function(player: Player)
		local data = ProgressionService.Get(player)
		if data then
			for _, def in LIST do
				if data.achievements[def.Id] then
					awardBadge(player.UserId, def.BadgeId) -- retry a badge that failed earlier
				end
			end
		end
		checkStats(player)
	end)
	task.spawn(function()
		while true do
			task.wait(CHECK_SECONDS)
			for _, player in Players:GetPlayers() do
				poll(player)
			end
		end
	end)
end

return AchievementService
