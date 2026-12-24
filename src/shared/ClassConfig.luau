--!strict
-- ClassConfig (L12, GDD Phase 2 Bab 4.5-4.9): the five classes, what each level costs and what it gives.
-- Role and level texts are in Locale (class.<Id>.role, class.<Id>.<level>): change them with the numbers here.
-- Data only, all values [PROPOSED]. Bonuses are economy / utility / information only (Bab 4.8), never combat.
--
-- Modifiers: a level lists the values that are NEW or CHANGED at that level; a later level replaces the value of
-- an earlier one (Forager yield is 10% at level 1 and 20% at level 3, not 30%). Fractions are 0..1.
-- Caps: the highest value any class may give per stat. 25% is the GDD default; BandageCraftSpeed is 30% because
-- the class table of Bab 4.6 asks for it.
--
-- ProductId 0 = the Developer Product does not exist yet: the Robux button is hidden. Each (class, level) needs
-- its own product, 15 in total. Prices in Robux are set in the Creator Hub after the Coins economy is playtested.

export type Level = {
	CoinCost: number,
	RequiredRank: number,
	ProductId: number,
	Modifiers: { [string]: number },
}

export type ClassDef = {
	Id: string,
	Name: string,
	Levels: { Level },
}

local COSTS = { 800, 1200, 2000 }
local RANKS = { 1, 10, 25 }

local function level(index: number, modifiers: { [string]: number }): Level
	return {
		CoinCost = COSTS[index],
		RequiredRank = RANKS[index],
		ProductId = 0,
		Modifiers = modifiers,
	}
end

local CLASSES: { [string]: ClassDef } = {
	Forager = {
		Id = "Forager",
		Name = "Forager",
		Levels = {
			level(1, { GatherYield = 0.10 }),
			level(2, { BagSlots = 2 }),
			level(3, { GatherYield = 0.20 }),
		},
	},
	Builder = {
		Id = "Builder",
		Name = "Builder",
		Levels = {
			level(1, { BuildCostReduction = 0.10 }),
			level(2, { PieceHealth = 0.10 }),
			level(3, { BuildCostReduction = 0.25 }),
		},
	},
	Hunter = {
		Id = "Hunter",
		Name = "Hunter",
		Levels = {
			level(1, { FoodDrop = 0.25 }),
			level(2, { HungerSlow = 0.15 }),
			level(3, { StalkerDetectReduction = 0.20 }),
		},
	},
	Medic = {
		Id = "Medic",
		Name = "Medic",
		Levels = {
			level(1, { BandageHeal = 0.25 }),
			level(2, {
				BandageCraftSpeed = 0.30,
				BandageAlly = 1,
			}),
			level(3, { HealthRegen = 0.20 }),
		},
	},
	Scout = {
		Id = "Scout",
		Name = "Scout",
		Levels = {
			level(1, { ScoutNodeRadius = 60 }),
			level(2, { ScoutMonsterRadius = 70 }),
			level(3, { ScoutLootRadius = 100 }),
		},
	},
}

local ORDER: { string } = { "Forager", "Builder", "Hunter", "Medic", "Scout" }

local CAPS: { [string]: number } = {
	GatherYield = 0.25,
	BagSlots = 2,
	BuildCostReduction = 0.25,
	PieceHealth = 0.25,
	FoodDrop = 0.25,
	HungerSlow = 0.25,
	StalkerDetectReduction = 0.25,
	BandageHeal = 0.25,
	BandageCraftSpeed = 0.30,
	BandageAlly = 1,
	HealthRegen = 0.25,
	ScoutNodeRadius = 60,
	ScoutMonsterRadius = 70,
	ScoutLootRadius = 100,
}

local ClassConfig = {}

ClassConfig.Classes = CLASSES
ClassConfig.Order = ORDER
ClassConfig.Caps = CAPS
ClassConfig.MaxLevel = 3

return ClassConfig
