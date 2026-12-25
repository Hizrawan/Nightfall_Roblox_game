--!strict
-- ShopService (L8, GDD Phase 2 Bab 8.2, 15.4, 15.5): the lobby shop. It sells the cosmetics of ShopConfig for Coins
-- or Robux and hands them to CosmeticService. It has NO DataStore of its own: Coins live in PlayerProgression,
-- items and Robux receipts in PlayerCosmetics (separate stores, GDD 15.2).
--
-- Remotes (one per action): RequestShop (C->S) -> ShopUpdated (S->C, offers with the SERVER's prices, Featured,
-- rotation countdown); ShopPurchase(itemId, payWith?) (C->S) -> ShopResult (S->C). The client never sends a price;
-- payWith only chooses between the two prices ShopConfig has for the item. Validation ladder (GDD 21.1): types -> rate limit -> shop enabled ->
-- offer exists -> lobby state -> busy -> data available -> not owned -> currency rules -> atomic execution.
--
-- COINS (instant). Everything between the checks and the grant is synchronous (no yield), so nothing can change in
-- between: one Progression Mutate takes the Coins and writes the idempotency key `Shop:<itemId>` into
-- appliedRewardIds in the SAME commit, then CosmeticService.Grant gives the item. If the grant answers anything but
-- Granted the Coins are refunded in the same synchronous run (and the key removed). Only then does the code yield:
-- it saves the ITEM first and the Coins second, so a crash between the two saves can only give a free item, never
-- take Coins without the item. If the key exists but the item is not owned (a crash or failed save after the
-- debit), the next purchase attempt completes the purchase WITHOUT charging again.
--
-- ROBUX (Developer Products, GDD 8.2, 15.5). ShopPurchase only opens the Roblox prompt (after the same checks);
-- the grant happens in ProcessReceipt, the only callback of the game (never set it anywhere else), which MUST be
-- idempotent: the receipt id `RB:<PurchaseId>` is stored in PlayerCosmetics.receipts in the same commit as the item
-- (CosmeticService.Grant), a repeated receipt answers Duplicate, and PurchaseGranted is returned only AFTER
-- CosmeticService.Flush saved it. Anything uncertain (player not here, data not loaded, unknown product, failed
-- save) answers NotProcessedYet and Roblox retries later; money is never lost, an item can not be granted twice.
-- Receipts are processed in any session state; only the prompt itself needs the lobby.
--
-- Meta service: it only reads session state and listens to nothing, and no core service calls it.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local ShopConfig = require(ReplicatedStorage.Shared.ShopConfig)
local ShopMath = require(ReplicatedStorage.Shared.ShopMath)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local Services = ServerScriptService.Services
local CosmeticService = require(Services.CosmeticService)
local ProgressionService = require(Services.ProgressionService)
local RewardService = require(Services.RewardService)
local SessionService = require(Services.SessionService)
local TelemetryService = require(Services.TelemetryService)

export type LogEntry = {
	time: number,
	userId: number,
	itemId: string,
	currency: string,
	price: number,
	source: string, -- "ShopCoins" | "ShopRobux"
	saved: boolean,
	sessionId: string?,
	purchaseId: string?, -- Robux: the Roblox PurchaseId, to compare with the Creator Dashboard
	note: string?,
}

local CONFIG = GameConfig.Shop

local ShopService = {}

-- Fires (player, itemId, currency, price) after an item was bought (Coins) or a Robux purchase was granted.
ShopService.Purchased = Signal.new()
-- L11: fires (player) when a player opens / refreshes the shop (RequestShop passed the rate limit). Metrics only.
ShopService.Viewed = Signal.new()

local updatedRemote: RemoteEvent
local requestRemote: RemoteEvent
local purchaseRemote: RemoteEvent
local resultRemote: RemoteEvent
local requestLimiter = RateLimiter.new(CONFIG.RequestRateLimit.Max, CONFIG.RequestRateLimit.Window)
local purchaseLimiter =
	RateLimiter.new(CONFIG.PurchaseRateLimit.Max, CONFIG.PurchaseRateLimit.Window)

local busy: { [number]: boolean } = {} -- one Coins purchase per player at a time
-- Receipts that were granted in memory but whose save failed: Roblox will deliver them again, the retry then sees
-- "Duplicate", and this table is how it knows the purchase was never audited / announced yet.
local unsavedReceipts: { [string]: boolean } = {}
local logEntries: { LogEntry } = {}

