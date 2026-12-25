--!strict
-- DailyRewardConfig (GDD Phase 3 P3-14): data only. The 7-day login reward track.
-- Every value here is a [PROPOSED] mock placeholder: the "item" names, rarities and icon codes are
-- DISPLAY ONLY labels for the reward cards (the real items they stand for are not designed yet and are
-- never granted to the session inventory). What a claim actually pays is Coins and / or XP through
-- RewardService (source "Daily"); the day boundary and cycle length are tunables in GameConfig.DailyReward.

export type DailyRewardKind = "Coins" | "Xp"
export type DailyRewardRarity = "Common" | "Uncommon" | "Rare" | "Epic" | "Legendary"
export type DailyRewardIcon = "Gold" | "Shard" | "Key" | "Potion" | "Ore" | "Banner" | "Chest"

export type DailyRewardDay = {
	Day: number,
	Coins: number?,
	Xp: number?,
	ItemName: string, -- mock placeholder label (display only)
	ItemRarity: DailyRewardRarity,
	Icon: DailyRewardIcon,
	Note: string?, -- optional short caption for the card
	GrandPrize: boolean?, -- Day 7 highlight
}

export type DailyRewardConfigData = {
	Track: { DailyRewardDay },
	ByDay: { [number]: DailyRewardDay },
	MaxXp: number,
	Milestone: { Every: number, CoinsPerStep: number, MaxSteps: number },
}

local TRACK: { DailyRewardDay } = {
	{
		Day = 1,
		Coins = 200,
		ItemName = "Gold Pouch",
		ItemRarity = "Common",
		Icon = "Gold",
	},
	{
		Day = 2,
		Xp = 250,
		ItemName = "Moon Shard",
		ItemRarity = "Common",
		Icon = "Shard",
	},
	{
		Day = 3,
		Coins = 400,
		ItemName = "Relic Key",
		ItemRarity = "Uncommon",
		Icon = "Key",
	},
	{
		Day = 4,
		Xp = 350,
		ItemName = "Greater Health Potion",
		ItemRarity = "Uncommon",
		Icon = "Potion",
	},
	{
		Day = 5,
		Coins = 600,
		ItemName = "Iron Ore Bundle",
		ItemRarity = "Rare",
		Icon = "Ore",
	},
	{
		Day = 6,
		Xp = 500,
		ItemName = "Royal Banner",
		ItemRarity = "Epic",
		Icon = "Banner",
	},
	{
		Day = 7,
		Coins = 1000,
		Xp = 750,
		ItemName = "Mythic Chest",
		ItemRarity = "Legendary",
		Icon = "Chest",
		Note = "Hadiah utama",
		GrandPrize = true,
	},
}

local byDay: { [number]: DailyRewardDay } = {}
local maxXp = 0
for _, def in TRACK do
	byDay[def.Day] = def
	maxXp = math.max(maxXp, def.Xp or 0)
end

local DailyRewardConfig: DailyRewardConfigData = {
	Track = TRACK,
	ByDay = byDay,
	MaxXp = maxXp,
	-- [PROPOSED] bonus for every 7 days in a row, on top of the card: day 7 +500, 14 +1000, 21 and later +1500.
	Milestone = { Every = 7, CoinsPerStep = 500, MaxSteps = 3 },
}

return DailyRewardConfig
