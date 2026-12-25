--!strict
-- OnceMissionService: the one-time missions (OnceMissionConfig). Pays through RewardService with the id Once:<Id>, which is
-- never pruned, so every mission pays once per account.
-- Invites: a new player who came through somebody's invite is written down under the inviter (own DataStore), because the
-- inviter can be on another server or offline. The inviter claims the reward in the lobby.
-- Remotes: OnceRequest (C->S), OnceClaim (C->S: id, code?), OnceState (S->C).

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local PolicyService = game:GetService("PolicyService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local CONFIG = require(ReplicatedStorage.Shared.OnceMissionConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Systems = ServerScriptService.Systems
local CommunityCode: string = require(Systems.CommunityCode)
local RateLimiter = require(Systems.RateLimiter)
local StoreName = require(Systems.StoreName)
local Services = ServerScriptService.Services
local ProgressionService = require(Services.ProgressionService)
local RewardService = require(Services.RewardService)

export type State = {
	discord: boolean, -- this player may see the Discord mission
	invited: boolean, -- a new player joined through this player's invite
	id: string?, -- answer to a claim
	code: string?, -- "Claimed" | "Already" | "NotReady" | "WrongCode" | "Unavailable"
	coins: number?,
}

local OnceMissionService = {}

local requestLimiter = RateLimiter.new(4, 10)
local claimLimiter = RateLimiter.new(6, 30) -- also keeps somebody from guessing the code
local discordAllowed: { [Player]: boolean } = {}
local invited: { [Player]: boolean } = {}
local store: any = nil

local function keyOf(userId: number): string
	return "Inviter_" .. userId
end

local function getStore(): any
	if not store then
		local ok, result = pcall(function()
			return DataStoreService:GetDataStore(StoreName(CONFIG.StoreName))
		end)
		store = if ok then result else nil
	end
	return store
end

local function clean(text: string): string
	return string.lower((string.gsub(text, "%s", "")))
end

local function mayUseDiscord(player: Player): boolean
	if CommunityCode == "" then
		return false
	end
	if discordAllowed[player] == nil then
		local ok, policy: any = pcall(function()
			return PolicyService:GetPolicyInfoForPlayerAsync(player)
		end)
		if not ok or type(policy) ~= "table" then
			return false -- asked again next time
		end
		local list = policy.AllowedExternalLinkReferences
		discordAllowed[player] = type(list) == "table" and table.find(list, "Discord") ~= nil
	end
	return discordAllowed[player]
end

local function claimedAlready(player: Player, id: string): boolean
	local data = ProgressionService.Get(player)
	return data ~= nil and data.onceMissions[id] ~= nil
end

local function hasInvited(player: Player): boolean
	if invited[player] then
		return true
	end
	local target = getStore()
	if not target or claimedAlready(player, "Invite") then
		return false
	end
	local ok, record = pcall(function()
		return target:GetAsync(keyOf(player.UserId))
	end)
	if ok and type(record) == "table" and next(record) ~= nil and player.Parent then
		invited[player] = true
	end
	return invited[player] == true
end

local function send(player: Player, id: string?, code: string?, coins: number?)
	local state: State = {
		discord = mayUseDiscord(player),
		invited = hasInvited(player),
		id = id,
		code = code,
		coins = coins,
	}
	if player.Parent then
		Remotes.get("OnceState"):FireClient(player, state)
	end
end

-- Returns the answer code and the Coins paid.
function OnceMissionService.Claim(player: Player, id: string, code: string?): (string, number?)
	local def = CONFIG.ById[id]
	if not def or not ProgressionService.IsAvailable(player) then
		return "Unavailable"
	end
	if claimedAlready(player, id) then
		return "Already"
	end
	if id == "Discord" then
		if not mayUseDiscord(player) then
			return "Unavailable"
		elseif type(code) ~= "string" or #code > 40 or clean(code) ~= clean(CommunityCode) then
			return "WrongCode"
		end
	elseif id == "Invite" and not hasInvited(player) then
		return "NotReady"
	end
	local paid = RewardService.Grant(
		player,
		{ rewardId = "Once:" .. id, source = "Once", coins = def.Coins }
	)
	if paid.status ~= "Granted" and paid.status ~= "Duplicate" then
		return "Unavailable"
	end
	ProgressionService.Mutate(player, function(mutable)
		mutable.onceMissions[id] = os.time()
		return true
	end)
	return if paid.status == "Granted" then "Claimed" else "Already", paid.coins
end

-- A brand new player who came through an invite: remember it for the inviter.
function OnceMissionService.CountInvite(player: Player)
	local ok, joinData: any = pcall(function()
		return player:GetJoinData()
	end)
	local inviter = if ok and type(joinData) == "table" then joinData.ReferredByPlayerId else nil
	if type(inviter) ~= "number" or inviter <= 0 or inviter == player.UserId then
		return
	end
	local data = ProgressionService.Get(player)
	local now = os.time()
	if not data or (data.firstSeenAt ~= 0 and now - data.firstSeenAt > CONFIG.NewPlayerSeconds) then
		return
	end
	local target = getStore()
	if not target then
		return
	end
	local id = tostring(player.UserId)
	local saved, err = pcall(function()
		target:UpdateAsync(keyOf(inviter), function(old: any)
			local record = if type(old) == "table" then old else {}
			local count = 0
			for _ in record do
				count += 1
			end
			if record[id] or count >= CONFIG.MaxInvitees then
				return nil
			end
			record[id] = now
			return record
		end)
	end)
	if not saved then
		warn("[OnceMissionService] invite not saved: " .. tostring(err))
		return
	end
	local here = Players:GetPlayerByUserId(inviter)
	if here then
		invited[here] = true
		send(here)
	end
end

function OnceMissionService.Init() end

function OnceMissionService.Start()
	Remotes.get("OnceRequest").OnServerEvent:Connect(function(player: Player)
		if requestLimiter:check(player) then
			send(player)
		end
	end)
	Remotes.get("OnceClaim").OnServerEvent:Connect(function(player: Player, id: any, code: any)
		if type(id) ~= "string" or not claimLimiter:check(player) then
			return
		end
		local answer, coins =
			OnceMissionService.Claim(player, id, if type(code) == "string" then code else nil)
		send(player, id, answer, coins)
	end)
	ProgressionService.Loaded:Connect(OnceMissionService.CountInvite)
	Players.PlayerRemoving:Connect(function(player: Player)
		requestLimiter:clear(player)
		claimLimiter:clear(player)
		discordAllowed[player] = nil
		invited[player] = nil
	end)
end

return OnceMissionService
