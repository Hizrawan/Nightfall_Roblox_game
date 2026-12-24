--!strict
-- L9 beginner guide data (GDD Phase 2 Bab 10). Data only, no Roblox APIs (Lune tests read it).
-- A step is finished when its event kinds have added up to `Target`. Steps count in ANY order (a player who builds
-- before crafting is not punished); the HUD simply points at the first unfinished one. The event kinds are produced
-- by TutorialService from core signals, never by a remote:
--   Gather  (amount = items added to the bag)       Craft   (1 per finished craft)
--   Piece   (1 per building piece the player places)
--   Night   (1 per night survived)                  Monster (1 per monster the player kills)
--
-- The client shows `tutorial.step.<Id>.title` and its own live advice (`guide.*` in Locale, see TutorialUI); the texts
-- here are the Indonesian summary of a step. Metadata:
--   Objective  one short active-objective line
--   Pointer    label shown above the world pointer/beam marker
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
		Title = "Tebang pohon",
		Text = "Pegang kapak, tebang pohon, lalu ambil kayunya.",
		Objective = "Kumpulkan 5 bahan di sekitar district-mu.",
		Pointer = "Bahan di sini",
		TargetTag = "ResourceNode",
	},
	{
		Id = "Craft",
		Events = { "Craft" },
		Target = 1,
		Title = "Buat alat",
		Text = "Tekan E di Meja Kerja dekat bendera, lalu pilih resep bertitik hijau.",
		Objective = "Buat 1 benda di Meja Kerja.",
		Pointer = "Meja Kerja",
		TargetTag = "CraftingStation",
	},
	{
		Id = "Build",
		Events = { "Piece" },
		Target = 1,
		Title = "Bangun markas",
		Text = "Buka menu Bangun di dekat bendera dan pasang satu bagian.",
		Objective = "Pasang 1 bagian bangunan di base.",
		Pointer = "Area base milikmu",
		TargetTag = "BaseFlag",
	},
	{
		Id = "Night",
		Events = { "Night", "Monster" },
		Target = 1,
		Title = "Hadapi malam",
		Text = "Bertahan sampai fajar, atau kalahkan satu monster malam.",
		Objective = "Bertahan hidup sampai fajar atau kalahkan 1 monster malam.",
		Pointer = "Bertahan di base-mu",
		TargetTag = "BaseFlag",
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
