--!strict
-- Pure combat geometry and timing math (no Roblox APIs, testable outside Studio).

local CombatMath = {}

-- True if the flat direction (dx, dz) lies within an `arcDegrees` wide cone around the look
-- direction (lx, lz). Targets almost on top of the attacker always count.
function CombatMath.InArc(
	lx: number,
	lz: number,
	dx: number,
	dz: number,
	arcDegrees: number
): boolean
	local distance = math.sqrt(dx * dx + dz * dz)
	if distance < 2 then
		return true
	end
	local look = math.sqrt(lx * lx + lz * lz)
	if look == 0 then
		return false
	end
	local cosine = (lx * dx + lz * dz) / (look * distance)
	return cosine >= math.cos(math.rad(arcDegrees / 2))
end

-- Next melee combo step (1..steps). Staying inside the combo window advances the chain and
-- wraps back to 1 after the finisher; timing out or an invalid step restarts at 1.
function CombatMath.NextCombo(
	step: number,
	lastAt: number,
	now: number,
	window: number,
	steps: number
): number
	if steps < 1 then
		return 1
	end
	if now - lastAt > window or step < 1 or step > steps then
		return 1
	end
	if step >= steps then
		return 1
	end
	return step + 1
end

-- Draw charge in 0..1 from the time the bow was drawn (server clock), clamped to [0, 1].
function CombatMath.DrawCharge(elapsed: number, fullDraw: number): number
	if elapsed ~= elapsed then
		return 0
	end
	if fullDraw <= 0 then
		return 1
	end
	return math.clamp(elapsed / fullDraw, 0, 1)
end

-- Damage multiplier of a charged bow shot (linear between min and max multiplier).
function CombatMath.BowDamageMultiplier(charge: number, minMult: number, maxMult: number): number
	local c = math.clamp(charge, 0, 1)
	return minMult + (maxMult - minMult) * c
end

-- Arrow flight speed in studs/s for a charge (linear between min and max speed).
function CombatMath.BowSpeed(charge: number, minSpeed: number, maxSpeed: number): number
	local c = math.clamp(charge, 0, 1)
	return minSpeed + (maxSpeed - minSpeed) * c
end

-- Launch angle (radians above the horizon) of the flat arc that passes through a point `distance`
-- studs away and `height` studs above the bow; nil when the arrow can not reach it.
function CombatMath.LaunchPitch(
	distance: number,
	height: number,
	speed: number,
	gravity: number
): number?
	if distance < 0.01 or gravity <= 0 or speed <= 0 then
		return math.atan2(height, math.max(distance, 0.0001))
	end
	local v2 = speed * speed
	local root = v2 * v2 - gravity * (gravity * distance * distance + 2 * height * v2)
	if root < 0 then
		return nil
	end
	return math.atan2(v2 - math.sqrt(root), gravity * distance)
end

-- Random aim offset in radians for a bow charge: wide when barely drawn, tight at full draw.
-- `rollX` / `rollY` are 0..1 random numbers supplied by the caller.
function CombatMath.BowSpread(
	charge: number,
	rollX: number,
	rollY: number,
	minDegrees: number,
	maxDegrees: number
): (number, number)
	local c = math.clamp(charge, 0, 1)
	local spread = math.rad(maxDegrees + (minDegrees - maxDegrees) * c)
	local angleX = (math.clamp(rollX, 0, 1) * 2 - 1) * spread
	local angleY = (math.clamp(rollY, 0, 1) * 2 - 1) * spread
	return angleX, angleY
end

return CombatMath
