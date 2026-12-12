--!strict
-- Pure survival arithmetic (GDD Bab 6.1): no Roblox APIs, so it can be tested outside Studio.

local SurvivalMath = {}

-- A stat after `dt` seconds of decay, never below zero.
function SurvivalMath.Decay(value: number, dt: number, secondsPerPoint: number): number
	return math.max(0, value - dt / secondsPerPoint)
end

-- Health regenerates only while BOTH stats are strictly above `threshold` of their maximum.
function SurvivalMath.CanRegen(
	hunger: number,
	maxHunger: number,
	thirst: number,
	maxThirst: number,
	threshold: number
): boolean
	return hunger > maxHunger * threshold and thirst > maxThirst * threshold
end

return SurvivalMath
