--!strict
-- Loot chests: how many stand in each zone, which kind, and what is inside. All values PROPOSED.
-- Timers and distances are in GameConfig.Chests; monster drops are in MonsterConfig.

local LootMath = require(script.Parent.LootMath)

export type ChestKind = {
	Id: string,
	Drops: { LootMath.Drop },
}

local function item(id: string, min: number, max: number, chance: number): LootMath.Drop
	return table.freeze({ ItemId = id, Min = min, Max = max, Chance = chance })
end

local KINDS: { [string]: ChestKind } = {
	-- Near the start: Lv1 wood tools, sometimes Lv2 stone.
	Wood = {
		Id = "Wood",
		Drops = {
			item("Wood", 6, 12, 1),
			item("Food", 1, 3, 0.7),
			item("Arrow", 4, 8, 0.6),
			item("WoodAxe", 1, 1, 0.35),
			item("WoodPickaxe", 1, 1, 0.35),
			item("WoodenSpear", 1, 1, 0.3),
			item("WoodArmor", 1, 1, 0.2),
			item("StoneAxe", 1, 1, 0.12),
			item("StonePickaxe", 1, 1, 0.12),
		},
	},
	Stone = {
		Id = "Stone",
		Drops = {
			item("Stone", 6, 12, 1),
			item("Bandage", 1, 2, 0.6),
			item("Arrow", 6, 12, 0.6),
			item("Scrap", 2, 5, 0.6),
			item("StoneAxe", 1, 1, 0.4),
			item("StonePickaxe", 1, 1, 0.4),
			item("HuntingBow", 1, 1, 0.2),
			item("StoneArmor", 1, 1, 0.18),
			item("IronAxe", 1, 1, 0.08),
			item("IronPickaxe", 1, 1, 0.08),
		},
	},
	-- Dangerous places: Lv3 iron tools.
	Iron = {
		Id = "Iron",
		Drops = {
			item("Scrap", 5, 10, 1),
			item("MedicalSupply", 1, 2, 0.6),
			item("Arrow", 8, 16, 0.7),
			item("IronAxe", 1, 1, 0.35),
			item("IronPickaxe", 1, 1, 0.35),
			item("Machete", 1, 1, 0.3),
			item("IronSpear", 1, 1, 0.3),
			item("IronArmor", 1, 1, 0.15),
			item("RadioPart", 1, 1, 0.15),
		},
	},
}

-- Chests per zone KIND, so every district is worth the same.
local ZONE_CHESTS: { [string]: { [string]: number } } = {
	District = { Wood = 1 },
	Wild = { Stone = 1 },
	Arena = { Iron = 4 },
}

for _, kind in KINDS do
	table.freeze(kind.Drops)
	table.freeze(kind)
end
for _, counts in ZONE_CHESTS do
	table.freeze(counts)
end

local LootConfig = {}

LootConfig.Kinds = table.freeze(KINDS)
LootConfig.ZoneChests = table.freeze(ZONE_CHESTS)
LootConfig.FoundDurabilityLow = 0.5 -- a found tool has at least this share of its durability

return LootConfig
