--!strict
-- UI strings in Indonesian and English (GDD Bab 2, PROPOSED). Language follows the
-- player's Roblox locale; "id" is used for Indonesian locales, English otherwise.
-- Add a key to BOTH tables. Use Locale.get(key) or Locale.format(key, ...).

local LocalizationService = game:GetService("LocalizationService")

type StringTable = { [string]: string }

local INDONESIAN: StringTable = {
	["lobby.title"] = "Gathering Point",
	["lobby.playSolo"] = "Main Solo",
	["lobby.createTeam"] = "Buat Tim",
	["lobby.teamNamePlaceholder"] = "Nama tim",
	["lobby.teams"] = "Daftar Tim",
	["lobby.noTeams"] = "Belum ada tim",
	["lobby.myTeam"] = "Grup Saya",
	["lobby.noGroup"] = "Kamu belum punya grup. Pilih Main Solo, buat tim, atau gabung tim.",
	["lobby.soloInfo"] = "Kamu bermain solo",
	["lobby.leave"] = "Keluar",
	["lobby.kick"] = "Kick",
	["lobby.lock"] = "Kunci Tim",
	["lobby.unlock"] = "Buka Kunci",
	["lobby.join"] = "Gabung",
	["lobby.full"] = "Penuh",
	["lobby.locked"] = "Terkunci",
	["lobby.leader"] = "Leader",
	["lobby.start"] = "Mulai",
	["status.waiting"] = "Menunggu pemain (%d/%d)",
	["status.ready"] = "Tekan Mulai untuk memulai sesi (%d pemain)",
	["status.countdown"] = "Sesi dimulai dalam %d detik",
	["status.starting"] = "Menyiapkan sesi...",
	["status.spectate"] = "Sesi sedang berjalan. Kamu bisa ikut di sesi berikutnya.",
	["err.FormationClosed"] = "Pembentukan grup sudah ditutup.",
	["err.AlreadyInGroup"] = "Kamu sudah punya grup. Keluar dulu.",
	["err.NoGroup"] = "Kamu belum punya grup.",
	["err.InvalidName"] = "Nama tim tidak valid (3-20 karakter).",
	["err.TooManyTeams"] = "Jumlah tim di server sudah penuh.",
	["err.GroupNotFound"] = "Tim tidak ditemukan.",
	["err.GroupLocked"] = "Tim sedang terkunci.",
	["err.GroupFull"] = "Tim sudah penuh.",
	["err.NotLeader"] = "Hanya leader yang bisa melakukan ini.",
	["err.TargetNotMember"] = "Pemain itu bukan anggota tim.",
	["err.CannotKickSelf"] = "Kamu tidak bisa kick diri sendiri.",
	["err.Kicked"] = "Kamu dikeluarkan dari tim.",
	["err.NotEnoughPlayers"] = "Pemain belum cukup untuk memulai.",
	["err.AlreadyCounting"] = "Hitung mundur sudah berjalan.",
	["err.NotInLobby"] = "Sesi sudah berjalan.",
	["err.Unknown"] = "Aksi gagal. Coba lagi.",
	["hud.phase.Day"] = "Siang",
	["hud.phase.NightPreparation"] = "Persiapan Malam",
	["hud.phase.RaidActive"] = "Serangan Malam",
	["hud.phase.NightEnding"] = "Menjelang Fajar",
	["hud.dayLabel"] = "Hari %d",
	["hud.nightLabel"] = "Malam %d",
	["hud.untilNight"] = "Malam tiba dalam %s",
	["hud.untilDawn"] = "Pagi tiba dalam %s",
	["item.Wood"] = "Kayu",
	["item.Stone"] = "Batu",
	["item.Fiber"] = "Serat",
	["item.Food"] = "Makanan",
	["item.Water"] = "Air",
	["item.Scrap"] = "Besi Tua",
	["item.StoneAxe"] = "Kapak Batu",
	["item.StonePickaxe"] = "Beliung Batu",
	["node.Tree"] = "Pohon",
	["node.Rock"] = "Batu Besar",
	["node.Bush"] = "Semak",
	["node.BerryBush"] = "Semak Buah",
	["node.ScrapPile"] = "Tumpukan Besi Tua",
	["node.WaterSpring"] = "Mata Air",
	["gather.action.Tree"] = "Tebang",
	["gather.action.Rock"] = "Tambang",
	["gather.action.Bush"] = "Ambil",
	["gather.action.BerryBush"] = "Petik",
	["gather.action.ScrapPile"] = "Kumpulkan",
	["gather.action.WaterSpring"] = "Ambil Air",
	["gather.gained"] = "+%d %s",
	["gather.err.NeedAxe"] = "Butuh kapak untuk ini.",
	["gather.err.NeedPickaxe"] = "Butuh beliung untuk ini.",
	["gather.err.InventoryFull"] = "Tas penuh.",
	["gather.err.Unknown"] = "Tidak bisa mengumpulkan.",
	["inv.title"] = "Tas",
	["inv.toggle"] = "Tas",
	["inv.empty"] = "Kosong",
}

