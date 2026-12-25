--!strict
-- Armor: one slot, one full suit. A worn suit takes away a share of every hit from players and monsters (not
-- hunger, thirst or falls) and loses 1 durability per hit. All values PROPOSED.
-- Balance idea: a suit buys one or two extra hits, it never makes a fight safe. Machete (28) against a full
-- health bar (100): 4 hits bare, 5 in wood, 5 in stone, 6 in iron, 7 in the
-- boss armor (needs an AlphaFang).

export type ArmorSpec = {
	Tier: number, -- same steps as the tools: 1 wood, 2 stone, 3 iron, 4 boss
	Reduction: number, -- share of the damage that is blocked, 0..1
	-- Dragon armor: about as strong as the Alpha armor, each with one gift.
	FireResist: number?, -- share of fire that is blocked on top (fire dragon, burning)
	ThirstSlow: number?, -- thirst grows this much slower
	Speed: number?, -- walking speed multiplier
}

local ARMORS: { [string]: ArmorSpec } = table.freeze({
	WoodArmor = table.freeze({ Tier = 1, Reduction = 0.15 }),
	StoneArmor = table.freeze({ Tier = 2, Reduction = 0.25 }),
	IronArmor = table.freeze({ Tier = 3, Reduction = 0.38 }),
	AlphaArmor = table.freeze({ Tier = 4, Reduction = 0.46 }),
	EmberArmor = table.freeze({ Tier = 4, Reduction = 0.44, FireResist = 0.5 }),
	TideArmor = table.freeze({ Tier = 4, Reduction = 0.44, ThirstSlow = 0.4 }),
	GraniteArmor = table.freeze({ Tier = 4, Reduction = 0.49 }),
	GaleArmor = table.freeze({ Tier = 4, Reduction = 0.38, Speed = 1.1 }),
})

local ArmorConfig = {}

ArmorConfig.Armors = ARMORS
ArmorConfig.Order = table.freeze({ "WoodArmor", "StoneArmor", "IronArmor", "AlphaArmor" })

function ArmorConfig.Get(itemId: string): ArmorSpec?
	return ARMORS[itemId]
end

-- What is left of a hit of `amount` for somebody wearing `itemId` (nil = nothing).
function ArmorConfig.Reduce(amount: number, itemId: string?): number
	local spec = if itemId then ARMORS[itemId] else nil
	return if spec then amount * (1 - spec.Reduction) else amount
end

function ArmorConfig.FireResist(itemId: string?): number
	local spec = if itemId then ARMORS[itemId] else nil
	return if spec then spec.FireResist or 0 else 0
end

return ArmorConfig
