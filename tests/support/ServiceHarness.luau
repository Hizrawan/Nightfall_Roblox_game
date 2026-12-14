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
function Harness.newServer(jobId: string, backend, options)
	options = options or {}
	local server = { closeCallbacks = {}, pushes = {}, warnings = {}, services = {} }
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
			local config = deepClone(loadFile("src/shared/GameConfig.luau"))
			for section, values in options.config or {} do
				for key, value in values do
					config[section][key] = value
				end
			end
			return config
		end
		local serviceName = string.match(path, "^ServerScriptService%.Services%.(%w+)$")
		if serviceName and options.mocks and options.mocks[serviceName] then
			return options.mocks[serviceName]
		end
		local shared = string.match(path, "^ReplicatedStorage%.Shared%.(.+)$")
		if shared then
			return loadFile("src/shared/" .. string.gsub(shared, "%.", "/") .. ".luau")
		end
		if serviceName then
			return loadFile("src/server/Services/" .. serviceName .. ".luau")
		end
		local system = string.match(path, "^ServerScriptService%.Systems%.(%w+)$")
		if system then
			return loadFile("src/server/Systems/" .. system .. ".luau")
		end
		error("harness: unmapped require " .. tostring(path))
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

	-- A controllable clock for os.time() (tests set server.clock.now; nil = the real time) and a Random
	-- stand-in (Lune has no Random class). Both are only visible to the code under test.
	local clock = { now = nil }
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

	env = setmetatable({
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
