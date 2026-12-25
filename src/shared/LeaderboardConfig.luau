--!strict
-- L6 board definitions (GDD Phase 2 Bab 7.1). Data only: the tunables (sizes, intervals, anti-boosting rules)
-- are in GameConfig.Leaderboard. Shared with the client so the tabs and the number formats cannot drift.
--
--   Kind  = "AllTime" (running total from a saved counter, scope "global"),
--           "Weekly"  (adds up during one week, scope = week id, resets Monday 00:00 WIB like the missions),
--           "Session" (best single session; scope = ConfigVersion so old records of other settings never mix in).
--   Order = "Desc" (bigger is better) or "Asc" (smaller is better: the fastest Flee times).
--   Unit  = "number" | "xp" | "robux" | "seconds" (how the client prints the value).
--   Source (AllTime only) = where the server reads the player's current total:
--           { From = "Progression", Field = "xp" } or { From = "Stats", Field = "<PlayerLifetimeStats counter>" }.
--   Team = true for the board whose rows are teams (Group Flee): key = lowest member UserId, details in the entries store.
-- Titles and hints are in Locale (board.<Id>.title / .hint).
-- StoreName is the OrderedDataStore name; it must end in _v<number> (scripts/release_check.py checks that).
-- Players Defeated is deliberately NOT a board (Bab 7.1, Q-07).

export type Source = { From: string, Field: string }
export type Board = {
	Id: string,
	Kind: string,
	Order: string,
	Unit: string,
	StoreName: string,
	Source: Source?,
	Team: boolean?,
}

local boards: { Board } = {
	{
		Id = "RankXp",
		Kind = "AllTime",
		Order = "Desc",
		Unit = "xp",
		StoreName = "Leaderboard_RankXP_v1",
		Source = { From = "Progression", Field = "xp" },
	},
	{
		Id = "NightsSurvived",
		Kind = "AllTime",
		Order = "Desc",
		Unit = "number",
		StoreName = "Leaderboard_NightsSurvived_v1",
		Source = { From = "Stats", Field = "nightsSurvived" },
	},
	{
		Id = "SuccessfulEscapes",
		Kind = "AllTime",
		Order = "Desc",
		Unit = "number",
		StoreName = "Leaderboard_SuccessfulEscapes_v1",
		Source = { From = "Stats", Field = "successfulEscapes" },
	},
	{
		Id = "CtfVictories",
		Kind = "AllTime",
		Order = "Desc",
		Unit = "number",
		StoreName = "Leaderboard_CtfVictories_v1",
		Source = { From = "Stats", Field = "ctfVictories" },
	},
	{
		Id = "TopSpender",
		Kind = "AllTime",
		Order = "Desc",
		Unit = "robux",
		StoreName = "Leaderboard_TopSpender_v1",
		Source = { From = "Progression", Field = "robuxSpent" },
	},
	{
		Id = "WeeklyXp",
		Kind = "Weekly",
		Order = "Desc",
		Unit = "xp",
		StoreName = "Leaderboard_WeeklyXP_v1",
	},
	{
		Id = "MostNights",
		Kind = "Session",
		Order = "Desc",
		Unit = "number",
		StoreName = "Leaderboard_MostNights_v1",
	},
	{
		Id = "LongestSurvival",
		Kind = "Session",
		Order = "Desc",
		Unit = "seconds",
		StoreName = "Leaderboard_LongestSurvival_v1",
	},
	{
		Id = "SoloSurvival",
		Kind = "Session",
		Order = "Desc",
		Unit = "seconds",
		StoreName = "Leaderboard_SoloSurvival_v1",
	},
	{
		Id = "FastestGroupFlee",
		Kind = "Session",
		Order = "Asc",
		Unit = "seconds",
		StoreName = "Leaderboard_FastestGroupFlee_v1",
		Team = true,
	},
	{
		Id = "FastestSoloFlee",
		Kind = "Session",
		Order = "Asc",
		Unit = "seconds",
		StoreName = "Leaderboard_FastestSoloFlee_v1",
	},
}

local byId: { [string]: Board } = {}
for _, board in boards do
	byId[board.Id] = board
end

return table.freeze({
	Boards = boards,
	ById = byId,
})
