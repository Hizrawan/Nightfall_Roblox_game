--!strict
-- L6 pure leaderboard rules (no Roblox APIs, so Lune can test them): score validation, scopes, "is this better",
-- row building and ranking, the Longest Survival tracker and value formatting. LeaderboardService owns every
-- DataStore call; the client only prints what these functions describe.

local LeaderboardMath = {}

export type Row = {
	rank: number,
	userId: number, -- the player, or for a team row the key member (lowest UserId)
	name: string,
	value: number,
	members: { string }?, -- team rows: member names
	memberIds: { number }?, -- team rows: used to find "my" team
}

export type Mine = { value: number?, rank: number? }

-- S->C answer to LeaderboardRequest. `available = false`: the store could not be read and there is nothing to show.
export type Payload = {
	boardId: string,
	available: boolean,
	updatedAt: number, -- os.time() of the last successful read of the list (0 = never)
	rows: { Row },
	mine: Mine?,
}

export type Survival = {
	streak: number, -- seconds of the current life that counted
	best: number, -- best finished life of the session
	lastActivity: number?,
	lastTick: number?,
	alive: boolean,
}

-- OrderedDataStore values are integers; anything beyond this is a bug or a cheat, never a score.
LeaderboardMath.MaxScore = 1e12

-- Integer score >= 0, or nil for anything else (NaN, inf, negative, not a number).
function LeaderboardMath.ToScore(value: any): number?
	if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
		return nil
	end
	if value < 0 then
		return nil
	end
	return math.min(math.floor(value), LeaderboardMath.MaxScore)
end

-- OrderedDataStore scope (<= 50 chars). Weekly boards carry the week, session boards the config version, so a reset
-- or a rule change never needs a delete (Bab 7.2 / 7.1).
function LeaderboardMath.ScopeFor(kind: string, weekKey: number, configVersion: number): string
	if kind == "Weekly" then
		return `w{weekKey}`
	elseif kind == "Session" then
		return `c{configVersion}`
	end
	return "global"
end

function LeaderboardMath.KeyOf(userId: number): string
	return tostring(math.floor(userId))
end

-- Inverse of KeyOf; nil for a key that is not a positive integer.
function LeaderboardMath.UserIdOf(key: string): number?
	local n = tonumber(key)
	if n == nil or n ~= n or n < 1 or n ~= math.floor(n) or n > 2 ^ 53 then
		return nil
	end
	return n
end

-- True when `candidate` beats `current` for this order (nil current = anything valid wins).
function LeaderboardMath.Better(order: string, candidate: number, current: number?): boolean
	if current == nil then
		return true
	end
	if order == "Asc" then
		return candidate < current
	end
	return candidate > current
end

-- The value an UpdateAsync callback should store, or nil to cancel (nothing better, or an invalid score).
function LeaderboardMath.Improve(order: string, old: any, candidate: any): number?
	local score = LeaderboardMath.ToScore(candidate)
	if score == nil then
		return nil
	end
	local previous = LeaderboardMath.ToScore(old)
	if previous ~= nil and not LeaderboardMath.Better(order, score, previous) then
		return nil
	end
	return score
end

-- Weekly XP: old + delta, capped. nil cancels (invalid delta).
function LeaderboardMath.Add(old: any, delta: any): number?
	local add = LeaderboardMath.ToScore(delta)
	if add == nil or add == 0 then
		return nil
	end
	local base = LeaderboardMath.ToScore(old) or 0
	return math.min(base + add, LeaderboardMath.MaxScore)
end

export type Item = { key: string, value: any }

-- Page items from GetSortedAsync -> ranked rows. Drops invalid keys / scores and excluded accounts, sorts by value
-- (ties: lower UserId first, so every server shows the same list) and keeps `limit` rows. Ranks run 1..n.
function LeaderboardMath.BuildRows(
	items: { Item },
	order: string,
	excluded: { [number]: boolean },
	limit: number
): { Row }
	local rows: { Row } = {}
	for _, item in items do
		local userId = LeaderboardMath.UserIdOf(item.key)
		local value = LeaderboardMath.ToScore(item.value)
		if userId and value and not excluded[userId] then
			table.insert(rows, { rank = 0, userId = userId, name = "", value = value })
		end
	end
	table.sort(rows, function(a: Row, b: Row)
		if a.value ~= b.value then
			return LeaderboardMath.Better(order, a.value, b.value)
		end
		return a.userId < b.userId
	end)
	while #rows > limit do
		table.remove(rows)
	end
	for index, row in rows do
		row.rank = index
	end
	return rows
