--!strict
-- ShopMath (L8, GDD Phase 2 Bab 8.2): the pure rules of the shop. No Roblox APIs and no sibling requires, so Lune
-- can test it. ShopService (server) and ShopUI (client) both use the payload types; only the server decides.
--   * ValidateOffers  catches a bad ShopConfig before a player can hit it (run by tests/shop_math and release_check).
--   * FeaturedIds     the rotating Featured slot (Q-09). Deterministic from the period key, so every server agrees
--                     without talking to each other, and the same day always shows the same items.
--   * CoinPrice       the Featured discount. Robux prices are fixed by the Developer Product and never discounted.
--   * ReceiptId       the idempotency key of a Robux purchase (stored in PlayerCosmetics.receipts).

export type OfferPayload = {
	itemId: string,
	currency: string, -- "Coins" | "Robux"
	price: number, -- what the player pays: Coins after the Featured discount, or the R$ amount shown for Robux
	basePrice: number, -- before the discount (equal to `price` when there is none)
	featured: boolean,
	robuxPrice: number?, -- a Coins offer that can also be paid with Robux: the R$ amount shown
	robuxForSale: boolean?, -- its Developer Product exists
	forSale: boolean, -- false: a Robux offer whose Developer Product does not exist yet ("segera hadir")
}

-- Pushed to the owning client only (ShopUpdated). Prices are display data; the server recomputes them on every purchase.
export type ShopPayload = {
	enabled: boolean,
	offers: { OfferPayload },
	secondsToRotation: number,
}

-- Answer to a ShopPurchase (ShopResult). `kind`: "Coins" (bought), "Prompted" (Robux prompt opened),
-- "Robux" (Robux purchase granted, sent by ProcessReceipt). `saved` is false while a bought item is still
-- waiting for the DataStore (it is kept in memory and saved by the autosave / when the player leaves).
export type ResultPayload = {
	ok: boolean,
	reason: string?,
	kind: string?,
	itemId: string?,
	saved: boolean?,
}

export type OfferLike = {
	ItemId: string,
	Currency: string,
	Price: number,
	ProductId: number?,
	Pool: boolean?,
	RefundCoins: number?,
	RobuxPrice: number?,
	RobuxProductId: number?,
}
export type CatalogLike = {
	Items: { { Id: string, Source: string } },
	ById: { [string]: { Id: string, Source: string } },
}

local SECONDS_PER_DAY = 86400
local MAX_COINS_PRICE = 100000
local MAX_ROBUX_PRICE = 100000
local MAX_ID_LENGTH = 64
local MAX_RECEIPT_ID = 64
local RECEIPT_PREFIX = "RB:"

local ShopMath = {}

local function isInteger(value: any): boolean
	return type(value) == "number"
		and value == value
		and value ~= math.huge
		and value ~= -math.huge
		and value == math.floor(value)
end