local ENGLISH: StringTable = {
	["lobby.title"] = "Gathering Point",
	["lobby.playSolo"] = "Play Solo",
	["lobby.createTeam"] = "Create Team",
	["lobby.teamNamePlaceholder"] = "Team name",
	["lobby.teams"] = "Teams",
	["lobby.noTeams"] = "No teams yet",
	["lobby.myTeam"] = "My Group",
	["lobby.noGroup"] = "You have no group. Play solo, create a team, or join one.",
	["lobby.soloInfo"] = "You are playing solo",
	["lobby.leave"] = "Leave",
	["lobby.kick"] = "Kick",
	["lobby.lock"] = "Lock Team",
	["lobby.unlock"] = "Unlock",
	["lobby.join"] = "Join",
	["lobby.full"] = "Full",
	["lobby.locked"] = "Locked",
	["lobby.leader"] = "Leader",
	["lobby.start"] = "Start",
	["status.waiting"] = "Waiting for players (%d/%d)",
	["status.ready"] = "Press Start to begin the session (%d players)",
	["status.countdown"] = "Session starts in %d seconds",
	["status.starting"] = "Preparing session...",
	["status.spectate"] = "A session is running. You can join the next one.",
	["err.FormationClosed"] = "Group formation is closed.",
	["err.AlreadyInGroup"] = "You already have a group. Leave it first.",
	["err.NoGroup"] = "You have no group.",
	["err.InvalidName"] = "Invalid team name (3-20 characters).",
	["err.TooManyTeams"] = "This server has reached its team limit.",
	["err.GroupNotFound"] = "Team not found.",
	["err.GroupLocked"] = "That team is locked.",
	["err.GroupFull"] = "That team is full.",
	["err.NotLeader"] = "Only the leader can do this.",
	["err.TargetNotMember"] = "That player is not in your team.",
	["err.CannotKickSelf"] = "You cannot kick yourself.",
	["err.Kicked"] = "You were removed from the team.",
	["err.NotEnoughPlayers"] = "Not enough players to start.",
	["err.AlreadyCounting"] = "The countdown is already running.",
	["err.NotInLobby"] = "A session is already running.",
	["err.Unknown"] = "Action failed. Try again.",
	["hud.phase.Day"] = "Daytime",
	["hud.phase.NightPreparation"] = "Night Preparation",
	["hud.phase.RaidActive"] = "Night Raid",
	["hud.phase.NightEnding"] = "Before Dawn",
	["hud.dayLabel"] = "Day %d",
	["hud.nightLabel"] = "Night %d",
	["hud.untilNight"] = "Night falls in %s",
	["hud.untilDawn"] = "Dawn in %s",
	["item.Wood"] = "Wood",
	["item.Stone"] = "Stone",
	["item.Fiber"] = "Fiber",
	["item.Food"] = "Food",
	["item.Water"] = "Water",
	["item.Scrap"] = "Scrap",
	["item.StoneAxe"] = "Stone Axe",
	["item.StonePickaxe"] = "Stone Pickaxe",
	["node.Tree"] = "Tree",
	["node.Rock"] = "Boulder",
	["node.Bush"] = "Bush",
	["node.BerryBush"] = "Berry Bush",
	["node.ScrapPile"] = "Scrap Pile",
	["node.WaterSpring"] = "Water Spring",
	["gather.action.Tree"] = "Chop",
	["gather.action.Rock"] = "Mine",
	["gather.action.Bush"] = "Pick",
	["gather.action.BerryBush"] = "Harvest",
	["gather.action.ScrapPile"] = "Salvage",
	["gather.action.WaterSpring"] = "Collect Water",
	["gather.gained"] = "+%d %s",
	["gather.err.NeedAxe"] = "You need an axe for this.",
	["gather.err.NeedPickaxe"] = "You need a pickaxe for this.",
	["gather.err.InventoryFull"] = "Bag is full.",
	["gather.err.Unknown"] = "Cannot gather right now.",
	["inv.title"] = "Bag",
	["inv.toggle"] = "Bag",
	["inv.empty"] = "Empty",
}

local function detectLanguage(): StringTable
	if string.sub(LocalizationService.RobloxLocaleId, 1, 2) == "id" then
		return INDONESIAN
	end
	return ENGLISH
end

local active: StringTable = detectLanguage()

local Locale = {}

function Locale.setLanguage(code: "id" | "en")
	active = if code == "id" then INDONESIAN else ENGLISH
end

function Locale.get(key: string): string
	return active[key] or ENGLISH[key] or key
end

function Locale.format(key: string, ...: any): string
	return string.format(Locale.get(key), ...)
end

return Locale
