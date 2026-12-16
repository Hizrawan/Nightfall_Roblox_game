--!strict
-- ClassConfig (L12, GDD Phase 2 Bab 4.5-4.9): the five classes, what each level costs and what it gives.
-- Data only, all values [PROPOSED]. Bonuses are economy / utility / information only (Bab 4.8), never combat.
--
-- Modifiers: a level lists the values that are NEW or CHANGED at that level; a later level replaces the value of
-- an earlier one (Forager yield is 10% at level 1 and 15% at level 3, not 25%). Fractions are 0..1.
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
	Text: string, -- shown in the lobby panel (Indonesian)
}

export type ClassDef = {
	Id: string,
	Name: string,
	Role: string,
	Levels: { Level },
}

local COSTS = { 800, 1200, 2000 }
local RANKS = { 1, 10, 25 }

local function level(index: number, text: string, modifiers: { [string]: number }): Level
	return {
		CoinCost = COSTS[index],
		RequiredRank = RANKS[index],
		ProductId = 0,
		Modifiers = modifiers,
		Text = text,
	}
end

local CLASSES: { [string]: ClassDef } = {
	Forager = {
		Id = "Forager",
		Name = "Forager",
		Role = "Ekonomi",
		Levels = {
			level(1, "Hasil Kayu, Batu, Serat +10%", { GatherYield = 0.10 }),
			level(2, "Tas +2 slot", { BagSlots = 2 }),
			level(
				3,
				"Hasil +15%, gathering 10% lebih cepat",
				{ GatherYield = 0.15, GatherSpeed = 0.10 }
			),
		},
	},
	Builder = {
		Id = "Builder",
		Name = "Builder",
		Role = "Base",
		Levels = {
			level(1, "Bahan bangunan -10%", { BuildCostReduction = 0.10 }),
			level(2, "HP bangunan buatanmu +10%", { PieceHealth = 0.10 }),
			level(3, "Bahan bangunan -20%, bahan Claim Flag -25%", {
				BuildCostReduction = 0.20,
				FlagCostReduction = 0.25,
			}),
		},
	},
	Hunter = {
		Id = "Hunter",
		Name = "Hunter",
		Role = "Berburu dan bertahan",
		Levels = {
			level(1, "Drop Makanan dari hewan +25%", { FoodDrop = 0.25 }),
			level(2, "Lapar turun 15% lebih lambat", { HungerSlow = 0.15 }),
			level(3, "Jarak deteksi Night Stalker -20%", { StalkerDetectReduction = 0.20 }),
		},
	},
	Medic = {
		Id = "Medic",
		Name = "Medic",
		Role = "Pemulihan",
		Levels = {
			level(1, "Efek Perban +25%", { BandageHeal = 0.25 }),
			level(2, "Perban dibuat 30% lebih cepat, bisa dipakai ke rekan tim", {
				BandageCraftSpeed = 0.30,
				BandageAlly = 1,
			}),
			level(3, "Regen Health +20%", { HealthRegen = 0.20 }),
		},
	},
	Scout = {
		Id = "Scout",
		Name = "Scout",
		Role = "Informasi",
		Levels = {
			level(1, "Tanda resource node dalam 60 stud", { ScoutNodeRadius = 60 }),
			level(2, "Peringatan arah monster dalam 70 stud", { ScoutMonsterRadius = 70 }),
			level(3, "Tanda Loot Bag dan loot langka dalam 100 stud", { ScoutLootRadius = 100 }),
		},
	},
}

local ORDER: { string } = { "Forager", "Builder", "Hunter", "Medic", "Scout" }

local CAPS: { [string]: number } = {
	GatherYield = 0.25,
	GatherSpeed = 0.25,
	BagSlots = 2,
	BuildCostReduction = 0.25,
	PieceHealth = 0.25,
	FlagCostReduction = 0.25,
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
