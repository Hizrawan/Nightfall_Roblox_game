--!nocheck
-- Shared Lune harness for the server-service scenario tests (tests/progression_service.luau,
-- tests/reward_service.luau). It loads the REAL service sources under Lune with a mocked Roblox
-- environment: a fake DataStore backend shared by several simulated servers, fake Players, remotes
-- and `game`. Services you do not want to run for real (SessionService, GroupService...) are
-- passed in as mocks. The fake DataStore mirrors the documented behaviour: UpdateAsync gives the
-- callback a copy and returns nil when the callback cancels; requests can be made to fail.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local task = require("@lune/task")

local Harness = {}

function Harness.deepClone(value)
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for k, v in value do
		out[k] = Harness.deepClone(v)
	end
	return out
end
local deepClone = Harness.deepClone

-- Deep-freezes a table, like GameConfig does at runtime: writing to a tunable now raises instead of
-- silently working in tests while failing in the real game.
function Harness.deepFreeze(value)
	if type(value) == "table" and not table.isfrozen(value) then
		for _, child in value do
			Harness.deepFreeze(child)
		end
		table.freeze(value)
	end
	return value
end

function Harness.waitFor(condition: () -> boolean, timeout: number?): boolean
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
function Harness.newBackend()
	local backend = { data = {}, writes = 0, requests = 0, failNext = 0 }
	local store = {}
	function store:UpdateAsync(key, callback)
		backend.requests += 1
		if backend.beforeUpdate then
			backend.beforeUpdate("default", key)
		end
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
		if backend.afterUpdate then
			backend.afterUpdate("default", key)
		end
		return result
	end
	function store:GetAsync(key)
		return deepClone(backend.data[key])
	end
	backend.store = store

	-- L8: a test that runs several real services (Progression + Cosmetics) sets `backend.separate = true` to get
	-- one fake store per DataStore name, like the real thing: backend.stores[name].data[key]. The failure counters
	-- (failNext) and the request / write counts are shared with the default store.
	backend.stores = {}
	function backend.named(name)
		local existing = backend.stores[name]
		if existing then
			return existing
		end
		local named = { data = {} }
		local namedStore = {}
		function namedStore:UpdateAsync(key, callback)
			backend.requests += 1
			if backend.beforeUpdate then
				backend.beforeUpdate(name, key)
			end
			if backend.failNext > 0 then
				backend.failNext -= 1
				error("simulated DataStore failure")
			end
			local result = callback(deepClone(named.data[key]))
			if result == nil then
				return nil
			end
			named.data[key] = deepClone(result)
			backend.writes += 1
			if backend.afterUpdate then
				backend.afterUpdate(name, key)
			end
			return result
		end
		function namedStore:GetAsync(key)
			return deepClone(named.data[key])
		end
		named.store = namedStore
		backend.stores[name] = named
		return named
	end

	-- L6: fake OrderedDataStores (one bucket per name + scope) and the plain entries store of the team boards.
	-- backend.orderedFail / entriesFail make the next N requests fail; counters help test the request budget.
	backend.ordered = {}
	backend.orderedRequests = 0
	backend.orderedWrites = 0
	backend.orderedFail = 0
	backend.entries = {}
	backend.entriesFail = 0
	backend.budget = 100
	backend.names = {}
	function backend.orderedStore(id)
		local bucket = backend.ordered[id] or {}
		backend.ordered[id] = bucket
		local ordered = {}
		local function request()
			backend.orderedRequests += 1
			if backend.orderedFail > 0 then
				backend.orderedFail -= 1
				error("simulated OrderedDataStore failure")
			end
		end
		function ordered:UpdateAsync(key, callback)
			request()
			local result = callback(bucket[key])
			if result == nil then
				return nil
			end
			assert(
				type(result) == "number" and result == math.floor(result),
				"ordered values must be integers"
			)
			bucket[key] = result
			backend.orderedWrites += 1
			return result
		end
		function ordered:GetAsync(key)
			request()
			return bucket[key]
		end
		function ordered:RemoveAsync(key)
			request()
			bucket[key] = nil
		end
		function ordered:GetSortedAsync(ascending, pageSize, minValue, maxValue)
			request()
			local list = {}
			for key, value in bucket do
				if
					(minValue == nil or value >= minValue)
					and (maxValue == nil or value <= maxValue)
				then
					table.insert(list, { key = key, value = value })
				end
			end
			table.sort(list, function(a, b)
				if a.value ~= b.value then
					if ascending then
						return a.value < b.value
					end
					return a.value > b.value
				end
				return a.key < b.key
			end)
			local page = {}
			for index = 1, math.min(pageSize, #list) do
				page[index] = list[index]
			end
			return {
				GetCurrentPage = function()
					return page
				end,
			}
		end
		return ordered
	end
	local entriesStore = {}
	function entriesStore:GetAsync(key)
		if backend.entriesFail > 0 then
			backend.entriesFail -= 1
			error("simulated entries failure")
		end
		return deepClone(backend.entries[key])
	end
	function entriesStore:SetAsync(key, value)
		if backend.entriesFail > 0 then
			backend.entriesFail -= 1
			error("simulated entries failure")
		end
		backend.entries[key] = deepClone(value)
	end
	backend.entriesStore = entriesStore
	return backend
end

function Harness.signalMock()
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
local signalMock = Harness.signalMock

local sourceCache = {}
local function readSource(path: string): string
	if not sourceCache[path] then
		sourceCache[path] = fs.readFile(path)
	end
	return sourceCache[path]
end

-- options:
--   config   = { Progression = {...}, Rewards = {...} }  overrides on top of the real GameConfig
--   services = { "ProgressionService", ... }             real services to load; Init() then Start(), in order
--   mocks    = { SessionService = {...}, ... }           stand-ins returned for ServerScriptService.Services.<name>
--   gameServices = { MarketplaceService = {...} }        extra stand-ins returned by game:GetService(<name>) (L8)
--   sharedModules = { ShopConfig = {...} }               replaces ReplicatedStorage.Shared.<name> with a table (L8: a shop with product ids)
--   systemModules = { AdminList = {...} }                replaces ServerScriptService.Systems.<name> with a table (L10: a test admin list)
function Harness.newServer(jobId: string, backend, options)
	options = options or {}
	local server =
		{ closeCallbacks = {}, pushes = {}, broadcasts = {}, warnings = {}, services = {} }
	local players = { list = {}, PlayerAdded = signalMock(), PlayerRemoving = signalMock() }
	function players:GetPlayers()
		return players.list
	end
	function players:GetPlayerByUserId(userId)
		for _, player in players.list do
			if player.UserId == userId then
				return player
			end
		end
		return nil
	end

	function players:GetNameFromUserIdAsync(userId)
		local name = backend.names[userId]
		if name == nil then
			error("no such user")
		end
		return name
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
			table.insert(
				server.pushes,
				{ player = player, payload = deepClone(payload), remote = name }
			)
		end
		-- L7: broadcasts are recorded as { remote, args }.
		function remote:FireAllClients(...)
			table.insert(server.broadcasts, { remote = name, args = deepClone({ ... }) })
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

	local function node(path)
		return setmetatable({ __path = path }, {
			__index = function(_, key)
				return node(path .. "." .. key)
			end,
		})
	end
	local function customRequire(target)
		local path = target.__path
		if path == "ReplicatedStorage.Shared.Remotes" then
			return remotesModule
		elseif path == "ReplicatedStorage.Shared.Types" then
			return {} -- types only; nothing exists at runtime
		elseif path == "ReplicatedStorage.Shared.GameConfig" then
			-- L11: ONE config table per simulated server, shared by every module (like the real game), so a service that
			-- changes a tunable at runtime (LiveOpsService) is seen by the others. Tests read it as `server.config`.
			if not server.config then
				local config = deepClone(loadFile("src/shared/GameConfig.luau"))
				for section, values in options.config or {} do
					for key, value in values do
						config[section][key] = value
					end
				end
				Harness.deepFreeze(config) -- the real GameConfig is frozen too
				server.config = config
			end
			return server.config
		end
		local serviceName = string.match(path, "^ServerScriptService%.Services%.(%w+)$")
		if serviceName and options.mocks and options.mocks[serviceName] then
			return options.mocks[serviceName]
		end
		local shared = string.match(path, "^ReplicatedStorage%.Shared%.(.+)$")
		if shared and options.sharedModules and options.sharedModules[shared] then
			return options.sharedModules[shared]
		end
		if shared then
			return loadFile("src/shared/" .. string.gsub(shared, "%.", "/") .. ".luau")
		end
		if serviceName then
			return loadFile("src/server/Services/" .. serviceName .. ".luau")
		end
		local system = string.match(path, "^ServerScriptService%.Systems%.(%w+)$")
		if system and options.systemModules and options.systemModules[system] then
			return options.systemModules[system] -- L10: e.g. a test admin list instead of the real, empty one
		end
		if system then
			return loadFile("src/server/Systems/" .. system .. ".luau")
		end
		error("harness: unmapped require " .. tostring(path))
	end

	local services = {
		DataStoreService = {
			GetDataStore = function(_, name)
				if type(name) == "string" and string.find(name, "^LeaderboardEntries") then
					return backend.entriesStore
				end
				if backend.separate then
					return backend.named(name).store
				end
				return backend.store
			end,
			GetOrderedDataStore = function(_, name, scope)
				return backend.orderedStore(name .. "|" .. (scope or "global"))
			end,
			GetRequestBudgetForRequestType = function()
				return backend.budget
			end,
		},
		CollectionService = {
			GetTagged = function()
				return {}
			end,
			AddTag = function() end,
		},
		LocalizationService = { RobloxLocaleId = "en-us" },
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
	-- L8: extra Roblox services a test wants to control (e.g. MarketplaceService), as options.gameServices.
	for name, value in options.gameServices or {} do
		services[name] = value
	end
	local game = {
		JobId = jobId,
		GetService = function(_, name)
			return services[name]
		end,
		BindToClose = function(_, callback)
			table.insert(server.closeCallbacks, callback)
		end,
	}

	-- A controllable clock for os.time() (tests set server.clock.now; nil = the real time) and a Random
	-- stand-in (Lune has no Random class). Both are only visible to the code under test.
	local clock = { now = options.now } -- options.now: for services that read the time while loading
	server.clock = clock
	local fakeOs = setmetatable({
		time = function(value)
			if value ~= nil then
				return os.time(value)
			end
			return clock.now or os.time()
		end,
	}, { __index = os })
	local randomStandIn = {
		new = function()
			return {
				NextNumber = function()
					return math.random()
				end,
			}
		end,
	}

	-- Server time (workspace:GetServerTimeNow) is set by the tests through server.serverTime.
	server.serverTime = 1000
	local workspaceMock = {
		GetServerTimeNow = function()
			return server.serverTime
		end,
	}
	local enumMock = {
		DataStoreRequestType = { OrderedWrite = "OrderedWrite" },
		ProductPurchaseDecision = {
			PurchaseGranted = "PurchaseGranted",
			NotProcessedYet = "NotProcessedYet",
		},
	}

	env = setmetatable({
		workspace = workspaceMock,
		Enum = enumMock,
		game = game,
		require = customRequire,
		task = task,
		os = fakeOs,
		Random = randomStandIn,
		warn = function(...)
			table.insert(server.warnings, table.concat({ ... }, " "))
		end,
	}, { __index = getfenv(0) })

	for _, name in options.services or {} do
		local service = loadFile("src/server/Services/" .. name .. ".luau")
		server.services[name] = service
		service.Init()
		task.spawn(service.Start)
	end
	task.wait(0.05) -- every Start connected its events

	server.service = server.services[(options.services or {})[1]]
	server.players = players
	function server.join(userId: number, extra)
		local player = { UserId = userId, Name = "P" .. userId, Parent = {} }
		for key, value in extra or {} do
			player[key] = value
		end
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

return Harness
