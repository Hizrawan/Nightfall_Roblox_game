--!strict
-- L5 mission pool and rules (GDD Phase 2 Bab 6). Everything here is data: add a mission by adding a row.
-- All numbers are [PROPOSED] and tuned by playtest (Phase 2 Bab 1.1). The pure rules that use this
-- config live in MissionMath; the server side is MissionService; the client only reads names/texts.
--
-- Event kinds a mission can listen to (MissionService turns core signals into these; it never
-- reads a number from a client):
--   Gather         resource gathered              filter: ItemId (nil = any resource)   amount = units added
--   CraftNewTool   first craft of a tool/weapon of that kind in a session (distinct)    amount = 1
--   Night          night survived                                                      amount = 1
--   SessionNights  nights survived in THIS session so far (Mode = "Max")                amount = count
--   Piece          building piece placed by the player                                  amount = 1
--   Monster        monster killed by the player   filter: DefId (nil = any)             amount = 1
--   Victory        victory recorded for the player (Flee / CTF / Surrender)             amount = 1
--   Defeat         valid PvP defeat (farm kills are already filtered by NightRecordService)
--   Session        session finished while present                                       amount = 1

export type Difficulty = "Easy" | "Medium" | "Hard" | "Weekly"

export type Def = {
	Id: string, -- <= 30 chars: it is part of the reward id (Reward ids are capped at 64 chars)
	Name: string,
	Text: string,
	Scope: "Daily" | "Weekly",
	Difficulty: Difficulty,
	Event: string,
	ItemId: string?,
	DefId: string?,
	Mode: "Add" | "Max",
	Target: number,
	Coins: number,
	Weight: number, -- relative chance among the missions of the same difficulty
	Pvp: boolean?, -- counts toward Settings.MaxPvpPerDay
	SessionLimit: number?, -- most progress this mission can gain from ONE session (anti-abuse, Bab 6.4)
}