-- A well-formed item id as it may arrive from a remote (length only; existence is the caller's check).
function ShopMath.IsItemId(value: any): boolean
	return type(value) == "string" and #value > 0 and #value <= MAX_ID_LENGTH
end

-- Problems found in a list of offers against the cosmetic catalog; an empty list = fine.
function ShopMath.ValidateOffers(offers: { OfferLike }, catalog: CatalogLike): { string }
	local problems: { string } = {}
	local seenItems: { [string]: boolean } = {}
	local seenProducts: { [number]: string } = {}
	for index, offer in offers do
		local label = `offer #{index} ({tostring(offer.ItemId)})`
		if not ShopMath.IsItemId(offer.ItemId) then
			table.insert(problems, `{label}: bad item id`)
			continue
		end
		if seenItems[offer.ItemId] then
			table.insert(problems, `{label}: item is offered twice`)
		end
		seenItems[offer.ItemId] = true
		local item = catalog.ById[offer.ItemId]
		if not item then
			table.insert(problems, `{label}: item is not in the cosmetic catalog`)
		elseif item.Source ~= "Shop" then
			table.insert(problems, `{label}: catalog Source is {item.Source}, must be Shop`)
		end
		if offer.Currency ~= "Coins" and offer.Currency ~= "Robux" then
			table.insert(problems, `{label}: currency must be Coins or Robux`)
		end
		local limit = if offer.Currency == "Robux" then MAX_ROBUX_PRICE else MAX_COINS_PRICE
		if not isInteger(offer.Price) or offer.Price < 1 or offer.Price > limit then
			table.insert(problems, `{label}: price must be a whole number from 1 to {limit}`)
		end
		if offer.Currency == "Coins" and offer.ProductId ~= nil then
			table.insert(problems, `{label}: a Coins offer must not have a ProductId`)
		end
		if offer.RefundCoins ~= nil then
			if
				not isInteger(offer.RefundCoins)
				or offer.RefundCoins < 0
				or offer.RefundCoins > MAX_COINS_PRICE
			then
				table.insert(
					problems,
					`{label}: RefundCoins must be a whole number from 0 to {MAX_COINS_PRICE}`
				)
			elseif offer.Currency ~= "Robux" and offer.RobuxPrice == nil then
				table.insert(problems, `{label}: only a Robux offer may have RefundCoins`)
			end
		end
		if offer.RobuxPrice ~= nil then
			if offer.Currency ~= "Coins" then
				table.insert(problems, `{label}: RobuxPrice is only for a Coins offer`)
			end
			if
				not isInteger(offer.RobuxPrice)
				or offer.RobuxPrice < 1
				or offer.RobuxPrice > MAX_ROBUX_PRICE
			then
				table.insert(
					problems,
					`{label}: RobuxPrice must be a whole number from 1 to {MAX_ROBUX_PRICE}`
				)
			end
			if (offer.RefundCoins or 0) < 1 then
				table.insert(problems, `{label}: an offer with two currencies needs RefundCoins`)
			end
		elseif offer.RobuxProductId ~= nil then
			table.insert(problems, `{label}: RobuxProductId without RobuxPrice`)
		end
		if offer.Currency == "Robux" or offer.RobuxProductId ~= nil then
			local product = if offer.Currency == "Robux"
				then offer.ProductId
				else offer.RobuxProductId
			if product ~= nil and (not isInteger(product) or product < 0) then
				table.insert(problems, `{label}: ProductId must be a whole number >= 0`)
			elseif product ~= nil and product > 0 then
				if seenProducts[product] then
					table.insert(
						problems,
						`{label}: ProductId {product} is already used by {seenProducts[product]}`
					)
				end
				seenProducts[product] = offer.ItemId
			end
		end
	end
	for _, item in catalog.Items do
		if item.Source == "Shop" and not seenItems[item.Id] then
			table.insert(problems, `catalog item {item.Id} has Source Shop but no offer`)
		end
	end
	return problems
end

-- Day number at `offsetHours` from UTC (7 = WIB). Changes at local 00:00.
local function dayKey(now: number, offsetHours: number): number
	return math.floor((now + offsetHours * 3600) / SECONDS_PER_DAY)
end

-- Number of the rotation period `now` is in. "Daily" changes at 00:00 WIB, "Weekly" on Monday 00:00 WIB
-- (1970-01-01 was a Thursday, hence the +3), the same boundaries as the missions (Q-06).
function ShopMath.PeriodKey(now: number, offsetHours: number, rotation: string): number
	local day = dayKey(now, offsetHours)
	if rotation == "Weekly" then
		return math.floor((day + 3) / 7)
	end
	return day
end

-- Seconds until the period changes (always > 0).
function ShopMath.SecondsToRotation(now: number, offsetHours: number, rotation: string): number
	local localNow = now + offsetHours * 3600
	local nextBoundaryDay: number
	if rotation == "Weekly" then
		nextBoundaryDay = (ShopMath.PeriodKey(now, offsetHours, rotation) + 1) * 7 - 3
	else
		nextBoundaryDay = dayKey(now, offsetHours) + 1
	end
	return nextBoundaryDay * SECONDS_PER_DAY - localNow
end

-- Park-Miller "minimal standard" generator: every product stays below 2^53, so the numbers are exact and the
-- same on every server.
local function nextSeed(seed: number): number
	return (seed * 16807) % 2147483647
end

-- `count` distinct ids out of `poolIds` for this period, in a stable order. The same inputs always give the same
-- answer; the pool order does not matter (it is sorted first). A pool smaller than `count` is returned whole.
function ShopMath.FeaturedIds(poolIds: { string }, periodKey: number, count: number): { string }
	local pool = table.clone(poolIds)
	table.sort(pool)
	if count <= 0 or #pool == 0 then
		return {}
	end
	if count >= #pool then
		return pool
	end
	local seed = (math.abs(math.floor(periodKey)) * 48271 + 12345) % 2147483646 + 1
	for _ = 1, 4 do
		seed = nextSeed(seed) -- the first draws of nearby seeds are correlated; skip them
	end
	local picked: { string } = {}
	for _ = 1, count do
		seed = nextSeed(seed)
		local index = seed % #pool + 1
		table.insert(picked, table.remove(pool, index) :: string)
	end
	table.sort(picked)
	return picked
end

-- Price in Coins after the Featured discount (0..1). Rounds to the nearest Coin and never goes below 1.
function ShopMath.CoinPrice(basePrice: number, featured: boolean, discount: number): number
	if not featured or discount <= 0 then
		return basePrice
	end
	local clamped = math.min(discount, 0.9)
	return math.max(1, math.floor(basePrice * (1 - clamped) + 0.5))
end

-- The idempotency key for a Developer Product receipt (PlayerCosmetics.receipts). nil = not a usable PurchaseId.
function ShopMath.ReceiptId(purchaseId: any): string?
	if type(purchaseId) ~= "string" or #purchaseId == 0 then
		return nil
	end
	local id = RECEIPT_PREFIX .. purchaseId
	if #id > MAX_RECEIPT_ID then
		return nil
	end
	return id
end

return ShopMath
