--!strict
-- L7 cosmetic catalog (GDD Phase 2 Bab 8). Data only, no Roblox APIs (Lune tests read it).
-- Rules for every entry (GDD 8.1): purely visual, never changes hitbox, damage or visibility, so a skin
-- only carries colours (no transparency, material or size). Item ids are stored in PlayerCosmetics_v1:
-- NEVER rename or reuse an id, retire it instead.
-- Source: Starter = owned by everybody (not stored), Rank / Achievement = granted by CosmeticService from the
-- tables at the bottom, Tutorial = the L9 starter kit (TutorialRewards, granted once by TutorialService), Shop = sold by ShopService (L8; price, currency and Developer Product ids are in ShopConfig).
-- Names are in Locale (cosmetic.<Id>); the "how to get it" text comes from Source and the reward tables below.
-- Colours are {r, g, b} 0-255. AnimationId values are PLACEHOLDERS to verify in Creator Hub (Roblox default
-- R15 emote animations); an empty id simply plays nothing.

export type Rgb = { number }
export type Rarity = "Common" | "Rare" | "Epic"
export type Category = "Skin" | "Nametag" | "Effect" | "Emote" | "Weapon"
export type WeaponSlot = "Axe" | "Pickaxe" | "Machete" | "Spear" | "Bow"
export type Source = "Starter" | "Rank" | "Achievement" | "Shop" | "Tutorial"

export type Item = {
	Id: string,
	Category: Category,
	Rarity: Rarity,
	Source: Source,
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
	-- Weapon skin: the tool it replaces, and the colour of the sweep behind a swing
	Weapon: WeaponSlot?,
	Swing: Rgb?,
}