local POOL: { Def } = {
	-- Daily / Easy
	{
		Id = "GatherWood",
		Name = "Kumpulkan Wood",
		Text = "Kumpulkan 100 Wood",
		Scope = "Daily",
		Difficulty = "Easy",
		Event = "Gather",
		ItemId = "Wood",
		Mode = "Add",
		Target = 100,
		Coins = 30,
		Weight = 1,
	},
	{
		Id = "GatherStone",
		Name = "Kumpulkan Stone",
		Text = "Kumpulkan 60 Stone",
		Scope = "Daily",
		Difficulty = "Easy",
		Event = "Gather",
		ItemId = "Stone",
		Mode = "Add",
		Target = 60,
		Coins = 30,
		Weight = 1,
	},
	{
		Id = "GatherFiber",
		Name = "Kumpulkan Fiber",
		Text = "Kumpulkan 60 Fiber",
		Scope = "Daily",
		Difficulty = "Easy",
		Event = "Gather",
		ItemId = "Fiber",
		Mode = "Add",
		Target = 60,
		Coins = 30,
		Weight = 1,
	},
	{
		Id = "CraftTools",
		Name = "Tukang Alat",
		Text = "Craft 3 alat atau senjata berbeda dalam satu sesi",
		Scope = "Daily",
		Difficulty = "Easy",
		Event = "CraftNewTool",
		Mode = "Add",
		Target = 3,
		Coins = 30,
		Weight = 1,
	},
	-- Daily / Medium
	{
		Id = "SurviveNight",
		Name = "Lewati Malam",
		Text = "Bertahan sampai Night Ending",
		Scope = "Daily",
		Difficulty = "Medium",
		Event = "Night",
		Mode = "Add",
		Target = 1,
		Coins = 60,
		Weight = 1,
	},
	{
		Id = "Build10",
		Name = "Pembangun",
		Text = "Bangun 10 bagian di base kamu",
		Scope = "Daily",
		Difficulty = "Medium",
		Event = "Piece",
		Mode = "Add",
		Target = 10,
		Coins = 60,
		Weight = 1,
	},
	{
		Id = "HuntStalkers",
		Name = "Pemburu Malam",
		Text = "Kalahkan 5 Feral Lynx",
		Scope = "Daily",
		Difficulty = "Medium",
		Event = "Monster",
		DefId = "FeralLynx",
		Mode = "Add",
		Target = 5,
		Coins = 70,
		Weight = 1,
	},
	{
		Id = "DefeatOne",
		Name = "Duel yang Adil",
		Text = "Kalahkan 1 pemain lawan (kill valid)",
		Scope = "Daily",
		Difficulty = "Medium",
		Event = "Defeat",
		Mode = "Add",
		Target = 1,
		Coins = 70,
		Weight = 0.5,
		Pvp = true,
	},
	-- Daily / Hard
	{
		Id = "WinAny",
		Name = "Pemenang",
		Text = "Rebut bendera tim lain atau kabur dengan perahu",
		Scope = "Daily",
		Difficulty = "Hard",
		Event = "Victory",
		Mode = "Add",
		Target = 1,
		Coins = 120,
		Weight = 1,
	},
	{
		Id = "Survive3",
		Name = "Tiga Malam",
		Text = "Bertahan 3 malam di satu sesi",
		Scope = "Daily",
		Difficulty = "Hard",
		Event = "SessionNights",
		Mode = "Max",
		Target = 3,
		Coins = 120,
		Weight = 1,
	},
	-- Weekly
	{
		Id = "WeekSessions",
		Name = "Rutin Bermain",
		Text = "Selesaikan 3 sesi",
		Scope = "Weekly",
		Difficulty = "Weekly",
		Event = "Session",
		Mode = "Add",
		Target = 3,
		Coins = 250,
		Weight = 1,
	},
	{
		Id = "WeekNights",
		Name = "Penyintas Pekan Ini",
		Text = "Bertahan 5 malam (total)",
		Scope = "Weekly",
		Difficulty = "Weekly",
		Event = "Night",
		Mode = "Add",
		Target = 5,
		Coins = 250,
		Weight = 1,
	},
	{
		Id = "WeekGather",
		Name = "Pengumpul Rajin",
		Text = "Kumpulkan 300 resource apa saja",
		Scope = "Weekly",
		Difficulty = "Weekly",
		Event = "Gather",
		Mode = "Add",
		Target = 300,
		Coins = 200,
		Weight = 1,
		SessionLimit = 150,
	},
	{
		Id = "WeekWins",
		Name = "Juara Pekan Ini",
		Text = "Menang 2 kali",
		Scope = "Weekly",
		Difficulty = "Weekly",
		Event = "Victory",
		Mode = "Add",
		Target = 2,
		Coins = 300,
		Weight = 1,
	},
	{
		Id = "WeekStalkers",
		Name = "Pembasmi Lynx",
		Text = "Kalahkan 15 Feral Lynx",
		Scope = "Weekly",
		Difficulty = "Weekly",
		Event = "Monster",
		DefId = "FeralLynx",
		Mode = "Add",
		Target = 15,
		Coins = 250,
		Weight = 1,
		SessionLimit = 8,
	},
}

local Settings = {
	-- Reset 00:00 WIB (UTC+7), Q-06. Weekly reset is Monday 00:00 WIB.
	UtcOffsetHours = 7,
	DailyComposition = { "Easy", "Medium", "Hard" } :: { string }, -- one mission of each difficulty (Bab 6.1)
	WeeklyCount = 3,
	MaxPvpPerDay = 1,
	-- Q-05: one reroll per day (the data shape, rerollUsedDay, holds exactly one)
	CheckSeconds = 30, -- how often a long-running server looks for a reset
	ClaimRateLimit = { Max = 6, Window = 5 },
	RerollRateLimit = { Max = 3, Window = 5 },
}

local ById: { [string]: Def } = {}
for _, def in POOL do
	ById[def.Id] = def
	table.freeze(def)
end
table.freeze(POOL)

return {
	Pool = POOL,
	ById = ById,
	Settings = Settings,
}
