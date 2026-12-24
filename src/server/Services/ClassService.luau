--!strict
-- ClassService (L12, GDD Phase 2 Bab 4.5-4.9): class ownership, the active class and its modifiers.
--
-- Data lives in PlayerProgression (classes, activeClass, classReceipts) and changes only through
-- ProgressionService.Mutate, so money and level are saved or lost together. No store of its own.
--
-- Rules (do not weaken):
--   * The active class is chosen in the lobby and LOCKED when a session starts: modifiers exist only for players
--     in that snapshot, only until the next Lobby. In the lobby every modifier is 0. Match servers start before
--     the saved data of everybody has arrived: such a player is locked once, when the data loads.
--   * Levels are bought one at a time and need the rank of ClassConfig, on the Coins AND the Robux path. A client
--     can open a Developer Product prompt by itself, so ProcessReceipt checks both again.
--   * The first class (level 1) is free while the player owns none.
--   * A receipt id is stored in classReceipts in the same commit as the level; PurchaseGranted only after Flush.
--     A receipt that can not be applied (already owned at that level or higher, rank too low, previous level
--     missing) is consumed and its CoinCost is refunded in Coins (idempotent `ClassRefund` reward id), so
--     Roblox never retries it forever and a duplicate purchase is never lost.
--
-- Remotes: RequestClass, ClassSelect(classId), ClassUnlock(classId, currency), ClassUpgrade(classId, level,
-- currency) C->S; ClassUpdated, ClassResult S->C. The client never sends a price.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local ClassConfig = require(ReplicatedStorage.Shared.ClassConfig)
local ClassMath = require(ReplicatedStorage.Shared.ClassMath)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local ClassModifiers = require(ServerScriptService.Systems.ClassModifiers)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local Services = ServerScriptService.Services
local InventoryService = require(Services.InventoryService)
local ProgressionService = require(Services.ProgressionService)
local RewardService = require(Services.RewardService)
local SessionService = require(Services.SessionService)
local ShopService = require(Services.ShopService)
local TelemetryService = require(Services.TelemetryService)

type Locked = { classId: string, level: number, modifiers: { [string]: number } }

local ClassService = {}

local updatedRemote: RemoteEvent
local resultRemote: RemoteEvent
local limiter = RateLimiter.new(8, 10)
local requestLimiter = RateLimiter.new(6, 10)
local locked: { [number]: Locked } = {} -- this session's snapshot
local decided: { [number]: boolean } = {} -- the class (or having none) is settled for this session
local busy: { [number]: boolean } = {}

local function inLobby(player: Player): boolean
	return SessionService.GetState() == "Lobby" or SessionService.IsSpectator(player)
end

function ClassService.GetModifier(player: Player, stat: string): number
	local entry = locked[player.UserId]
	return if entry then entry.modifiers[stat] or 0 else 0
end

local function push(player: Player)
	local data = ProgressionService.Get(player)
	local entry = locked[player.UserId]
	updatedRemote:FireClient(player, {
		available = data ~= nil,
		classes = if data then data.classes else {},
		activeClass = if data then data.activeClass else nil,
		rank = if data then data.level else 1,
		coins = if data then data.coins else 0,
		lockedClass = if entry then entry.classId else nil,
		modifiers = if entry then entry.modifiers else {},
	})
	-- Visible to others in the lobby only: during a session nobody may pick targets by class (Bab 4.8).
	local show = if data and SessionService.GetState() == "Lobby" then data.activeClass else nil
	player:SetAttribute("LobbyClass", show)
end

local function reply(player: Player, ok: boolean, reason: string?, classId: string?)
	resultRemote:FireClient(player, { ok = ok, reason = reason, classId = classId })
end

-- Once per player and session, as soon as the saved data is there. A rejoin never changes the class.
local function lock(player: Player)
	local data = ProgressionService.Get(player)
	if not data or decided[player.UserId] then
		return
	end
	decided[player.UserId] = true
	local classId = data.activeClass
	local def = if classId then ClassConfig.Classes[classId] else nil
	local owned = if classId then data.classes[classId] else nil
	if def and owned then
		locked[player.UserId] = {
			classId = def.Id,
			level = owned,
			modifiers = ClassMath.Modifiers(def.Levels, owned, ClassConfig.Caps),
		}
		TelemetryService.Log("class_lock", {
			userId = player.UserId,
			classId = def.Id,
			level = owned,
			sessionId = SessionService.GetSessionId(),
		})
	end