local ITEMS: { Item } = {
	-- Skins
	{
		Id = "SkinRaider",
		Category = "Skin",
		Rarity = "Rare",
		Source = "Rank",
		Head = { 226, 190, 150 },
		Torso = { 150, 60, 50 },
		Arms = { 150, 60, 50 },
		Legs = { 70, 60, 55 },
	},
	{
		Id = "SkinApex",
		Category = "Skin",
		Rarity = "Epic",
		Source = "Rank",
		Head = { 226, 190, 150 },
		Torso = { 235, 190, 70 },
		Arms = { 235, 190, 70 },
		Legs = { 60, 60, 70 },
	},
	{
		Id = "SkinVeteran",
		Category = "Skin",
		Rarity = "Rare",
		Source = "Achievement",
		Head = { 226, 190, 150 },
		Torso = { 80, 110, 80 },
		Arms = { 80, 110, 80 },
		Legs = { 90, 80, 60 },
	},
	{
		Id = "SkinSand",
		Category = "Skin",
		Rarity = "Common",
		Source = "Shop",
		Head = { 226, 190, 150 },
		Torso = { 225, 205, 150 },
		Arms = { 225, 205, 150 },
		Legs = { 120, 150, 170 },
	},
	-- Nametags / titles
	{
		Id = "TagSurvivor",
		Category = "Nametag",
		Rarity = "Common",
		Source = "Starter",
		Title = "Survivor",
		TitleColor = { 220, 224, 232 },
	},
	{
		Id = "TagScavenger",
		Category = "Nametag",
		Rarity = "Common",
		Source = "Rank",
		Title = "Scavenger",
		TitleColor = { 190, 210, 150 },
	},
	{
		Id = "TagWarden",
		Category = "Nametag",
		Rarity = "Rare",
		Source = "Rank",
		Title = "Warden",
		TitleColor = { 120, 190, 235 },
	},
	{
		Id = "TagNightOwl",
		Category = "Nametag",
		Rarity = "Common",
		Source = "Achievement",
		Title = "Night Owl",
		TitleColor = { 150, 150, 240 },
	},
	{
		Id = "TagEscapist",
		Category = "Nametag",
		Rarity = "Rare",
		Source = "Achievement",
		Title = "Escapist",
		TitleColor = { 240, 200, 110 },
	},
	{
		Id = "TagArchitect",
		Category = "Nametag",
		Rarity = "Rare",
		Source = "Achievement",
		Title = "Architect",
		TitleColor = { 210, 170, 130 },
	},
	-- Effects
	{
		Id = "TrailEmber",
		Category = "Effect",
		Rarity = "Common",
		Source = "Rank",
		Trail = { 255, 150, 60 },
	},
	{
		Id = "TrailAurora",
		Category = "Effect",
		Rarity = "Epic",
		Source = "Rank",
		Trail = { 120, 240, 200 },
	},
	{
		Id = "TrailSpark",
		Category = "Effect",
		Rarity = "Common",
		Source = "Shop",
		Trail = { 255, 240, 140 },
	},
	-- Emotes
	{
		Id = "EmoteWave",
		Category = "Emote",
		Rarity = "Common",
		Source = "Starter",
		AnimationId = "rbxassetid://507770239",
	},
	{
		Id = "EmoteCheer",
		Category = "Emote",
		Rarity = "Common",
		Source = "Rank",
		AnimationId = "rbxassetid://507770677",
	},
	{
		Id = "EmotePoint",
		Category = "Emote",
		Rarity = "Common",
		Source = "Achievement",
		AnimationId = "rbxassetid://507770453",
	},
	{
		Id = "EmoteDance",
		Category = "Emote",
		Rarity = "Rare",
		Source = "Shop",
		AnimationId = "rbxassetid://507771019",
	},
	-- L8 additions (all Source = "Shop"; price and currency live in ShopConfig). Same rules: colours / titles only.
	{
		Id = "SkinDusk",
		Category = "Skin",
		Rarity = "Rare",
		Source = "Shop",
		Head = { 226, 190, 150 },
		Torso = { 190, 105, 80 },
		Arms = { 190, 105, 80 },
		Legs = { 70, 70, 100 },
	},
	{
		Id = "SkinNightwalker",
		Category = "Skin",
		Rarity = "Epic",
		Source = "Shop",
		Head = { 226, 190, 150 },
		Torso = { 60, 55, 110 },
		Arms = { 60, 55, 110 },
		Legs = { 35, 35, 60 },
	},
	{
		Id = "TagLoneWolf",
		Category = "Nametag",
		Rarity = "Common",
		Source = "Shop",
		Title = "Lone Wolf",
		TitleColor = { 180, 190, 205 },
	},
	{
		Id = "TrailMoon",
		Category = "Effect",
		Rarity = "Epic",
		Source = "Shop",
		Trail = { 170, 190, 255 },
	},
	{
		Id = "EmoteLaugh",
		Category = "Emote",
		Rarity = "Common",
		Source = "Shop",
		AnimationId = "rbxassetid://507770818",
	},
	-- L9 tutorial starter kit (Source = "Tutorial"; granted by TutorialService when the guide is finished, never for skipping)
	{
		Id = "TagRookie",
		Category = "Nametag",
		Rarity = "Common",
		Source = "Tutorial",
		Title = "Rookie",
		TitleColor = { 170, 220, 170 },
	},
	{
		Id = "SkinScout",
		Category = "Skin",
		Rarity = "Common",
		Source = "Tutorial",
		Head = { 226, 190, 150 },
		Torso = { 90, 140, 100 },
		Arms = { 90, 140, 100 },
		Legs = { 110, 95, 70 },
	},
	-- Weapon skins (December 2026): another model in the hand for every tier of one tool. Mesh, name and icon belong to
	-- the id: ReplicatedStorage.WeaponModels.<Id> (art/blender/weapon_skins), cosmetic.<Id>, art/icons/shop/<Id>_512.png.
	{
		Id = "AxeEmberDrake",
		Category = "Weapon",
		Rarity = "Epic",
		Source = "Shop",
		Weapon = "Axe",
		Swing = { 255, 138, 42 },
	},
	{
		Id = "AxeFrostShard",
		Category = "Weapon",
		Rarity = "Rare",
		Source = "Shop",
		Weapon = "Axe",
		Swing = { 127, 224, 255 },
	},
	{
		Id = "PickaxeRaven",
		Category = "Weapon",
		Rarity = "Epic",
		Source = "Shop",
		Weapon = "Pickaxe",
		Swing = { 190, 140, 255 },
	},
	{
		Id = "PickaxeGolem",
		Category = "Weapon",
		Rarity = "Rare",
		Source = "Shop",
		Weapon = "Pickaxe",
		Swing = { 140, 240, 122 },
	},
	{
		Id = "MacheteKeris",
		Category = "Weapon",
		Rarity = "Epic",
		Source = "Shop",
		Weapon = "Machete",
		Swing = { 255, 160, 80 },
	},
	{
		Id = "MacheteShark",
		Category = "Weapon",
		Rarity = "Rare",
		Source = "Shop",
		Weapon = "Machete",
		Swing = { 111, 240, 255 },
	},
	{
		Id = "SpearTrident",
		Category = "Weapon",
		Rarity = "Epic",
		Source = "Shop",
		Weapon = "Spear",
		Swing = { 111, 245, 228 },
	},
	{
		Id = "SpearMoon",
		Category = "Weapon",
		Rarity = "Rare",
		Source = "Shop",
		Weapon = "Spear",
		Swing = { 255, 230, 154 },
	},
	{
		Id = "BowDawnwing",
		Category = "Weapon",
		Rarity = "Epic",
		Source = "Shop",
		Weapon = "Bow",
		Swing = { 255, 190, 90 },
	},
	{
		Id = "BowSakura",
		Category = "Weapon",
		Rarity = "Rare",
		Source = "Shop",
		Weapon = "Bow",
		Swing = { 255, 170, 205 },
	},
}

