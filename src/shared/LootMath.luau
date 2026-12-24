--!strict
-- Pure loot rolls (no Roblox APIs, testable outside Studio), shared by monster drops and chests.

export type Drop = {
	ItemId: string,
	Min: number,
	Max: number,
	Chance: number, -- 0..1
}

export type Rolled = { id: string, qty: number }

local LootMath = {}

-- Rolls every entry of `drops` on its own. `roll` returns a number in [0, 1).
function LootMath.Roll(drops: { Drop }, roll: () -> number): { Rolled }
	local out: { Rolled } = {}
	for _, drop in drops do
		if roll() < drop.Chance then
			local span = drop.Max - drop.Min + 1
			local qty = math.min(drop.Min + math.floor(roll() * span), drop.Max)
			if qty > 0 then
				table.insert(out, { id = drop.ItemId, qty = qty })
			end
		end
	end
	return out
end

-- Durability of a found tool: used, but never nearly broken (`low`..1 of the maximum).
function LootMath.FoundDurability(max: number, low: number, roll: number): number
	return math.max(1, math.floor(max * (low + (1 - low) * math.clamp(roll, 0, 1)) + 0.5))
end

return LootMath