-- L12: Developer Products sold by other services. ProcessReceipt stays the only callback (here).
local productHandlers: { [number]: (Player, string) -> boolean } = {}

-- Featured slot of the current period, recomputed when the period changes.
local featuredKey: number? = nil
local featuredSet: { [string]: boolean } = {}

local function periodKeyAt(now: number): number
	return ShopMath.PeriodKey(now, CONFIG.UtcOffsetHours, CONFIG.FeaturedRotation)
end

local function featuredAt(now: number): { [string]: boolean }
	local key = periodKeyAt(now)
	if key ~= featuredKey then
		local pool: { string } = {}
		for _, offer in ShopConfig.Offers do
			if offer.Pool then
				table.insert(pool, offer.ItemId)
			end
		end
		local set: { [string]: boolean } = {}
		for _, itemId in ShopMath.FeaturedIds(pool, key, CONFIG.FeaturedCount) do
			set[itemId] = true
		end
		featuredSet = set
		featuredKey = key
	end
	return featuredSet
end

-- What the player pays RIGHT NOW. The only place a price is computed for a purchase.
local function priceOf(offer: ShopConfig.Offer, featured: boolean): number
	if offer.Currency == "Coins" then
		return ShopMath.CoinPrice(offer.Price, featured, CONFIG.FeaturedCoinDiscount)
	end
	return offer.Price
end

local function buildPayload(): ShopMath.ShopPayload
	if not CONFIG.Enabled then
		return { enabled = false, offers = {}, secondsToRotation = 0 }
	end
	local now = os.time()
	local set = featuredAt(now)
	local offers: { ShopMath.OfferPayload } = {}
	for _, offer in ShopConfig.Offers do
		local featured = set[offer.ItemId] == true
		table.insert(offers, {
			itemId = offer.ItemId,
			currency = offer.Currency,
			price = priceOf(offer, featured),
			basePrice = offer.Price,
			featured = featured,
			robuxPrice = offer.RobuxPrice,
			robuxForSale = if offer.RobuxPrice then (offer.RobuxProductId or 0) > 0 else nil,
			forSale = offer.Currency == "Coins" or (offer.ProductId ~= nil and offer.ProductId > 0),
		})
	end
	local down = GameConfig.Down
	table.insert(offers, {
		itemId = ShopConfig.ReviveId,
		currency = "Robux",
		price = down.RevivePrice,
		basePrice = math.max(down.RevivePrice, down.RevivePriceBefore),
		featured = false,
		forSale = down.ReviveProductId > 0,
	})
	return {
		enabled = true,
		offers = offers,
		secondsToRotation = ShopMath.SecondsToRotation(
			now,
			CONFIG.UtcOffsetHours,
			CONFIG.FeaturedRotation
		),
	}
end

local function reply(
	player: Player,
	ok: boolean,
	reason: string?,
	kind: string?,
	itemId: string?,
	saved: boolean?
)
	local payload: ShopMath.ResultPayload =
		{ ok = ok, reason = reason, kind = kind, itemId = itemId, saved = saved }
	resultRemote:FireClient(player, payload)
end

-- Audit trail (GDD 12, 15.5): every purchase is a log entry, a Telemetry line and a signal.
local function record(
	player: Player,
	offer: ShopConfig.Offer,
	price: number,
	source: string,
	saved: boolean,
	purchaseId: string?,
	note: string?
)
	local entry: LogEntry = {
		time = os.time(),
		userId = player.UserId,
		itemId = offer.ItemId,
		currency = offer.Currency,
		price = price,
		source = source,
		saved = saved,
		sessionId = SessionService.GetSessionId(),
		purchaseId = purchaseId,
		note = note,
	}
	table.insert(logEntries, entry)
	while #logEntries > CONFIG.LogSize do
		table.remove(logEntries, 1)
	end
	TelemetryService.Log("purchase", {
		userId = entry.userId,
		itemId = entry.itemId,
		currency = entry.currency,
		price = entry.price,
		source = entry.source,
		saved = entry.saved,
		purchaseId = entry.purchaseId,
		note = entry.note,
	})
	ShopService.Purchased:Fire(player, offer.ItemId, offer.Currency, price)
end