local byId: { [string]: Item } = {}
for _, item in ITEMS do
	byId[item.Id] = item
end

-- Loadout slots (GDD 8.3): one skin, one nametag, one effect, one skin per weapon, up to MaxEmotes emotes.
-- `Slot` is the name used by the LoadoutSet remote.
local SLOTS = table.freeze({
	{ Slot = "Skin", Category = "Skin" :: Category, Field = "skin" },
	{ Slot = "Nametag", Category = "Nametag" :: Category, Field = "nametag" },
	{ Slot = "Effect", Category = "Effect" :: Category, Field = "effect" },
	{ Slot = "Emote", Category = "Emote" :: Category, Field = "emotes" },
	{ Slot = "Axe", Category = "Weapon" :: Category, Field = "axe" },
	{ Slot = "Pickaxe", Category = "Weapon" :: Category, Field = "pickaxe" },
	{ Slot = "Machete", Category = "Weapon" :: Category, Field = "machete" },
	{ Slot = "Spear", Category = "Weapon" :: Category, Field = "spear" },
	{ Slot = "Bow", Category = "Weapon" :: Category, Field = "bow" },
})

local Config = {}

Config.Items = ITEMS
Config.ById = byId
Config.Slots = SLOTS
Config.MaxEmotes = 3
Config.Categories = { "Skin", "Weapon", "Nametag", "Effect", "Emote" } :: { Category }
Config.WeaponSlots = { "Axe", "Pickaxe", "Machete", "Spear", "Bow" } :: { WeaponSlot }
-- Item id -> the skin slot that dresses it. AlphaBlade keeps its own look: it is the trophy of a boss.
Config.WeaponSlotOf = {
	WoodAxe = "Axe",
	StoneAxe = "Axe",
	IronAxe = "Axe",
	WoodPickaxe = "Pickaxe",
	StonePickaxe = "Pickaxe",
	IronPickaxe = "Pickaxe",
	Machete = "Machete",
	WoodenSpear = "Spear",
	IronSpear = "Spear",
	HuntingBow = "Bow",
} :: { [string]: WeaponSlot }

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
