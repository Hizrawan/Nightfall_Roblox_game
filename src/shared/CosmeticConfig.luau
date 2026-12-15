--!strict
-- L7 cosmetic catalog (GDD Phase 2 Bab 8). Data only, no Roblox APIs (Lune tests read it).
-- Rules for every entry (GDD 8.1): purely visual, never changes hitbox, damage or visibility, so a skin
-- only carries colours (no transparency, material or size). Item ids are stored in PlayerCosmetics_v1:
-- NEVER rename or reuse an id, retire it instead.
-- Source: Starter = owned by everybody (not stored), Rank / Achievement = granted by CosmeticService from the
-- tables at the bottom, Tutorial = the L9 starter kit (TutorialRewards, granted once by TutorialService), Shop = sold by ShopService (L8; price, currency and Developer Product ids are in ShopConfig).
-- Colours are {r, g, b} 0-255. AnimationId values are PLACEHOLDERS to verify in Creator Hub (Roblox default
-- R15 emote animations); an empty id simply plays nothing.

export type Rgb = { number }
export type Rarity = "Common" | "Rare" | "Epic"
export type Category = "Skin" | "Nametag" | "Effect" | "Emote"
export type Source = "Starter" | "Rank" | "Achievement" | "Shop" | "Tutorial"

export type Item = {
	Id: string,
	Category: Category,
	Name: string,
	Rarity: Rarity,
	Source: Source,
	Hint: string, -- shown in the Locker while the item is locked
	-- Skin
	Head: Rgb?,
	Torso: Rgb?,
	Arms: Rgb?,
	Legs: Rgb?,
	-- Nametag
	Title: string?,
	TitleColor: Rgb?,
	-- Effect (footstep / movement trail)
	Trail: Rgb?,
	-- Emote
	AnimationId: string?,
}

local ITEMS: { Item } = {
	-- Skins
	{
		Id = "SkinRaider",
		Category = "Skin",
		Name = "Raider",
		Rarity = "Rare",
		Source = "Rank",
		Hint = "Rank Raider (level 30)",
		Head = { 226, 190, 150 },
		Torso = { 150, 60, 50 },
		Arms = { 150, 60, 50 },
		Legs = { 70, 60, 55 },
	},
	{
		Id = "SkinApex",
		Category = "Skin",
		Name = "Apex",
		Rarity = "Epic",
		Source = "Rank",
		Hint = "Rank Apex (level 50)",
		Head = { 226, 190, 150 },
		Torso = { 235, 190, 70 },
		Arms = { 235, 190, 70 },
		Legs = { 60, 60, 70 },
	},
	{
		Id = "SkinVeteran",
		Category = "Skin",
		Name = "Veteran",
		Rarity = "Rare",
		Source = "Achievement",
		Hint = "Achievement Veteran",
		Head = { 226, 190, 150 },
		Torso = { 80, 110, 80 },
		Arms = { 80, 110, 80 },
		Legs = { 90, 80, 60 },
	},
	{
		Id = "SkinSand",
		Category = "Skin",
		Name = "Pasir Pantai",
		Rarity = "Common",
		Source = "Shop",
		Hint = "Dijual di Shop",
		Head = { 226, 190, 150 },
		Torso = { 225, 205, 150 },
		Arms = { 225, 205, 150 },
		Legs = { 120, 150, 170 },
	},
	-- Nametags / titles
	{
		Id = "TagSurvivor",
		Category = "Nametag",
		Name = "Survivor",
		Rarity = "Common",
		Source = "Starter",
		Hint = "Bawaan",
		Title = "Survivor",
		TitleColor = { 220, 224, 232 },
	},
	{
		Id = "TagScavenger",
		Category = "Nametag",
		Name = "Scavenger",
		Rarity = "Common",
		Source = "Rank",
		Hint = "Rank Scavenger (level 10)",
		Title = "Scavenger",
		TitleColor = { 190, 210, 150 },
	},
	{
		Id = "TagWarden",
		Category = "Nametag",
		Name = "Warden",
		Rarity = "Rare",
		Source = "Rank",
		Hint = "Rank Warden (level 40)",
		Title = "Warden",
		TitleColor = { 120, 190, 235 },
	},
	{
		Id = "TagNightOwl",
		Category = "Nametag",
		Name = "Night Owl",
		Rarity = "Common",
		Source = "Achievement",
		Hint = "Achievement Malam Pertama",
		Title = "Night Owl",
		TitleColor = { 150, 150, 240 },
	},
	{
		Id = "TagEscapist",
		Category = "Nametag",
		Name = "Escapist",
		Rarity = "Rare",
		Source = "Achievement",
		Hint = "Achievement Lolos!",
		Title = "Escapist",
		TitleColor = { 240, 200, 110 },
	},
	{
		Id = "TagArchitect",
		Category = "Nametag",
		Name = "Architect",
		Rarity = "Rare",
		Source = "Achievement",
		Hint = "Achievement Arsitek",
		Title = "Architect",
		TitleColor = { 210, 170, 130 },
	},
	-- Effects
	{
		Id = "TrailEmber",
		Category = "Effect",
		Name = "Bara",
		Rarity = "Common",
		Source = "Rank",
		Hint = "Rank Forager (level 20)",
		Trail = { 255, 150, 60 },
	},
	{
		Id = "TrailAurora",
		Category = "Effect",
		Name = "Aurora",
		Rarity = "Epic",
		Source = "Rank",
		Hint = "Rank Apex (level 50)",
		Trail = { 120, 240, 200 },
	},
	{
		Id = "TrailSpark",
		Category = "Effect",
		Name = "Percikan",
		Rarity = "Common",
		Source = "Shop",
		Hint = "Dijual di Shop",
		Trail = { 255, 240, 140 },
	},
	-- Emotes
	{
		Id = "EmoteWave",
		Category = "Emote",
		Name = "Melambai",
		Rarity = "Common",
		Source = "Starter",
		Hint = "Bawaan",
		AnimationId = "rbxassetid://507770239",
	},
	{
		Id = "EmoteCheer",
		Category = "Emote",
		Name = "Bersorak",
		Rarity = "Common",
		Source = "Rank",
		Hint = "Capai level 5",
		AnimationId = "rbxassetid://507770677",
	},
	{
		Id = "EmotePoint",
		Category = "Emote",
		Name = "Menunjuk",
		Rarity = "Common",
		Source = "Achievement",
		Hint = "Achievement Penjelajah",
		AnimationId = "rbxassetid://507770453",
	},
	{
		Id = "EmoteDance",
		Category = "Emote",
		Name = "Menari",
		Rarity = "Rare",
		Source = "Shop",
		Hint = "Dijual di Shop",
		AnimationId = "rbxassetid://507771019",
	},
	-- L8 additions (all Source = "Shop"; price and currency live in ShopConfig). Same rules: colours / titles only.
	{
		Id = "SkinDusk",
		Category = "Skin",
		Name = "Senja",
		Rarity = "Rare",
		Source = "Shop",
		Hint = "Dijual di Shop",
		Head = { 226, 190, 150 },
		Torso = { 190, 105, 80 },
		Arms = { 190, 105, 80 },
		Legs = { 70, 70, 100 },
	},
	{
		Id = "SkinNightwalker",
		Category = "Skin",
		Name = "Nightwalker",
		Rarity = "Epic",
		Source = "Shop",
		Hint = "Dijual di Shop (Robux)",
		Head = { 226, 190, 150 },
		Torso = { 60, 55, 110 },
		Arms = { 60, 55, 110 },
		Legs = { 35, 35, 60 },
	},
	{
		Id = "TagLoneWolf",
		Category = "Nametag",
		Name = "Lone Wolf",
		Rarity = "Common",
		Source = "Shop",
		Hint = "Dijual di Shop",
		Title = "Lone Wolf",
		TitleColor = { 180, 190, 205 },
	},
	{
		Id = "TrailMoon",
		Category = "Effect",
		Name = "Cahaya Bulan",
		Rarity = "Epic",
		Source = "Shop",
		Hint = "Dijual di Shop (Robux)",
		Trail = { 170, 190, 255 },
	},
	{
		Id = "EmoteLaugh",
		Category = "Emote",
		Name = "Tertawa",
		Rarity = "Common",
		Source = "Shop",
		Hint = "Dijual di Shop",
		AnimationId = "rbxassetid://507770818",
	},
	-- L9 tutorial starter kit (Source = "Tutorial"; granted by TutorialService when the guide is finished, never for skipping)
	{
		Id = "TagRookie",
		Category = "Nametag",
		Name = "Pemula",
		Rarity = "Common",
		Source = "Tutorial",
		Hint = "Selesaikan panduan pemula",
		Title = "Pemula",
		TitleColor = { 170, 220, 170 },
	},
	{
		Id = "SkinScout",
		Category = "Skin",
		Name = "Pramuka Pulau",
		Rarity = "Common",
		Source = "Tutorial",
		Hint = "Selesaikan panduan pemula",
		Head = { 226, 190, 150 },
		Torso = { 90, 140, 100 },
		Arms = { 90, 140, 100 },
		Legs = { 110, 95, 70 },
	},
}

