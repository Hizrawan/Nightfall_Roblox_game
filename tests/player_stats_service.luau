--!nocheck
-- PlayerStatsService scenario tests (M16 save safety). Runs the REAL service source under Lune with a
-- fake DataStore, fake Players and one simulated server. Run from the project root:
--   lune run tests/player_stats_service
-- Covers: additive saves with unknown fields kept, snapshot-before-yield so an Increment during a save
-- is never lost, failed save keeps its delta, an ambiguous commit (writes then errors) is not counted
-- twice, a failed release keeps the entry and a rejoin adopts it, autosave retries the release, and a
-- newer schema record is never overwritten.

local process = require("@lune/process")
local task = require("@lune/task")
local Harness = require("./support/ServiceHarness")

local waitFor = Harness.waitFor
local newBackend = Harness.newBackend

local passed, failed = 0, 0
local function check(name: string, condition: boolean)
	if condition then
		passed += 1
	else
		failed += 1
		print("FAIL: " .. name)
	end
end

local FAST = {
	Enabled = true,
	AutosaveSeconds = 999,
	Retries = 3,
	BackoffSeconds = 0.02,
	FlushTimeoutSeconds = 3,
}
local function statsConfig(extra)
	local out = Harness.deepClone(FAST)
	for key, value in extra or {} do
		out[key] = value
	end
	return out
end

local function newServer(jobId, backend, config)
	return Harness.newServer(jobId, backend, {
		config = { Stats = config or statsConfig() },
		services = { "PlayerStatsService" },
	})
end

local function joined(server, userId)
	local player = server.join(userId)
	waitFor(function()
		return server.service.IsAvailable(player)
	end)
	return player
end

local KEY = "Player_1"

-- 1. Load, additive save, unknown fields kept, migration strips lastWrite from the shown counters.
do
	local backend = newBackend()
	backend.data[KEY] = { schemaVersion = 1, totalDeaths = 4, futureField = "keep" }
	local a = newServer("A", backend)
	local p = joined(a, 1)
	check("loaded existing counter", a.service.GetLifetime(p).totalDeaths == 4)
	a.service.Increment(p, "totalDeaths", 2)
	check("Increment is visible before saving", a.service.GetLifetime(p).totalDeaths == 6)
	check("flush stores the sum", a.service.Flush(p) == true)
	check(
		"stored record has the sum, keeps unknown fields and stamps lastWrite",
		backend.data[KEY].totalDeaths == 6
			and backend.data[KEY].futureField == "keep"
			and type(backend.data[KEY].lastWrite) == "string"
	)
	local shown = a.service.GetLifetime(p)
	check("shown counters stay clean after load", shown.totalDeaths == 6 and shown.lastWrite == nil)

	-- Additive on top of another server's committed data.
	backend.data[KEY].totalDeaths = 10
	a.service.Increment(p, "totalDeaths", 1)
	check(
		"next save adds to what is stored",
		a.service.Flush(p) == true and backend.data[KEY].totalDeaths == 11
	)
end

-- 2. Snapshot-before-yield: an Increment landing during a save stays in the next delta.
do
	local backend = newBackend()
	local a = newServer("A", backend)
	local p = joined(a, 1)
	local hold = { entered = false, open = false }
	backend.beforeUpdate = function(name, key)
		if name == "default" and key == KEY and not hold.entered then
			hold.entered = true
			while not hold.open do
				task.wait(0.02)
			end
		end
	end
	a.service.Increment(p, "totalDeaths", 1)
	local done, result = false, nil
	task.spawn(function()
		result = a.service.Flush(p)
		done = true
	end)
	check(
		"first save reached the store",
		waitFor(function()
			return hold.entered
		end)
	)
	a.service.Increment(p, "totalDeaths", 2) -- lands while the first save waits
	hold.open = true
	check(
		"first save finishes",
		waitFor(function()
			return done
		end)
	)
	check("first save succeeded", result == true and backend.data[KEY].totalDeaths == 1)
	check("the later increment is kept in memory", a.service.GetLifetime(p).totalDeaths == 3)
	backend.beforeUpdate = nil
	check(
		"second flush stores both parts",
		a.service.Flush(p) == true and backend.data[KEY].totalDeaths == 3
	)
