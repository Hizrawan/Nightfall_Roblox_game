--!strict
-- L9 beginner guide data (GDD Phase 2 Bab 10). Data only, no Roblox APIs (Lune tests read it).
-- A step is finished when its event kinds have added up to `Target`. Steps count in ANY order (a player who builds
-- before crafting is not punished); the HUD simply points at the first unfinished one. The event kinds are produced
-- by TutorialService from core signals, never by a remote:
--   Gather  (amount = items added to the bag)       Craft   (1 per finished craft)
--   Claim   (1 when the player claims a base)       Piece   (1 per building piece the player places)
--   Night   (1 per night survived)                  Monster (1 per monster the player kills)
--
-- Text fallbacks are Indonesian; the client reads every visible string from Locale (`tutorial.step.<Id>.*` in both
-- Indonesian and English). The new metadata:
--   Objective  one short active-objective line (also Locale `tutorial.step.<Id>.objective`)
--   Pointer    label shown above the world pointer/beam marker (also Locale `tutorial.step.<Id>.pointer`)
--   TargetTag  CollectionService tag the client pointer looks for (display metadata only)

export type Step = {
	Id: string,
	Events: { string },
	Target: number,
	Title: string,
	Text: string,
	Objective: string,
	Pointer: string,
	TargetTag: string,
}

local STEPS: { Step } = {
	{
		Id = "Gather",
		Events = { "Gather" },
		Target = 5,
		Title = "Kumpulkan bahan",
		Text = "Dekati pohon, batu, atau semak, lalu tahan tombol interaksi di layar. Kumpulkan 5 bahan.",
		Objective = "Kumpulkan 5 bahan di sekitar Gathering Point.",
		Pointer = "Bahan di sini",
		TargetTag = "ResourceNode",
	},
	{
		Id = "Craft",
		Events = { "Craft" },
		Target = 1,
		Title = "Buat sesuatu",
		Text = "Buka tombol Craft di layar lalu buat satu resep, misalnya kapak kayu atau api unggun.",
		Objective = "Buat 1 benda lewat menu Craft.",
		Pointer = "Stasiun crafting",
		TargetTag = "CraftingStation",
	},
	{
		Id = "Claim",
		Events = { "Claim" },
		Target = 1,
		Title = "Klaim base",
		Text = "Buat Claim Flag di menu Craft, lalu buka tombol Base dan tekan Klaim di lahan datar.",
		Objective = "Klaim 1 base untuk timmu.",
		Pointer = "Lokasi base",
		TargetTag = "BaseFlag",
	},
	{
		Id = "Build",
		Events = { "Piece" },
		Target = 1,
		Title = "Bangun pondasi",
		Text = "Buka tombol Build di dalam area base dan pasang satu bagian bangunan.",
		Objective = "Pasang 1 bagian bangunan di base.",
		Pointer = "Area base milikmu",
		TargetTag = "BaseFlag",
	},
	{
		Id = "Night",
		Events = { "Night", "Monster" },
		Target = 1,
		Title = "Hadapi malam pertama",
		Text = "Bertahan sampai fajar, atau kalahkan satu monster malam.",
		Objective = "Bertahan hidup sampai fajar atau kalahkan 1 monster malam.",
		Pointer = "Arah malam",
		TargetTag = "Zone",
	},
}

local byId: { [string]: Step } = {}
for _, step in STEPS do
	byId[step.Id] = step
end

local Config = {}
Config.Steps = STEPS
Config.ById = byId

return Config
