--!strict
-- Pure monster math (no Roblox APIs, testable outside Studio): how many monsters a phase wants,
-- target scoring, weighted picks. MonsterService feeds it numbers and acts on the results.

local MonsterMath = {}

local function clamp01(value: number): number
	return math.clamp(value, 0, 1)
end

-- Share (0..1) of the full night population wanted at `progress` (0..1) through a phase.
-- GDD Bab 10: Day none, Night Preparation spawns gradually (0 -> prepFraction), Raid Active full,
-- Night Ending despawns gradually (1 -> 0).
function MonsterMath.HostileFraction(
	phaseName: string,
	progress: number,
	prepFraction: number
): number
	if phaseName == "NightPreparation" then
		return clamp01(prepFraction) * clamp01(progress)
	elseif phaseName == "RaidActive" then
		return 1
	elseif phaseName == "NightEnding" then
		return 1 - clamp01(progress)
	end
	return 0
end

-- Night monsters wanted right now. `perPlayer` and `growth` scale with the player count and the
-- night number (night 1 has no growth); `budget` is the hard server cap (GDD 11.4).
function MonsterMath.HostileTarget(
	fraction: number,
	playerCount: number,
	night: number,
	perPlayer: number,
	growth: number,
	budget: number
): number
	if playerCount <= 0 or fraction <= 0 then
		return 0
	end
	local full = playerCount * perPlayer * (1 + math.max(night - 1, 0) * growth)
	return math.clamp(math.floor(full * fraction + 0.5), 0, budget)
end

-- Wildlife wanted right now. Boars roam all day and thin out at night instead of vanishing:
-- full in Day, half through NightPreparation, a quarter during RaidActive, gone by NightEnding
-- (they shelter from the stalkers). Never zero while a session runs before NightEnding.
function MonsterMath.AnimalTarget(
	phaseName: string,
	playerCount: number,
	base: number,
	perPlayer: number,
	budget: number
): number
	if playerCount <= 0 then
		return 0
	end
	local fraction = 0
	if phaseName == "Day" then
		fraction = 1
	elseif phaseName == "NightPreparation" then
		fraction = 0.5
	elseif phaseName == "RaidActive" then
		fraction = 0.25
	end
	if fraction <= 0 then
		return 0
	end
	return math.clamp(math.floor((base + perPlayer * playerCount) * fraction + 0.5), 0, budget)
end

-- Lower is better. Damage a player dealt to the monster (threat) pulls its attention.
function MonsterMath.TargetScore(distance: number, threat: number, threatWeight: number): number
	return distance - threat * threatWeight
end

-- Index picked by `roll` (0 <= roll < 1) from non-negative weights; nil if all weights are zero.
function MonsterMath.PickWeighted(weights: { number }, roll: number): number?
	local total = 0
	for _, weight in weights do
		total += math.max(weight, 0)
	end
	if total <= 0 then
		return nil
	end
	local threshold = clamp01(roll) * total
	local running = 0
	local lastPositive: number? = nil
	for index, weight in weights do
		if weight > 0 then
			running += weight
			lastPositive = index
			if threshold < running then
				return index
			end
		end
	end
	return lastPositive
end

function MonsterMath.FlatDistance(ax: number, az: number, bx: number, bz: number): number
	local dx = ax - bx
	local dz = az - bz
	return math.sqrt(dx * dx + dz * dz)
end

return MonsterMath