-- Shopping is a lobby activity (GDD 8.2): the session is in the Lobby state, or the player waits in the lobby as a
-- spectator (late join, or fled). Same rule as editing the loadout.
local function canShop(player: Player): boolean
	return SessionService.GetState() == "Lobby" or SessionService.IsSpectator(player)
end

-- Gives the Coins back after a failed grant. Synchronous (no yield). A failure here is logged loudly: it is the one
-- way a player could lose Coins, so it must be visible in the audit.
local function refund(player: Player, offer: ShopConfig.Offer, price: number)
	local key = "Shop:" .. offer.ItemId
	local ok = ProgressionService.Mutate(player, function(data)
		data.coins += price
		data.appliedRewardIds[key] = nil
		return true
	end)
	TelemetryService.Log(if ok then "purchase_refund" else "purchase_refund_FAILED", {
		userId = player.UserId,
		itemId = offer.ItemId,
		price = price,
	})
	if not ok then
		warn(
			`[ShopService] REFUND FAILED for {player.Name} ({player.UserId}): {price} Coins for {offer.ItemId}`
		)
	end
end

-- Coins purchase after every rule check. Returns (reason, saved): reason nil = bought.
local function purchaseWithCoins(
	player: Player,
	offer: ShopConfig.Offer,
	price: number
): (string?, boolean)
	local key = "Shop:" .. offer.ItemId
	local alreadyPaid = false
	local notEnough = false

	-- ---- synchronous section: no yield from here until the saves ----
	local debited = ProgressionService.Mutate(player, function(data)
		if data.appliedRewardIds[key] ~= nil then
			alreadyPaid = true -- paid before, item never arrived: complete it without charging again
			return false
		end
		if data.coins < price then
			notEnough = true
			return false
		end
		data.coins -= price
		data.appliedRewardIds[key] = os.time()
		return true
	end)
	if not debited and not alreadyPaid then
		return if notEnough then "NotEnoughCoins" else "Unavailable", false
	end

	local status = CosmeticService.Grant(player, offer.ItemId, "ShopCoins", nil)
	if status ~= "Granted" then
		-- AlreadyOwned can not happen (checked just before, no yield) and neither can Unavailable; if it does,
		-- nobody pays for nothing.
		if debited then
			refund(player, offer, price)
		end
		return "Unavailable", false
	end
	-- ---- end of the synchronous section ----

	-- Item first, Coins second (see the header). Both are always attempted.
	local itemSaved = CosmeticService.Flush(player)
	local coinsSaved = ProgressionService.Flush(player)
	local saved = itemSaved and coinsSaved
	record(
		player,
		offer,
		if debited then price else 0,
		"ShopCoins",
		saved,
		nil,
		if alreadyPaid then "completed an earlier payment" else nil
	)
	return nil, saved
end

-- ShopPurchase(itemId). Junk arguments are ignored without an answer; everything else gets exactly one ShopResult.
-- Opens the Roblox purchase window and tells the shop screen.
local function promptRobux(player: Player, id: string, productId: number?)
	if productId == nil or productId <= 0 then
		reply(player, false, "NotForSale", nil, id)
		return
	end
	local ok, err = pcall(function()
		MarketplaceService:PromptProductPurchase(player, productId)
	end)
	if not ok then
		warn(`[ShopService] could not open the purchase prompt for {id}: {tostring(err)}`)
		reply(player, false, "Unavailable", nil, id)
		return
	end
	reply(player, true, nil, "Prompted", id)
end

