--!strict
-- ModerationConfig (L10, GDD Phase 2 Bab 12): the data behind reports and admin actions. Tunable numbers (limits, cooldowns,
-- store name) live in GameConfig.Moderation; the admin UserIds live in the server-only module Systems/AdminList.luau.
--
-- Why fixed lists and no free text:
--   * A report is a category, never a typed message, so there is nothing to filter, nothing to abuse and nothing to store
--     that could itself break the rules (GDD 12 asks for TextService filtering of free text: this milestone adds none;
--     team names already go through TextService in GroupService).
--   * `Display` is what a banned / kicked player sees. Players:BanAsync filters DisplayReason and FAILS the ban when the
--     text is filtered, so the texts are plain, fixed and safe. An admin picks a reason code, never types one.
-- Ids are never renamed or reused: they are stored in the moderation log.

export type Category = {
	Id: string,
	Label: string, -- shown to the admin; players see Locale report.cat.<Id>
}

export type Reason = {
	Id: string,
	Label: string, -- shown to the admin
	Display: string, -- shown to the player in both languages (kick message / ban DisplayReason)
}

export type Duration = {
	Id: string,
	Label: string,
	Seconds: number, -- BanAsync Duration; -1 = permanent
}

local ModerationConfig = {}

-- GDD 12: cheating, griefing, inappropriate name.
ModerationConfig.ReportCategories = {
	{ Id = "Cheating", Label = "Curang / cheat" },
	{ Id = "Griefing", Label = "Griefing / mengganggu" },
	{ Id = "InappropriateName", Label = "Nama tidak pantas" },
} :: { Category }

ModerationConfig.Reasons = {
	{
		Id = "Cheating",
		Label = "Cheat / exploit",
		Display = "Removed from RAX: cheating or using exploits. / Dikeluarkan dari RAX: curang atau memakai exploit.",
	},
	{
		Id = "Griefing",
		Label = "Griefing",
		Display = "Removed from RAX: harassing other players. / Dikeluarkan dari RAX: mengganggu pemain lain.",
	},
	{
		Id = "InappropriateName",
		Label = "Nama tidak pantas",
		Display = "Removed from RAX: inappropriate name. / Dikeluarkan dari RAX: nama tidak pantas.",
	},
	{
		Id = "Other",
		Label = "Pelanggaran lain",
		Display = "Removed from RAX: breaking the game rules. / Dikeluarkan dari RAX: melanggar aturan permainan.",
	},
} :: { Reason }

ModerationConfig.BanDurations = {
	{ Id = "Day1", Label = "1 hari", Seconds = 24 * 3600 },
	{ Id = "Day7", Label = "7 hari", Seconds = 7 * 24 * 3600 },
	{ Id = "Day30", Label = "30 hari", Seconds = 30 * 24 * 3600 },
	{ Id = "Permanent", Label = "Permanen", Seconds = -1 },
} :: { Duration }

-- The kinds of log the admin panel can ask for (AdminLogRequest).
ModerationConfig.LogKinds = { "Reports", "Actions", "Rewards", "Purchases" } :: { string }

return ModerationConfig
