--!strict
-- L4 (GDD Phase 2 Bab 5). Coins are [PROPOSED]. BadgeId = 0 means no Roblox Badge yet:
-- create it in Creator Hub and paste its id here. No achievement asks for kills.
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
		Id = "Escapist",
		Coins = 100,
		BadgeId = 0,
		Stat = "successfulEscapes",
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
		Id = "Veteran",
		Coins = 500,
		BadgeId = 0,
		Stat = "nightsSurvived",
		Goal = 100,
	},
}

return LIST
