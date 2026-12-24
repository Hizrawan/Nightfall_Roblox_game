--!nocheck
-- ProgressionService scenario tests (L1). Runs the REAL service source under Lune with a fake
-- DataStore, fake Players and two simulated servers sharing one backend. Run from the project root:
--   lune run tests/progression_service
-- It covers the L1 acceptance criteria: no overwrite when the load fails, session lock between
-- servers, PlayerRemoving and BindToClose saves, rejected mutations, unknown fields kept.
-- The fake mirrors the documented DataStore behaviour: UpdateAsync returns nil when the callback
-- cancels, the callback gets a copy, requests can be made to fail.

local process = require("@lune/process")
local task = require("@lune/task")
local Harness = require("./support/ServiceHarness")

local deepClone = Harness.deepClone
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

local function newServer(jobId: string, backend, progression)
	return Harness.newServer(jobId, backend, {
		config = { Progression = progression },
		services = { "ProgressionService" },
	})
end

local FAST = {
	AutosaveSeconds = 999,
	Retries = 3,
	BackoffSeconds = 0.02,
	FlushTimeoutSeconds = 3,
	LockStaleSeconds = 360,
	LockWaitSeconds = 0.3,
	LockRetrySeconds = 0.05,
	PushDebounceSeconds = 0.02,
}
local function overrides(extra)
	local out = deepClone(FAST)
	for key, value in extra or {} do
		out[key] = value
	end
	return out
end

local KEY = "Player_1"

-- 1. New player: loads defaults, takes the lock, pushes the snapshot.
do
	local backend = newBackend()
	local a = newServer("A", backend, overrides())
	local p = a.join(1)
	check(
		"new player becomes available",
		waitFor(function()
			return a.service.IsAvailable(p)
		end)
	)
	local data = a.service.Get(p)
	check(
		"new player starts at level 1 with 0 coins",
		data ~= nil and data.level == 1 and data.coins == 0
	)
	check("load took the lock", backend.data[KEY] ~= nil and backend.data[KEY].lock.serverId == "A")
	check(
		"client got an available snapshot",
		a.lastPayload(p) ~= nil and a.lastPayload(p).available == true
	)
	check("snapshot hides reward ids", a.lastPayload(p).progression.appliedRewardIds == nil)

	-- 2. Mutate, Flush, PlayerRemoving releases the lock.
	check(
		"mutate commits",
		a.service.Mutate(p, function(d)
			d.coins += 100
			d.xp += 40
		end)
	)
	check("Get returns the new value", a.service.Get(p).coins == 100)
	check(
		"mutate does not write by itself",
		backend.data[KEY].coins == nil or backend.data[KEY].coins == 0
	)
	check("flush stores the change", a.service.Flush(p) and backend.data[KEY].coins == 100)
	check(
		"flush keeps the lock",
		backend.data[KEY].lock ~= nil and backend.data[KEY].lock.serverId == "A"
	)
	waitFor(function()
		local payload = a.lastPayload(p)
		return payload.progression.coins == 100
	end)
	check("client snapshot follows the mutation", a.lastPayload(p).progression.coins == 100)

	a.service.Mutate(p, function(d)
		d.coins += 5
	end)
	a.leave(p)
	check(
		"PlayerRemoving saves and releases the lock",
		waitFor(function()
			return backend.data[KEY].lock == nil and backend.data[KEY].coins == 105
		end)
	)
	check(
		"service forgets the player",
		waitFor(function()
			return a.service.Get(p) == nil
		end)
	)

	-- 3. Another server picks the data up after the release.
	local b = newServer("B", backend, overrides())
	local q = b.join(1)
	check(
		"server B loads after the release",
		waitFor(function()
			return b.service.IsAvailable(q)
		end)
	)
	check(
		"server B sees the saved coins",
		b.service.Get(q).coins == 105 and b.service.Get(q).xp == 40
	)
	check("server B holds the lock now", backend.data[KEY].lock.serverId == "B")
end

