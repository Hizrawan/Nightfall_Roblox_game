--!strict
-- L8 shop catalog (GDD Phase 2 Bab 8.2). Data only, no Roblox APIs (Lune tests read it).
-- One Offer per sellable cosmetic. The cosmetic itself (name, rarity, look) stays in CosmeticConfig; this file
-- only says what it costs and how it is paid. Rules (do not weaken):
--   * Every offer points at a CosmeticConfig item whose Source is "Shop", and every Shop item has exactly one offer
--     (tests/shop_math checks both, so the Locker never lists an item that can not be bought).
--   * Two ways to pay (GDD 3.1, 8.2): "Coins" (earned in game) and "Robux" (a Developer Product). Coins can NOT be
--     bought with Robux (Q-01). A Coins offer with a RobuxPrice can be paid either way. So there is no Coins pack and no offer may use a product for anything but its item.
--   * Cosmetics only, except the Medkit (ReviveId below) (Q-08): no random / loot-box offers, nothing that changes damage, HP, hitbox or visibility.
--   * Price is [PROPOSED] and tunable. A Robux price here is only the default for the Creator Dashboard: what a player sees
--     and pays is their regional price, asked from Roblox (client RobuxPrices).
--   * ProductId: the Developer Product id from Creator Hub. 0 = not created yet, the offer is listed as "segera
--     hadir" and can not be bought. Create one product per Robux offer, then paste its id here (docs/L8_STUDIO_TEST.md).
--   * Pool: the offer may appear in the rotating Featured slot (GameConfig.Shop.FeaturedCount, Q-09).
-- Never delete or reuse an item id once it was sold: players own it. Retire an offer by removing it from this list
-- (the item stays in CosmeticConfig and in every inventory that already has it).

export type Currency = "Coins" | "Robux"

export type Offer = {
	ItemId: string,
	Currency: Currency,
	Price: number,
	ProductId: number?, -- Robux offers only
	Pool: boolean?,
	-- Coins offers only: the same item can also be bought with this Developer Product (the player chooses).
	RobuxPrice: number?,
	RobuxProductId: number?,
	-- Offers with a Robux price: Coins credited when a receipt arrives for an item the player already owns
	-- (a second purchase of the same product, or a race with another grant). 0 / nil = none.
	RefundCoins: number?,
}

local OFFERS: { Offer } = {
	-- Coins (soft currency). Session end pays ~50, missions 100-250, so a Common item is a few sessions of play.
	{ ItemId = "TagLoneWolf", Currency = "Coins", Price = 120, Pool = true },
	{ ItemId = "EmoteLaugh", Currency = "Coins", Price = 100, Pool = true },
	{ ItemId = "SkinSand", Currency = "Coins", Price = 150, Pool = true },
	{ ItemId = "TrailSpark", Currency = "Coins", Price = 150, Pool = true },
	{ ItemId = "EmoteDance", Currency = "Coins", Price = 400, Pool = true },
	{ ItemId = "SkinDusk", Currency = "Coins", Price = 450, Pool = true },
	-- Robux (Developer Products). ProductId 0 until the products exist in Creator Hub.
	{
		ItemId = "TrailMoon",
		Currency = "Robux",
		Price = 99,
		ProductId = 3751919333,
		RefundCoins = 600,
	},
	{
		ItemId = "SkinNightwalker",
		Currency = "Robux",
		Price = 149,
		ProductId = 0,
		RefundCoins = 900,
	},
	-- Weapon skins: the player chooses Coins or Robux. RobuxProductId 0 = the Robux button says "soon", Coins work already.
	{
		ItemId = "AxeEmberDrake",
		Currency = "Coins",
		Price = 3000,
		RobuxPrice = 199,
		RobuxProductId = 3751915700,
		RefundCoins = 3000,
	},
	{
		ItemId = "AxeFrostShard",
		Currency = "Coins",
		Price = 1500,
		RobuxPrice = 99,
		RobuxProductId = 3751916072,
		RefundCoins = 1500,
	},
	{
		ItemId = "PickaxeRaven",
		Currency = "Coins",
		Price = 2500,
		RobuxPrice = 149,
		RobuxProductId = 3751916495,
		RefundCoins = 2500,
	},
	{
		ItemId = "PickaxeGolem",
		Currency = "Coins",
		Price = 1500,
		RobuxPrice = 99,
		RobuxProductId = 3751916954,
		RefundCoins = 1500,
	},
	{
		ItemId = "MacheteKeris",
		Currency = "Coins",
		Price = 3000,
		RobuxPrice = 199,
		RobuxProductId = 3751917376,
		RefundCoins = 3000,
	},
	{
		ItemId = "MacheteShark",
		Currency = "Coins",
		Price = 1800,
		RobuxPrice = 129,
		RobuxProductId = 3751917594,
		RefundCoins = 1800,
	},
	{
		ItemId = "SpearTrident",
		Currency = "Coins",
		Price = 2500,
		RobuxPrice = 149,
		RobuxProductId = 3751918135,
		RefundCoins = 2500,
	},
	{
		ItemId = "SpearMoon",
		Currency = "Coins",
		Price = 1800,
		RobuxPrice = 129,
		RobuxProductId = 3751918491,
		RefundCoins = 1800,
	},
	{
		ItemId = "BowDawnwing",
		Currency = "Coins",
		Price = 3000,
		RobuxPrice = 199,
		RobuxProductId = 3751918795,
		RefundCoins = 3000,
	},
	{
		ItemId = "BowSakura",
		Currency = "Coins",
		Price = 1500,
		RobuxPrice = 99,
		RobuxProductId = 3751918953,
		RefundCoins = 1500,
	},
}

local byItem: { [string]: Offer } = {}
local byProduct: { [number]: Offer } = {}
for _, offer in OFFERS do
	byItem[offer.ItemId] = offer
	if offer.Currency == "Robux" and offer.ProductId and offer.ProductId > 0 then
		byProduct[offer.ProductId] = offer
	elseif offer.RobuxPrice and offer.RobuxProductId and offer.RobuxProductId > 0 then
		-- What a receipt of this product means: a plain Robux offer for the same item.
		byProduct[offer.RobuxProductId] = {
			ItemId = offer.ItemId,
			Currency = "Robux",
			Price = offer.RobuxPrice,
			ProductId = offer.RobuxProductId,
			RefundCoins = offer.RefundCoins,
		}
	end
end

local ShopConfig = {}

ShopConfig.Offers = OFFERS
ShopConfig.ByItem = byItem
ShopConfig.ByProductId = byProduct
-- The Medkit card (decision of the owner, December 2026: the one paid item that is not a cosmetic). It is a Revive Now
-- token: product id and price are GameConfig.Down.ReviveProductId / RevivePrice, DownService grants and spends it.
ShopConfig.ReviveId = "ReviveKit"

return ShopConfig
