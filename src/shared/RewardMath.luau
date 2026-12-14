--!strict
-- RewardMath (L2, GDD Phase 2 Bab 3.2): the pure rules behind RewardService. No Roblox APIs, so
-- tests/run.luau can test them with Lune. The types live here for the same reason as in ProgressionData.

export type SourceDef = {
	Capped: boolean, -- true: counts toward the per-session soft cap (gameplay rewards)
}

export type RewardConfig = {
	SessionCapCoins: number,
	SessionCapXp: number,
	MaxSingleGrant: number,
	Sources: { [string]: SourceDef },
}

export type GrantRequest = {
	rewardId: string, -- idempotency key: the same id is never paid twice (kept in the saved data)
	source: string, -- must be registered in GameConfig.Rewards.Sources
	coins: number?,
	xp: number?,
}

export type GrantStatus =
	"Granted"
	| "Duplicate" -- rewardId was already paid: nothing changed
	| "Unavailable" -- the player's progression data is not loaded / writable
	| "UnknownSource"
	| "Invalid"
	| "CapReached" -- the session soft cap left nothing to pay
	| "NoSession" -- a capped (gameplay) source was used outside a session

export type GrantResult = {
	status: GrantStatus,
	coins: number, -- what was really paid (after the cap)
	xp: number,
	clipped: boolean, -- the soft cap reduced the payment
}

export type LogEntry = {
	time: number,
	userId: number,
	rewardId: string,
	source: string,
	coins: number,
	xp: number,
	requestedCoins: number,
	requestedXp: number,
	clipped: boolean,
	sessionId: string?,
}

local RewardMath = {}

-- Must equal ProgressionData.MaxIdLength (the reward id is a key of appliedRewardIds); tests/run.luau checks it.
RewardMath.MaxIdLength = 64

local function isWholeAmount(value: any, max: number): boolean
	return type(value) == "number"
		and value == value
		and value >= 0
		and value <= max
		and value == math.floor(value)
end

-- Checks a request. Returns nil when it is fine, otherwise the status to answer with.
function RewardMath.Validate(request: any, config: RewardConfig): GrantStatus?
	if type(request) ~= "table" then
		return "Invalid"
	end
	local source: any = request
	local rewardId = source.rewardId
	if type(rewardId) ~= "string" or #rewardId == 0 or #rewardId > RewardMath.MaxIdLength then
		return "Invalid"
	end
	if type(source.source) ~= "string" then
		return "Invalid"
	end
	if config.Sources[source.source] == nil then
		return "UnknownSource"
	end
	if source.coins ~= nil and not isWholeAmount(source.coins, config.MaxSingleGrant) then
		return "Invalid"
	end
	if source.xp ~= nil and not isWholeAmount(source.xp, config.MaxSingleGrant) then
		return "Invalid"
	end
	if (source.coins or 0) + (source.xp or 0) <= 0 then
		return "Invalid"
	end
	return nil
end

-- Soft cap (GDD 3.2): pays at most what is left of the session allowance.
-- Returns the paid coins, the paid xp and whether anything was cut.
function RewardMath.ApplyCap(
	coins: number,
	xp: number,
	usedCoins: number,
	usedXp: number,
	capCoins: number,
	capXp: number
): (number, number, boolean)
	local paidCoins = math.min(coins, math.max(0, capCoins - usedCoins))
	local paidXp = math.min(xp, math.max(0, capXp - usedXp))
	return paidCoins, paidXp, paidCoins < coins or paidXp < xp
end

return RewardMath