end

-- 3. A failed save restores the delta; a retry pays once. An ambiguous commit is not counted twice.
do
	local backend = newBackend()
	local a = newServer("A", backend)
	local p = joined(a, 1)
	a.service.Increment(p, "totalDeaths", 5)
	backend.failNext = 50
	check("failed save reports false", a.service.Flush(p) == false)
	check("stored value unchanged", backend.data[KEY] == nil)
	check("failed save kept its delta", a.service.GetLifetime(p).totalDeaths == 5)
	backend.failNext = 0
	check("retry saves once", a.service.Flush(p) == true and backend.data[KEY].totalDeaths == 5)
	check("in-memory total is still 5", a.service.GetLifetime(p).totalDeaths == 5)

	-- Let the store commit, then raise once: the service thinks the save failed and retries.
	local armed = true
	backend.afterUpdate = function(name, key)
		if name == "default" and key == KEY and armed then
			armed = false
			error("simulated timeout after commit")
		end
	end
	a.service.Increment(p, "totalDeaths", 7)
	check("ambiguous commit surface failure/retry ends saved", a.service.Flush(p) == true)
	backend.afterUpdate = nil
	check(
		"ambiguous commit added 7 exactly once",
		backend.data[KEY].totalDeaths == 12 and a.service.GetLifetime(p).totalDeaths == 12
	)
end

-- 4. Failed release keeps the entry; a same-server rejoin adopts it without reloading.
do
	local backend = newBackend()
	local a = newServer("A", backend)
	local p = joined(a, 1)
	a.service.Increment(p, "totalDeaths", 5)
	local requestsBefore = backend.requests
	backend.failNext = 100
	a.leave(p)
	waitFor(function()
		return backend.requests > requestsBefore
	end)
	task.wait(0.15)
	check("failed release saved nothing", backend.data[KEY] == nil)
	check("failed release keeps the entry", a.service.IsAvailable(p))
	backend.failNext = 0
	local requestsAfterFailure = backend.requests
	local q = joined(a, 1)
	check("rejoin adopted the entry without another load", backend.requests == requestsAfterFailure)
	check("adopted delta is intact", a.service.GetLifetime(q).totalDeaths == 5)
	a.leave(q)
	check(
		"last save stores the adopted delta",
		waitFor(function()
			return backend.data[KEY] ~= nil and backend.data[KEY].totalDeaths == 5
		end)
	)
	check(
		"entry is forgotten after a successful release",
		waitFor(function()
			return not a.service.IsAvailable(q)
		end, 2)
	)
end

-- 5. Autosave retries a failed release even without a rejoin.
do
	local backend = newBackend()
	local a = newServer(
		"A",
		backend,
		statsConfig({
			AutosaveSeconds = 0.15,
			Retries = 1,
			BackoffSeconds = 0.01,
		})
	)
	local p = joined(a, 1)
	a.service.Increment(p, "totalDeaths", 8)
	local requestsBefore = backend.requests
	backend.failNext = 100
	a.leave(p)
	waitFor(function()
		return backend.requests > requestsBefore
	end)
	task.wait(0.1)
	check("failed release kept entry and lock-free delta", a.service.IsAvailable(p))
	backend.failNext = 0
	check(
		"autosave retries and stores the counter",
		waitFor(function()
			return backend.data[KEY] ~= nil and backend.data[KEY].totalDeaths == 8
		end, 3)
	)
	check(
		"entry is dropped after the retried release",
		waitFor(function()
			return not a.service.IsAvailable(p)
		end, 2)
	)
end

-- 6. A newer schema record is never overwritten.
do
	local backend = newBackend()
	backend.data[KEY] = { schemaVersion = 99, totalDeaths = 3 }
	local a = newServer("A", backend)
	local p = joined(a, 1)
	a.service.Increment(p, "totalDeaths", 1)
	check("newer schema: save refused", a.service.Flush(p) == false)
	check(
		"newer schema: record untouched",
		backend.data[KEY].schemaVersion == 99
			and backend.data[KEY].totalDeaths == 3
			and backend.data[KEY].lastWrite == nil
	)
end

print(`player_stats_service: {passed} passed, {failed} failed`)
if failed > 0 then
	process.exit(1)
end
process.exit(0)
