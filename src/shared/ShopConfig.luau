--!strict
-- ShopConfig (lobby hub): the Robux shop catalogue, the daily mission pool and the leaderboards.
-- GDD Bab 17 (PROPOSED): cosmetics only, never pay-to-win, never sold resources / weapons / PvP
-- advantages, and cosmetics are not session inventory so they never drop on death.
--
-- BEFORE SELLING ANYTHING (Roblox Creator Dashboard, in the experience):
--   * Monetization > Developer Products: create one product per `Source = "Product"` item and put
--     its id in `ProductId`.
--   * Monetization > Passes: create the Game Pass and put its id in `GamePassId`.
--   * Roblox decides the Robux price; `PriceHint` is only shown while the real price is loading.
-- An item whose id is still 0 shows "coming soon". In Studio only, Buy on such an item grants it
-- for free so the UI can be tested (see `ShopService`).

export type Kind = "Title" | "Trail"
export type Source = "Product" | "GamePass" | "Stars"

export type Item = {
	Id: string,
	Kind: Kind,
	Source: Source,
	ProductId: number?, -- Source = "Product"
	GamePassId: number?, -- Source = "GamePass"
	StarsRequired: number?, -- Source = "Stars": unlocked for free by daily mission stars
	PriceHint: number?, -- Robux, display fallback
	Text: string?, -- Title: the name tag shown over the head
	Color: Color3, -- Title text colour / Trail colour
}

export type MissionDef = {
	Id: string,
	Event: string, -- Gather | Monster | Craft | Station | Survive | Defeat | Flee | CTF
	Target: number,
	Stars: number,
	Tier: number, -- 1 easy, 2 medium, 3 hard: every day has one mission per tier
}

export type BoardDef = {
	Id: string,
	Field: string, -- PlayerLifetimeStats field, or "stars"
	Store: string, -- OrderedDataStore name
}

local ShopConfig = {}

ShopConfig.Items = {
	{
		Id = "title_survivor",
		Kind = "Title",
		Source = "Product",
		ProductId = 0,
		PriceHint = 49,
		Text = "Survivor",
		Color = Color3.fromRGB(120, 220, 140),
	},
	{
		Id = "title_raider",
		Kind = "Title",
		Source = "Product",
		ProductId = 0,
		PriceHint = 79,
		Text = "Raider",
		Color = Color3.fromRGB(235, 110, 90),
	},
	{
		Id = "title_supporter",
		Kind = "Title",
		Source = "GamePass",
		GamePassId = 0,
		PriceHint = 199,
		Text = "Supporter",
		Color = Color3.fromRGB(245, 200, 70),
	},
	{
		Id = "title_nightowl",
		Kind = "Title",
		Source = "Stars",
		StarsRequired = 5,
		Text = "Night Owl",
		Color = Color3.fromRGB(150, 160, 255),
	},
	{
		Id = "title_veteran",
		Kind = "Title",
		Source = "Stars",
		StarsRequired = 20,
		Text = "Veteran",
		Color = Color3.fromRGB(220, 220, 230),
	},
	{
		Id = "title_legend",
		Kind = "Title",
		Source = "Stars",
		StarsRequired = 60,
		Text = "Legend",
		Color = Color3.fromRGB(255, 170, 60),
	},
	{
		Id = "trail_ember",
		Kind = "Trail",
		Source = "Product",
		ProductId = 0,
		PriceHint = 99,
		Color = Color3.fromRGB(255, 120, 40),
	},
	{
		Id = "trail_frost",
		Kind = "Trail",
		Source = "Product",
		ProductId = 0,
		PriceHint = 99,
		Color = Color3.fromRGB(120, 200, 255),
	},
	{
		Id = "trail_void",
		Kind = "Trail",
		Source = "Product",
		ProductId = 0,
		PriceHint = 149,
		Color = Color3.fromRGB(170, 90, 255),
	},
} :: { Item }

-- One mission of each tier is picked per UTC day, the same for every player and server.
ShopConfig.Missions = {
	{ Id = "gather", Event = "Gather", Target = 40, Stars = 1, Tier = 1 },
	{ Id = "monster", Event = "Monster", Target = 5, Stars = 1, Tier = 1 },
	{ Id = "craft", Event = "Craft", Target = 3, Stars = 1, Tier = 1 },
	{ Id = "station", Event = "Station", Target = 1, Stars = 1, Tier = 1 },
	{ Id = "survive", Event = "Survive", Target = 1, Stars = 2, Tier = 2 },
	{ Id = "hunt", Event = "Monster", Target = 15, Stars = 2, Tier = 2 },
	{ Id = "harvest", Event = "Gather", Target = 120, Stars = 2, Tier = 2 },
	{ Id = "flee", Event = "Flee", Target = 1, Stars = 3, Tier = 3 },
	{ Id = "ctf", Event = "CTF", Target = 1, Stars = 3, Tier = 3 },
	{ Id = "defeat", Event = "Defeat", Target = 2, Stars = 3, Tier = 3 },
} :: { MissionDef }

ShopConfig.Boards = {
	{ Id = "nights", Field = "nightsSurvived", Store = "LB_NightsSurvived_v1" },
	{ Id = "escapes", Field = "successfulEscapes", Store = "LB_Escapes_v1" },
	{ Id = "defeated", Field = "playersDefeated", Store = "LB_PlayersDefeated_v1" },
	{ Id = "stars", Field = "stars", Store = "LB_MissionStars_v1" },
} :: { BoardDef }

ShopConfig.Leaderboard = {
	Entries = 10, -- rows shown
	CacheSeconds = 60, -- a board is fetched at most this often
	WriteIntervalSeconds = 2, -- OrderedDataStore writes are queued and spread out
}

local itemsById: { [string]: Item } = {}
for _, item in ShopConfig.Items do
	itemsById[item.Id] = item
end
local missionsById: { [string]: MissionDef } = {}
for _, mission in ShopConfig.Missions do
	missionsById[mission.Id] = mission
end
local boardsById: { [string]: BoardDef } = {}
for _, board in ShopConfig.Boards do
	boardsById[board.Id] = board
end

function ShopConfig.GetItem(id: string): Item?
	return itemsById[id]
end

function ShopConfig.GetMission(id: string): MissionDef?
	return missionsById[id]
end

function ShopConfig.GetBoard(id: string): BoardDef?
	return boardsById[id]
end

return ShopConfig
