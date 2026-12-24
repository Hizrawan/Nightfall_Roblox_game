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
-- (they shelter from the night monsters). Never zero while a session runs before NightEnding.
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

-- Which boss comes when, for one match: on `first` and every `interval` nights after that. A boss that survives the night
-- comes back on the next boss night with the HP it had left; only a kill moves on to the next roster entry.
export type BossPlan = {
	index: number, -- next roster entry
	nextNight: number,
	interval: number,
	pending: string?, -- appeared and was not killed yet
	hp: number?, -- what the pending boss had left when it walked away
	kills: number, -- bosses killed in this match: each new one is stronger
}

function MonsterMath.NewBossPlan(first: number, interval: number): BossPlan
	return {
		index = 1,
		nextNight = if first > 0 then first else math.huge,
		interval = interval,
		pending = nil,
		hp = nil,
		kills = 0,
	}
end

-- The boss that should appear in `night`, or nil. A missed boss night is made up the next one.
function MonsterMath.BossDue(plan: BossPlan, night: number, roster: { string }): string?
	if night <= 0 or night < plan.nextNight then
		return nil
	end
	return plan.pending or roster[(plan.index - 1) % math.max(#roster, 1) + 1]
end

function MonsterMath.BossAppeared(plan: BossPlan, id: string, night: number)
	plan.pending = id
	plan.nextNight = if plan.interval > 0 then night + plan.interval else math.huge
end

function MonsterMath.BossLeft(plan: BossPlan, hp: number)
	if plan.pending then
		plan.hp = math.max(1, math.floor(hp))
	end
end

function MonsterMath.BossKilled(plan: BossPlan)
	plan.pending = nil
	plan.hp = nil
	plan.kills += 1
	plan.index += 1
end

-- Full HP of a boss after `kills` earlier ones.
function MonsterMath.BossHealth(base: number, growth: number, kills: number): number
	return math.floor(base * (1 + math.max(kills, 0) * growth) + 0.5)
end

-- The base a boss attacks next: a team that had the fewest visits in this match, the closest of those.
function MonsterMath.NextBossBase(
	bases: { { id: string, visits: number, distance: number } }
): string?
	local best = bases[1]
	for _, base in bases do
		if
			base.visits < best.visits
			or (base.visits == best.visits and base.distance < best.distance)
		then
			best = base
		end
	end
	return if best then best.id else nil
end

-- Solo Mode: HP and damage factor of the night monsters, growing every night after the first.
function MonsterMath.NightPower(night: number, perNight: number, max: number): number
	return math.min(1 + math.max(night - 1, 0) * perNight, max)
end

-- Lower is better. Damage a player dealt to the monster (threat) pulls its attention.
function MonsterMath.TargetScore(distance: number, threat: number, threatWeight: number): number
	return distance - threat * threatWeight
end

-- Who a fighting monster should attack; lower is better. Damage dealt pulls it (up to `maxBonus`
-- studs), monsters already on that player push it towards somebody else.
function MonsterMath.AggroScore(
	distance: number,
	threat: number,
	threatWeight: number,
	maxBonus: number,
	crowd: number,
	crowdWeight: number
): number
	return distance - math.min(threat * threatWeight, maxBonus) + crowd * crowdWeight
end

-- Angle (radians) around a player a monster should stand at: its own bearing, moved away from the
-- closest bearing already taken when that one is nearer than `gap`.
function MonsterMath.SurroundAngle(own: number, taken: { number }, gap: number): number
	local nearest: number? = nil
	for _, other in taken do
		local delta = (own - other + math.pi) % (2 * math.pi) - math.pi
		if nearest == nil or math.abs(delta) < math.abs(nearest) then
			nearest = delta
		end
	end
	if nearest == nil or math.abs(nearest) >= gap then
		return own
	end
	return own + (if nearest < 0 then -1 else 1) * (gap - math.abs(nearest))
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

-- Which kind of a mix to add next: the one furthest below its share, given how many of each are
-- alive. Keeps a small population mixed, where independent random picks often give one kind only.
-- `roll` (0 <= roll < 1) breaks ties. nil if every weight is zero.
function MonsterMath.PickMix(weights: { number }, alive: { number }, roll: number): number?
	local best = 0
	local tied: { number } = {}
	for index, weight in weights do
		local need = math.max(weight, 0) / ((alive[index] or 0) + 1)
		if need > 0 and need > best then
			best = need
			tied = { index }
		elseif need > 0 and need == best then
			table.insert(tied, index)
		end
	end
	if #tied == 0 then
		return nil
	end
	return tied[math.min(math.floor(clamp01(roll) * #tied) + 1, #tied)]
end

function MonsterMath.FlatDistance(ax: number, az: number, bx: number, bz: number): number
	local dx = ax - bx
	local dz = az - bz
	return math.sqrt(dx * dx + dz * dz)
end

return MonsterMath
