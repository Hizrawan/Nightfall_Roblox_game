--!strict
-- Pure level/tier rules (no Roblox APIs, so Lune can test them). data.xp is lifetime XP.
local RankMath = {}

export type Curve = { MaxLevel: number, BaseXp: number, StepXp: number }

-- Returns level, XP inside that level, XP needed for the next one (0 at max level).
function RankMath.FromXp(totalXp: number, curve: Curve): (number, number, number)
	local level, left = 1, math.max(0, totalXp)
	while level < curve.MaxLevel do
		local need = curve.BaseXp + curve.StepXp * (level - 1)
		if left < need then
			return level, left, need
		end
		left -= need
		level += 1
	end
	return level, 0, 0
end

function RankMath.Tier(level: number, tiers: { { Level: number, Name: string } }): string
	local name = tiers[1].Name
	for _, tier in tiers do
		if level >= tier.Level then
			name = tier.Name
		end
	end
	return name
end

return RankMath
