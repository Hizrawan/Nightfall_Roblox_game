--!strict
-- Item definitions (GDD Bab 6.2, 6.4, 6.6). Stack sizes are PROPOSED values from the GDD.
-- Non-stackable items (tools, weapons) occupy one slot and carry durability.
-- Only MVP items exist for now; Phase 2 resources (Fuel, Radio Parts, Medical Supplies)
-- are added with their milestones.

export type Rarity = "Common" | "Uncommon" | "Rare"

export type ItemDef = {
	Id: string,
	Kind: "Resource" | "Tool" | "Weapon" | "Placeable",
	StackSize: number, -- 1 for non-stackable items
	Rarity: Rarity,
	ToolClass: string?, -- "Axe" | "Pickaxe" (tools only)
	Tier: number?, -- tool tier (tools only)
	MaxDurability: number?, -- tools and weapons
	StationType: string?, -- "Campfire" | "Workbench": placeable as a crafting station (M5 stand-in)
}

local ITEMS: { [string]: ItemDef } = {
	Wood = { Id = "Wood", Kind = "Resource", StackSize = 50, Rarity = "Common" },
	Stone = { Id = "Stone", Kind = "Resource", StackSize = 50, Rarity = "Common" },
	Fiber = { Id = "Fiber", Kind = "Resource", StackSize = 50, Rarity = "Common" },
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

	StoneAxe = {
		Id = "StoneAxe",
		Kind = "Tool",
		StackSize = 1,
		Rarity = "Common",
		ToolClass = "Axe",
		Tier = 1,
		MaxDurability = 100,
	},
	StonePickaxe = {
		Id = "StonePickaxe",
		Kind = "Tool",
		StackSize = 1,
		Rarity = "Common",
		ToolClass = "Pickaxe",
		Tier = 1,
		MaxDurability = 100,
	},
	-- M5 crafting results. Stack sizes and durability are PROPOSED (GDD does not list them).
	Machete = {
		Id = "Machete",
		Kind = "Weapon",
		StackSize = 1,
		Rarity = "Uncommon",
		MaxDurability = 120,
	},
	WoodenSpear = {
		Id = "WoodenSpear",
		Kind = "Weapon",
		StackSize = 1,
		Rarity = "Common",
		MaxDurability = 60,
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
