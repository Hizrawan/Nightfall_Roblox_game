--!strict
-- Recipe data (GDD Bab 6.5, 24.1 "Crafting cost: RecipeConfig"). Recipes are pure data: there is
-- no per-recipe logic anywhere in code (CraftingService reads this table, nothing else).
-- Amounts and times are PROPOSED. How they were chosen (one tree = 12 Wood, rock = 16 Stone, bush = 4 Fiber,
-- scrap pile = 6 Scrap, boar = 1-2 Hide):
--   Lv1 wood  : one tree and two bushes.
--   Lv2 stone : one rock on top of that.
--   Lv3 iron  : upgrades the stone tool with Scrap and Hide (hunting). One or two piles per tool, three for a suit.
-- Everything is made at a crafting table (item id "Workbench"); every team has one beside its flag (StationService).
-- tests/recipe_config.luau checks that every ingredient can be found and that no step needs a later one.

export type StationType = "Workbench"
export type Category = "Tools" | "Weapons" | "Armor" | "Base" | "Supplies"

export type Recipe = {
	Id: string, -- also the id the client sends in CraftRequest
	ResultItem: string, -- ItemConfig id
	ResultQty: number,
	Ingredients: { [string]: number }, -- itemId -> quantity
	Station: StationType,
	Time: number, -- seconds, before GameConfig.Crafting.TimeScale
	Category: Category, -- tab in the crafting menu
}

local function recipe(
	id: string,
	category: Category,
	station: StationType,
	time: number,
	ingredients: { [string]: number },
	qty: number?
): Recipe
	return table.freeze({
		Id = id,
		ResultItem = id,
		ResultQty = qty or 1,
		Ingredients = table.freeze(ingredients),
		Station = station,
		Time = time,
		Category = category,
	})
end

-- In the order the crafting menu shows them.
local LIST: { Recipe } = {
	recipe("StoneAxe", "Tools", "Workbench", 4, { Wood = 3, Stone = 4, Fiber = 2 }),
	recipe("StonePickaxe", "Tools", "Workbench", 4, { Wood = 3, Stone = 5, Fiber = 2 }),
	recipe("IronAxe", "Tools", "Workbench", 8, { StoneAxe = 1, Scrap = 8, Hide = 1 }),
	recipe("IronPickaxe", "Tools", "Workbench", 8, { StonePickaxe = 1, Scrap = 10, Hide = 1 }),
	recipe("WoodAxe", "Tools", "Workbench", 3, { Wood = 2, Fiber = 2 }),
	recipe("WoodPickaxe", "Tools", "Workbench", 3, { Wood = 2, Fiber = 2 }),
	recipe("WoodenSpear", "Weapons", "Workbench", 4, { Wood = 4, Stone = 3, Fiber = 2 }),
	recipe("IronSpear", "Weapons", "Workbench", 8, { Wood = 5, Scrap = 8, Hide = 1 }),
	recipe("Machete", "Weapons", "Workbench", 8, { Wood = 2, Scrap = 12, Hide = 2 }),
	recipe("HuntingBow", "Weapons", "Workbench", 6, { Wood = 8, Fiber = 6, Hide = 1 }),
	recipe("Arrow", "Weapons", "Workbench", 3, { Wood = 2, Stone = 1, Fiber = 1 }, 6),
	recipe("FireArrow", "Weapons", "Workbench", 6, { EmberScale = 1, Wood = 10, Fiber = 5 }, 20),
	recipe("WoodArmor", "Armor", "Workbench", 6, { Wood = 16, Fiber = 8 }),
	recipe("StoneArmor", "Armor", "Workbench", 8, { Stone = 24, Fiber = 8, Hide = 3 }),
	recipe("IronArmor", "Armor", "Workbench", 12, { Scrap = 18, Fiber = 8, Hide = 6 }),
	recipe(
		"AlphaArmor",
		"Armor",
		"Workbench",
		14,
		{ AlphaFang = 1, Scrap = 12, Fiber = 8, Hide = 8 }
	),
	recipe(
		"EmberArmor",
		"Armor",
		"Workbench",
		14,
		{ EmberScale = 1, Scrap = 14, Fiber = 8, Hide = 8 }
	),
	recipe(
		"TideArmor",
		"Armor",
		"Workbench",
		14,
		{ DragonPearl = 1, Scrap = 14, Fiber = 8, Hide = 8 }
	),
	recipe(
		"GraniteArmor",
		"Armor",
		"Workbench",
		14,
		{ StoneCore = 1, Stone = 30, Scrap = 10, Hide = 6 }
	),
	recipe(
		"GaleArmor",
		"Armor",
		"Workbench",
		14,
		{ StormFeather = 1, Scrap = 8, Fiber = 16, Hide = 8 }
	),
	recipe("DragonBrick", "Base", "Workbench", 8, { StoneCore = 1, Stone = 30 }, 6),
	recipe("Campfire", "Base", "Workbench", 5, { Wood = 8, Stone = 4 }),
	recipe("Workbench", "Base", "Workbench", 8, { Wood = 20, Stone = 10, Fiber = 6 }),
	recipe("Bandage", "Supplies", "Workbench", 3, { Fiber = 3, Water = 1 }),
	recipe("MedicalSupply", "Supplies", "Workbench", 8, { Bandage = 2, Hide = 1 }),
	recipe("EndlessFlask", "Supplies", "Workbench", 10, { DragonPearl = 1, Scrap = 8, Hide = 2 }),
	recipe(
		"Glider",
		"Supplies",
		"Workbench",
		12,
		{ StormFeather = 1, Wood = 12, Fiber = 12, Hide = 4 }
	),
	recipe("NavigationDevice", "Supplies", "Workbench", 12, { Scrap = 10, RadioPart = 1 }),
}

local RECIPES: { [string]: Recipe } = {}
local ORDER: { string } = {}
for _, entry in LIST do
	RECIPES[entry.Id] = entry
	table.insert(ORDER, entry.Id)
end
table.freeze(RECIPES)
table.freeze(ORDER)

local RecipeConfig = {}

RecipeConfig.Recipes = RECIPES
RecipeConfig.Order = ORDER

-- Tabs of the crafting menu; Icon = the item drawn on the tab.
RecipeConfig.Categories = table.freeze({
	table.freeze({ Id = "Tools", Icon = "StonePickaxe" }),
	table.freeze({ Id = "Weapons", Icon = "Machete" }),
	table.freeze({ Id = "Armor", Icon = "IronArmor" }),
	table.freeze({ Id = "Base", Icon = "Campfire" }),
	table.freeze({ Id = "Supplies", Icon = "Bandage" }),
})

function RecipeConfig.Get(recipeId: string): Recipe?
	return RECIPES[recipeId]
end

return RecipeConfig
