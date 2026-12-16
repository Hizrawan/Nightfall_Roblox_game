--!strict
-- AchievementService (L4): listens only. Saves to PlayerProgression.achievements, pays Coins through
-- RewardService and awards the Roblox Badge when one is configured.

local BadgeService = game:GetService("BadgeService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local LIST = require(ReplicatedStorage.Shared.AchievementConfig)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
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

local AchievementService = {}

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

-- value of an in-session event, or of a lifetime stat
local function progress(player: Player, event: string, value: number)
	for _, def in LIST do
		if def.Event == event and value >= def.Goal then
			unlock(player, def.Id)
		end
	end
end

local function checkStats(player: Player)
	local stats: any = PlayerStatsService.GetLifetime(player)
	if not stats then
		return
	end
	for _, def in LIST do
		if def.Stat and (stats[def.Stat] or 0) >= def.Goal then
			unlock(player, def.Id)
		end
	end
	if stats.successfulEscapes > 0 and stats.ctfVictories > 0 and stats.surrenderVictories > 0 then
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
	local visitedAll = true
	for _, zone in WorldConfig.Zones do
		if zone.Phase == 1 then
			local offset = Vector2.new(root.Position.X, root.Position.Z) - zone.Center
			if offset.Magnitude <= zone.Radius then
				track.zones[zone.Id] = true
			end
			visitedAll = visitedAll and track.zones[zone.Id] == true
		end
	end
	if visitedAll then
		progress(player, "Explored", 1)
	end
end

function AchievementService.Init() end

function AchievementService.Start()
	NightRecordService.NightSurvived:Connect(function(player: Player)
		local track = trackOf(player.UserId)
		track.nights += 1
		progress(player, "Nights", track.nights)
		checkStats(player)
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