end

local function clearLocks()
	table.clear(locked)
	table.clear(decided)
end

local function refresh(player: Player)
	push(player)
	InventoryService.SendSnapshot(player) -- bag size may have changed
end

local function lockAll()
	clearLocks()
	for _, player in Players:GetPlayers() do
		lock(player)
		refresh(player)
	end
end

local function unlockAll()
	clearLocks()
	for _, player in Players:GetPlayers() do
		refresh(player)
	end
end

local function onLoaded(player: Player)
	local state = SessionService.GetState()
	if (state == "Starting" or state == "InSession") and not decided[player.UserId] then
		lock(player)
		refresh(player)
	else
		push(player)
	end
end

local function record(player: Player, classId: string, level: number, source: string, price: number)
	TelemetryService.Log("class_purchase", {
		userId = player.UserId,
		classId = classId,
		level = level,
		source = source,
		price = price,
	})
end

local function onSelect(player: Player, classId: any)
	if type(classId) ~= "string" or not limiter:check(player) then
		return
	end
	if not ClassConfig.Classes[classId] then
		reply(player, false, "BadClass", nil)
	elseif not inLobby(player) then
		reply(player, false, "NotInLobby", classId)
	elseif not ProgressionService.IsAvailable(player) then
		reply(player, false, "Unavailable", classId)
	else
		local ok = ProgressionService.Mutate(player, function(data)
			if not data.classes[classId] then
				return false
			end
			data.activeClass = classId
			return true
		end)
		push(player)
		reply(player, ok, if ok then nil else "Locked", classId)
	end
end

local function purchase(player: Player, classId: any, target: any, currency: any)
	if
		type(classId) ~= "string"
		or type(target) ~= "number"
		or (currency ~= "Coins" and currency ~= "Robux")
		or not limiter:check(player)
	then
		return
	end
	local def = ClassConfig.Classes[classId]
	if not def then
		reply(player, false, "BadClass", nil)
		return
	end
	if not inLobby(player) then
		reply(player, false, "NotInLobby", classId)
		return
	end
	local data = ProgressionService.Get(player)
	if not data or busy[player.UserId] then
		reply(player, false, if data then "Busy" else "Unavailable", classId)
		return
	end
	local reason = ClassMath.CheckStep(data.classes[classId] or 0, target, ClassConfig.MaxLevel)
	if not reason and data.level < def.Levels[target].RequiredRank then
		reason = "RankTooLow"
	end
	if reason then
		reply(player, false, reason, classId)
		return
	end
	local step = def.Levels[target]
	local free = target == 1 and next(data.classes) == nil

	if currency == "Robux" and not free then
		if step.ProductId <= 0 then
			reply(player, false, "NotForSale", classId)
			return
		end
		local ok = pcall(function()
			MarketplaceService:PromptProductPurchase(player, step.ProductId)
		end)
		reply(player, ok, if ok then "Prompted" else "Unavailable", classId)
		return
	end

	local price = if free then 0 else step.CoinCost
	busy[player.UserId] = true
	local poor = false
	-- One commit, no yield: Coins and level change together.
	local bought = ProgressionService.Mutate(player, function(fresh)
		if (fresh.classes[classId] or 0) ~= target - 1 then
			return false
		end
		if fresh.coins < price then
			poor = true
			return false
		end
		fresh.coins -= price
		fresh.classes[classId] = target
		if not fresh.activeClass then
			fresh.activeClass = classId
		end
		return true
	end)
	if bought then
		record(player, classId, target, if free then "Free" else "Coins", price)
		push(player)
		ProgressionService.Flush(player) -- a failed save is retried by the autosave
	end
	busy[player.UserId] = nil
	reply(
		player,
		bought,
		if bought then nil elseif poor then "NotEnoughCoins" else "Unavailable",
		classId
	)
