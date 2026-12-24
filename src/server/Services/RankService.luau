--!strict
-- RankService (L3; the GDD calls this part of ProgressionService, kept separate so the L1 store
-- stays small). Listens to core signals, pays XP through RewardService and keeps data.level.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local CONFIG = require(ReplicatedStorage.Shared.ProgressionConfig)
local RankMath = require(ReplicatedStorage.Shared.RankMath)
local Services = ServerScriptService.Services
local BaseService = require(Services.BaseService)
local CraftingService = require(Services.CraftingService)
local GroupService = require(Services.GroupService)
local MonsterService = require(Services.MonsterService)
local NightRecordService = require(Services.NightRecordService)
local PhaseService = require(Services.PhaseService)
local ProgressionService = require(Services.ProgressionService)
local RewardService = require(Services.RewardService)
local SessionService = require(Services.SessionService)
local VictoryService = require(Services.VictoryService)

local RankService = {}

local counts: { [string]: number } = {} -- per-session limits, key includes the session id

local function grant(player: Player, source: string, amount: number, key: string?)
	local sessionId = SessionService.GetSessionId()
	if sessionId then
		RewardService.Grant(player, {
			rewardId = `{source}:{sessionId}:{key or ""}`,
			source = source,
			xp = amount,
		})
	end
end

-- Pays each level not yet rewarded, then stores it. Safe to call any time.
local function sync(player: Player)
	local data = ProgressionService.Get(player)
	if not data then
		return
	end
	local target = RankMath.FromXp(data.xp, CONFIG)
	for level = data.level + 1, target do
		local newTier = RankMath.Tier(level, CONFIG.Tiers) ~= RankMath.Tier(level - 1, CONFIG.Tiers)
		local paid = RewardService.Grant(player, {
			rewardId = "Level:" .. level,
			source = "RankUp",
			coins = CONFIG.LevelCoins + (if newTier then CONFIG.TierBonusCoins else 0),
		})
		if paid.status ~= "Granted" and paid.status ~= "Duplicate" then
			return -- retried on the next XP grant or load
		end
		ProgressionService.Mutate(player, function(mutable)
			mutable.level = level
			return true
		end)
	end
end

-- Counts one more event and returns its number, or nil once the limit is reached.
local function nextCount(player: Player, kind: string, limit: number): number?
	local key = `{SessionService.GetSessionId()}:{player.UserId}:{kind}`
	local n = (counts[key] or 0) + 1
	if n > limit then
		return nil
	end
	counts[key] = n
	return n
end

function RankService.Init() end

function RankService.Start()
	ProgressionService.Loaded:Connect(sync)
	RewardService.Granted:Connect(function(player: Player, entry: RewardService.LogEntry)
		if entry.xp > 0 then
			sync(player)
		end
	end)
	NightRecordService.NightSurvived:Connect(function(player: Player, night: number)
		grant(player, "XpNight", CONFIG.Xp.Night, tostring(night))
	end)
	NightRecordService.Defeated:Connect(function(killer: Player)
		local n = nextCount(killer, "defeat", CONFIG.DefeatsPerSession)
		if n then
			grant(killer, "XpDefeat", CONFIG.Xp.Defeat, tostring(n))
		end
	end)
	MonsterService.MonsterKilled:Connect(function(defId: string, killer: Player?)
		local phase = PhaseService.GetPhase()
		if not killer or not phase or defId == "WildBoar" then
			return
		end
		local n = nextCount(killer, "mob" .. phase.night, CONFIG.MonstersPerNight)
		if n then
			grant(killer, "XpMonster", CONFIG.Xp.Monster, `{phase.night}:{n}`)
		end
	end)
	CraftingService.Crafted:Connect(function(player: Player, _recipeId: string, itemId: string)
		grant(player, "XpCraft", CONFIG.Xp.Craft, itemId) -- the id makes it once per item per session
	end)
	BaseService.Claimed:Connect(function(base: any)
		for _, player in Players:GetPlayers() do
			local group = GroupService.GetGroupOf(player)
			if group and group.id == base.ownerGroupId then
				grant(player, "XpBase", CONFIG.Xp.BaseClaim)
			end
		end
	end)
	VictoryService.Recorded:Connect(function(victory: VictoryService.Victory)
		local amount = (CONFIG.Xp :: { [string]: number })[victory.type]
		if not amount then
			return
		end
		for _, userId in victory.playerIds do
			local player = Players:GetPlayerByUserId(userId)
			if player then
				grant(
					player,
					"XpVictory",
					amount,
					`{victory.type}{math.floor(victory.sessionTime)}`
				)
			end
		end
	end)
	SessionService.Eliminated:Connect(function(player: Player)
		grant(player, "XpSession", CONFIG.Xp.Session)
	end)
	SessionService.Ended:Connect(function()
		for _, player in Players:GetPlayers() do
			if GroupService.GetGroupOf(player) then
				grant(player, "XpSession", CONFIG.Xp.Session)
			end
		end
		task.spawn(ProgressionService.FlushAll, false)
	end)
end

return RankService
