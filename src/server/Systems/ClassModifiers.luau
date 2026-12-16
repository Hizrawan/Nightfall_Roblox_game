--!strict
-- ClassModifiers (L12): the question core services ask, "how much does this player's class change <stat>?".
-- It has no dependencies on purpose: ClassService requires SessionService, which requires the core services, so
-- they cannot require ClassService. ClassService registers itself here (same pattern as
-- GroupService.SetAllianceResolver). Without a resolver every modifier is 0.

local ClassModifiers = {}

local resolver: ((Player, string) -> number)? = nil

function ClassModifiers.SetResolver(fn: (Player, string) -> number)
	resolver = fn
end

function ClassModifiers.Get(player: Player, stat: string): number
	return if resolver then resolver(player, stat) else 0
end

return ClassModifiers
