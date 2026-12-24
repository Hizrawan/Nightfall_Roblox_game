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

export type Stack = { id: string, qty: number, durability: number? }

-- Adds `stacks` to the contents of a loot bag. Equal materials become one stack; anything with a durability (tools, weapons,
-- armor) stays apart, or a worn axe would come out of the bag with the durability of another one.
function LootMath.Merge(into: { Stack }, stacks: { Stack })
	for _, stack in stacks do
		local target: Stack? = nil
		if stack.durability == nil then
			for _, existing in into do
				if existing.id == stack.id and existing.durability == nil then
					target = existing
					break
				end
			end
		end
		if target then
			target.qty += stack.qty
		else
			table.insert(into, stack)
		end
	end
end

-- One boss reward per player: half of them get the weapon, the others (and the odd one out) the trophy.
export type RewardEntry = {
	id: number,
	team: string,
	balance: number, -- weapons minus trophies this player got from earlier bosses
}

-- Who gets the weapon. First those who have had fewer weapons than trophies, then as evenly over the teams as possible,
-- then by chance (`roll` returns a number in [0, 1)).
function LootMath.SplitReward(entries: { RewardEntry }, roll: () -> number): { [number]: boolean }
	local size: { [string]: number } = {}
	for _, entry in entries do
		size[entry.team] = (size[entry.team] or 0) + 1
	end
	local given: { [string]: number } = {}
	local weapon: { [number]: boolean } = {}
	for _ = 1, #entries // 2 do
		local best: RewardEntry? = nil
		local bestShare, bestLuck = 0, 0
		for _, entry in entries do
			if not weapon[entry.id] then
				local share = ((given[entry.team] or 0) + 0.5) / size[entry.team]
				local luck = roll()
				if
					best == nil
					or entry.balance < best.balance
					or (
						entry.balance == best.balance
						and (share < bestShare or (share == bestShare and luck < bestLuck))
					)
				then
					best, bestShare, bestLuck = entry, share, luck
				end
			end
		end
		if best then
			weapon[best.id] = true
			given[best.team] = (given[best.team] or 0) + 1
		end
	end
	-- Alone there is no half: the weapon comes with every second boss.
	if #entries == 1 and entries[1].balance < 0 then
		weapon[entries[1].id] = true
	end
	return weapon
end

return LootMath
