--!strict
-- LiveOpsMath (L11): pure helpers, no Roblox APIs (Lune can test them). Event windows in WIB, multipliers,
-- sanitising a remote config, and the small metric helpers used by AnalyticsService.
-- Every function treats its input as untrusted: a remote config comes from a DataStore anybody with
-- Creator Hub access can edit, so a typo must never crash a server or hand out absurd rewards.

export type Event = {
	Id: string,
	Kind: string,
	Multiplier: number,
	Sources: { string },
	Window: {
		Weekdays: { number }?,
		Start: { number }?,
		End: { number }?,
	},
}

export type Tunable = { Min: number, Max: number, Integer: boolean }

export type Rules = {
	Kinds: { [string]: string }, -- event kind -> "Xp" | "Coins"
	MultiplierSources: { [string]: boolean },
	Tunables: { [string]: Tunable },
	MaxMultiplier: number,
	MaxEvents: number,
}

local WIB_OFFSET = 7 * 3600
local DAY = 86400

local LiveOpsMath = {}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

-- Days since 1970-01-01 for a civil date (proleptic Gregorian, Howard Hinnant's algorithm).
local function daysFromCivil(y: number, m: number, d: number): number
	y -= if m <= 2 then 1 else 0
	local era = math.floor(y / 400)
	local yoe = y - era * 400
	local mp = (m + 9) % 12
	local doy = math.floor((153 * mp + 2) / 5) + d - 1
	local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
	return era * 146097 + doe - 719468
end

-- {y, m, d, h, mi} in WIB -> UTC epoch seconds. nil for a malformed or impossible date.
function LiveOpsMath.WibToEpoch(parts: any): number?
	if type(parts) ~= "table" then
		return nil
	end
	local p: any = parts
	local limits = { { 2000, 2100 }, { 1, 12 }, { 1, 31 }, { 0, 23 }, { 0, 59 } }
	for index, limit in limits do
		local value = p[index]
		if
			not isFinite(value)
			or value ~= math.floor(value)
			or value < limit[1]
			or value > limit[2]
		then
			return nil
		end
	end
	local monthDays = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }
	local y = p[1]
	if y % 4 == 0 and (y % 100 ~= 0 or y % 400 == 0) then
		monthDays[2] = 29
	end
	if p[3] > monthDays[p[2]] then
		return nil
	end
	return daysFromCivil(y, p[2], p[3]) * DAY + p[4] * 3600 + p[5] * 60 - WIB_OFFSET
end

-- WIB day number since the epoch (changes at 00:00 WIB).
function LiveOpsMath.WibDay(now: number): number
	return math.floor((now + WIB_OFFSET) / DAY)
end

-- 1 = Monday ... 7 = Sunday, in WIB. 1970-01-01 was a Thursday.
function LiveOpsMath.WibWeekday(now: number): number
	return (LiveOpsMath.WibDay(now) + 3) % 7 + 1
end

-- Returns a list of problems (empty = valid). `knownIds` is optional: events from the remote config may not reuse an id.
function LiveOpsMath.ValidateEvent(event: any, rules: Rules): { string }
	local problems: { string } = {}
	if type(event) ~= "table" then
		return { "not a table" }
	end
	local e: any = event
	if type(e.Id) ~= "string" or #e.Id == 0 or #e.Id > 64 then
		table.insert(problems, "bad Id")
	end
	if type(e.Kind) ~= "string" or rules.Kinds[e.Kind] == nil then
		table.insert(problems, "unknown Kind")
	end
	if not isFinite(e.Multiplier) or e.Multiplier < 1 or e.Multiplier > rules.MaxMultiplier then
		table.insert(problems, "Multiplier out of range")
	end
	if type(e.Sources) ~= "table" or #e.Sources == 0 then
		table.insert(problems, "no Sources")
	else
		for _, source in e.Sources do
			if type(source) ~= "string" or not rules.MultiplierSources[source] then
				table.insert(problems, "source not allowed: " .. tostring(source))
			end
		end
	end
	local window = e.Window
	if type(window) ~= "table" then
		table.insert(problems, "no Window")
	elseif window.Weekdays ~= nil then
		if type(window.Weekdays) ~= "table" or #window.Weekdays == 0 then
			table.insert(problems, "bad Weekdays")
		else
			for _, day in window.Weekdays do
				if not isFinite(day) or day ~= math.floor(day) or day < 1 or day > 7 then
					table.insert(problems, "bad weekday")
					break
				end
			end
		end
	else
		local startAt = LiveOpsMath.WibToEpoch(window.Start)
		local endAt = LiveOpsMath.WibToEpoch(window.End)
		if not startAt or not endAt then
			table.insert(problems, "bad Start/End")
		elseif endAt <= startAt then
			table.insert(problems, "End before Start")
		end
	end
	return problems
end

