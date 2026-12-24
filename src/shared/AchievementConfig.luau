--!strict
-- L4 (GDD Phase 2 Bab 5). Coins are [PROPOSED]. BadgeId = 0 means no Roblox Badge yet:
-- create it in Creator Hub and paste its id here. No achievement asks for kills.
export type Def = {
	Id: string,
	Name: string,
	Text: string,
	Coins: number,
	BadgeId: number,
	Stat: string?,
	Event: string?,
	Goal: number,
}

local LIST: { Def } = {
	{
		Id = "FirstNight",
		Name = "Malam Pertama",
		Text = "Bertahan satu malam",
		Coins = 50,
		BadgeId = 0,
		Stat = "nightsSurvived",
		Goal = 1,
	},
	{
		Id = "Survive3",
		Name = "Tahan Banting",
		Text = "Bertahan 3 malam dalam satu sesi",
		Coins = 100,
		BadgeId = 0,
		Event = "Nights",
		Goal = 3,
	},
	{
		Id = "Escapist",
		Name = "Lolos!",
		Text = "Kabur dari pulau pertama kali",
		Coins = 100,
		BadgeId = 0,
		Stat = "successfulEscapes",
		Goal = 1,
	},
	{
		Id = "AllWays",
		Name = "Dua Jalan",
		Text = "Rebut bendera tim lain dan kabur dengan perahu",
		Coins = 300,
		BadgeId = 0,
		Event = "AllWays",
		Goal = 1,
	},
	{
		Id = "Builder",
		Name = "Arsitek",
		Text = "Base dengan 50 piece",
		Coins = 150,
		BadgeId = 0,
		Event = "Pieces",
		Goal = 50,
	},
	{
		Id = "Explorer",
		Name = "Penjelajah",
		Text = "Kunjungi 12 district dalam satu pertandingan",
		Coins = 100,
		BadgeId = 0,
		Event = "Explored",
		Goal = 1,
	},
	{
		Id = "Social",
		Name = "Setia Kawan",
		Text = "Beraliansi melawan boss, lalu kabur bersama tim",
		Coins = 200,
		BadgeId = 0,
		Event = "Social",
		Goal = 1,
	},
	{
		Id = "Veteran",
		Name = "Veteran",
		Text = "Total 100 malam bertahan",
		Coins = 500,
		BadgeId = 0,
		Stat = "nightsSurvived",
		Goal = 100,
	},
}

return LIST
