--!strict
-- L9 beginner guide data (GDD Phase 2 Bab 10). Data only, no Roblox APIs (Lune tests read it).
-- A step is finished when its event kinds have added up to `Target`. Steps count in ANY order (a player who builds
-- before crafting is not punished); the HUD simply points at the first unfinished one. The event kinds are produced
-- by TutorialService from core signals, never by a remote:
--   Gather  (amount = items added to the bag)       Craft   (1 per finished craft)
--   Claim   (1 when the player claims a base)       Piece   (1 per building piece the player places)
--   Night   (1 per night survived)                  Monster (1 per monster the player kills)
-- Texts are Indonesian like the rest of the meta UI (English strings are still open, see CLAUDE.md).
-- Hints: first-time tooltips for actions the player opens themselves (GDD 10). `Key` is the keyboard key the
-- client listens to, `Button` is the label of the on-screen button (mobile has no keys). Display only.

export type Step = {
	Id: string,
	Events: { string },
	Target: number,
	Title: string,
	Text: string,
}

export type Hint = {
	Id: string,
	Key: string, -- Enum.KeyCode name
	Text: string,
}

local STEPS: { Step } = {
	{
		Id = "Gather",
		Events = { "Gather" },
		Target = 5,
		Title = "Kumpulkan bahan",
		Text = "Dekati pohon, batu, atau semak lalu tahan tombol interaksi. Kumpulkan 5 bahan.",
	},
	{
		Id = "Craft",
		Events = { "Craft" },
		Target = 1,
		Title = "Buat sesuatu",
		Text = "Buka menu Craft (tombol C) lalu buat satu benda, misalnya kapak batu atau api unggun.",
	},
	{
		Id = "Claim",
		Events = { "Claim" },
		Target = 1,
		Title = "Klaim base",
		Text = "Buat Claim Flag, lalu buka menu Base (tombol N) dan klaim lahan untuk timmu.",
	},
	{
		Id = "Build",
		Events = { "Piece" },
		Target = 1,
		Title = "Bangun pondasi",
		Text = "Buka menu Build (tombol V) di dalam base dan pasang satu bagian bangunan.",
	},
	{
		Id = "Night",
		Events = { "Night", "Monster" },
		Target = 1,
		Title = "Hadapi malam pertama",
		Text = "Bertahan hidup sampai fajar, atau kalahkan satu monster malam.",
	},
}

local HINTS: { Hint } = {
	{
		Id = "Inventory",
		Key = "B",
		Text = "Tas: bahan dan alat tersimpan di sini. Hotbar menjadi alat di tanganmu.",
	},
	{
		Id = "Crafting",
		Key = "C",
		Text = "Craft: pilih resep, bahan diambil dari tas. Beberapa resep butuh Workbench di dekatmu.",
	},
	{
		Id = "Building",
		Key = "V",
		Text = "Build: pondasi dulu, baru dinding, pintu, dan atap. Hanya di dalam base milik timmu.",
	},
	{
		Id = "Base",
		Key = "N",
		Text = "Base: klaim lahan dengan Claim Flag. Base melindungi hasil bangunanmu dari serangan malam.",
	},
}

local byId: { [string]: Step } = {}
for _, step in STEPS do
	byId[step.Id] = step
end

local Config = {}
Config.Steps = STEPS
Config.ById = byId
Config.Hints = HINTS

return Config