end

function LeaderboardMath.FindRank(rows: { Row }, userId: number): number?
	for _, row in rows do
		if row.userId == userId then
			return row.rank
		end
		local ids = row.memberIds
		if ids and table.find(ids, userId) then
			return row.rank
		end
	end
	return nil
end

-- The lowest UserId of a team: the stable key of a team record.
function LeaderboardMath.TeamKey(ids: { number }): number?
	local lowest: number? = nil
	for _, id in ids do
		if type(id) == "number" and id >= 1 and (lowest == nil or id < lowest) then
			lowest = id
		end
	end
	return lowest
end

-- Which Flee board a Flee Victory belongs to: a group of at least `groupMin` players is a Group Flee.
function LeaderboardMath.FleeBoardId(playerCount: number, groupMin: number): string
	return if playerCount >= groupMin then "FastestGroupFlee" else "FastestSoloFlee"
end

-- Bab 7.1 "syarat rekor": a session counts for the session boards only when enough players took part.
function LeaderboardMath.SessionEligible(participants: number, minPlayers: number): boolean
	return participants >= minPlayers
end

-- Longest Survival -----------------------------------------------------------------------------------------------

function LeaderboardMath.NewSurvival(): Survival
	return { streak = 0, best = 0, lastActivity = nil, lastTick = nil, alive = false }
end

-- The player gathered, crafted, built or hit something at `now`.
function LeaderboardMath.SurvivalActivity(state: Survival, now: number)
	state.lastActivity = now
end

-- Call about once a second while the session runs. Time only counts while the player is alive AND was active within
-- `window` seconds; a gap longer than `maxGap` (stalled server) is credited as `maxGap` at most; the tick that
-- brings a player back to life credits nothing. Dying ends the life: its streak is banked into `best`.
function LeaderboardMath.SurvivalTick(
	state: Survival,
	now: number,
	alive: boolean,
	window: number,
	maxGap: number
)
	local previous = state.lastTick
	state.lastTick = now
	if not alive then
		state.best = math.max(state.best, state.streak)
		state.streak = 0
		state.alive = false
		return
	end
	if not state.alive then
		state.alive = true
		return
	end
	if previous == nil then
		return
	end
	local active = state.lastActivity
	if active ~= nil and now - active <= window then
		state.streak += math.min(math.max(now - previous, 0), maxGap)
	end
	state.best = math.max(state.best, state.streak)
end

-- Best life so far, including the one still running.
function LeaderboardMath.SurvivalBest(state: Survival): number
	return math.max(state.best, state.streak)
end

-- Formatting (client and the lobby wall) --------------------------------------------------------------------------

-- 1234567 -> "1.234.567" (Indonesian grouping).
function LeaderboardMath.GroupDigits(value: number): string
	local text = tostring(math.floor(math.max(0, value)))
	local out = text
	while true do
		local replaced, count = string.gsub(out, "^(%d+)(%d%d%d)", "%1.%2")
		out = replaced
		if count == 0 then
			break
		end
	end
	return out
end

-- seconds -> "12:05" or "1:02:05"
function LeaderboardMath.FormatSeconds(seconds: number): string
	local total = math.floor(math.max(0, seconds))
	local hours = total // 3600
	local minutes = (total % 3600) // 60
	local secs = total % 60
	if hours > 0 then
		return string.format("%d:%02d:%02d", hours, minutes, secs)
	end
	return string.format("%d:%02d", minutes, secs)
end

function LeaderboardMath.FormatValue(unit: string, value: number): string
	if unit == "seconds" then
		return LeaderboardMath.FormatSeconds(value)
	elseif unit == "xp" then
		return LeaderboardMath.GroupDigits(value) .. " XP"
	elseif unit == "robux" then
		return "R$ " .. LeaderboardMath.GroupDigits(value)
	end
	return LeaderboardMath.GroupDigits(value)
end

return LeaderboardMath
