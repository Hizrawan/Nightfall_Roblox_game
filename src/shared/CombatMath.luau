--!strict
-- Pure combat geometry (no Roblox APIs, testable outside Studio).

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

return CombatMath