-- 4. Lock held by a live server: the second server plays without meta and writes nothing.
do
	local backend = newBackend()
	local a = newServer("A", backend, overrides())
	local p = a.join(1)
	waitFor(function()
		return a.service.IsAvailable(p)
	end)
	a.service.Mutate(p, function(d)
		d.coins = 77
	end)
	a.service.Flush(p)
	local b = newServer("B", backend, overrides())
	local q = b.join(1)
	check(
		"held lock: B ends up unavailable",
		waitFor(function()
			local payload = b.lastPayload(q)
			return payload ~= nil and payload.available == false
		end)
	)
	check("held lock: B has no data", b.service.Get(q) == nil)
	check("held lock: B can not mutate", b.service.Mutate(q, function(d)
		d.coins = 999999
	end) == false)
	local writesBefore = backend.writes
	b.service.Flush(q)
	b.leave(q)
	task.wait(0.2)
	check("held lock: B wrote nothing", backend.writes == writesBefore)
	check(
		"held lock: A's data and lock are intact",
		backend.data[KEY].coins == 77 and backend.data[KEY].lock.serverId == "A"
	)
end

-- 5. Stale lock (crashed server) is taken over; a fresh foreign lock is not.
do
	local backend = newBackend()
	backend.data[KEY] = {
		schemaVersion = 1,
		level = 3,
		xp = 10,
		coins = 500,
		lock = { serverId = "DEAD", at = os.time() - 1000 },
	}
	local a = newServer("A", backend, overrides())
	local p = a.join(1)
	check(
		"stale lock is taken over",
		waitFor(function()
			return a.service.IsAvailable(p)
		end)
	)
	check(
		"stale takeover keeps the data",
		a.service.Get(p).coins == 500 and a.service.Get(p).level == 3
	)
	check("stale takeover moves the lock", backend.data[KEY].lock.serverId == "A")

	local backend2 = newBackend()
	backend2.data[KEY] = {
		schemaVersion = 1,
		level = 3,
		coins = 500,
		lock = { serverId = "LIVE", at = os.time() - 30 },
	}
	local b = newServer("B", backend2, overrides())
	local q = b.join(1)
	task.wait(0.6)
	check(
		"fresh foreign lock is respected",
		not b.service.IsAvailable(q) and backend2.data[KEY].lock.serverId == "LIVE"
	)
end

-- 6. Lock lost mid-session (another server took over): stop writing, never overwrite.
do
	local backend = newBackend()
	local a = newServer("A", backend, overrides())
	local p = a.join(1)
	waitFor(function()
		return a.service.IsAvailable(p)
	end)
	a.service.Mutate(p, function(d)
		d.coins = 10
	end)
	-- Simulate another server stealing the lock after this one stalled and wrote its own data.
	backend.data[KEY].lock = { serverId = "B", at = os.time() }
	backend.data[KEY].coins = 4242
	check("flush with a lost lock fails", a.service.Flush(p) == false)
	check(
		"lost lock: the other server's data stays",
		backend.data[KEY].coins == 4242 and backend.data[KEY].lock.serverId == "B"
	)
	check("lost lock: player becomes unavailable", a.service.IsAvailable(p) == false)
	check("lost lock: mutate refuses", a.service.Mutate(p, function(d)
		d.coins = 1
	end) == false)
	a.leave(p)
	task.wait(0.2)
	check(
		"lost lock: leaving does not overwrite",
		backend.data[KEY].coins == 4242 and backend.data[KEY].lock.serverId == "B"
	)
end

-- 7. Load failures never overwrite; the failure is retried at autosave.
do
	local backend = newBackend()
	backend.data[KEY] = { schemaVersion = 1, level = 9, coins = 800 }
	backend.failNext = 3 -- all three attempts fail
	local a = newServer("A", backend, overrides({ AutosaveSeconds = 0.5 }))
	local p = a.join(1)
	check(
		"failed load: unavailable",
		waitFor(function()
			local payload = a.lastPayload(p)
			return payload ~= nil and payload.available == false
		end)
	)
	check("failed load: mutate refuses", a.service.Mutate(p, function(d)
		d.coins = 0
	end) == false)
	check(
		"failed load: stored data untouched",
		backend.data[KEY].coins == 800 and backend.data[KEY].level == 9
	)
	check(
		"autosave retries the load",
		waitFor(function()
			return a.service.IsAvailable(p)
		end, 5)
	)
	check(
		"retried load has the real data",
		a.service.Get(p).coins == 800 and a.service.Get(p).level == 9
	)
	check("retry announces Loaded to the client", a.lastPayload(p).available == true)
