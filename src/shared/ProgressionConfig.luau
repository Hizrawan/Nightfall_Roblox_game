--!strict
-- L3 Rank and XP values (GDD Phase 2 Bab 4.1-4.3). Tune by playtest.
return {
	MaxLevel = 50,
	BaseXp = 100, -- XP from level n to n+1 = BaseXp + StepXp * (n - 1)
	StepXp = 25,
	LevelCoins = 20, -- [PROPOSED] paid for every level reached
	TierBonusCoins = 100, -- [PROPOSED] extra when a new tier starts
	Tiers = {
		{ Level = 1, Name = "Castaway" },
		{ Level = 10, Name = "Scavenger" },
		{ Level = 20, Name = "Forager" },
		{ Level = 30, Name = "Raider" },
		{ Level = 40, Name = "Warden" },
		{ Level = 50, Name = "Apex" },
	},
	Xp = {
		Night = 50,
		Flee = 300,
		CTF = 250,
		Surrender = 250,
		Defeat = 40,
		Monster = 5,
		Craft = 10,
		BaseClaim = 30,
		Session = 100,
	},
	DefeatsPerSession = 5,
	MonstersPerNight = 20,
}
