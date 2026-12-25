--!nocheck
-- Balance checks for crafting and armor: every ingredient can be found, no step needs a later one, better gear
-- costs more and does more, and one recipe never eats more than a bag or a few nodes.
-- Run: lune run tests/recipe_config

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")

local function load(name)
	local source = fs.readFile(`src/shared/{name}.luau`)
	return luau.load(source, {
		debugName = name,
		environment = {
			require = function()
				return {}
			end,
			script = { Parent = {} },
		},
	})()
end

local Items = load("ItemConfig")
local Recipes = load("RecipeConfig")
local Resources = load("ResourceConfig")
local Armor = load("ArmorConfig")
local Combat = load("CombatConfig")
local Locale = fs.readFile("src/shared/Locale.luau")

local passed, failed = 0, 0
local function check(name, ok)
	if ok then
		passed += 1
	else
		failed += 1
		print("FAIL " .. name)
	end
end

-- What can be had without crafting, and with which tool tier. Hide comes from hunting, AlphaFang from the boss.
local function countKey(key)
	local _, count = string.gsub(Locale, `%["{string.gsub(key, "%.", "%%.")}"%]`, "")
	return count
end

local categories = {}
for _, entry in Recipes.Categories do
	categories[entry.Id] = true
	check(`{entry.Id}: name in both languages`, countKey("craft.cat." .. entry.Id) == 2)
end
for _, id in Recipes.Order do
	local recipe = Recipes.Get(id)
	local def = Items.Get(recipe.ResultItem)
	check(`{id}: result exists`, def ~= nil)
	check(`{id}: known tab`, categories[recipe.Category] == true)
	check(
		`{id}: name and description in both languages`,
		countKey("item." .. id) == 2 and countKey("item.desc." .. id) == 2
	)
	local kinds = 0
	for item, qty in recipe.Ingredients do
		kinds += 1
		check(
			`{id}: {item} exists and fits one stack`,
			Items.Get(item) ~= nil and qty <= Items.Get(item).StackSize
		)
		check(`{id}: tells where {item} comes from`, countKey("item.from." .. item) == 2)
	end
	check(`{id}: at most 4 ingredients`, kinds <= 4)
end

-- Play it through: craft everything reachable until nothing new appears.
local owned = {
	Hide = true,
	AlphaFang = true,
	EmberScale = true,
	DragonPearl = true,
	StoneCore = true,
	StormFeather = true,
}
local REWARDS = {
	AlphaBlade = true,
	EmberBlade = true,
	WaveTrident = true,
	QuakeHammer = true,
	StormBow = true,
}
local benches = { Workbench = true } -- StationService: every team starts with a crafting table
local tier = { Axe = 0, Pickaxe = 0 }
local kit = { WoodAxe = true, WoodPickaxe = true } -- GameConfig.StarterKit
local step = {}
for round = 1, 12 do
	for id in kit do
		owned[id] = true
	end
	for id in table.clone(owned) do
		local def = Items.Get(id)
		if def.ToolClass then
			tier[def.ToolClass] = math.max(tier[def.ToolClass], def.Tier)
		elseif def.StationType == "Workbench" then
			benches.Workbench = true
		end
	end
	for _, node in Resources.Nodes do
		if
			not node.ToolClass
			or (tier[node.ToolClass] > 0 and tier[node.ToolClass] >= node.MinTier)
		then
			owned[node.ItemId] = true
		end
	end
	for _, id in Recipes.Order do
		local recipe = Recipes.Get(id)
		local ok = benches[recipe.Station] == true
		for item in recipe.Ingredients do
			ok = ok and owned[item] == true
		end
		if ok and not step[id] then
			step[id] = round
			owned[id] = true
		end
	end
end
for _, id in Recipes.Order do
	check(`{id}: reachable from the starter kit`, step[id] ~= nil)
end
check("scrap is taken by hand", Resources.GetNode("ScrapPile").ToolClass == nil)
check("iron axe upgrades the stone axe", Recipes.Get("IronAxe").Ingredients.StoneAxe == 1)
check(
	"iron pickaxe upgrades the stone one",
	Recipes.Get("IronPickaxe").Ingredients.StonePickaxe == 1
)