local byId: { [string]: Item } = {}
for _, item in ITEMS do
	byId[item.Id] = item
end

-- Loadout slots (GDD 8.3): one skin, one nametag, one effect, up to MaxEmotes emotes.
-- `Slot` is the name used by the LoadoutSet remote.
local SLOTS = table.freeze({
	{ Slot = "Skin", Category = "Skin" :: Category, Field = "skin" },
	{ Slot = "Nametag", Category = "Nametag" :: Category, Field = "nametag" },
	{ Slot = "Effect", Category = "Effect" :: Category, Field = "effect" },
	{ Slot = "Emote", Category = "Emote" :: Category, Field = "emotes" },
})

local Config = {}

Config.Items = ITEMS
Config.ById = byId
Config.Slots = SLOTS
Config.MaxEmotes = 3
Config.Categories = { "Skin", "Nametag", "Effect", "Emote" } :: { Category }

-- Rank rewards (GDD 4.3: tier rewards are cosmetic). Granted once the player's level reaches `Level`.
Config.RankRewards = {
	{ Level = 5, Item = "EmoteCheer" },
	{ Level = 10, Item = "TagScavenger" },
	{ Level = 20, Item = "TrailEmber" },
	{ Level = 30, Item = "SkinRaider" },
	{ Level = 40, Item = "TagWarden" },
	{ Level = 50, Item = "SkinApex" },
	{ Level = 50, Item = "TrailAurora" },
}

-- Achievement rewards (GDD 5: Coins + small cosmetics). Key = AchievementConfig id.
Config.AchievementRewards = {
	FirstNight = "TagNightOwl",
	Escapist = "TagEscapist",
	Builder = "TagArchitect",
	Explorer = "EmotePoint",
	Veteran = "SkinVeteran",
} :: { [string]: string }

-- L9 starter kit: granted once, when the player finishes the beginner guide (TutorialService). Every item must be
-- Source = "Tutorial" and every Tutorial item must be listed here (tests/cosmetic_data).
Config.TutorialRewards = { "TagRookie", "SkinScout" } :: { string }

return Config
