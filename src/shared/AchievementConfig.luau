--!strict
-- L4 (GDD Phase 2 Bab 5). Coins are [PROPOSED]. BadgeId = 0 means no Roblox Badge yet:
-- create it in Creator Hub and paste its id here. Stat = a lifetime counter: PlayerStatsService, or daysPlayed from the progression.
-- Names and texts are in Locale (badge.<Id>.name / .text, where %d is the Goal).
export type Def = {
	Id: string,
	Coins: number,
	BadgeId: number,
	Stat: string?,
	Event: string?,
	Goal: number,
}

local LIST: { Def } = {
	{
		Id = "FirstNight",
		Coins = 50,
		BadgeId = 0,
		Stat = "nightsSurvived",
		Goal = 1,
	},
	{
		Id = "Survive3",
		Coins = 100,
		BadgeId = 0,
		Event = "Nights",
		Goal = 3,
	},
	{
		Id = "Builder",
		Coins = 150,
		BadgeId = 0,
		Event = "Pieces",
		Goal = 50,
	},
	{
		Id = "Explorer",
		Coins = 100,
		BadgeId = 0,
		Event = "Explored",
		Goal = 12, -- districts
	},
	{
		Id = "Gatherer",
		Coins = 200,
		BadgeId = 0,
		Stat = "totalResourcesGathered",
		Goal = 2000,
	},
	{
		Id = "Friends",
		Coins = 150,
		BadgeId = 0,
		Event = "Friends",
		Goal = 1,
	},
	{
		Id = "Escapist",
		Coins = 100,
		BadgeId = 0,
		Stat = "successfulEscapes",
		Goal = 1,
	},
	{
		Id = "Social",
		Coins = 200,
		BadgeId = 0,
		Event = "Social",
		Goal = 1,
	},
	{
		Id = "Hunter1",
		Coins = 100,
		BadgeId = 0,
		Stat = "monstersKilled",
		Goal = 100,
	},
	{
		Id = "Hunter2",
		Coins = 250,
		BadgeId = 0,
		Stat = "monstersKilled",
		Goal = 250,
	},
	{
		Id = "Hunter3",
		Coins = 500,
		BadgeId = 0,
		Stat = "monstersKilled",
		Goal = 500,
	},
	{
		Id = "DragonSlayer",
		Coins = 500,
		BadgeId = 0,
		Stat = "dragonsKilled",
		Goal = 1,
	},
	{
		Id = "AllWays",
		Coins = 300,
		BadgeId = 0,
		Event = "AllWays",
		Goal = 1,
	},
	{
		Id = "Flags50",
		Coins = 750,
		BadgeId = 0,
		Stat = "ctfVictories",
		Goal = 50,
	},
	{
		Id = "Veteran",
		Coins = 500,
		BadgeId = 0,
		Stat = "nightsSurvived",
		Goal = 100,
	},
	{
		Id = "Days100",
		Coins = 1000,
		BadgeId = 0,
		Stat = "daysPlayed",
		Goal = 100,
	},
}

return LIST