-- Every tool, weapon and suit has a recipe, but the boss weapon is only a reward.
check("the boss weapon cannot be crafted", Recipes.Get("AlphaBlade") == nil)
check("one boss trophy is enough", Recipes.Get("AlphaArmor").Ingredients.AlphaFang == 1)
for id in REWARDS do
	check(`{id}: only a reward`, Recipes.Get(id) == nil and Items.Get(id).Kind == "Weapon")
	check(`{id}: has stats`, Combat.Weapons[id] ~= nil and countKey("reward." .. id) == 2)
	check(`{id}: has texts`, countKey("item." .. id) == 2 and countKey("item.desc." .. id) == 2)
end
for trophy, made in
	{
		EmberScale = { "EmberArmor", "FireArrow" },
		DragonPearl = { "TideArmor", "EndlessFlask" },
		StoneCore = { "GraniteArmor", "DragonBrick" },
		StormFeather = { "GaleArmor", "Glider" },
	}
do
	check(
		`{trophy}: has texts`,
		countKey("reward." .. trophy) == 2 and countKey("item." .. trophy) == 2
	)
	for _, id in made do
		check(`{trophy} makes {id}`, Recipes.Get(id).Ingredients[trophy] == 1)
	end
end
for id, spec in Armor.Armors do
	check(`{id}: blocks less than half`, spec.Reduction < 0.5)
end
for id, def in Items.Items do
	if not REWARDS[id] and (def.Kind == "Tool" or def.Kind == "Weapon" or def.Kind == "Armor") then
		check(`{id}: has a recipe`, Recipes.Get(id) ~= nil)
	end
end

-- Effort in tool-free units: how many nodes a recipe costs.
local PER_NODE = { Wood = 12, Stone = 16, Fiber = 4, Scrap = 6, Hide = 1.5 }
local nodes
function nodes(id)
	local total = 0
	for item, qty in Recipes.Get(id).Ingredients do
		total += if PER_NODE[item] then qty / PER_NODE[item] else qty * nodes(item)
	end
	return total
end
for _, chain in
	{
		{ "WoodAxe", "StoneAxe", "IronAxe" },
		{ "WoodPickaxe", "StonePickaxe", "IronPickaxe" },
		{ "WoodArmor", "StoneArmor", "IronArmor" },
		{ "WoodenSpear", "IronSpear", "Machete" },
	}
do
	for index = 2, #chain do
		check(
			`{chain[index]} costs more than {chain[index - 1]}`,
			nodes(chain[index]) > nodes(chain[index - 1])
		)
	end
	check(`{chain[3]} costs at most 10 nodes`, nodes(chain[3]) <= 10)
end

-- Armor.
local last, lastWear = 0, 0
for _, id in Armor.Order do
	local spec, def = Armor.Get(id), Items.Get(id)
	check(`{id}: is an armor item`, def.Kind == "Armor" and def.StackSize == 1)
	check(
		`{id}: better than the one before`,
		spec.Reduction > last and def.MaxDurability > lastWear
	)
	last, lastWear = spec.Reduction, def.MaxDurability
end
check("no armor blocks half of a hit", last < 0.5)
check("no armor = full damage", Armor.Reduce(20, nil) == 20 and Armor.Reduce(20, "Wood") == 20)
check("wood armor blocks 15%", math.abs(Armor.Reduce(20, "WoodArmor") - 17) < 1e-6)
local function hitsToKill(armor)
	return math.ceil(100 / Armor.Reduce(Combat.Weapons.Machete.Damage, armor) - 1e-9)
end
check("machete: 4 hits bare", hitsToKill(nil) == 4)
check("machete: iron armor buys two hits", hitsToKill("IronArmor") == 6)
check("machete: boss armor buys three", hitsToKill("AlphaArmor") == 7)

print(`recipe_config: {passed} passed, {failed} failed`)
if failed > 0 then
	process.exit(1)
end
