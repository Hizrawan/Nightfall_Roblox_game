--!nocheck
-- ShopMath + ShopConfig tests (L8). Pure logic, no Roblox APIs. Run from the project root:
--   lune run tests/shop_math
-- Covers: the real ShopConfig against the real CosmeticConfig (every Shop item has exactly one offer, ids and
-- products unique, Coins offers carry no product, Q-01 / Q-08), every ValidateOffers failure, Featured rotation
-- (deterministic, distinct, order independent, actually rotates), the 00:00 WIB boundaries, the Featured discount
-- and the receipt id.

local process = require("@lune/process")

local ShopMath = require("../src/shared/ShopMath")
local ShopConfig = require("../src/shared/ShopConfig")
local CosmeticConfig = require("../src/shared/CosmeticConfig")

local passed, failed = 0, 0
local function check(name: string, condition: boolean)
	if condition then
		passed += 1
	else
		failed += 1
		print("FAIL: " .. name)
	end
end

local function contains(list: { string }, fragment: string): boolean
	for _, text in list do
		if string.find(text, fragment, 1, true) then
			return true
		end
	end
	return false
end

-- 1. The real config ----------------------------------------------------------------------------------------------
do
	local problems = ShopMath.ValidateOffers(ShopConfig.Offers, CosmeticConfig)
	if #problems > 0 then
		print("config problems: " .. table.concat(problems, " | "))
	end
	check("the real ShopConfig validates against the real catalog", #problems == 0)

	local shopItems = 0
	for _, item in CosmeticConfig.Items do
		if item.Source == "Shop" then
			shopItems += 1
			check("shop item " .. item.Id .. " has an offer", ShopConfig.ByItem[item.Id] ~= nil)
		end
	end
	check("as many offers as Shop items", shopItems == #ShopConfig.Offers)
	check("there are offers", #ShopConfig.Offers >= 6)

	local coins, robux = 0, 0
	for _, offer in ShopConfig.Offers do
		if offer.Currency == "Coins" then
			coins += 1
			check("coins offer " .. offer.ItemId .. " has no product", offer.ProductId == nil)
		else
			robux += 1
		end
		local item = CosmeticConfig.ById[offer.ItemId]
		-- Q-08: a shop item is a cosmetic and nothing else; the catalog types allow no gameplay field at all.
		check(
			"offer " .. offer.ItemId .. " is a catalog cosmetic",
			item ~= nil and item.Category ~= nil
		)
	end
	check("both currencies are sold", coins > 0 and robux > 0)
	check("a non-shop item is not for sale", ShopConfig.ByItem["SkinRaider"] == nil)
	check("a starter item is not for sale", ShopConfig.ByItem["TagSurvivor"] == nil)

	local pool = 0
	for _, offer in ShopConfig.Offers do
		if offer.Pool then
			pool += 1
		end
	end
	check("the Featured pool can fill the slot", pool >= 4)

	-- Products that exist are looked up by id; ProductId 0 is not a product.
	check("ProductId 0 is not indexed", ShopConfig.ByProductId[0] == nil)
	for productId, offer in ShopConfig.ByProductId do
		check("product " .. productId .. " maps to a Robux offer", offer.Currency == "Robux")
	end
end

-- 2. ValidateOffers rejects bad config -------------------------------------------------------------------------------
do
	local catalog = {
		Items = {
			{ Id = "A", Source = "Shop" },
			{ Id = "B", Source = "Shop" },
			{ Id = "R", Source = "Rank" },
		},
		ById = {
			A = { Id = "A", Source = "Shop" },
			B = { Id = "B", Source = "Shop" },
			R = { Id = "R", Source = "Rank" },
		},
	}
	local function problemsOf(offers)
		return ShopMath.ValidateOffers(offers, catalog)
	end
	local good = {
		{ ItemId = "A", Currency = "Coins", Price = 10 },
		{ ItemId = "B", Currency = "Robux", Price = 99, ProductId = 5 },
	}
	check("a good list passes", #problemsOf(good) == 0)
	check("a Robux offer without product (not created yet) is allowed", #problemsOf({
		{ ItemId = "A", Currency = "Coins", Price = 10 },
		{ ItemId = "B", Currency = "Robux", Price = 99, ProductId = 0 },
	}) == 0)
	check(
		"a duplicate item is caught",
		contains(
			problemsOf({
				{ ItemId = "A", Currency = "Coins", Price = 10 },
				{ ItemId = "A", Currency = "Coins", Price = 20 },
				{ ItemId = "B", Currency = "Coins", Price = 10 },
			}),
			"offered twice"
		)
	)
	check(
		"an unknown item is caught",
		contains(
			problemsOf({
				{ ItemId = "A", Currency = "Coins", Price = 10 },
				{ ItemId = "B", Currency = "Coins", Price = 10 },
				{ ItemId = "Z", Currency = "Coins", Price = 10 },
			}),
			"not in the cosmetic catalog"
		)
	)
	check(
		"a non-Shop item is caught",
		contains(
			problemsOf({
				{ ItemId = "A", Currency = "Coins", Price = 10 },
				{ ItemId = "B", Currency = "Coins", Price = 10 },
				{ ItemId = "R", Currency = "Coins", Price = 10 },
			}),
			"must be Shop"
		)
	)
	check(
		"a Shop item without offer is caught",
		contains(problemsOf({ { ItemId = "A", Currency = "Coins", Price = 10 } }), "no offer")
	)
	local function withB(offer)
		return problemsOf({ { ItemId = "A", Currency = "Coins", Price = 10 }, offer })
	end
	check(
		"bad currency",
		contains(withB({ ItemId = "B", Currency = "Gems", Price = 10 }), "currency")
	)
	check("price 0", contains(withB({ ItemId = "B", Currency = "Coins", Price = 0 }), "price"))
	check(
		"negative price",
		contains(withB({ ItemId = "B", Currency = "Coins", Price = -5 }), "price")
	)
	check(
		"fractional price",
		contains(withB({ ItemId = "B", Currency = "Coins", Price = 2.5 }), "price")
	)
	check(
		"NaN price",
		contains(withB({ ItemId = "B", Currency = "Coins", Price = 0 / 0 }), "price")
	)
	check(
		"huge price",
		contains(withB({ ItemId = "B", Currency = "Coins", Price = 10 ^ 9 }), "price")
	)
	check(
		"a Coins offer with a product is caught (no Coins from Robux, Q-01)",
		contains(
			withB({ ItemId = "B", Currency = "Coins", Price = 10, ProductId = 7 }),
			"must not have a ProductId"
		)
	)
	check(
		"negative product",
		contains(
			withB({ ItemId = "B", Currency = "Robux", Price = 10, ProductId = -1 }),
			"ProductId"
		)
	)
	check(
		"fractional product",
		contains(
			withB({ ItemId = "B", Currency = "Robux", Price = 10, ProductId = 1.5 }),
			"ProductId"
		)
	)
	check("a Robux offer with a valid RefundCoins passes", #withB({
		ItemId = "B",
		Currency = "Robux",
		Price = 99,
		ProductId = 5,
		RefundCoins = 600,
	}) == 0)
	check(
		"negative RefundCoins is caught",
		contains(
			withB({ ItemId = "B", Currency = "Robux", Price = 99, ProductId = 5, RefundCoins = -1 }),
			"RefundCoins"
		)
	)
	check(
		"fractional RefundCoins is caught",
		contains(
			withB({ ItemId = "B", Currency = "Robux", Price = 99, ProductId = 5, RefundCoins = 1.5 }),
			"RefundCoins"
		)
	)
	check(
		"a Coins offer can not have RefundCoins",
		contains(
			withB({ ItemId = "B", Currency = "Coins", Price = 10, RefundCoins = 100 }),
			"RefundCoins"
		)
	)
	check(
		"one product on two items is caught",
		contains(
			problemsOf({
				{ ItemId = "A", Currency = "Robux", Price = 10, ProductId = 9 },
				{ ItemId = "B", Currency = "Robux", Price = 10, ProductId = 9 },
			}),
			"already used"
		)
	)
	check(
		"bad item id",
		contains(problemsOf({ { ItemId = "", Currency = "Coins", Price = 1 } }), "bad item id")
	)
