--!strict
-- ClassMath (L12): pure class rules. No Roblox APIs and no sibling requires, so Lune can test it; the catalog
-- is passed in.

local ClassMath = {}

-- The modifiers of `levels[1..owned]`, later levels replacing earlier ones, every value clamped to its cap.
-- A stat without a cap is dropped: a new modifier has to declare its limit before it works.
function ClassMath.Modifiers(
	levels: { any },
	owned: number,
	caps: { [string]: number }
): { [string]: number }
	local out: { [string]: number } = {}
	for index = 1, math.min(owned, #levels) do
		for stat, value in levels[index].Modifiers do
			local cap = caps[stat]
			if cap then
				out[stat] = math.clamp(value, 0, cap)
			end
		end
	end
	return out
end

-- Why `target` cannot be bought now, or nil. Levels go strictly 1, 2, 3.
function ClassMath.CheckStep(owned: number, target: number, maxLevel: number): string?
	if target ~= math.floor(target) or target < 1 or target > maxLevel then
		return "BadLevel"
	end
	if target <= owned then
		return "Owned"
	end
	if target > owned + 1 then
		return "BadLevel"
	end
	return nil
end

-- A material cost after a discount. Rounded down so that 10% already helps on the cheap pieces (4-8 wood), never free.
function ClassMath.Discount(cost: { [string]: number }, fraction: number): { [string]: number }
	if fraction <= 0 then
		return cost
	end
	local out: { [string]: number } = {}
	for itemId, qty in cost do
		out[itemId] = math.max(1, math.floor(qty * (1 - fraction) + 1e-6))
	end
	return out
end

-- Rounds up with a chance equal to the fraction, so +10% on a yield of 2 is worth +10% on average instead of
-- nothing. `roll` is uniform in [0, 1).
function ClassMath.RoundChance(value: number, roll: number): number
	local whole = math.floor(value)
	return if roll < value - whole then whole + 1 else whole
end

return ClassMath