-- `payWith` "Robux" picks the Robux price of an offer that has both; anything else is the offer's own currency.
local function onPurchase(player: Player, itemId: any, payWith: any)
	if not ShopMath.IsItemId(itemId) then
		return
	end
	if not purchaseLimiter:check(player) then
		return
	end
	local id = itemId :: string
	if not CONFIG.Enabled then
		reply(player, false, "Disabled", nil, id)
		return
	end
	local offer = ShopConfig.ByItem[id]
	if id == ShopConfig.ReviveId then
		if not canShop(player) then
			reply(player, false, "NotInLobby", nil, id)
		elseif not ProgressionService.IsAvailable(player) then
			reply(player, false, "Unavailable", nil, id)
		else
			promptRobux(player, id, GameConfig.Down.ReviveProductId)
		end
		return
	end
	if not offer then
		reply(player, false, "BadItem", nil, id)
		return
	end
	if not canShop(player) then
		reply(player, false, "NotInLobby", nil, id)
		return
	end
	if busy[player.UserId] then
		reply(player, false, "Busy", nil, id)
		return
	end
	if not CosmeticService.IsAvailable(player) then
		reply(player, false, "Unavailable", nil, id)
		return
	end
	if CosmeticService.Owns(player, id) then
		reply(player, false, "Owned", nil, id)
		return
	end

	if offer.Currency == "Robux" then
		promptRobux(player, id, offer.ProductId)
		return
	end
	if payWith == "Robux" then
		promptRobux(player, id, if offer.RobuxPrice then offer.RobuxProductId else nil)
		return
	end

	if not ProgressionService.IsAvailable(player) then
		reply(player, false, "Unavailable", nil, id)
		return
	end
	local price = priceOf(offer, featuredAt(os.time())[id] == true)
	busy[player.UserId] = true
	local ok, reason, saved = pcall(purchaseWithCoins, player, offer, price)
	busy[player.UserId] = nil
	if not ok then
		warn(`[ShopService] purchase of {id} failed for {player.Name}: {tostring(reason)}`)
		reply(player, false, "Unavailable", nil, id)
		return
	end
	if reason then
		reply(player, false, reason :: string, nil, id)
	else
		reply(player, true, nil, "Coins", id, saved :: boolean)
	end
end

-- Idempotency key for the Coins refund of a duplicate Robux purchase. The "RB:" prefix of the cosmetic
-- receipt is replaced by "SR:" so the result is never longer than the 64-char reward id limit.
local function refundRewardId(receiptId: string): string
	local suffix = if string.sub(receiptId, 1, 3) == "RB:"
		then string.sub(receiptId, 4)
		else receiptId
	local id = "SR:" .. suffix
	if #id > 64 then
		id = string.sub(id, 1, 64)
	end
	return id
end

-- A Robux receipt arrived for an item the player already owns (a second purchase of the same product,
-- or another grant won the race). The item is not granted twice; the offer's RefundCoins are credited
-- idempotently through RewardService, and PurchaseGranted is returned only after the balance is saved.
local function compensateOwned(
	player: Player,
	offer: ShopConfig.Offer,
	receiptId: string,
	purchaseId: string,
	spent: any
): Enum.ProductPurchaseDecision
	local notYet = Enum.ProductPurchaseDecision.NotProcessedYet
	local refundCoins = offer.RefundCoins or 0
	if refundCoins <= 0 then
		return notYet
	end
	-- A receipt already in the saved record (and not waiting for a retried save) means this duplicate
	-- purchase was fully handled before: a plain replay, nothing more to pay or audit.
	if CosmeticService.HasReceipt(player, receiptId) and not unsavedReceipts[receiptId] then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	-- Refund the Coins FIRST and save progression, then record the cosmetic receipt and save it. A
	-- crash between the two saves leaves the receipt absent, so the retry finds the refund id in
	-- appliedRewardIds (Duplicate) and only finishes recording the receipt: no double refund and no
	-- lost refund. The reverse order could lose the refund forever.
	local granted = RewardService.Grant(player, {
		rewardId = refundRewardId(receiptId),
		source = "ShopRefund",
		coins = refundCoins,
	})
	if granted.status ~= "Granted" and granted.status ~= "Duplicate" then
		warn(
			`[ShopService] refund for duplicate receipt {receiptId} ({offer.ItemId}) failed ({granted.status}); will be retried`
		)
		return notYet
	end
	if not ProgressionService.Flush(player) then
		unsavedReceipts[receiptId] = true
		return notYet
	end
	local status = CosmeticService.Grant(player, offer.ItemId, "ShopRobux", receiptId)
	if status ~= "Granted" and status ~= "AlreadyOwned" and status ~= "Duplicate" then
		warn(
			`[ShopService] receipt {receiptId} for owned {offer.ItemId} could not be recorded ({status}); will be retried`
		)
		return notYet
	end
	if not CosmeticService.Flush(player) then
		unsavedReceipts[receiptId] = true
		return notYet
	end
	if status ~= "Duplicate" or unsavedReceipts[receiptId] then
		unsavedReceipts[receiptId] = nil
		record(
			player,
			offer,
			if type(spent) == "number" then spent else offer.Price,
			"ShopRobux",
			true,
			purchaseId,
			`item already owned; refunded {refundCoins} Coins`
		)
		reply(player, true, nil, "Robux", offer.ItemId, true)
	end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

local announced: { [string]: boolean } = {} -- medkit receipts already logged on this server

