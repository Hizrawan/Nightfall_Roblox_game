--!strict
-- LiveOpsConfig (L11, GDD Phase 2 Bab 13): data only. Scheduled events and the list of numbers a live
-- override may change. Validated by LiveOpsMath.ValidateEvents / tests/liveops_math.
-- Times are WIB (UTC+7), the same clock as missions and the shop. Dates are {year, month, day, hour, minute}.

export type Window = {
	Weekdays: { number }?, -- recurring: 1 = Monday ... 7 = Sunday (WIB). Active the whole day.
	Start: { number }?, -- dated window {y, m, d, h, mi} (WIB), End is exclusive
	End: { number }?,
}

export type Event = {
	Id: string,
	Kind: string, -- "XpMultiplier" | "CoinMultiplier"
	Multiplier: number,
	Sources: { string }, -- RewardService sources the multiplier applies to
	Window: Window,
}

local LiveOpsConfig = {}

-- Kinds this build understands. An event with another kind is dropped (an older server must ignore a
-- newer event instead of guessing).
LiveOpsConfig.Kinds = { XpMultiplier = "Xp", CoinMultiplier = "Coins" }

-- Sources a multiplier may ever touch: gameplay income only. Never missions, rank-ups, achievements,
-- the tutorial or admin grants (those are paid once or are fixed by design, GDD 4.8).
LiveOpsConfig.MultiplierSources = {
	SessionEnd = true,
	XpNight = true,
	XpDefeat = true,
	XpMonster = true,
	XpCraft = true,
	XpBase = true,
	XpVictory = true,
	XpSession = true,
}

-- Built-in schedule (GDD 13: "double XP akhir pekan"). [PROPOSED]; the remote config may add more events.
LiveOpsConfig.Events = {
	{
		Id = "WeekendDoubleXp",
		Kind = "XpMultiplier",
		Multiplier = 2,
		Sources = {
			"XpNight",
			"XpDefeat",
			"XpMonster",
			"XpCraft",
			"XpBase",
			"XpVictory",
			"XpSession",
		},
		Window = { Weekdays = { 6, 7 } }, -- Saturday + Sunday WIB
	},
} :: { Event }

-- Numbers a remote override may change, path inside GameConfig -> allowed range. Only values the services
-- read AT CALL TIME belong here (a value copied into a local at Init would ignore the override).
LiveOpsConfig.Tunables = {
	["Rewards.SessionEndCoins"] = { Min = 0, Max = 500, Integer = true },
	["Rewards.SessionCapCoins"] = { Min = 100, Max = 5000, Integer = true },
	["Rewards.SessionCapXp"] = { Min = 100, Max = 10000, Integer = true },
	["Tutorial.RewardCoins"] = { Min = 0, Max = 1000, Integer = true },
} :: { [string]: { Min: number, Max: number, Integer: boolean } }

return LiveOpsConfig
