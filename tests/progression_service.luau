--!nocheck
-- ProgressionService scenario tests (L1). Runs the REAL service source under Lune with a fake
-- DataStore, fake Players and two simulated servers sharing one backend. Run from the project root:
--   lune run tests/progression_service
-- It covers the L1 acceptance criteria: no overwrite when the load fails, session lock between
-- servers, PlayerRemoving and BindToClose saves, rejected mutations, unknown fields kept.
-- The fake mirrors the documented DataStore behaviour: UpdateAsync returns nil when the callback
-- cancels, the callback gets a copy, requests can be made to fail.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local task = require("@lune/task")

local passed, failed = 0, 0
local function check(name: string, condition: boolean)
	if condition then
		passed += 1
	else
		failed += 1
		print("FAIL: " .. name)
	end
end

local function deepClone(value)
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for k, v in value do
		out[k] = deepClone(v)
	end
	return out
end

local function waitFor(condition: () -> boolean, timeout: number?): boolean
	local deadline = os.clock() + (timeout or 3)
	while os.clock() < deadline do
		if condition() then
			return true
		end
		task.wait(0.02)
	end
	return condition()
end

-- Fake DataStore backend shared by every simulated server.
local function newBackend()
	local backend = { data = {}, writes = 0, requests = 0, failNext = 0, warnings = {} }
	local store = {}
	function store:UpdateAsync(key, callback)
		backend.requests += 1
		if backend.failNext > 0 then
			backend.failNext -= 1
			error("simulated DataStore failure")
		end
		local result = callback(deepClone(backend.data[key]))
		if result == nil then
			return nil
		end
		backend.data[key] = deepClone(result)
		backend.writes += 1
		return result
	end
	function store:GetAsync(key)
		return deepClone(backend.data[key])
	end
	backend.store = store
	return backend
end

local function signalMock()
	local handlers = {}
	local signal = { handlers = handlers }
	function signal:Connect(handler)
		table.insert(handlers, handler)
		return { Disconnect = function() end }
	end
	function signal:Fire(...)
		for _, handler in handlers do
			task.spawn(handler, ...)
		end
	end
	return signal
end

local sourceCache = {}
local function readSource(path: string): string
	if not sourceCache[path] then
		sourceCache[path] = fs.readFile(path)
	end
	return sourceCache[path]
end

-- One simulated game server: its own module instances, `game`, Players and remotes.
local function newServer(jobId: string, backend, progressionOverrides)
	local server = { closeCallbacks = {}, pushes = {}, warnings = {}, requestHandlers = {} }
	local players = { list = {}, PlayerAdded = signalMock(), PlayerRemoving = signalMock() }
	function players:GetPlayers()
		return players.list
	end

	local env
	local modules = {}
	local function loadFile(path: string)
		if modules[path] == nil then
			local chunk = luau.load(readSource(path), { debugName = path, environment = env })
			modules[path] = chunk()
		end
		return modules[path]
	end

	local function remoteMock(name)
		local remote = { name = name, OnServerEvent = signalMock() }
		function remote:FireClient(player, payload)
			table.insert(server.pushes, { player = player, payload = deepClone(payload) })
		end
		function remote:FireServer() end
		return remote
	end
	local remotes = {}
	local remotesModule = {
		get = function(name)
			remotes[name] = remotes[name] or remoteMock(name)
			return remotes[name]
		end,
	}
	server.remotes = remotes

	local paths = {
		["ReplicatedStorage.Shared.ProgressionData"] = "src/shared/ProgressionData.luau",
		["ReplicatedStorage.Shared.Util.Signal"] = "src/shared/Util/Signal.luau",
		["ServerScriptService.Systems.RateLimiter"] = "src/server/Systems/RateLimiter.luau",
	}
	local function node(path)
		return setmetatable({ __path = path }, {
			__index = function(self, key)
				return node(path .. "." .. key)
			end,
		})
	end
	local function customRequire(target)
		local path = target.__path
		if path == "ReplicatedStorage.Shared.Remotes" then
			return remotesModule
		elseif path == "ReplicatedStorage.Shared.GameConfig" then
			local config = deepClone(loadFile("src/shared/GameConfig.luau"))
			for key, value in progressionOverrides do
				config.Progression[key] = value
			end
			return config
		end
		local file = paths[path]
		assert(file, "harness: unmapped require " .. tostring(path))
		return loadFile(file)
	end

	local services = {
		DataStoreService = {
			GetDataStore = function()
				return backend.store
			end,
		},
		HttpService = {
			GenerateGUID = function()
				return "guid-" .. jobId
			end,
		},
		Players = players,
		ReplicatedStorage = node("ReplicatedStorage"),
		ServerScriptService = node("ServerScriptService"),
		RunService = {
			IsStudio = function()
				return false
			end,
		},
	}
	local game = {
		JobId = jobId,
		GetService = function(_, name)
			return services[name]
		end,
		BindToClose = function(_, callback)
			table.insert(server.closeCallbacks, callback)
		end,
	}

	env = setmetatable({
		game = game,
		require = customRequire,
		task = task,
		warn = function(...)
			table.insert(server.warnings, table.concat({ ... }, " "))
		end,
	}, { __index = getfenv(0) })

	local service = loadFile("src/server/Services/ProgressionService.luau")
	service.Init()
	task.spawn(service.Start)
	task.wait(0.05) -- Start connected its events

	server.service = service
	server.players = players
	function server.join(userId: number)
		local player = { UserId = userId, Name = "P" .. userId, Parent = {} }
		table.insert(players.list, player)
		players.PlayerAdded:Fire(player)
		return player
	end
	function server.leave(player)
		player.Parent = nil
		for index, other in players.list do
			if other == player then
				table.remove(players.list, index)
				break
			end
		end
		players.PlayerRemoving:Fire(player)
	end
	function server.lastPayload(player)
		for index = #server.pushes, 1, -1 do
			if server.pushes[index].player == player then
				return server.pushes[index].payload
			end
		end
		return nil
	end
	function server.close()
		for _, callback in server.closeCallbacks do
			task.spawn(callback)
		end
	end
	return server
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

print(`{passed} passed, {failed} failed`)
if failed > 0 then
	process.exit(1)
end
process.exit(0)
