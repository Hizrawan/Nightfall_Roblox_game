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
	["status.waiting"] = "Menunggu pemain (%d/%d)",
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
	["err.Unknown"] = "Aksi gagal. Coba lagi.",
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
	["status.waiting"] = "Waiting for players (%d/%d)",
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
	["err.Unknown"] = "Action failed. Try again.",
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