end

-- 8. A request that fails once is retried inside the same load.
do
	local backend = newBackend()
	backend.data[KEY] = { schemaVersion = 1, level = 2, coins = 30 }
	backend.failNext = 1
	local a = newServer("A", backend, overrides())
	local p = a.join(1)
	check("one failed request is retried", waitFor(function()
		return a.service.IsAvailable(p)
	end) and a.service.Get(p).coins == 30)
end

-- 9. Garbled and newer-schema records are never touched.
do
	local backend = newBackend()
	backend.data[KEY] = "garbage"
	local a = newServer("A", backend, overrides())
	local p = a.join(1)
	check(
		"garbled record: unavailable",
		waitFor(function()
			local payload = a.lastPayload(p)
			return payload ~= nil and payload.available == false
		end)
	)
	a.leave(p)
	task.wait(0.2)
	check("garbled record: left alone", backend.data[KEY] == "garbage")

	local backend2 = newBackend()
	backend2.data[KEY] = { schemaVersion = 99, coins = 5, brandNew = "x" }
	local b = newServer("B", backend2, overrides())
	local q = b.join(1)
	task.wait(0.4)
	check("newer schema: unavailable", not b.service.IsAvailable(q))
	check(
		"newer schema: left alone",
		backend2.data[KEY].schemaVersion == 99
			and backend2.data[KEY].lock == nil
			and backend2.data[KEY].coins == 5
	)
end

-- 10. Unknown fields survive a save; reward ids are pruned on save.
do
	local backend = newBackend()
	backend.data[KEY] = { schemaVersion = 1, coins = 1, futureFeature = { a = 1 } }
	local a = newServer("A", backend, overrides({ MaxAppliedRewardIds = 3 }))
	local p = a.join(1)
	waitFor(function()
		return a.service.IsAvailable(p)
	end)
	a.service.Mutate(p, function(d)
		for index = 1, 6 do
			d.appliedRewardIds["r" .. index] = 1000 + index
		end
	end)
	a.service.Flush(p)
	check(
		"unknown top-level field survives",
		backend.data[KEY].futureFeature ~= nil and backend.data[KEY].futureFeature.a == 1
	)
	local kept = 0
	for _ in backend.data[KEY].appliedRewardIds do
		kept += 1
	end
	check(
		"reward ids pruned to the cap",
		kept == 3 and backend.data[KEY].appliedRewardIds.r6 == 1006
	)
end

-- 11. Mutate is atomic and validated.
do
	local backend = newBackend()
	local a = newServer("A", backend, overrides())
	local p = a.join(1)
	waitFor(function()
		return a.service.IsAvailable(p)
	end)
	a.service.Mutate(p, function(d)
		d.coins = 50
	end)
	check("negative coins rejected", a.service.Mutate(p, function(d)
		d.coins -= 80
	end) == false)
	check("rejected mutate changed nothing", a.service.Get(p).coins == 50)
	check("throwing mutate rejected", a.service.Mutate(p, function(d)
		d.coins = 1
		error("boom")
	end) == false)
	check("throwing mutate changed nothing", a.service.Get(p).coins == 50)
	check("level 0 rejected", a.service.Mutate(p, function(d)
		d.level = 0
	end) == false)
	check("fractional coins rejected", a.service.Mutate(p, function(d)
		d.coins = 1.5
	end) == false)
	local writesBeforeCancel = backend.writes
	check("returning false cancels a mutate", a.service.Mutate(p, function(d)
		d.coins = 9999
		return false
	end) == false)
	check("cancelled mutate changed nothing", a.service.Get(p).coins == 50)
	a.service.Flush(p)
	task.wait(0.05)
	check("cancelled mutate is not dirty", backend.writes == writesBeforeCancel + 1) -- only the earlier committed change
	local copy = a.service.Get(p)
	copy.coins = 123456
	check("Get returns a copy", a.service.Get(p).coins == 50)
