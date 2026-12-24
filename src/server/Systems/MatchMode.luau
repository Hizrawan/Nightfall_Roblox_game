--!strict
-- MatchMode: which rules the running match uses. Solo Mode (GameConfig.SoloMode) = one player alone on the island:
-- no other teams, the boat only after some nights, monsters that grow stronger every night, smaller rewards and an own
-- leaderboard. SessionService sets it when a match begins; every other service only asks. Clients read the Workspace
-- attribute `SoloMode`.

local solo = false

local MatchMode = {}

function MatchMode.IsSolo(): boolean
	return solo
end

function MatchMode.SetSolo(value: boolean)
	solo = value
	workspace:SetAttribute("SoloMode", value)
end

return MatchMode
