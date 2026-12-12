--!strict
-- Fixed-window per-player rate limiter for remote handlers.
-- Usage: local limiter = RateLimiter.new(5, 10) -- 5 calls per 10 seconds
--        if not limiter:check(player) then return end
-- Call limiter:clear(player) on PlayerRemoving.

export type RateLimiter = {
	_max: number,
	_window: number,
	_hits: { [Player]: { count: number, resetAt: number } },
	check: (self: RateLimiter, player: Player) -> boolean,
	clear: (self: RateLimiter, player: Player) -> (),
}

local RateLimiter = {}
RateLimiter.__index = RateLimiter

function RateLimiter.new(maxPerWindow: number, windowSeconds: number): RateLimiter
	return setmetatable({
		_max = maxPerWindow,
		_window = windowSeconds,
		_hits = {},
	}, RateLimiter) :: any
end

function RateLimiter.check(self: RateLimiter, player: Player): boolean
	local now = os.clock()
	local entry = self._hits[player]
	if not entry or now >= entry.resetAt then
		self._hits[player] = { count = 1, resetAt = now + self._window }
		return true
	end
	if entry.count >= self._max then
		return false
	end
	entry.count += 1
	return true
end

function RateLimiter.clear(self: RateLimiter, player: Player)
	self._hits[player] = nil
end

return RateLimiter