end

-- 12. BindToClose saves and releases every player; PlayerRemoving afterwards is harmless.
do
	local backend = newBackend()
	local a = newServer("A", backend, overrides())
	local p1 = a.join(1)
	local p2 = a.join(2)
	waitFor(function()
		return a.service.IsAvailable(p1) and a.service.IsAvailable(p2)
	end)
	a.service.Mutate(p1, function(d)
		d.coins = 11
	end)
	a.service.Mutate(p2, function(d)
		d.coins = 22
	end)
	a.close()
	check(
		"BindToClose saves both players",
		waitFor(function()
			return backend.data["Player_1"].coins == 11 and backend.data["Player_2"].coins == 22
		end)
	)
	check(
		"BindToClose releases both locks",
		waitFor(function()
			return backend.data["Player_1"].lock == nil and backend.data["Player_2"].lock == nil
		end)
	)
	local writes = backend.writes
	a.leave(p1)
	a.leave(p2)
	task.wait(0.3)
	check("PlayerRemoving after close writes nothing more", backend.writes == writes)
	check("no warnings from the clean shutdown", #a.warnings == 0)
end

-- 13. Autosave renews the lock without changes; rejoining the same server works.
do
	local backend = newBackend()
	local a = newServer("A", backend, overrides({ AutosaveSeconds = 0.4 }))
	local p = a.join(1)
	waitFor(function()
		return a.service.IsAvailable(p)
	end)
	local firstAt = backend.data[KEY].lock.at
	backend.data[KEY].lock.at = firstAt - 100 -- pretend the lock aged
	check(
		"autosave renews the lock",
		waitFor(function()
			return backend.data[KEY].lock.at >= firstAt
		end, 4)
	)
	a.leave(p)
	local q = a.join(1)
	check(
		"rejoin on the same server loads again",
		waitFor(function()
			return a.service.IsAvailable(q)
		end)
	)
	check("rejoin keeps the data", a.service.Get(q).level == 1)
end

-- 14. Save safety: single-flight writer, monotonic revision, late old-visit release rejected,
--     failed release retained / retried / adopted on a same-server rejoin.
do
	local backend = newBackend()
	local a = newServer("A", backend, overrides())
	local p = a.join(1)
	waitFor(function()
		return a.service.IsAvailable(p)
	end)
	check("load stamps revision 1", backend.data[KEY].revision == 1)
	check("load stamps a visit token", type(backend.data[KEY].lock.visit) == "string")

	-- Hold the first save inside UpdateAsync; a second Flush must wait, not start a second writer.
	local hold = { entered = false, open = false, active = 0, maxActive = 0 }
	backend.beforeUpdate = function(name, key)
		if name == "default" and key == KEY then
			hold.active += 1
			if hold.active > hold.maxActive then
				hold.maxActive = hold.active
			end
			if not hold.entered then
				hold.entered = true
				while not hold.open do
					task.wait(0.02)
				end
			end
		end
	end
	backend.afterUpdate = function(name, key)
		if name == "default" and key == KEY then
			hold.active -= 1
		end
	end
	a.service.Mutate(p, function(d)
		d.coins = 10
	end)
	local firstDone, firstResult = false, nil
	task.spawn(function()
		firstResult = a.service.Flush(p)
		firstDone = true
	end)
	check(
		"first save reached the store",
		waitFor(function()
			return hold.entered
		end)
	)
	a.service.Mutate(p, function(d)
		d.coins = 20
	end)
	local secondDone, secondResult = false, nil
	task.spawn(function()
		secondResult = a.service.Flush(p)
		secondDone = true
	end)
	task.wait(0.25)
	check("second save waits while the first is in flight", hold.active == 1 and not secondDone)
	hold.open = true
	check(
		"both saves finish",
		waitFor(function()
			return firstDone and secondDone
		end)
	)
	check("single-flight: never two UpdateAsync at once", hold.maxActive == 1)
	check("the second save stores the newer snapshot", secondResult == true)
	check(
		"the newer snapshot won",
		backend.data[KEY].coins == 20 and backend.data[KEY].revision == 3
	)
	check("first save did not report all stored", firstResult == false)
	check("still available after concurrent saves", a.service.IsAvailable(p))
	a.leave(p)
	waitFor(function()
		return backend.data[KEY].lock == nil
	end)
	backend.beforeUpdate = nil
	backend.afterUpdate = nil
end

-- 15. A late release save from an old visit is rejected after another server took the stale lock.
do
	local backend = newBackend()
	local a = newServer("A", backend, overrides())
	local p = a.join(1)
	waitFor(function()
		return a.service.IsAvailable(p)
	end)
	a.service.Mutate(p, function(d)
		d.coins = 100
	end)
	check("flushed before leave", a.service.Flush(p) and backend.data[KEY].coins == 100)

	local hold = { entered = false, open = false }
	backend.beforeUpdate = function(name, key)
		if name == "default" and key == KEY and not hold.entered then
			hold.entered = true
			while not hold.open do
				task.wait(0.02)
			end
		end
	end
	a.leave(p)
	check(
		"release save is in flight",
		waitFor(function()
			return hold.entered
		end)
	)
	-- Server B sees the stale lock, takes over with its own visit token and writes newer data.
	local b = newServer("B", backend, overrides({ LockStaleSeconds = 0, LockWaitSeconds = 0.1 }))
	local q = b.join(1)
	check(
		"B loads after taking the stale lock",
		waitFor(function()
			return b.service.IsAvailable(q)
		end)
	)
	check("B starts from A's saved data", b.service.Get(q).coins == 100)
	check(
		"B holds the lock with its own visit",
		backend.data[KEY].lock.serverId == "B"
			and backend.data[KEY].lock.visit ~= nil
			and backend.data[KEY].revision == 3
	)
	b.service.Mutate(q, function(d)
		d.coins = 500
	end)
	check("B saves its data", b.service.Flush(q) and backend.data[KEY].coins == 500)

	hold.open = true
	check(
		"A's late release finishes without overwriting B",
		waitFor(function()
			return not a.service.IsAvailable(p)
		end)
	)
	task.wait(0.15)
	check(
		"B's data and lock are untouched by the old visit",
		backend.data[KEY].coins == 500
			and backend.data[KEY].lock ~= nil
			and backend.data[KEY].lock.serverId == "B"
			and backend.data[KEY].revision == 4
	)
	local lostWarned = false
	for _, line in a.warnings do
		if string.find(line, "LockLost", 1, true) then
			lostWarned = true
		end
	end
	check("the rejected release is logged", lostWarned)
	backend.beforeUpdate = nil
	b.leave(q)
	waitFor(function()
		return backend.data[KEY].lock == nil
	end)
end

-- 16. Revision guard: a save with an older revision than the stored record is refused even with the lock.
do
	local backend = newBackend()
	local a = newServer("A", backend, overrides())
	local p = a.join(1)
	waitFor(function()
		return a.service.IsAvailable(p)
	end)
	a.service.Mutate(p, function(d)
		d.coins = 30
	end)
	local hold = { entered = false, open = false }
	backend.beforeUpdate = function(name, key)
		if name == "default" and key == KEY and not hold.entered then
			hold.entered = true
			while not hold.open do
				task.wait(0.02)
			end
		end
	end
	local done, result = false, nil
	task.spawn(function()
		result = a.service.Flush(p)
		done = true
	end)
	waitFor(function()
		return hold.entered
	end)
	-- Pretend a newer snapshot was written while this save was waiting.
	backend.data[KEY].revision = 99
	backend.data[KEY].coins = 777
	hold.open = true
	check(
		"stale save finishes",
		waitFor(function()
			return done
		end)
	)
	check(
		"revision guard refused the older write",
		result == false and backend.data[KEY].coins == 777 and backend.data[KEY].revision == 99
	)
	check("service stops writing after losing the lock", not a.service.IsAvailable(p))
	backend.beforeUpdate = nil
end

-- 17. Failed release keeps the entry and its data; a same-server rejoin adopts it, then releases.
do
	local backend = newBackend()
	local a = newServer("A", backend, overrides())
	local p = a.join(1)
	waitFor(function()
		return a.service.IsAvailable(p)
	end)
	a.service.Mutate(p, function(d)
		d.coins = 55
	end)
	local requestsBefore = backend.requests
	backend.failNext = 100
	a.leave(p)
	check(
		"release attempt hit the failing store",
		waitFor(function()
			return backend.requests > requestsBefore
		end)
	)
	task.wait(0.2) -- let the release retries finish failing
	check(
		"failed release kept the lock",
		backend.data[KEY].lock ~= nil and backend.data[KEY].coins ~= 55
	)
	backend.failNext = 0
	local q = a.join(1)
	check(
		"same-server rejoin adopts the pending entry",
		waitFor(function()
			return a.service.IsAvailable(q)
		end)
	)
	check("adopted data keeps the unsaved change", a.service.Get(q).coins == 55)
	check(
		"adoption issued no extra load write",
		backend.data[KEY].coins ~= 55 and backend.data[KEY].lock.serverId == "A"
	)
	a.leave(q)
	check(
		"adopted entry releases after the last save",
		waitFor(function()
			return backend.data[KEY].lock == nil and backend.data[KEY].coins == 55
		end)
	)
end

-- 18. A failed release is retried by the autosave loop even without a rejoin.
do
	local backend = newBackend()
	local a = newServer(
		"A",
		backend,
		overrides({
			AutosaveSeconds = 0.2,
			Retries = 1,
			BackoffSeconds = 0.01,
			LockWaitSeconds = 0.1,
		})
	)
	local p = a.join(1)
	waitFor(function()
		return a.service.IsAvailable(p)
	end)
	a.service.Mutate(p, function(d)
		d.coins = 66
	end)
	local requestsBefore = backend.requests
	backend.failNext = 100
	a.leave(p)
	waitFor(function()
		return backend.requests > requestsBefore
	end)
	task.wait(0.1)
	check("after failure the entry is still known", a.service.IsAvailable(p))
	backend.failNext = 0
	check(
		"autosave retries the release and saves the data",
		waitFor(function()
			return backend.data[KEY] ~= nil
				and backend.data[KEY].lock == nil
				and backend.data[KEY].coins == 66
		end, 3)
	)
	check(
		"the released entry is forgotten",
		waitFor(function()
			return not a.service.IsAvailable(p)
		end, 2)
	)
end

-- 19. An ambiguous commit (store wrote the record, then the call errored) is reported Saved after retry,
--     without writing a second time or losing write access.
do
	local backend = newBackend()
	local a = newServer("A", backend, overrides())
	local p = a.join(1)
	waitFor(function()
		return a.service.IsAvailable(p)
	end)
	a.service.Mutate(p, function(d)
		d.coins = 40
	end)
	local armed = true
	backend.afterUpdate = function(name, key)
		if name == "default" and key == KEY and armed then
			armed = false
			error("simulated timeout after commit")
		end
	end
	check("ambiguous commit reports saved after retry", a.service.Flush(p) == true)
	backend.afterUpdate = nil
	check(
		"ambiguous commit stored once and bumped the revision once",
		backend.data[KEY].coins == 40
			and backend.data[KEY].revision == 2
			and a.service.IsAvailable(p)
	)
	a.service.Mutate(p, function(d)
		d.coins = 50
	end)
	check(
		"the next save still writes normally",
		a.service.Flush(p) == true
			and backend.data[KEY].coins == 50
			and backend.data[KEY].revision == 3
	)
	a.leave(p)
	waitFor(function()
		return backend.data[KEY].lock == nil
	end)
end

print(`{passed} passed, {failed} failed`)
if failed > 0 then
	process.exit(1)
end
process.exit(0)
