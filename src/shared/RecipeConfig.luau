--!strict
-- Recipe data (GDD Bab 6.5, 24.1 "Crafting cost: RecipeConfig"). Recipes are pure data: there is
-- no per-recipe logic anywhere in code (CraftingService reads this table, nothing else).
-- Ingredient amounts and times are PROPOSED starting values from the GDD table. Only the MVP
-- recipes exist; Phase 2/3 rows (Metal Axe/Pickaxe, Bandage, Machete, Bow + Arrow) are added
-- here together with their items when those milestones land.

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
	"StoneAxe",
	"StonePickaxe",
	"WoodenSpear",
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
