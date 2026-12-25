--!strict
-- Item definitions (GDD Bab 6.2, 6.4, 6.6). Stack sizes are PROPOSED values from the GDD.
-- Non-stackable items (tools, weapons) occupy one slot and carry durability.
-- Only MVP items exist for now; Phase 2 resources (Fuel, Radio Parts, Medical Supplies)
-- are added with their milestones.

export type Rarity = "Common" | "Uncommon" | "Rare"

export type ItemDef = {
	Id: string,
	Kind: "Resource" | "Tool" | "Weapon" | "Armor" | "Placeable",
	StackSize: number, -- 1 for non-stackable items
	Rarity: Rarity,
	ToolClass: string?, -- "Axe" | "Pickaxe" (tools only)
	Tier: number?, -- tool tier (tools only)
	MaxDurability: number?, -- tools, weapons and armor
	StationType: string?, -- "Campfire" | "Workbench": placeable as a crafting station (M5 stand-in)
}

local ITEMS: { [string]: ItemDef } = {
	Wood = { Id = "Wood", Kind = "Resource", StackSize = 50, Rarity = "Common" },
	Stone = { Id = "Stone", Kind = "Resource", StackSize = 50, Rarity = "Common" },
	Fiber = { Id = "Fiber", Kind = "Resource", StackSize = 50, Rarity = "Common" },
	-- From animals and lynxes: the reason to hunt. Straps for armor and grips.
	Hide = { Id = "Hide", Kind = "Resource", StackSize = 30, Rarity = "Common" },
	-- Boss trophies: one per boss, only a boss reward, used in its own armor recipe.
	AlphaFang = { Id = "AlphaFang", Kind = "Resource", StackSize = 10, Rarity = "Rare" },
	Food = { Id = "Food", Kind = "Resource", StackSize = 10, Rarity = "Common" },
	Water = { Id = "Water", Kind = "Resource", StackSize = 5, Rarity = "Common" },
	Scrap = { Id = "Scrap", Kind = "Resource", StackSize = 30, Rarity = "Common" },
	Fuel = { Id = "Fuel", Kind = "Resource", StackSize = 10, Rarity = "Uncommon" },
	RadioPart = { Id = "RadioPart", Kind = "Resource", StackSize = 5, Rarity = "Rare" },
	MedicalSupply = { Id = "MedicalSupply", Kind = "Resource", StackSize = 10, Rarity = "Uncommon" },
	Bandage = { Id = "Bandage", Kind = "Resource", StackSize = 10, Rarity = "Common" },
	SignalFlare = { Id = "SignalFlare", Kind = "Resource", StackSize = 5, Rarity = "Uncommon" },
	NavigationDevice = {
		Id = "NavigationDevice",
		Kind = "Resource",
		StackSize = 5,
		Rarity = "Rare",
	},

	-- Tool tiers (Gathering): Lv1 = Wood, Lv2 = Rock/Stone, Lv3 = Metal/Iron. The ids are kept
	-- stable: StoneAxe / StonePickaxe are the Lv2 (rock) tools their Blender templates are named
	-- after, and IronAxe / IronPickaxe are the Lv3 (metal) tools. Wood tools have no mesh template
	-- yet, so CombatAnim falls back to its graybox build for them. Stats are PROPOSED.
	WoodAxe = {
		Id = "WoodAxe",
		Kind = "Tool",
		StackSize = 1,
		Rarity = "Common",
		ToolClass = "Axe",
		Tier = 1,
		MaxDurability = 60,
	},
	WoodPickaxe = {
		Id = "WoodPickaxe",
		Kind = "Tool",
		StackSize = 1,
		Rarity = "Common",
		ToolClass = "Pickaxe",
		Tier = 1,
		MaxDurability = 60,
	},
	StoneAxe = {
		Id = "StoneAxe",
		Kind = "Tool",
		StackSize = 1,
		Rarity = "Uncommon",
		ToolClass = "Axe",
		Tier = 2,
		MaxDurability = 100,
	},
	StonePickaxe = {
		Id = "StonePickaxe",
		Kind = "Tool",
		StackSize = 1,
		Rarity = "Uncommon",
		ToolClass = "Pickaxe",
		Tier = 2,
		MaxDurability = 100,
	},
	IronAxe = {
		Id = "IronAxe",
		Kind = "Tool",
		StackSize = 1,
		Rarity = "Rare",
		ToolClass = "Axe",
		Tier = 3,
		MaxDurability = 180,
	},
	IronPickaxe = {
		Id = "IronPickaxe",
		Kind = "Tool",
		StackSize = 1,
		Rarity = "Rare",
		ToolClass = "Pickaxe",
		Tier = 3,
		MaxDurability = 180,
	},
	-- M5 crafting results. Stack sizes and durability are PROPOSED (GDD does not list them).
	Machete = {
		Id = "Machete",
		Kind = "Weapon",
		StackSize = 1,
		Rarity = "Uncommon",
		MaxDurability = 120,
	},
	AlphaBlade = {
		Id = "AlphaBlade",
		Kind = "Weapon",
		StackSize = 1,
		Rarity = "Rare",
		MaxDurability = 220,
	},
	WoodenSpear = {
		Id = "WoodenSpear",
		Kind = "Weapon",
		StackSize = 1,
		Rarity = "Common",
		MaxDurability = 60,
	},
	IronSpear = {
		Id = "IronSpear",
		Kind = "Weapon",
		StackSize = 1,
		Rarity = "Uncommon",
		MaxDurability = 120,
	},
	-- Armor (ArmorConfig holds what it blocks). Durability = hits it survives.
	WoodArmor = {
		Id = "WoodArmor",
		Kind = "Armor",
		StackSize = 1,
		Rarity = "Common",
		MaxDurability = 40,
	},
	StoneArmor = {
		Id = "StoneArmor",
		Kind = "Armor",
		StackSize = 1,
		Rarity = "Uncommon",
		MaxDurability = 70,
	},
	IronArmor = {
		Id = "IronArmor",
		Kind = "Armor",
		StackSize = 1,
		Rarity = "Rare",
		MaxDurability = 120,
	},
	AlphaArmor = {
		Id = "AlphaArmor",
		Kind = "Armor",
		StackSize = 1,
		Rarity = "Rare",
		MaxDurability = 180,
	},
	-- Trial ranged weapon + its ammo (GDD "Bow + Arrow"; ammo is a plain resource, never gathered
	-- from nodes, only crafted). PROPOSED stats.
	HuntingBow = {
		Id = "HuntingBow",
		Kind = "Weapon",
		StackSize = 1,
		Rarity = "Uncommon",
		MaxDurability = 80,
	},
	Arrow = { Id = "Arrow", Kind = "Resource", StackSize = 50, Rarity = "Common" },
	Campfire = {
		Id = "Campfire",
		Kind = "Placeable",
		StackSize = 5,
		Rarity = "Common",
		StationType = "Campfire",
	},
	Workbench = {
		Id = "Workbench",
		Kind = "Placeable",
		StackSize = 1,
		Rarity = "Common",
		StationType = "Workbench",
	},
	-- Dragons: each gives its own weapon or its own material (MonsterDef.Reward). The player chooses what the material becomes.
	EmberBlade = {
		Id = "EmberBlade",
		Kind = "Weapon",
		StackSize = 1,
		Rarity = "Rare",
		MaxDurability = 220,
	},
	WaveTrident = {
		Id = "WaveTrident",
		Kind = "Weapon",
		StackSize = 1,
		Rarity = "Rare",
		MaxDurability = 220,
	},
	QuakeHammer = {
		Id = "QuakeHammer",
		Kind = "Weapon",
		StackSize = 1,
		Rarity = "Rare",
		MaxDurability = 200,
	},
	StormBow = {
		Id = "StormBow",
		Kind = "Weapon",
		StackSize = 1,
		Rarity = "Rare",
		MaxDurability = 160,
	},
	EmberScale = {
		Id = "EmberScale",
		Kind = "Resource",
		StackSize = 10,
		Rarity = "Rare",
	},
	DragonPearl = {
		Id = "DragonPearl",
		Kind = "Resource",
		StackSize = 10,
		Rarity = "Rare",
	},
	StoneCore = {
		Id = "StoneCore",
		Kind = "Resource",
		StackSize = 10,
		Rarity = "Rare",
	},
	StormFeather = {
		Id = "StormFeather",
		Kind = "Resource",
		StackSize = 10,
		Rarity = "Rare",
	},
	EmberArmor = {
		Id = "EmberArmor",
		Kind = "Armor",
		StackSize = 1,
		Rarity = "Rare",
		MaxDurability = 190,
	},
	TideArmor = {
		Id = "TideArmor",
		Kind = "Armor",
		StackSize = 1,
		Rarity = "Rare",
		MaxDurability = 190,
	},
	GraniteArmor = {
		Id = "GraniteArmor",
		Kind = "Armor",
		StackSize = 1,
		Rarity = "Rare",
		MaxDurability = 240,
	},
	GaleArmor = {
		Id = "GaleArmor",
		Kind = "Armor",
		StackSize = 1,
		Rarity = "Rare",
		MaxDurability = 170,
	},
	FireArrow = {
		Id = "FireArrow",
		Kind = "Resource",
		StackSize = 50,
		Rarity = "Rare",
	},
	EndlessFlask = {
		Id = "EndlessFlask",
		Kind = "Resource",
		StackSize = 1,
		Rarity = "Rare",
	},
	DragonBrick = {
		Id = "DragonBrick",
		Kind = "Resource",
		StackSize = 20,
		Rarity = "Rare",
	},
	Glider = {
		Id = "Glider",
		Kind = "Resource",
		StackSize = 1,
		Rarity = "Rare",
	},
	-- Placed by base claiming (M6), not by the station placement in M5.
	ClaimFlag = { Id = "ClaimFlag", Kind = "Placeable", StackSize = 1, Rarity = "Common" },
}

for _, item in ITEMS do
	table.freeze(item)
end
table.freeze(ITEMS)

local ItemConfig = {}

ItemConfig.Items = ITEMS

function ItemConfig.Get(itemId: string): ItemDef?
	return ITEMS[itemId]
end

return ItemConfig