function LiveOpsMath.IsActive(event: Event, now: number): boolean
	local window = event.Window
	if window.Weekdays then
		local today = LiveOpsMath.WibWeekday(now)
		for _, day in window.Weekdays do
			if day == today then
				return true
			end
		end
		return false
	end
	local startAt = LiveOpsMath.WibToEpoch(window.Start)
	local endAt = LiveOpsMath.WibToEpoch(window.End)
	return startAt ~= nil and endAt ~= nil and now >= startAt and now < endAt
end

-- The multiplier for one reward source: the LARGEST active matching event (events never stack, so two
-- overlapping events cannot multiply into something nobody designed), clamped to MaxMultiplier. 1 when none.
function LiveOpsMath.Multiplier(
	events: { Event },
	resource: string, -- "Xp" | "Coins"
	source: string,
	now: number,
	rules: Rules
): number
	local best = 1
	for _, event in events do
		if rules.Kinds[event.Kind] == resource and event.Multiplier > best then
			if LiveOpsMath.IsActive(event, now) and table.find(event.Sources, source) then
				best = event.Multiplier
			end
		end
	end
	return math.min(best, rules.MaxMultiplier)
end

-- Scales an amount; never below the original, never fractional.
function LiveOpsMath.Scale(amount: number, multiplier: number): number
	if amount <= 0 or multiplier <= 1 then
		return amount
	end
	return math.floor(amount * multiplier)
end

export type Sanitized = {
	overrides: { [string]: number },
	events: { Event },
	rejected: { string },
}

-- Turns whatever was stored as the remote config into a safe table. Unknown tunables, out-of-range
-- numbers and invalid / duplicate events are dropped and listed in `rejected`; the rest still applies.
-- `builtinIds` are the ids of the built-in schedule (a remote event may not replace one).
function LiveOpsMath.Sanitize(raw: any, rules: Rules, builtinIds: { [string]: boolean }): Sanitized
	local out: Sanitized = { overrides = {}, events = {}, rejected = {} }
	if type(raw) ~= "table" then
		return out
	end
	local source: any = raw
	if type(source.overrides) == "table" then
		for path, value in source.overrides do
			local tunable = if type(path) == "string" then rules.Tunables[path] else nil
			if not tunable then
				table.insert(out.rejected, "override " .. tostring(path) .. ": not tunable")
			elseif not isFinite(value) or value < tunable.Min or value > tunable.Max then
				table.insert(out.rejected, "override " .. path .. ": out of range")
			elseif tunable.Integer and value ~= math.floor(value) then
				table.insert(out.rejected, "override " .. path .. ": not an integer")
			else
				out.overrides[path] = value
			end
		end
	end
	if type(source.events) == "table" then
		local seen: { [string]: boolean } = {}
		for index, event in source.events do
			if #out.events >= rules.MaxEvents then
				table.insert(out.rejected, "events: more than " .. rules.MaxEvents)
				break
			end
			local problems = LiveOpsMath.ValidateEvent(event, rules)
			local id = if type(event) == "table" and type(event.Id) == "string"
				then event.Id
				else "#" .. tostring(index)
			if #problems > 0 then
				table.insert(out.rejected, "event " .. id .. ": " .. problems[1])
			elseif builtinIds[id] or seen[id] then
				table.insert(out.rejected, "event " .. id .. ": duplicate id")
			else
				seen[id] = true
				table.insert(out.events, event :: Event)
			end
		end
	end
	return out
end

-- ----- metrics (AnalyticsService) -----

-- Days between the first visit and `now` on the WIB calendar (0 = the same day). nil when firstSeenAt is unknown.
function LiveOpsMath.DayIndex(firstSeenAt: number, now: number): number?
	if not isFinite(firstSeenAt) or firstSeenAt <= 0 or now < firstSeenAt then
		return nil
	end
	return LiveOpsMath.WibDay(now) - LiveOpsMath.WibDay(firstSeenAt)
end

-- Label for a retention log line: "d1" / "d7" exactly on those days after the first visit, "new" on day 0, else "other".
function LiveOpsMath.RetentionLabel(dayIndex: number?): string
	if dayIndex == nil then
		return "unknown"
	elseif dayIndex == 0 then
		return "new"
	elseif dayIndex == 1 then
		return "d1"
	elseif dayIndex == 7 then
		return "d7"
	end
	return "other"
end

-- Bucket name of a level for the distribution snapshot, e.g. edges {5, 10, 20} -> "1-4", "5-9", "10-19", "20+".
function LiveOpsMath.LevelBucket(level: number, edges: { number }): string
	local low = 1
	for _, edge in edges do
		if level < edge then
			return `{low}-{edge - 1}`
		end
		low = edge
	end
	return `{low}+`
end

-- Adds `amount` to `map[key]` (the tally AnalyticsService flushes).
function LiveOpsMath.Tally(map: { [string]: number }, key: string, amount: number)
	map[key] = (map[key] or 0) + amount
end

return LiveOpsMath