-- The game's only ProcessReceipt (GDD 15.5). Never throws; see the header for the contract.
local function processReceipt(receiptInfo: { [string]: any }): Enum.ProductPurchaseDecision
	local notYet = Enum.ProductPurchaseDecision.NotProcessedYet
	local receiptId = ShopMath.ReceiptId(receiptInfo.PurchaseId)
	local productId = receiptInfo.ProductId
	local offer = if type(productId) == "number" then ShopConfig.ByProductId[productId] else nil
	local handler = if type(productId) == "number" then productHandlers[productId] else nil
	if handler and receiptId then
		local buyer = Players:GetPlayerByUserId(receiptInfo.PlayerId)
		local deadline = os.clock() + CONFIG.ReceiptWaitSeconds
		while buyer and not ProgressionService.IsAvailable(buyer) do
			if buyer.Parent == nil or os.clock() >= deadline then
				return notYet
			end
			task.wait(CONFIG.ReceiptPollSeconds)
		end
		if buyer and handler(buyer, receiptId) then
			if productId == GameConfig.Down.ReviveProductId and not announced[receiptId] then
				announced[receiptId] = true
				local spent = receiptInfo.CurrencySpent
				local price = if type(spent) == "number" then spent else GameConfig.Down.RevivePrice
				local kit: ShopConfig.Offer =
					{ ItemId = ShopConfig.ReviveId, Currency = "Robux", Price = price }
				record(buyer, kit, price, "ShopRobux", true, tostring(receiptInfo.PurchaseId))
				reply(buyer, true, nil, "Robux", ShopConfig.ReviveId, true)
			end
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end
		return notYet
	end
	if not receiptId or not offer then
		warn(
			`[ShopService] receipt {tostring(receiptInfo.PurchaseId)} is for an unknown product {tostring(
				productId
			)}; not processed (fix ShopConfig, Roblox will retry)`
		)
		return notYet
	end
	local userId = receiptInfo.PlayerId
	local player = if type(userId) == "number" then Players:GetPlayerByUserId(userId) else nil
	if not player then
		return notYet -- left already; Roblox delivers it again when they rejoin
	end

	-- Receipts arrive right at join, often before the cosmetics finished loading.
	local deadline = os.clock() + CONFIG.ReceiptWaitSeconds
	while not CosmeticService.IsAvailable(player) do
		if player.Parent == nil or os.clock() >= deadline then
			return notYet
		end
		task.wait(CONFIG.ReceiptPollSeconds)
	end

	if CosmeticService.Owns(player, offer.ItemId) and (offer.RefundCoins or 0) > 0 then
		return compensateOwned(
			player,
			offer,
			receiptId,
			tostring(receiptInfo.PurchaseId),
			receiptInfo.CurrencySpent
		)
	end
	local status = CosmeticService.Grant(player, offer.ItemId, "ShopRobux", receiptId)
	if status ~= "Granted" and status ~= "AlreadyOwned" and status ~= "Duplicate" then
		warn(
			`[ShopService] receipt {receiptId} for {offer.ItemId} was not granted ({status}); will be retried`
		)
		return notYet
	end
	if status == "AlreadyOwned" and (offer.RefundCoins or 0) > 0 then
		return compensateOwned(
			player,
			offer,
			receiptId,
			tostring(receiptInfo.PurchaseId),
			receiptInfo.CurrencySpent
		)
	end
	-- PurchaseGranted only after the item and the receipt id are SAVED (GDD 15.5).
	if not CosmeticService.Flush(player) then
		unsavedReceipts[receiptId] = true
		return notYet
	end
	-- Audit and tell the player once per purchase: the first time, or the retry of a receipt whose save had failed.
	-- A plain replay (Duplicate) of an old, saved receipt only answers PurchaseGranted.
	if status ~= "Duplicate" or unsavedReceipts[receiptId] then
		unsavedReceipts[receiptId] = nil
		local spent = receiptInfo.CurrencySpent
		record(
			player,
			offer,
			if type(spent) == "number" then spent else offer.Price,
			"ShopRobux",
			true,
			tostring(receiptInfo.PurchaseId),
			if status == "AlreadyOwned" then "item was already owned" else nil
		)
		reply(player, true, nil, "Robux", offer.ItemId, true)
	end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

