--!nocheck
-- ShopService scenario tests (L8). Runs the REAL ShopService on top of the REAL ProgressionService and the REAL
-- CosmeticService, with fake DataStores (one per store name), fake Players and a fake MarketplaceService. Run from
-- the project root:
--   lune run tests/shop_service
-- Mocks: SessionService (state, spectators, id), RewardService (the Granted signal only), TelemetryService (a log).
-- Covers the L8 acceptance ("pembelian Coins dan Robux berhasil, tidak ganda saat rejoin, dan ProcessReceipt
-- idempotent"): Coins purchases (price chosen by the server, Featured discount, atomic debit + grant, refund when the
-- grant fails, completing an earlier payment, double fire), every rejection (junk, unknown, not for sale, owned, no
-- Coins, not in the lobby, data unavailable, disabled, rate limit), the Robux prompt, ProcessReceipt (saved before
-- PurchaseGranted, replay, replay on another server, failed save, unknown product, absent player, late data,
-- already owned, any session state), and the Featured rotation push.

local process = require("@lune/process")
local task = require("@lune/task")
local Harness = require("./support/ServiceHarness")
local ShopMath = require("../src/shared/ShopMath")
local RealShopConfig = require("../src/shared/ShopConfig")

local waitFor = Harness.waitFor
local newBackend = Harness.newBackend

local passed, failed = 0, 0
local function check(name: string, condition: boolean)
	if condition then
		passed += 1
	else
		failed += 1
		print("FAIL: " .. name)
	end
end

local PROGRESSION = "PlayerProgression_v1"
local COSMETICS = "PlayerCosmetics_v1"

local FAST_PROGRESSION = {
	AutosaveSeconds = 999,
	Retries = 3,
	BackoffSeconds = 0.02,
	FlushTimeoutSeconds = 3,
	LockWaitSeconds = 0.3,
	LockRetrySeconds = 0.05,
	PushDebounceSeconds = 0.02,
}
local FAST_COSMETICS = {
	AutosaveSeconds = 999,
	Retries = 3,
	BackoffSeconds = 0.02,
	FlushTimeoutSeconds = 3,
	LockStaleSeconds = 360,
	LockWaitSeconds = 0.3,
	LockRetrySeconds = 0.05,
	PushDebounceSeconds = 0.02,
	EntitlementDelaySeconds = 0.02,
}

local NOW = 1797267600 + 3600 -- Tuesday 2026-12-15 01:00 WIB
local DAY = 86400
local PRODUCT_MOON = 1001
local PRODUCT_NIGHTWALKER = 1002
local PRODUCT_DRAKE = 1010

-- The real offers with test Developer Product ids: the two Robux items and one weapon skin have a product, every
-- other offer has none (0), whatever ids the real config holds. withProducts = false: no offer has a product.
local function shopConfigWithProducts(withProducts: boolean)
	local offers = Harness.deepClone(RealShopConfig.Offers)
	local byItem, byProduct = {}, {}
	for _, offer in offers do
		if offer.ItemId == "TrailMoon" then
			offer.ProductId = if withProducts then PRODUCT_MOON else 0
		elseif offer.ItemId == "SkinNightwalker" then
			offer.ProductId = if withProducts then PRODUCT_NIGHTWALKER else 0
		elseif offer.RobuxPrice then
			offer.RobuxProductId = 0
		end
		byItem[offer.ItemId] = offer
		if offer.ProductId and offer.ProductId > 0 then
			byProduct[offer.ProductId] = offer
		end
		if withProducts and offer.ItemId == "AxeEmberDrake" then
			offer.RobuxProductId = PRODUCT_DRAKE
			byProduct[PRODUCT_DRAKE] = {
				ItemId = offer.ItemId,
				Currency = "Robux",
				Price = offer.RobuxPrice,
				ProductId = PRODUCT_DRAKE,
				RefundCoins = offer.RefundCoins,
			}
		end
	end
	return {
		Offers = offers,
		ByItem = byItem,
		ByProductId = byProduct,
		ReviveId = RealShopConfig.ReviveId,
	}
end