end

-- 3. IsItemId --------------------------------------------------------------------------------------------------------
check("item id ok", ShopMath.IsItemId("SkinSand"))
check("item id empty", not ShopMath.IsItemId(""))
check("item id number", not ShopMath.IsItemId(5))
check("item id table", not ShopMath.IsItemId({}))
check("item id nil", not ShopMath.IsItemId(nil))
check("item id too long", not ShopMath.IsItemId(string.rep("x", 65)))
check("item id longest ok", ShopMath.IsItemId(string.rep("x", 64)))

-- 4. Featured rotation -----------------------------------------------------------------------------------------------
do
	local pool = { "TagLoneWolf", "EmoteLaugh", "SkinSand", "TrailSpark", "EmoteDance", "SkinDusk" }
	local function key(ids: { string }): string
		return table.concat(ids, ",")
	end

	local a = ShopMath.FeaturedIds(pool, 20000, 2)
	local b = ShopMath.FeaturedIds(pool, 20000, 2)
	check("the same period gives the same Featured items", key(a) == key(b))
	check("count is respected", #a == 2)
	check("Featured items are distinct", a[1] ~= a[2])
	local reversed = {}
	for index = #pool, 1, -1 do
		table.insert(reversed, pool[index])
	end
	check("pool order does not matter", key(ShopMath.FeaturedIds(reversed, 20000, 2)) == key(a))
	check("the input pool is not modified", pool[1] == "TagLoneWolf" and #pool == 6)

	local inPool = {}
	for _, id in pool do
		inPool[id] = true
	end
	local seenSets, appeared = {}, {}
	for period = 20000, 20059 do
		local ids = ShopMath.FeaturedIds(pool, period, 2)
		check(
			"period " .. period .. " has 2 distinct pool items",
			#ids == 2 and ids[1] ~= ids[2] and inPool[ids[1]] == true and inPool[ids[2]] == true
		)
		seenSets[key(ids)] = true
		for _, id in ids do
			appeared[id] = true
		end
	end
	local distinctSets = 0
	for _ in seenSets do
		distinctSets += 1
	end
	check("the Featured slot really rotates (many different sets in 60 days)", distinctSets >= 8)
	local everyone = true
	for _, id in pool do
		if not appeared[id] then
			everyone = false
		end
	end
	check("every pool item gets featured at some point", everyone)

	check(
		"a pool smaller than the count is returned whole",
		#ShopMath.FeaturedIds({ "x", "y" }, 5, 5) == 2
	)
	check("count 0 gives nothing", #ShopMath.FeaturedIds(pool, 5, 0) == 0)
	check("empty pool gives nothing", #ShopMath.FeaturedIds({}, 5, 2) == 0)
	check("negative count gives nothing", #ShopMath.FeaturedIds(pool, 5, -1) == 0)
	check(
		"a negative or huge period does not break it",
		#ShopMath.FeaturedIds(pool, -7, 2) == 2 and #ShopMath.FeaturedIds(pool, 10 ^ 12, 2) == 2
	)
	check("count 3 works", #ShopMath.FeaturedIds(pool, 20001, 3) == 3)
end

-- 5. Rotation boundaries (00:00 WIB) -----------------------------------------------------------------------------------
do
	local TUESDAY_MIDNIGHT_WIB = 1797267600 -- 2026-12-15 00:00 WIB = 2026-12-14 17:00 UTC
	local MONDAY_MIDNIGHT_WIB = 1797181200 -- 2026-12-14 00:00 WIB (a Monday)
	local DAY = 86400
	local WIB = 7

	local before = ShopMath.PeriodKey(TUESDAY_MIDNIGHT_WIB - 1, WIB, "Daily")
	local after = ShopMath.PeriodKey(TUESDAY_MIDNIGHT_WIB, WIB, "Daily")
	check("daily period changes exactly at 00:00 WIB", after == before + 1)
	check(
		"daily period is stable during the day",
		ShopMath.PeriodKey(TUESDAY_MIDNIGHT_WIB + DAY - 1, WIB, "Daily") == after
	)
	check(
		"seconds to the daily rotation, 1 s before",
		ShopMath.SecondsToRotation(TUESDAY_MIDNIGHT_WIB - 1, WIB, "Daily") == 1
	)
	check(
		"seconds to the daily rotation, right at midnight",
		ShopMath.SecondsToRotation(TUESDAY_MIDNIGHT_WIB, WIB, "Daily") == DAY
	)
	check(
		"seconds to the daily rotation, mid day",
		ShopMath.SecondsToRotation(TUESDAY_MIDNIGHT_WIB + 3600, WIB, "Daily") == DAY - 3600
	)

	local weekBefore = ShopMath.PeriodKey(MONDAY_MIDNIGHT_WIB - 1, WIB, "Weekly")
	local weekAfter = ShopMath.PeriodKey(MONDAY_MIDNIGHT_WIB, WIB, "Weekly")
	check("weekly period changes at Monday 00:00 WIB", weekAfter == weekBefore + 1)
	check(
		"weekly period holds all week",
		ShopMath.PeriodKey(MONDAY_MIDNIGHT_WIB + 7 * DAY - 1, WIB, "Weekly") == weekAfter
	)
	check(
		"weekly period changes again next Monday",
		ShopMath.PeriodKey(MONDAY_MIDNIGHT_WIB + 7 * DAY, WIB, "Weekly") == weekAfter + 1
	)
	check(
		"seconds to the weekly rotation, 1 s before",
		ShopMath.SecondsToRotation(MONDAY_MIDNIGHT_WIB - 1, WIB, "Weekly") == 1
	)
	check(
		"seconds to the weekly rotation, right at Monday",
		ShopMath.SecondsToRotation(MONDAY_MIDNIGHT_WIB, WIB, "Weekly") == 7 * DAY
	)
	check(
		"Tuesday sees six days left",
		ShopMath.SecondsToRotation(MONDAY_MIDNIGHT_WIB + DAY, WIB, "Weekly") == 6 * DAY
	)

	-- the countdown is always positive and never longer than the period
	for offset = 0, 5000, 137 do
		local now = TUESDAY_MIDNIGHT_WIB + offset * 997
		local daily = ShopMath.SecondsToRotation(now, WIB, "Daily")
		local weekly = ShopMath.SecondsToRotation(now, WIB, "Weekly")
		check("daily countdown in range at " .. now, daily > 0 and daily <= DAY)
		check("weekly countdown in range at " .. now, weekly > 0 and weekly <= 7 * DAY)
	end
	check(
		"an unknown rotation name falls back to daily",
		ShopMath.PeriodKey(TUESDAY_MIDNIGHT_WIB, WIB, "whatever") == after
	)
end

-- 6. Featured discount -----------------------------------------------------------------------------------------------
check("no discount when not featured", ShopMath.CoinPrice(150, false, 0.2) == 150)
check("20% off 150", ShopMath.CoinPrice(150, true, 0.2) == 120)
check("20% off 100", ShopMath.CoinPrice(100, true, 0.2) == 80)
check("20% off 450", ShopMath.CoinPrice(450, true, 0.2) == 360)
check("20% off 120", ShopMath.CoinPrice(120, true, 0.2) == 96)
check("zero discount changes nothing", ShopMath.CoinPrice(150, true, 0) == 150)
check("negative discount changes nothing", ShopMath.CoinPrice(150, true, -1) == 150)
check("a silly discount is clamped to 90%", ShopMath.CoinPrice(100, true, 5) == 10)
check("the price never drops below 1", ShopMath.CoinPrice(1, true, 0.9) == 1)
check(
	"rounding is to the nearest Coin",
	ShopMath.CoinPrice(15, true, 0.1) == 14 or ShopMath.CoinPrice(15, true, 0.1) == 13
)

-- 7. Receipt ids -----------------------------------------------------------------------------------------------------
do
	local guid = "2f1b6c1e-3d2a-4c55-9a0b-0123456789ab"
	check("receipt id of a GUID", ShopMath.ReceiptId(guid) == "RB:" .. guid)
	check("receipt id fits the 64 character limit", #ShopMath.ReceiptId(guid) <= 64)
	check("receipt id of nil", ShopMath.ReceiptId(nil) == nil)
	check("receipt id of a number", ShopMath.ReceiptId(12345) == nil)
	check("receipt id of an empty string", ShopMath.ReceiptId("") == nil)
	check("receipt id too long", ShopMath.ReceiptId(string.rep("x", 62)) == nil)
	check("receipt id longest allowed", ShopMath.ReceiptId(string.rep("x", 61)) ~= nil)
	check(
		"different purchases get different ids",
		ShopMath.ReceiptId("a") ~= ShopMath.ReceiptId("b")
	)
end

-- Two currencies ----------------------------------------------------------------------------------------------------
do
	local catalog =
		{ Items = { { Id = "A", Source = "Shop" } }, ById = { A = { Id = "A", Source = "Shop" } } }
	local function problemsOf(offer)
		return ShopMath.ValidateOffers({ offer }, catalog)
	end
	local function dual(changes)
		local offer = {
			ItemId = "A",
			Currency = "Coins",
			Price = 10,
			RobuxPrice = 5,
			RobuxProductId = 7,
			RefundCoins = 10,
		}
		for key, value in changes do
			offer[key] = value
		end
		return offer
	end
	check("dual offer passes", #problemsOf(dual({})) == 0)
	check("dual offer without product yet passes", #problemsOf(dual({ RobuxProductId = 0 })) == 0)
	check(
		"dual offer needs a refund",
		contains(problemsOf(dual({ RefundCoins = 0 })), "RefundCoins")
	)
	check(
		"dual price must be whole",
		contains(problemsOf(dual({ RobuxPrice = 1.5 })), "RobuxPrice")
	)
	check(
		"dual only on Coins offers",
		contains(problemsOf(dual({ Currency = "Robux" })), "only for a Coins")
	)
	check(
		"product without a price",
		contains(
			problemsOf({ ItemId = "A", Currency = "Coins", Price = 10, RobuxProductId = 7 }),
			"without RobuxPrice"
		)
	)
	for _, item in CosmeticConfig.Items do
		if item.Category == "Weapon" then
			local offer = ShopConfig.ByItem[item.Id]
			check(
				"weapon skin sold both ways " .. item.Id,
				offer.Price > 0 and (offer.RobuxPrice or 0) > 0
			)
		end
	end
end

print(`shop_math: {passed} passed, {failed} failed`)
if failed > 0 then
	process.exit(1)
end
