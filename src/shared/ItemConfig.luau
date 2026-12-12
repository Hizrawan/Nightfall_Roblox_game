--!strict
-- Item definitions (GDD Bab 6.2, 6.4, 6.6). Stack sizes are PROPOSED values from the GDD.
-- Non-stackable items (tools, weapons) occupy one slot and carry durability.
-- Only MVP items exist for now; Phase 2 resources (Fuel, Radio Parts, Medical Supplies)
-- are added with their milestones.

export type Rarity = "Common" | "Uncommon" | "Rare"

export type ItemDef = {
	Id: string,
	Kind: "Resource" | "Tool",
	StackSize: number, -- 1 for non-stackable items
	Rarity: Rarity,
	ToolClass: string?, -- "Axe" | "Pickaxe" (tools only)
	Tier: number?, -- tool tier (tools only)
	MaxDurability: number?, -- tools only
}

local ITEMS: { [string]: ItemDef } = {
	Wood = { Id = "Wood", Kind = "Resource", StackSize = 50, Rarity = "Common" },
	Stone = { Id = "Stone", Kind = "Resource", StackSize = 50, Rarity = "Common" },
	Fiber = { Id = "Fiber", Kind = "Resource", StackSize = 50, Rarity = "Common" },
	Food = { Id = "Food", Kind = "Resource", StackSize = 10, Rarity = "Common" },
	Water = { Id = "Water", Kind = "Resource", StackSize = 5, Rarity = "Common" },
	Scrap = { Id = "Scrap", Kind = "Resource", StackSize = 30, Rarity = "Common" },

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