local function newServer(jobId: string, backend, options)
	options = options or {}
	local control = {
		state = "Lobby",
		spectators = {},
		sessionId = "S1",
		telemetry = {},
		promptFails = false,
	}
	local marketplace = { prompts = {} }
	function marketplace:PromptProductPurchase(player, productId)
		if control.promptFails then
			error("prompt failed")
		end
		table.insert(marketplace.prompts, { player = player, productId = productId })
	end
	local shopConfig = {
		RotationCheckSeconds = 0.05,
		ReceiptWaitSeconds = 0.4,
		ReceiptPollSeconds = 0.02,
		PurchaseRateLimit = options.purchaseLimit or { Max = 100, Window = 5 },
		RequestRateLimit = options.requestLimit or { Max = 100, Window = 5 },
	}
	for key, value in options.shop or {} do
		shopConfig[key] = value
	end
	local server = Harness.newServer(jobId, backend, {
		config = {
			Progression = FAST_PROGRESSION,
			Cosmetics = FAST_COSMETICS,
			Shop = shopConfig,
			Down = options.down,
			Down = options.down,
		},
		sharedModules = { ShopConfig = shopConfigWithProducts(not options.noProducts) },
		mocks = {
			SessionService = {
				GetState = function()
					return control.state
				end,
				IsSpectator = function(player)
					return control.spectators[player.UserId] == true
				end,
				GetSessionId = function()
					return control.sessionId
				end,
			},
			TelemetryService = {
				Log = function(event, fields)
					table.insert(control.telemetry, { event = event, fields = fields })
				end,
			},
		},
		gameServices = { MarketplaceService = marketplace },
		services = { "ProgressionService", "CosmeticService", "ShopService" },
		now = NOW, -- the service reads the clock while it starts
	})
	server.control = control
	server.marketplace = marketplace
	server.prog = server.services.ProgressionService
	server.cos = server.services.CosmeticService
	server.shop = server.services.ShopService
	server.clock.now = NOW

	function server.joinPlayer(userId)
		return server.join(userId, { CharacterAppearanceLoaded = Harness.signalMock() })
	end
	function server.ready(player)
		return waitFor(function()
			return server.prog.IsAvailable(player) and server.cos.IsAvailable(player)
		end)
	end
	function server.setCoins(player, amount)
		return server.prog.Mutate(player, function(data)
			data.coins = amount
			return true
		end)
	end
	function server.coins(player)
		local data = server.prog.Get(player)
		return if data then data.coins else nil
	end
	function server.fire(remote, player, ...)
		server.remotes[remote].OnServerEvent:Fire(player, ...)
	end
	function server.results(player)
		local out = {}
		for _, push in server.pushes do
			if push.remote == "ShopResult" and push.player == player then
				table.insert(out, push.payload)
			end
		end
		return out
	end
	function server.lastResult(player)
		local all = server.results(player)
		return all[#all]
	end
	function server.shopPayloads(player)
		local out = {}
		for _, push in server.pushes do
			if push.remote == "ShopUpdated" and push.player == player then
				table.insert(out, push.payload)
			end
		end
		return out
	end
	-- Fires ShopPurchase and waits for the one answer it must produce.
	function server.buy(player, itemId, payWith)
		local before = #server.results(player)
		server.fire("ShopPurchase", player, itemId, payWith)
		waitFor(function()
			return #server.results(player) > before
		end, 2)
		return server.lastResult(player), #server.results(player) - before
	end
	function server.telemetryCount(event)
		local count = 0
		for _, line in control.telemetry do
			if line.event == event then
				count += 1
			end
		end
		return count
	end
	function server.receipt(info)
		return server.marketplace.ProcessReceipt(info)
	end
	return server
end

-- Which offers are Featured at `now`, derived independently from ShopMath.
local function featuredAt(now)
	local pool = {}
	for _, offer in RealShopConfig.Offers do
		if offer.Pool then
			table.insert(pool, offer.ItemId)
		end
	end
	local set = {}
	for _, id in ShopMath.FeaturedIds(pool, ShopMath.PeriodKey(now, 7, "Daily"), 2) do
		set[id] = true
	end
	return set
end

local featured = featuredAt(NOW)
local featuredCoins, plain1, plain2, plain3
for _, offer in RealShopConfig.Offers do
	if offer.Currency == "Coins" then
		if featured[offer.ItemId] and not featuredCoins then
			featuredCoins = offer
		elseif not featured[offer.ItemId] then
			if not plain1 then
				plain1 = offer
			elseif not plain2 then
				plain2 = offer
			elseif not plain3 then
				plain3 = offer
			end
		end
	end
end
assert(
	featuredCoins and plain1 and plain2 and plain3,
	"test setup: need featured and plain Coins offers"
)
local featuredPrice = ShopMath.CoinPrice(featuredCoins.Price, true, 0.2)

local function ownedInStore(backend, userId, itemId)
	local record = backend.stores[COSMETICS] and backend.stores[COSMETICS].data["Player_" .. userId]
	return record ~= nil and record.owned ~= nil and record.owned[itemId] ~= nil
end
local function storedCoins(backend, userId)
	local record = backend.stores[PROGRESSION]
		and backend.stores[PROGRESSION].data["Player_" .. userId]
	return if record then record.coins else nil
end
local function storedKey(backend, userId, key)
	local record = backend.stores[PROGRESSION]
		and backend.stores[PROGRESSION].data["Player_" .. userId]
	return record ~= nil and record.appliedRewardIds ~= nil and record.appliedRewardIds[key] ~= nil
end
local function newBackendSeparate()
	local backend = newBackend()
	backend.separate = true
	return backend
end

local function receiptFor(purchaseId, productId, userId)
	return {
		PurchaseId = purchaseId,
		PlayerId = userId,
		ProductId = productId,
		CurrencySpent = 99,
		CurrencyType = "Robux",
		PlaceIdWherePurchased = 1,
	}
end

-- 1. Coins purchase: the happy path ------------------------------------------------------------------------------------
do
	local backend = newBackendSeparate()
	local a = newServer("A", backend)
	local p = a.joinPlayer(1)
	check("player data loaded", a.ready(p))
	check("the Coins can be set (test helper)", a.setCoins(p, 1000))

	local bought = {}
	a.shop.Purchased:Connect(function(_, itemId, currency, price)
		table.insert(bought, `{itemId}:{currency}:{price}`)
	end)

	local result, count = a.buy(p, plain1.ItemId)
	check("buy: one answer", count == 1)
	check(
		"buy: ok, kind Coins, saved",
		result.ok == true
			and result.kind == "Coins"
			and result.itemId == plain1.ItemId
			and result.saved == true
	)
	check("buy: the item is owned", a.cos.Owns(p, plain1.ItemId))
	check("buy: the server's price was taken", a.coins(p) == 1000 - plain1.Price)
	check(
		"buy: idempotency key written",
		a.prog.Get(p).appliedRewardIds["Shop:" .. plain1.ItemId] ~= nil
	)
	check("buy: the item is in the DataStore", ownedInStore(backend, 1, plain1.ItemId))
	check("buy: the debit is in the DataStore", storedCoins(backend, 1) == 1000 - plain1.Price)
	check("buy: the key is in the DataStore", storedKey(backend, 1, "Shop:" .. plain1.ItemId))
	check(
		"buy: Purchased signal",
		waitFor(function()
			return bought[1] == `{plain1.ItemId}:Coins:{plain1.Price}`
		end)
	)
	check("buy: telemetry line", a.telemetryCount("purchase") == 1)
	local log = a.shop.GetLog(1)
	check(
		"buy: audit log entry",
		#log == 1
			and log[1].itemId == plain1.ItemId
			and log[1].price == plain1.Price
			and log[1].currency == "Coins"
			and log[1].source == "ShopCoins"
			and log[1].saved == true
			and log[1].sessionId == "S1"
	)
	check("buy: audit log of another player is empty", #a.shop.GetLog(2) == 0)

	-- buying it again is refused and charges nothing
	local again = a.buy(p, plain1.ItemId)
	check("buy again: Owned", again.ok == false and again.reason == "Owned")
	check("buy again: no second debit", a.coins(p) == 1000 - plain1.Price)
	check("buy again: no second audit entry", #a.shop.GetLog(1) == 1)

	-- a purchase never touches the other store's unrelated data
	local data = a.cos.Get(p)
	check("buy: nothing else changed in the cosmetics", data.owned[plain2.ItemId] == nil)
end

-- 2. Featured discount, prices come from the server ----------------------------------------------------------------------
do
	local backend = newBackendSeparate()
	local a = newServer("A", backend)
	local p = a.joinPlayer(1)
	a.ready(p)
	a.setCoins(p, 1000)

	a.fire("RequestShop", p)
	check(
		"RequestShop answered",
		waitFor(function()
			return #a.shopPayloads(p) == 1
		end)
	)
	local payload = a.shopPayloads(p)[1]
	check(
		"payload enabled with every offer",
		payload.enabled == true and #payload.offers == #RealShopConfig.Offers + 1
	)
	local featuredCount, robuxForSale = 0, 0
	local byId = {}
	for _, offer in payload.offers do
		byId[offer.itemId] = offer
		if offer.featured then
			featuredCount += 1
		end
		if
			offer.currency == "Robux"
			and offer.forSale
			and offer.itemId ~= RealShopConfig.ReviveId -- has its own product id
		then
			robuxForSale += 1
		end
	end
	check("exactly the configured number of Featured offers", featuredCount == 2)
	check(
		"Featured set matches the independent derivation",
		byId[featuredCoins.ItemId].featured == true
	)
	check("Featured Coins price is discounted", byId[featuredCoins.ItemId].price == featuredPrice)
	check("base price is still shown", byId[featuredCoins.ItemId].basePrice == featuredCoins.Price)
	check(
		"a plain offer pays full price",
		byId[plain1.ItemId].price == plain1.Price and not byId[plain1.ItemId].featured
	)
	check("Robux offers with a product are for sale", robuxForSale == 2)
	check("Robux price is never discounted", byId["TrailMoon"].price == byId["TrailMoon"].basePrice)
	check(
		"rotation countdown is positive and within a day",
		payload.secondsToRotation > 0 and payload.secondsToRotation <= DAY
	)
	check("countdown matches 01:00 WIB", payload.secondsToRotation == DAY - 3600)

	local result = a.buy(p, featuredCoins.ItemId)
	check("Featured buy ok", result.ok == true)
	check("Featured buy charged the discounted price", a.coins(p) == 1000 - featuredPrice)
	check("discounted price is really smaller", featuredPrice < featuredCoins.Price)
	local entry = a.shop.GetLog(1)[1]
	check("audit logs the discounted price", entry ~= nil and entry.price == featuredPrice)

	-- a client can not pick the price or the currency: extra arguments are ignored
	local before = a.coins(p)
	a.fire("ShopPurchase", p, plain1.ItemId, 1, "Robux", { price = 1 })
	check(
		"extra arguments are ignored",
		waitFor(function()
			return a.cos.Owns(p, plain1.ItemId)
		end)
	)
	check("charged the real price, not a client price", a.coins(p) == before - plain1.Price)
end

-- 3. Rejections change nothing ----------------------------------------------------------------------------------------------
do
	local backend = newBackendSeparate()
	local a = newServer("A", backend)
	local p = a.joinPlayer(1)
	a.ready(p)
	a.setCoins(p, 50)

	local function untouched(name)
		check(name .. ": Coins unchanged", a.coins(p) == 50)
		check(
			name .. ": nothing granted",
			not a.cos.Owns(p, plain1.ItemId) and not a.cos.Owns(p, "SkinRaider")
		)
		check(
			name .. ": no key written",
			a.prog.Get(p).appliedRewardIds["Shop:" .. plain1.ItemId] == nil
		)
	end

	local poor = a.buy(p, plain1.ItemId)
	check("not enough Coins", poor.ok == false and poor.reason == "NotEnoughCoins")
	untouched("not enough Coins")
	check("not enough Coins: no audit entry", #a.shop.GetLog(1) == 0)

	local unknown = a.buy(p, "NoSuchItem")
	check("unknown item", unknown.ok == false and unknown.reason == "BadItem")
	local rank = a.buy(p, "SkinRaider")
	check("a Rank item is not for sale", rank.ok == false and rank.reason == "BadItem")
	local starter = a.buy(p, "TagSurvivor")
	check("a Starter item is not for sale", starter.ok == false and starter.reason == "BadItem")
	untouched("unknown / rank / starter")

	-- junk arguments get no answer at all and change nothing
	local before = #a.results(p)
	a.fire("ShopPurchase", p, 5)
	a.fire("ShopPurchase", p, {})
	a.fire("ShopPurchase", p, nil)
	a.fire("ShopPurchase", p, "")
	a.fire("ShopPurchase", p, string.rep("x", 200))
	a.fire("ShopPurchase", p, true)
	a.fire("ShopPurchase", p)
	task.wait(0.15)
	check("junk arguments: no answers", #a.results(p) == before)
	untouched("junk arguments")

	-- not in the lobby
	a.setCoins(p, 1000)
	a.control.state = "InSession"
	local inSession = a.buy(p, plain1.ItemId)
	check(
		"during a session: NotInLobby",
		inSession.ok == false and inSession.reason == "NotInLobby"
	)
	check("during a session: not charged", a.coins(p) == 1000 and not a.cos.Owns(p, plain1.ItemId))
	local prompted = a.buy(p, "TrailMoon")
	check(
		"during a session: no Robux prompt either",
		prompted.reason == "NotInLobby" and #a.marketplace.prompts == 0
	)
	a.control.spectators[1] = true
	local spectator = a.buy(p, plain1.ItemId)
	check("a spectator waiting in the lobby may shop", spectator.ok == true)
	check("spectator purchase charged once", a.coins(p) == 1000 - plain1.Price)
	a.control.spectators[1] = nil
	a.control.state = "Lobby"
end

-- 4. Unavailable data ------------------------------------------------------------------------------------------------------
do
	local backend = newBackendSeparate()
	backend.named(COSMETICS).data["Player_1"] = "garbage" -- unreadable record: cosmetics unavailable for this visit
	backend.named(PROGRESSION).data["Player_2"] = "garbage" -- unreadable record: progression unavailable
	local a = newServer("A", backend)
	local noCosmetics = a.joinPlayer(1)
	local noProgression = a.joinPlayer(2)
	task.wait(0.5)
	check("setup: cosmetics unavailable", not a.cos.IsAvailable(noCosmetics))
	check("setup: progression unavailable", not a.prog.IsAvailable(noProgression))
	check(
		"setup: the other stores loaded",
		a.prog.IsAvailable(noCosmetics) and a.cos.IsAvailable(noProgression)
	)

	a.setCoins(noCosmetics, 500)
	local r1 = a.buy(noCosmetics, plain1.ItemId)
	check("no cosmetics data: Unavailable", r1.ok == false and r1.reason == "Unavailable")
	check("no cosmetics data: Coins untouched", a.coins(noCosmetics) == 500)
	local r2 = a.buy(noProgression, plain1.ItemId)
	check("no progression data: Unavailable", r2.ok == false and r2.reason == "Unavailable")
	check("no progression data: nothing granted", not a.cos.Owns(noProgression, plain1.ItemId))
	local r3 = a.buy(noCosmetics, "TrailMoon")
	check(
		"no cosmetics data: no Robux prompt",
		r3.reason == "Unavailable" and #a.marketplace.prompts == 0
	)
	check(
		"unavailable purchases leave the stored garbage alone",
		backend.stores[COSMETICS].data["Player_1"] == "garbage"
	)
end

-- 5. Refund when the grant fails ----------------------------------------------------------------------------------------------
do
	local backend = newBackendSeparate()
	local a = newServer("A", backend)
	local p = a.joinPlayer(1)
	a.ready(p)
	a.setCoins(p, 700)
	local realGrant = a.cos.Grant

	a.cos.Grant = function()
		return "Unavailable"
	end
	local failed1 = a.buy(p, plain1.ItemId)
	check(
		"grant failed: purchase reported failed",
		failed1.ok == false and failed1.reason == "Unavailable"
	)
	check("grant failed: Coins refunded exactly", a.coins(p) == 700)
	check(
		"grant failed: key removed",
		a.prog.Get(p).appliedRewardIds["Shop:" .. plain1.ItemId] == nil
	)
	check("grant failed: no item", not a.cos.Owns(p, plain1.ItemId))
	check("grant failed: refund is audited", a.telemetryCount("purchase_refund") == 1)
	check(
		"grant failed: no purchase audited",
		#a.shop.GetLog(1) == 0 and a.telemetryCount("purchase") == 0
	)

	a.cos.Grant = function()
		return "AlreadyOwned"
	end
	local failed2 = a.buy(p, plain1.ItemId)
	check("grant says AlreadyOwned: refunded too", failed2.ok == false and a.coins(p) == 700)

	a.cos.Grant = realGrant
	local ok = a.buy(p, plain1.ItemId)
	check(
		"after the failure the same purchase works",
		ok.ok == true and a.coins(p) == 700 - plain1.Price
	)
	check("and charges once", #a.shop.GetLog(1) == 1)

	-- a refund that itself fails is loud and audited (the one way Coins could be lost)
	a.setCoins(p, 700)
	local calls = 0
	local realMutate = a.prog.Mutate
	a.prog.Mutate = function(player, change)
		calls += 1
		if calls == 1 then
			return realMutate(player, change)
		end
		return false
	end
	a.cos.Grant = function()
		return "Unavailable"
	end
	local lost = a.buy(p, plain2.ItemId)
	a.prog.Mutate = realMutate
	a.cos.Grant = realGrant
	check("failed refund: purchase reported failed", lost.ok == false)
	check("failed refund: audited as FAILED", a.telemetryCount("purchase_refund_FAILED") == 1)
	local warned = false
	for _, text in a.warnings do
		if string.find(text, "REFUND FAILED", 1, true) then
			warned = true
		end
	end
	check("failed refund: a warning names the player and amount", warned)
	-- the stuck state heals: the key exists but the item is not owned, so the next attempt completes it for free
	local balanceBefore = a.coins(p)
	local healed = a.buy(p, plain2.ItemId)
	check("heal: the next attempt succeeds", healed.ok == true and a.cos.Owns(p, plain2.ItemId))
	check("heal: without charging a second time", a.coins(p) == balanceBefore)
	local healedEntry = a.shop.GetLog(1)
	check(
		"heal: audited with price 0 and a note",
		healedEntry[#healedEntry].price == 0 and healedEntry[#healedEntry].note ~= nil
	)
end

-- 6. Completing an earlier payment (crash after the debit) -------------------------------------------------------------------------
do
	local backend = newBackendSeparate()
	local a = newServer("A", backend)
	local p = a.joinPlayer(1)
	a.ready(p)
	a.setCoins(p, 500)
	-- state left behind by a crash: Coins taken and the key saved, the item never arrived
	a.prog.Mutate(p, function(data)
		data.coins = 500 - plain3.Price
		data.appliedRewardIds["Shop:" .. plain3.ItemId] = NOW
		return true
	end)
	local result = a.buy(p, plain3.ItemId)
	check("crash recovery: purchase completes", result.ok == true and a.cos.Owns(p, plain3.ItemId))
	check("crash recovery: no second charge", a.coins(p) == 500 - plain3.Price)
end

-- 7. Double fire ------------------------------------------------------------------------------------------------------------------
do
	local backend = newBackendSeparate()
	local a = newServer("A", backend)
	local p = a.joinPlayer(1)
	a.ready(p)
	a.setCoins(p, 1000)
	a.fire("ShopPurchase", p, plain1.ItemId)
	a.fire("ShopPurchase", p, plain1.ItemId)
	a.fire("ShopPurchase", p, plain1.ItemId)
	check(
		"double fire: three answers",
		waitFor(function()
			return #a.results(p) == 3
		end)
	)
	local oks, others = 0, 0
	for _, result in a.results(p) do
		if result.ok then
			oks += 1
		elseif result.reason == "Busy" or result.reason == "Owned" then
			others += 1
		end
	end
	check("double fire: exactly one purchase succeeded", oks == 1 and others == 2)
	check("double fire: charged once", a.coins(p) == 1000 - plain1.Price)
	check("double fire: one audit entry", #a.shop.GetLog(1) == 1)
	check(
		"double fire: the stored balance is charged once",
		storedCoins(backend, 1) == 1000 - plain1.Price
	)
end

-- 8. Rate limit --------------------------------------------------------------------------------------------------------------------
do
	local backend = newBackendSeparate()
	local a = newServer(
		"A",
		backend,
		{ purchaseLimit = { Max = 3, Window = 60 }, requestLimit = { Max = 2, Window = 60 } }
	)
	local p = a.joinPlayer(1)
	a.ready(p)
	for _ = 1, 8 do
		a.fire("ShopPurchase", p, "NoSuchItem")
	end
	task.wait(0.15)
	check("purchase rate limit: only 3 of 8 answered", #a.results(p) == 3)
	for _ = 1, 6 do
		a.fire("RequestShop", p)
	end
	task.wait(0.15)
	check("request rate limit: only 2 of 6 answered", #a.shopPayloads(p) == 2)
end

-- 9. Rejoin: nothing doubles, nothing is lost ---------------------------------------------------------------------------------------------
do
	local backend = newBackendSeparate()
	local a = newServer("A", backend)
	local p = a.joinPlayer(1)
	a.ready(p)
	a.setCoins(p, 1000)
	a.buy(p, plain1.ItemId)
	a.receipt(receiptFor("rejoin-1", PRODUCT_MOON, 1))
	a.leave(p)
	task.wait(0.3)

	local b = newServer("B", backend)
	local p2 = b.joinPlayer(1)
	check("rejoin: data loads on the other server", b.ready(p2))
	check("rejoin: the Coins item is still owned", b.cos.Owns(p2, plain1.ItemId))
	check("rejoin: the Robux item is still owned", b.cos.Owns(p2, "TrailMoon"))
	check("rejoin: Coins were charged once", b.coins(p2) == 1000 - plain1.Price)
	local again = b.buy(p2, plain1.ItemId)
	check(
		"rejoin: buying again is refused",
		again.ok == false and again.reason == "Owned" and b.coins(p2) == 1000 - plain1.Price
	)
	local moonAgain = b.buy(p2, "TrailMoon")
	check(
		"rejoin: no Robux prompt for an owned item",
		moonAgain.reason == "Owned" and #b.marketplace.prompts == 0
	)
	local replay = b.receipt(receiptFor("rejoin-1", PRODUCT_MOON, 1))
	check("rejoin: the old receipt replays as PurchaseGranted", replay == "PurchaseGranted")
	check(
		"rejoin: and grants nothing new",
		#b.shop.GetLog(1) == 0 and b.telemetryCount("purchase") == 0
	)
	local owned = 0
	for _ in b.cos.Get(p2).owned do
		owned += 1
	end
	check("rejoin: exactly the two purchased items are stored", owned == 2)
end

-- 10. The Robux prompt ----------------------------------------------------------------------------------------------------------------------
do
	local backend = newBackendSeparate()
	local a = newServer("A", backend)
	local p = a.joinPlayer(1)
	a.ready(p)
	a.setCoins(p, 999)
	local result = a.buy(p, "TrailMoon")
	check(
		"Robux: prompt answer",
		result.ok == true and result.kind == "Prompted" and result.itemId == "TrailMoon"
	)
	check(
		"Robux: the right product was prompted for the right player",
		#a.marketplace.prompts == 1
			and a.marketplace.prompts[1].productId == PRODUCT_MOON
			and a.marketplace.prompts[1].player == p
	)
	check(
		"Robux: prompting grants nothing and charges no Coins",
		not a.cos.Owns(p, "TrailMoon") and a.coins(p) == 999
	)
	local second = a.buy(p, "SkinNightwalker")
	check(
		"Robux: second product",
		second.ok == true and a.marketplace.prompts[2].productId == PRODUCT_NIGHTWALKER
	)

	a.control.promptFails = true
	local broken = a.buy(p, "TrailMoon")
	check(
		"Robux: a failing prompt is reported",
		broken.ok == false and broken.reason == "Unavailable"
	)
	a.control.promptFails = false
end
do
	-- offers without a Developer Product: nothing can be prompted
	local backend = newBackendSeparate()
	local a = newServer("A", backend, { noProducts = true })
	local p = a.joinPlayer(1)
	a.ready(p)
	local result = a.buy(p, "TrailMoon")
	check("product 0: NotForSale", result.ok == false and result.reason == "NotForSale")
	check("product 0: no prompt", #a.marketplace.prompts == 0)
	a.fire("RequestShop", p)
	waitFor(function()
		return #a.shopPayloads(p) == 1
	end)
	local forSale = 0
	for _, offer in a.shopPayloads(p)[1].offers do
		if
			offer.currency == "Robux"
			and offer.forSale
			and offer.itemId ~= RealShopConfig.ReviveId -- has its own product id
		then
			forSale += 1
		end
	end
	check("product 0: the payload marks Robux offers not for sale", forSale == 0)
end

-- 10b. The Medkit (a Revive Now token, granted by the handler of DownService) ----------------------------------------------
do
	local backend = newBackendSeparate()
	local a = newServer("A", backend, { down = { ReviveProductId = 1003, RevivePrice = 45 } })
	local p = a.joinPlayer(1)
	a.ready(p)
	local granted, answer = {}, false
	a.shop.RegisterProductHandler(1003, function(_, receiptId)
		if answer then
			granted[receiptId] = true
		end
		return answer
	end)
	local card
	for _, offer in a.shop.GetPayload().offers do
		if offer.itemId == "ReviveKit" then
			card = offer
		end
	end
	check("medkit: listed with its price", card ~= nil and card.price == 45 and card.forSale)
	local result = a.buy(p, "ReviveKit")
	check("medkit: opens the Roblox window", result.ok and result.kind == "Prompted")
	check("medkit: for the right product", a.marketplace.prompts[1].productId == 1003)
	local receipt = receiptFor("KIT1", 1003, 1)
	check("medkit: not saved yet = not processed", a.receipt(receipt) == "NotProcessedYet")
	answer = true
	check("medkit: granted", a.receipt(receipt) == "PurchaseGranted")
	a.receipt(receipt)
	check("medkit: logged once", #a.shop.GetLog(1) == 1 and next(granted) ~= nil)
	a.control.state = "InSession"
	check("medkit: shop only in the lobby", a.buy(p, "ReviveKit").reason == "NotInLobby")
end

-- 11. ProcessReceipt ------------------------------------------------------------------------------------------------------------------------------
do
	local backend = newBackendSeparate()
	local a = newServer("A", backend)
	local p = a.joinPlayer(1)
	a.ready(p)
	a.setCoins(p, 321)
	local bought = {}
	a.shop.Purchased:Connect(function(_, itemId, currency, price)
		table.insert(bought, `{itemId}:{currency}:{price}`)
	end)

	check("ProcessReceipt is installed", type(a.marketplace.ProcessReceipt) == "function")
	local decision = a.receipt(receiptFor("p-1", PRODUCT_MOON, 1))
	check("receipt: PurchaseGranted", decision == "PurchaseGranted")
	check("receipt: owned", a.cos.Owns(p, "TrailMoon"))
	-- the decision may only come after the data is SAVED (GDD 15.5)
	check(
		"receipt: the item is already saved when PurchaseGranted returns",
		ownedInStore(backend, 1, "TrailMoon")
	)
	check(
		"receipt: the receipt id is already saved",
		backend.stores[COSMETICS].data["Player_1"].receipts["RB:p-1"] == true
	)
	local last = a.lastResult(p)
	check(
		"receipt: the client is told",
		last ~= nil and last.ok == true and last.kind == "Robux" and last.itemId == "TrailMoon"
	)
	check(
		"receipt: Purchased signal",
		waitFor(function()
			return bought[1] == "TrailMoon:Robux:99"
		end)
	)
	local log = a.shop.GetLog(1)
	check(
		"receipt: audit entry with the PurchaseId",
		#log == 1
			and log[1].purchaseId == "p-1"
			and log[1].source == "ShopRobux"
			and log[1].currency == "Robux"
	)
	check("receipt: Coins untouched (Coins can not be bought with Robux)", a.coins(p) == 321)

	local replay = a.receipt(receiptFor("p-1", PRODUCT_MOON, 1))
	check("replay: PurchaseGranted again", replay == "PurchaseGranted")
	check("replay: not audited twice", #a.shop.GetLog(1) == 1 and #bought == 1)
	check("replay: the client is not told twice", #a.results(p) == 1)
	check("spend: counted once per receipt", a.prog.Get(p).robuxSpent == 99)
	check(
		"spend: saved",
		waitFor(function()
			return backend.stores[PROGRESSION].data["Player_1"].robuxSpent == 99
		end)
	)
	local receipts = 0
	for _ in backend.stores[COSMETICS].data["Player_1"].receipts do
		receipts += 1
	end
	check("replay: still one receipt stored", receipts == 1)
	check(
		"replay: a real replay never refunds",
		a.coins(p) == 321 and a.prog.Get(p).appliedRewardIds["SR:p-1"] == nil
	)

	-- a second purchase of the same product is a different receipt: the item is already owned, the
	-- money was spent, so the offer's RefundCoins are credited once and the receipt consumed.
	local refundCoins = RealShopConfig.ByItem["TrailMoon"].RefundCoins or 0
	local second = a.receipt(receiptFor("p-2", PRODUCT_MOON, 1))
	check("second receipt for an owned item: PurchaseGranted", second == "PurchaseGranted")
	check(
		"second receipt: receipt saved",
		backend.stores[COSMETICS].data["Player_1"].receipts["RB:p-2"] == true
	)
	check(
		"second receipt: audited with a note",
		#a.shop.GetLog(1) == 2 and a.shop.GetLog(1)[2].note ~= nil
	)
	check(
		"second receipt: Coins refunded by RefundCoins",
		refundCoins > 0
			and a.coins(p) == 321 + refundCoins
			and storedCoins(backend, 1) == 321 + refundCoins
	)
	check(
		"second receipt: refund idempotency key saved",
		a.prog.Get(p).appliedRewardIds["SR:p-2"] ~= nil and storedKey(backend, 1, "SR:p-2")
	)
	local coinsAfterSecond = a.coins(p)
	check(
		"second receipt replay: PurchaseGranted, pays nothing more",
		a.receipt(receiptFor("p-2", PRODUCT_MOON, 1)) == "PurchaseGranted"
			and a.coins(p) == coinsAfterSecond
			and #a.shop.GetLog(1) == 2
	)
	check("spend: a second paid receipt adds up", a.prog.Get(p).robuxSpent == 198)
	local owned = 0
	for _ in a.cos.Get(p).owned do
		owned += 1
	end
	check("second receipt: the item is not owned twice", owned == 1)

	-- the other product
	check(
		"another product",
		a.receipt(receiptFor("p-3", PRODUCT_NIGHTWALKER, 1)) == "PurchaseGranted"
			and a.cos.Owns(p, "SkinNightwalker")
	)

	-- processed in any session state (a purchase made right before the session started)
	a.control.state = "InSession"
	local b = a.joinPlayer(2)
	a.ready(b)
	check(
		"receipt during a session",
		a.receipt(receiptFor("p-4", PRODUCT_MOON, 2)) == "PurchaseGranted"
			and a.cos.Owns(b, "TrailMoon")
	)
	a.control.state = "Lobby"
end

do
	-- uncertain situations answer NotProcessedYet and grant nothing
	local backend = newBackendSeparate()
	local a = newServer("A", backend)
	local p = a.joinPlayer(1)
	a.ready(p)

	check("absent player", a.receipt(receiptFor("x-1", PRODUCT_MOON, 999)) == "NotProcessedYet")
	check("unknown product", a.receipt(receiptFor("x-2", 4242, 1)) == "NotProcessedYet")
	check("product 0", a.receipt(receiptFor("x-3", 0, 1)) == "NotProcessedYet")
	check("missing product", a.receipt({ PurchaseId = "x-4", PlayerId = 1 }) == "NotProcessedYet")
	check(
		"missing PurchaseId",
		a.receipt({ PlayerId = 1, ProductId = PRODUCT_MOON }) == "NotProcessedYet"
	)
	check(
		"numeric PurchaseId",
		a.receipt({ PurchaseId = 77, PlayerId = 1, ProductId = PRODUCT_MOON }) == "NotProcessedYet"
	)
	check("empty PurchaseId", a.receipt(receiptFor("", PRODUCT_MOON, 1)) == "NotProcessedYet")
	check("a table that is not a receipt", a.receipt({}) == "NotProcessedYet")
	check(
		"nothing was granted by any of them",
		not a.cos.Owns(p, "TrailMoon") and not a.cos.Owns(p, "SkinNightwalker")
	)
	check("nothing was audited", #a.shop.GetLog(1) == 0)
	local unknownWarned = false
	for _, text in a.warnings do
		if string.find(text, "unknown product", 1, true) then
			unknownWarned = true
		end
	end
	check("an unknown product is reported loudly", unknownWarned)

	-- a failed save: the decision is NotProcessedYet, the retry finishes it, and it is audited once
	backend.failNext = 50
	local firstTry = a.receipt(receiptFor("save-1", PRODUCT_MOON, 1))
	check("failed save: NotProcessedYet", firstTry == "NotProcessedYet")
	check("failed save: nothing reached the store", not ownedInStore(backend, 1, "TrailMoon"))
	check("failed save: not audited yet", #a.shop.GetLog(1) == 0)
	backend.failNext = 0
	local retry = a.receipt(receiptFor("save-1", PRODUCT_MOON, 1))
	check("retry after the save recovered: PurchaseGranted", retry == "PurchaseGranted")
	check(
		"retry: saved",
		ownedInStore(backend, 1, "TrailMoon")
			and backend.stores[COSMETICS].data["Player_1"].receipts["RB:save-1"] == true
	)
	check(
		"retry: audited exactly once and the client told",
		#a.shop.GetLog(1) == 1 and #a.results(p) == 1
	)
	check(
		"retry: a third delivery changes nothing",
		a.receipt(receiptFor("save-1", PRODUCT_MOON, 1)) == "PurchaseGranted"
			and #a.shop.GetLog(1) == 1
	)

	-- an error inside the handler never escapes
	local realGrant = a.cos.Grant
	a.cos.Grant = function()
		error("boom")
	end
	local threw = a.receipt(receiptFor("err-1", PRODUCT_NIGHTWALKER, 1))
	a.cos.Grant = realGrant
	check("an error inside: NotProcessedYet, no throw", threw == "NotProcessedYet")
	check("an error inside: nothing granted", not a.cos.Owns(p, "SkinNightwalker"))
	-- an unexpected Grant status is not "granted" either
	a.cos.Grant = function()
		return "Invalid"
	end
	check(
		"an unexpected status: NotProcessedYet",
		a.receipt(receiptFor("err-2", PRODUCT_NIGHTWALKER, 1)) == "NotProcessedYet"
	)
	a.cos.Grant = realGrant
	check(
		"and the receipt works afterwards",
		a.receipt(receiptFor("err-1", PRODUCT_NIGHTWALKER, 1)) == "PurchaseGranted"
			and a.cos.Owns(p, "SkinNightwalker")
	)
end

do
	-- a duplicate Robux purchase whose refund progression save fails first: nothing saved, no
	-- cosmetic receipt yet, and the retry pays the refund exactly once
	local backend = newBackendSeparate()
	local a = newServer("A", backend)
	local p = a.joinPlayer(1)
	a.ready(p)
	a.setCoins(p, 500)
	check(
		"refund save: first purchase",
		a.receipt(receiptFor("dupe-1", PRODUCT_MOON, 1)) == "PurchaseGranted"
	)
	local refundCoins = RealShopConfig.ByItem["TrailMoon"].RefundCoins or 0
	backend.failNext = 50
	local first = a.receipt(receiptFor("dupe-2", PRODUCT_MOON, 1))
	check("refund save: failure answers NotProcessedYet", first == "NotProcessedYet")
	check(
		"refund save: receipt was not stored yet",
		backend.stores[COSMETICS].data["Player_1"].receipts["RB:dupe-2"] == nil
	)
	check("refund save: not audited yet", #a.shop.GetLog(1) == 1)
	backend.failNext = 0
	check(
		"refund save: retry is PurchaseGranted",
		a.receipt(receiptFor("dupe-2", PRODUCT_MOON, 1)) == "PurchaseGranted"
	)
	check(
		"refund save: paid and saved exactly once",
		a.coins(p) == 500 + refundCoins and storedCoins(backend, 1) == 500 + refundCoins
	)
	check(
		"refund save: receipt saved",
		backend.stores[COSMETICS].data["Player_1"].receipts["RB:dupe-2"] == true
	)
	check(
		"refund save: audited once and client told",
		#a.shop.GetLog(1) == 2 and #a.results(p) == 2
	)
	check(
		"refund save: replay after success pays nothing more",
		a.receipt(receiptFor("dupe-2", PRODUCT_MOON, 1)) == "PurchaseGranted"
			and a.coins(p) == 500 + refundCoins
			and #a.shop.GetLog(1) == 2
	)
end

do
	-- the refund was saved but the cosmetic receipt save failed: the retry flushes the receipt and
	-- audits once without paying the refund again
	local backend = newBackendSeparate()
	local a = newServer("A", backend)
	local p = a.joinPlayer(1)
	a.ready(p)
	a.setCoins(p, 700)
	check(
		"refund flush: first purchase",
		a.receipt(receiptFor("flush-1", PRODUCT_MOON, 1)) == "PurchaseGranted"
	)
	local refundCoins = RealShopConfig.ByItem["TrailMoon"].RefundCoins or 0
	local armed = true
	backend.beforeUpdate = function(name, _key)
		if name == COSMETICS and armed then
			error("simulated cosmetic store outage")
		end
	end
	check(
		"refund flush: failure answers NotProcessedYet",
		a.receipt(receiptFor("flush-2", PRODUCT_MOON, 1)) == "NotProcessedYet"
	)
	check(
		"refund flush: refund already saved, receipt not saved yet",
		storedCoins(backend, 1) == 700 + refundCoins
			and backend.stores[COSMETICS].data["Player_1"].receipts["RB:flush-2"] == nil
	)
	check("refund flush: not audited yet", #a.shop.GetLog(1) == 1)
	armed = false
	backend.beforeUpdate = nil
	check(
		"refund flush: retry is PurchaseGranted",
		a.receipt(receiptFor("flush-2", PRODUCT_MOON, 1)) == "PurchaseGranted"
	)
	check(
		"refund flush: saved once, audit once",
		a.coins(p) == 700 + refundCoins
			and storedCoins(backend, 1) == 700 + refundCoins
			and backend.stores[COSMETICS].data["Player_1"].receipts["RB:flush-2"] == true
			and #a.shop.GetLog(1) == 2
	)
end

do
	-- data that never loads (or loads late)
	local backend = newBackendSeparate()
	backend.named(COSMETICS).data["Player_1"] = "garbage"
	local a = newServer("A", backend)
	local p = a.joinPlayer(1)
	local started = os.clock()
	local decision = a.receipt(receiptFor("late-1", PRODUCT_MOON, 1))
	check(
		"data that never loads: NotProcessedYet after the wait",
		decision == "NotProcessedYet" and os.clock() - started >= 0.3
	)
	check(
		"the garbled record is left alone",
		backend.stores[COSMETICS].data["Player_1"] == "garbage"
	)

	-- a receipt that arrives while the data is still loading waits for it
	local b = newServer("B", backend)
	local q = b.joinPlayer(2)
	local late = b.receipt(receiptFor("late-2", PRODUCT_MOON, 2))
	check(
		"receipt right at join waits for the data",
		late == "PurchaseGranted" and b.cos.Owns(q, "TrailMoon")
	)

	-- the player leaves while the receipt waits
	local c = newServer("C", backend)
	backend.named(COSMETICS).data["Player_3"] = "garbage"
	local r = c.joinPlayer(3)
	task.spawn(function()
		task.wait(0.05)
		c.leave(r)
	end)
	local left = c.receipt(receiptFor("late-3", PRODUCT_MOON, 3))
	check("a player who leaves while waiting: NotProcessedYet", left == "NotProcessedYet")
end

do
	-- the shop switched off still processes money that was already spent
	local backend = newBackendSeparate()
	local a = newServer("A", backend, { shop = { Enabled = false } })
	local p = a.joinPlayer(1)
	a.ready(p)
	a.setCoins(p, 1000)
	local result = a.buy(p, plain1.ItemId)
	check(
		"shop disabled: Disabled",
		result.ok == false and result.reason == "Disabled" and a.coins(p) == 1000
	)
	a.fire("RequestShop", p)
	waitFor(function()
		return #a.shopPayloads(p) == 1
	end)
	local payload = a.shopPayloads(p)[1]
	check(
		"shop disabled: an empty, disabled payload",
		payload.enabled == false and #payload.offers == 0
	)
	check(
		"shop disabled: receipts are still processed",
		a.receipt(receiptFor("off-1", PRODUCT_MOON, 1)) == "PurchaseGranted"
			and a.cos.Owns(p, "TrailMoon")
	)
end

-- 12. Featured rotation ---------------------------------------------------------------------------------------------------------------------------------
do
	local backend = newBackendSeparate()
	local a = newServer("A", backend)
	local p = a.joinPlayer(1)
	a.ready(p)
	task.wait(0.2)
	check("no rotation push while the period holds", #a.broadcasts == 0)

	local function broadcastsOf(server)
		local out = {}
		for _, entry in server.broadcasts do
			if entry.remote == "ShopUpdated" then
				table.insert(out, entry.args[1])
			end
		end
		return out
	end
	check("no rotation push yet", #broadcastsOf(a) == 0)
	a.clock.now = NOW + DAY
	check(
		"a new day pushes the new shop to everybody",
		waitFor(function()
			return #broadcastsOf(a) >= 1
		end)
	)
	local pushed = broadcastsOf(a)[1]
	local expected = featuredAt(NOW + DAY)
	local matches = true
	for _, offer in pushed.offers do
		if offer.featured ~= (expected[offer.itemId] == true) then
			matches = false
		end
	end
	check("the pushed Featured list matches the new day", matches)
	check("the pushed countdown restarted", pushed.secondsToRotation == DAY - 3600)
	task.wait(0.2)
	check("one push per rotation", #broadcastsOf(a) == 1)
	-- the price of a purchase follows the new Featured list at once
	a.setCoins(p, 1000)
	local nextFeatured
	for id in expected do
		local offer = RealShopConfig.ByItem[id]
		if offer.Currency == "Coins" then
			nextFeatured = offer
			break
		end
	end
	local result = a.buy(p, nextFeatured.ItemId)
	check(
		"buying after the rotation pays the new discounted price",
		result.ok == true and a.coins(p) == 1000 - ShopMath.CoinPrice(nextFeatured.Price, true, 0.2)
	)
end

-- One item, two currencies (weapon skins) ---------------------------------------------------------------------------------
do
	local backend = newBackendSeparate()
	local a = newServer("A", backend)
	local p, q = a.joinPlayer(1), a.joinPlayer(2)
	a.ready(p)
	a.ready(q)
	local offer = RealShopConfig.ByItem["AxeEmberDrake"]
	a.setCoins(p, offer.Price)
	a.setCoins(q, 5)
	local result = a.buy(p, offer.ItemId)
	check(
		"dual: Coins buy it at once",
		result.ok == true
			and result.kind == "Coins"
			and a.coins(p) == 0
			and a.cos.Owns(p, offer.ItemId)
	)
	check("dual: too few Coins", a.buy(q, offer.ItemId).reason == "NotEnoughCoins")
	result = a.buy(q, offer.ItemId, "Robux")
	check("dual: Robux opens the prompt", result.ok == true and result.kind == "Prompted")
	check(
		"dual: the prompt is for its product",
		a.marketplace.prompts[1].productId == PRODUCT_DRAKE and not a.cos.Owns(q, offer.ItemId)
	)
	local decision = a.receipt(receiptFor("dual1", PRODUCT_DRAKE, 2))
	check("dual: receipt granted", tostring(decision):find("PurchaseGranted") ~= nil)
	check(
		"dual: Robux gives the item and takes no Coins",
		a.cos.Owns(q, offer.ItemId) and a.coins(q) == 5
	)
	local log = a.shop.GetLog(2)
	check("dual: audited as Robux", log[1].currency == "Robux" and log[1].price == 99)
	-- already bought with Coins, then the Robux receipt arrives: the Coins value comes back
	a.receipt(receiptFor("dual2", PRODUCT_DRAKE, 1))
	check("dual: paid twice gives Coins back", a.coins(p) == offer.RefundCoins)
	check("dual: no product yet", a.buy(q, "BowSakura", "Robux").reason == "NotForSale")
	check(
		"dual: Coins item has no Robux price",
		a.buy(q, plain1.ItemId, "Robux").reason == "NotForSale"
	)
	check(
		"dual: junk payment means Coins",
		a.buy(q, "BowSakura", "Gems").reason == "NotEnoughCoins"
	)
end

print(`shop_service: {passed} passed, {failed} failed`)
process.exit(if failed > 0 then 1 else 0) -- the services' loops would keep Lune alive
