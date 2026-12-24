--!strict
-- Pure rules for filling a match: who plays together and who gets which district. Tested by tests/district_math.

local DistrictMath = {}

-- Players without a group at the start. `free` = groups that may still be created. Everybody plays Solo while there
-- is room; otherwise they are dealt round over the free groups, at most `capacity` each. Leftovers get no group.
function DistrictMath.Distribute(
	userIds: { number },
	free: number,
	capacity: number
): ({ { number } }, { number })
	local groups: { { number } } = {}
	local left: { number } = {}
	local count = math.min(free, #userIds)
	for index, userId in userIds do
		if count <= 0 or index > count * capacity then
			table.insert(left, userId)
		else
			local slot = (index - 1) % count + 1
			groups[slot] = groups[slot] or {}
			table.insert(groups[slot], userId)
		end
	end
	return groups, left
end

export type Arrival = { userId: number, groupId: string?, size: number } -- size = members of the group (1 without one)

-- Who may stay in the start circle, first come first served. A team takes the places of all its members, because the
-- whole team is sent; players without a group are put together later, so they need room in the free groups.
-- Returns who has to leave, and whether not even one more player without a group would fit.
function DistrictMath.Admit(
	arrivals: { Arrival },
	maxPlayers: number,
	maxGroups: number,
	capacity: number
): ({ number }, boolean)
	local rejected: { number } = {}
	local seen: { [string]: boolean } = {}
	local heads, groups, loose = 0, 0, 0
	local function fits(size: number, newGroups: number, newLoose: number): boolean
		return heads + size <= maxPlayers
			and loose + newLoose <= (maxGroups - groups - newGroups) * capacity
	end
	for _, arrival in arrivals do
		local groupId = arrival.groupId
		if groupId and seen[groupId] then
			continue
		end
		if groupId and fits(arrival.size, 1, 0) then
			seen[groupId] = true
			heads += arrival.size
			groups += 1
		elseif not groupId and fits(1, 0, 1) then
			heads += 1
			loose += 1
		else
			table.insert(rejected, arrival.userId)
		end
	end
	return rejected, not fits(1, 0, 1)
end

-- Gives every group without a district one of the free ones. `picked` = groupId -> district index.
-- `roll(n)` returns 1..n. Groups are handled in the order given; with more groups than districts the rest get none.
function DistrictMath.Assign(
	groupIds: { string },
	picked: { [string]: number },
	total: number,
	roll: (number) -> number
): { [string]: number }
	local result: { [string]: number } = {}
	local taken: { [number]: boolean } = {}
	for _, groupId in groupIds do
		local index = picked[groupId]
		if index and index >= 1 and index <= total and not taken[index] then
			result[groupId] = index
			taken[index] = true
		end
	end
	local free: { number } = {}
	for index = 1, total do
		if not taken[index] then
			table.insert(free, index)
		end
	end
	for _, groupId in groupIds do
		if not result[groupId] and #free > 0 then
			result[groupId] = table.remove(free, roll(#free)) :: number
		end
	end
	return result
end

-- Seconds left before a team with nobody standing loses; nil while somebody stands.
function DistrictMath.WipeDeadline(
	standing: number,
	since: number?,
	now: number,
	seconds: number
): number?
	if standing > 0 then
		return nil
	end
	return (since or now) + seconds
end

return DistrictMath