-- Board TopSpender: adds the Robux of a granted purchase to PlayerProgression.robuxSpent, once per receipt (the id is
-- written in the same commit). It never blocks or fails a purchase: while the progression data is not loaded the
-- amount waits in memory (lost only if the player leaves before it loads).
local pendingSpend: { [number]: { [string]: number } } = {}

local function creditSpend(player: Player, id: string, robux: number): boolean
	if not ProgressionService.IsAvailable(player) then
		return false
	end
	local added = ProgressionService.Mutate(player, function(data)
		if data.appliedRewardIds[id] then
			return false
		end
		data.appliedRewardIds[id] = os.time()
		data.robuxSpent += robux
		return nil
	end)
	if added then
		task.spawn(ProgressionService.Flush, player)
	end
	return true
end

local function countSpend(receiptInfo: { [string]: any })
	local robux = receiptInfo.CurrencySpent
	local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
	if not player or type(robux) ~= "number" or robux ~= robux or robux < 1 or robux > 1e9 then
		return
	end
	local id = string.sub("Spend:" .. tostring(receiptInfo.PurchaseId), 1, 64)
	if not creditSpend(player, id, math.floor(robux)) then
		local waiting = pendingSpend[player.UserId] or {}
		pendingSpend[player.UserId] = waiting
		waiting[id] = math.floor(robux)
	end
end

local function creditPending(player: Player)
	local waiting = pendingSpend[player.UserId]
	if waiting and ProgressionService.IsAvailable(player) then
		pendingSpend[player.UserId] = nil
		for id, robux in waiting do
			creditSpend(player, id, robux)
		end
	end
end

local function safeProcessReceipt(receiptInfo: { [string]: any }): Enum.ProductPurchaseDecision
	local ok, decision = pcall(processReceipt, receiptInfo)
	if ok then
		if decision == Enum.ProductPurchaseDecision.PurchaseGranted then
			local counted, err = pcall(countSpend, receiptInfo)
			if not counted then
				warn("[ShopService] spend total error: " .. tostring(err))
			end
		end
		return decision
	end
	warn("[ShopService] ProcessReceipt error: " .. tostring(decision))
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

-- L12: `handler(player, receiptId)` returns true only once the purchase is granted AND saved.
function ShopService.RegisterProductHandler(productId: number, handler: (Player, string) -> boolean)
	assert(
		not productHandlers[productId] and not ShopConfig.ByProductId[productId],
		"product id used twice"
	)
	productHandlers[productId] = handler
end

-- The current shop snapshot (what RequestShop answers). For tests and other server code.
function ShopService.GetPayload(): ShopMath.ShopPayload
	return buildPayload()
end

-- A copy of the most recent purchases (oldest first), optionally only one player's. For audits and tests.
function ShopService.GetLog(userId: number?): { LogEntry }
	local out: { LogEntry } = {}
	for _, entry in logEntries do
		if userId == nil or entry.userId == userId then
			table.insert(out, table.clone(entry))
		end
	end
	return out
end

function ShopService.Init()
	updatedRemote = Remotes.get("ShopUpdated")
	requestRemote = Remotes.get("RequestShop")
	purchaseRemote = Remotes.get("ShopPurchase")
	resultRemote = Remotes.get("ShopResult")
end

function ShopService.Start()
	requestRemote.OnServerEvent:Connect(function(player: Player)
		if requestLimiter:check(player) then
			ShopService.Viewed:Fire(player)
			updatedRemote:FireClient(player, buildPayload())
		end
	end)
	purchaseRemote.OnServerEvent:Connect(onPurchase)
	Players.PlayerRemoving:Connect(function(player: Player)
		requestLimiter:clear(player)
		purchaseLimiter:clear(player)
		busy[player.UserId] = nil
		pendingSpend[player.UserId] = nil
	end)
	ProgressionService.Loaded:Connect(creditPending)
	MarketplaceService.ProcessReceipt = safeProcessReceipt

	-- A server that stays up for days still rotates the Featured slot at 00:00 WIB.
	local lastKey = periodKeyAt(os.time())
	while true do
		task.wait(CONFIG.RotationCheckSeconds)
		local ok, err = pcall(function()
			local key = periodKeyAt(os.time())
			if key ~= lastKey then
				lastKey = key
				updatedRemote:FireAllClients(buildPayload())
			end
		end)
		if not ok then
			warn("[ShopService] rotation check error: " .. tostring(err))
		end
	end
end

return ShopService