end

local function refundRewardId(receiptId: string): string
	local suffix = if string.sub(receiptId, 1, 3) == "RB:"
		then string.sub(receiptId, 4)
		else receiptId
	local id = "CR:" .. suffix
	if #id > 64 then
		id = string.sub(id, 1, 64)
	end
	return id
end

-- true = the receipt is granted (or compensated) AND saved. false = Roblox delivers it again later.
local function onReceipt(
	player: Player,
	receiptId: string,
	classId: string,
	target: number
): boolean
	local def = ClassConfig.Classes[classId]
	local outcome = "Wait"
	ProgressionService.Mutate(player, function(data)
		if data.classReceipts[receiptId] then
			outcome = "Duplicate"
			return false
		end
		local owned = data.classes[classId] or 0
		if owned == target - 1 and data.level >= def.Levels[target].RequiredRank then
			data.classes[classId] = target
			data.activeClass = data.activeClass or classId
			data.classReceipts[receiptId] = os.time()
			outcome = "Granted"
			return true
		end
		-- Already owned at this level or higher (a second purchase, or bought with Coins while the
		-- prompt was open), or this receipt can not skip a level / the rank gate. Never retry forever:
		-- the receipt is consumed and its CoinCost refunded in Coins through RewardService.
		outcome = "Refund"
		return false
	end)
	if outcome == "Wait" then
		return false
	end
	if outcome == "Refund" then
		local coinCost = def.Levels[target].CoinCost
		local refund = RewardService.Grant(player, {
			rewardId = refundRewardId(receiptId),
			source = "ClassRefund",
			coins = coinCost,
		})
		if refund.status ~= "Granted" and refund.status ~= "Duplicate" then
			return false
		end
		local stored = false
		ProgressionService.Mutate(player, function(data)
			if data.classReceipts[receiptId] then
				stored = true
				return false
			end
			data.classReceipts[receiptId] = os.time()
			stored = true
			return true
		end)
		if not stored then
			return false
		end
		outcome = "Refunded"
	end
	if not ProgressionService.Flush(player) then
		return false
	end
	if outcome ~= "Duplicate" then
		record(
			player,
			classId,
			target,
			if outcome == "Granted" then "Robux" else "Robux_refund",
			if outcome == "Refunded" then def.Levels[target].CoinCost else 0
		)
		push(player)
		reply(player, true, nil, classId)
	end
	return true
end

function ClassService.Init()
	updatedRemote = Remotes.get("ClassUpdated")
	resultRemote = Remotes.get("ClassResult")
	for classId, def in ClassConfig.Classes do
		for index, step in def.Levels do
			if step.ProductId > 0 then
				ShopService.RegisterProductHandler(step.ProductId, function(player, receiptId)
					return onReceipt(player, receiptId, classId, index)
				end)
			end
		end
	end
	ClassModifiers.SetResolver(ClassService.GetModifier)
end

function ClassService.Start()
	Remotes.get("RequestClass").OnServerEvent:Connect(function(player: Player)
		if requestLimiter:check(player) then
			push(player)
		end
	end)
	Remotes.get("ClassSelect").OnServerEvent:Connect(onSelect)
	Remotes.get("ClassUnlock").OnServerEvent
		:Connect(function(player: Player, classId: any, currency: any)
			purchase(player, classId, 1, currency)
		end)
	Remotes.get("ClassUpgrade").OnServerEvent
		:Connect(function(player: Player, classId: any, target: any, currency: any)
			if target ~= 1 then
				purchase(player, classId, target, currency)
			end
		end)
	SessionService.StateChanged:Connect(function(state: string)
		if state == "Starting" then
			lockAll()
		elseif state == "Lobby" then
			unlockAll()
		end
	end)
	ProgressionService.Loaded:Connect(onLoaded)
	Players.PlayerRemoving:Connect(function(player: Player)
		limiter:clear(player)
		requestLimiter:clear(player)
		busy[player.UserId] = nil
		-- `locked` and `decided` stay: a player who rejoins the same session keeps the class they started with.
	end)
end

return ClassService
