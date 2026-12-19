--!strict
-- Recipe data (GDD Bab 6.5, 24.1 "Crafting cost: RecipeConfig"). Recipes are pure data: there is
-- no per-recipe logic anywhere in code (CraftingService reads this table, nothing else).
-- Ingredient amounts and times are PROPOSED starting values from the GDD table. Only the MVP
-- recipes exist; Phase 2/3 rows (Metal Axe/Pickaxe) are added here together with their items
-- when those milestones land. Bow + Arrow exists as a trial (PROPOSED; the bow always consumes
-- one Arrow per shot, there is no ammo-less variant).

export type StationType = "Hand" | "Workbench"

export type Recipe = {
	Id: string, -- also the id the client sends in CraftRequest
	ResultItem: string, -- ItemConfig id
	ResultQty: number,
	Ingredients: { [string]: number }, -- itemId -> quantity
	Station: StationType,
	Time: number, -- seconds, before GameConfig.Crafting.TimeScale
}

local RECIPES: { [string]: Recipe } = {
	-- Lv1 Wood tools (PROPOSED): cheap enough to remake, and their inputs (Wood, Fiber) are
	-- gatherable without any tool or with the StarterKit pair, so a new player is never stuck.
	WoodAxe = {
		Id = "WoodAxe",
		ResultItem = "WoodAxe",
		ResultQty = 1,
		Ingredients = { Wood = 2, Fiber = 2 },
		Station = "Hand",
		Time = 3,
	},
	WoodPickaxe = {
		Id = "WoodPickaxe",
		ResultItem = "WoodPickaxe",
		ResultQty = 1,
		Ingredients = { Wood = 2, Fiber = 2 },
		Station = "Hand",
		Time = 3,
	},
	-- Lv2 Rock/Stone tools: mined with a Lv1 Wood Pickaxe held.
	StoneAxe = {
		Id = "StoneAxe",
		ResultItem = "StoneAxe",
		ResultQty = 1,
		Ingredients = { Wood = 3, Stone = 2, Fiber = 2 },
		Station = "Hand",
		Time = 4,
	},
	StonePickaxe = {
		Id = "StonePickaxe",
		ResultItem = "StonePickaxe",
		ResultQty = 1,
		Ingredients = { Wood = 3, Stone = 3, Fiber = 2 },
		Station = "Hand",
		Time = 4,
	},
	-- Lv3 Metal/Iron tools (PROPOSED): Workbench work paid in Scrap, which only a Lv2 Stone
	-- Pickaxe can gather (see ResourceConfig ScrapPile MinTier).
	IronAxe = {
		Id = "IronAxe",
		ResultItem = "IronAxe",
		ResultQty = 1,
		Ingredients = { Wood = 3, Scrap = 8, Fiber = 3 },
		Station = "Workbench",
		Time = 8,
	},
	IronPickaxe = {
		Id = "IronPickaxe",
		ResultItem = "IronPickaxe",
		ResultQty = 1,
		Ingredients = { Wood = 3, Scrap = 10, Fiber = 3 },
		Station = "Workbench",
		Time = 8,
	},
	WoodenSpear = {
		Id = "WoodenSpear",
		ResultItem = "WoodenSpear",
		ResultQty = 1,
		Ingredients = { Wood = 4, Fiber = 2 },
		Station = "Hand",
		Time = 3,
	},
	Campfire = {
		Id = "Campfire",
		ResultItem = "Campfire",
		ResultQty = 1,
		Ingredients = { Wood = 8, Stone = 4 },
		Station = "Hand",
		Time = 5,
	},
	Workbench = {
		Id = "Workbench",
		ResultItem = "Workbench",
		ResultQty = 1,
		Ingredients = { Wood = 20, Stone = 10, Fiber = 6 },
		Station = "Hand",
		Time = 8,
	},
	Bandage = {
		Id = "Bandage",
		ResultItem = "Bandage",
		ResultQty = 1,
		Ingredients = { Fiber = 3, Water = 1 },
		Station = "Hand",
		Time = 3,
	},
	SignalFlare = {
		Id = "SignalFlare",
		ResultItem = "SignalFlare",
		ResultQty = 1,
		Ingredients = { Fuel = 1, Fiber = 2 },
		Station = "Hand",
		Time = 5,
	},
	NavigationDevice = {
		Id = "NavigationDevice",
		ResultItem = "NavigationDevice",
		ResultQty = 1,
		Ingredients = { Scrap = 10, RadioPart = 1 },
		Station = "Workbench",
		Time = 12,
	},
	Machete = {
		Id = "Machete",
		ResultItem = "Machete",
		ResultQty = 1,
		Ingredients = { Wood = 3, Scrap = 10, Fiber = 4 },
		Station = "Workbench",
		Time = 8,
	},
	-- Trial ranged set (GDD "Bow + Arrow" row, stats PROPOSED). Hand-made on purpose so the bow
	-- can be tried without a Workbench first.
	HuntingBow = {
		Id = "HuntingBow",
		ResultItem = "HuntingBow",
		ResultQty = 1,
		Ingredients = { Wood = 5, Fiber = 4 },
		Station = "Hand",
		Time = 6,
	},
	Arrow = {
		Id = "Arrow",
		ResultItem = "Arrow",
		ResultQty = 6,
		Ingredients = { Wood = 2, Fiber = 1 },
		Station = "Hand",
		Time = 3,
	},
	ClaimFlag = {
		Id = "ClaimFlag",
		ResultItem = "ClaimFlag",
		ResultQty = 1,
		Ingredients = { Wood = 15, Stone = 10, Scrap = 5 },
		Station = "Workbench",
		Time = 10,
	},
}

-- Display order for the crafting menu (dictionaries have no order).
local ORDER: { string } = {
	"WoodAxe",
	"WoodPickaxe",
	"StoneAxe",
	"StonePickaxe",
	"IronAxe",
	"IronPickaxe",
	"WoodenSpear",
	"HuntingBow",
	"Arrow",
	"Machete",
	"Campfire",
	"Workbench",
	"ClaimFlag",
	"Bandage",
	"SignalFlare",
	"NavigationDevice",
}

for _, recipe in RECIPES do
	table.freeze(recipe.Ingredients)
	table.freeze(recipe)
end
table.freeze(RECIPES)
table.freeze(ORDER)

local RecipeConfig = {}

RecipeConfig.Recipes = RECIPES
RecipeConfig.Order = ORDER

function RecipeConfig.Get(recipeId: string): Recipe?
	return RECIPES[recipeId]
end

return RecipeConfig
