--!nocheck
-- CosmeticService scenario tests (L7). Runs the REAL service source under Lune with a fake DataStore, fake Players
-- and two simulated servers sharing one backend. Run from the project root:
--   lune run tests/cosmetic_service
-- Mocks: SessionService (state + spectators), ProgressionService (level / achievements, Loaded signal) and
-- RewardService (Granted signal). Covers: load + lock, no overwrite on failed / held / garbled / newer records,
-- lock takeover, Grant (idempotent, receipts), loadout validation ladder (lobby only, ownership, slots,
-- rate limit), rank / achievement entitlements, persistence across servers, emote broadcast rules.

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

local FAST = {
	AutosaveSeconds = 999,
	Retries = 3,
	BackoffSeconds = 0.02,
	FlushTimeoutSeconds = 3,
	LockStaleSeconds = 360,
	LockWaitSeconds = 0.3,
	LockRetrySeconds = 0.05,
	PushDebounceSeconds = 0.02,
	EntitlementDelaySeconds = 0.02,
	EmoteCooldownSeconds = 0.3,
}

-- A server with controllable session / progression mocks.
local function newServer(jobId: string, backend)
	local control = {
		state = "Lobby",
		spectators = {},
		progression = {}, -- userId -> { level, achievements }
		loaded = Harness.signalMock(),
		granted = Harness.signalMock(),
	}
	local server = Harness.newServer(jobId, backend, {
		config = { Cosmetics = FAST },
		mocks = {
			SessionService = {
				GetState = function()
					return control.state
				end,
				IsSpectator = function(player)
					return control.spectators[player.UserId] == true
				end,
			},
			ProgressionService = {
				Loaded = control.loaded,
				Get = function(player)
					return control.progression[player.UserId]
				end,
			},
			RewardService = { Granted = control.granted },
		},
		services = { "CosmeticService" },
	})
	server.control = control
	function server.joinPlayer(userId)
		return server.join(userId, { CharacterAppearanceLoaded = Harness.signalMock() })
	end
	function server.fire(remote, player, ...)
		server.remotes[remote].OnServerEvent:Fire(player, ...)
	end
	function server.results(player)
		local out = {}
		for _, push in server.pushes do
			if push.remote == "LoadoutResult" and push.player == player then
				table.insert(out, push.payload)
			end
		end
		return out
	end
	function server.lastResult(player)
		local all = server.results(player)
		return all[#all]
	end
	function server.lastSnapshot(player)
		for index = #server.pushes, 1, -1 do
			local push = server.pushes[index]
			if push.remote == "CosmeticsUpdated" and push.player == player then
				return push.payload
			end
		end
		return nil
	end
	return server
end

local KEY = "Player_1"
local function ready(server, player)
	return waitFor(function()
		return server.service.IsAvailable(player)
	end)
end

-- 1. New player: defaults, lock, snapshot without receipts ----------------------------------------------------
do
	local backend = newBackend()
	local a = newServer("A", backend)
	local p = a.joinPlayer(1)
	check("new player becomes available", ready(a, p))
	local data = a.service.Get(p)
	check(
		"default loadout",
		data and data.loadout.nametag == "TagSurvivor" and #data.loadout.emotes == 1
	)
	check("load took the lock", backend.data[KEY] ~= nil and backend.data[KEY].lock.serverId == "A")
	local snapshot = a.lastSnapshot(p)
	check("client got an available snapshot", snapshot ~= nil and snapshot.available == true)
	check("snapshot hides receipts", snapshot.cosmetics.receipts == nil)
	check("starter is owned", a.service.Owns(p, "TagSurvivor"))
	check("non-starter is not owned", not a.service.Owns(p, "SkinRaider"))

	-- 2. Grant ---------------------------------------------------------------------------------------------------
	local grantedEvents = {}
	a.service.Granted:Connect(function(_, itemId, source)
		table.insert(grantedEvents, itemId .. ":" .. source)
	end)
	check("grant", a.service.Grant(p, "SkinRaider", "Test") == "Granted")
	check(
		"granted signal",
		waitFor(function()
			return grantedEvents[1] == "SkinRaider:Test"
		end)
	)
	check("owned after grant", a.service.Owns(p, "SkinRaider"))
	check("grant twice", a.service.Grant(p, "SkinRaider", "Test") == "AlreadyOwned")
	check("grant starter", a.service.Grant(p, "TagSurvivor", "Test") == "AlreadyOwned")
	check("grant unknown", a.service.Grant(p, "Nope", "Test") == "UnknownItem")
	check("grant bad types", a.service.Grant(p, 5, "Test") == "Invalid")
	check("grant bad receipt", a.service.Grant(p, "SkinSand", "Shop", "") == "Invalid")
	check("receipt grant", a.service.Grant(p, "SkinSand", "Shop", "r-1") == "Granted")
	check("same receipt again", a.service.Grant(p, "SkinSand", "Shop", "r-1") == "Duplicate")
	check(
		"same receipt, other item: nothing given",
		a.service.Grant(p, "TrailSpark", "Shop", "r-1") == "Duplicate"
			and not a.service.Owns(p, "TrailSpark")
	)
	check(
		"receipt for an owned item is recorded",
		a.service.Grant(p, "SkinRaider", "Shop", "r-2") == "AlreadyOwned"
			and a.service.Get(p).receipts["r-2"] == true
	)
	check("only one Granted event per new item", #grantedEvents == 2)

	-- 3. Loadout ladder -----------------------------------------------------------------------------------------
	a.fire("LoadoutSet", p, "Skin", "SkinApex")
	check(
		"equip not-owned rejected",
		waitFor(function()
			local r = a.lastResult(p)
			return r and r.ok == false and r.reason == "NotOwned"
		end)
	)
	check("loadout unchanged", a.service.Get(p).loadout.skin == nil)
	a.fire("LoadoutSet", p, "Skin", "SkinRaider")
	check(
		"equip owned skin",
		waitFor(function()
			local r = a.lastResult(p)
			return r and r.ok == true and a.service.Get(p).loadout.skin == "SkinRaider"
		end)
	)
	check(
		"snapshot follows the change",
		waitFor(function()
			local s = a.lastSnapshot(p)
			return s and s.cosmetics.loadout.skin == "SkinRaider"
		end)
	)
	a.fire("LoadoutSet", p, "Hat", "SkinRaider")
	check(
		"bad slot",
		waitFor(function()
			local r = a.lastResult(p)
			return r and r.reason == "BadSlot"
		end)
	)
	a.fire("LoadoutSet", p, "Nametag", "SkinRaider")
	check(
		"wrong category",
		waitFor(function()
			local r = a.lastResult(p)
			return r and r.reason == "WrongCategory"
		end)
	)
	a.fire("LoadoutSet", p, "Emote", "EmoteWave")
	check(
		"duplicate emote",
		waitFor(function()
			local r = a.lastResult(p)
			return r and r.reason == "Duplicate"
		end)
	)

	-- lobby only: InSession blocks, a spectator may edit
	a.control.state = "InSession"
	a.fire("LoadoutSet", p, "Skin", nil)
	check(
		"edit during a session is refused",
		waitFor(function()
			local r = a.lastResult(p)
			return r and r.reason == "NotInLobby"
		end)
	)
	check("skin kept", a.service.Get(p).loadout.skin == "SkinRaider")
	a.control.spectators[1] = true
	a.fire("LoadoutSet", p, "Skin", nil)
	check(
		"a spectator waiting in the lobby may edit",
		waitFor(function()
			return a.service.Get(p).loadout.skin == nil
		end)
	)
	a.control.state = "Lobby"
	a.control.spectators[1] = nil

	-- argument types
	local before = #a.results(p)
	a.fire("LoadoutSet", p, 5, "SkinRaider")
	a.fire("LoadoutSet", p, string.rep("x", 40), "SkinRaider")
	task.wait(0.1)
	check("non-string / huge slot is ignored silently", #a.results(p) == before)
	a.fire("LoadoutSet", p, "Skin", {})
	a.fire("LoadoutSet", p, "Skin", string.rep("x", 100))
	a.fire("LoadoutSet", p, "Emote", "EmoteCheer", "one")
	task.wait(0.1)
	check(
		"bad item / index types get a rejection",
		#a.results(p) == before + 3 and a.service.Get(p).loadout.skin == nil
	)

	-- rate limit: 10 per 5 s window, some were used above
	local sent = 0
	for _ = 1, 30 do
		a.fire("LoadoutSet", p, "Effect", nil)
		sent += 1
	end
	task.wait(0.2)
	check("remote is rate limited", #a.results(p) - before - 3 < sent)

	-- 4. Persistence: flush, leave (releases the lock), join on another server -------------------------------------
	local b = newServer("B", backend)
	check("flush ok", a.service.Flush(p) == true)
	a.leave(p)
	check(
		"lock released on leave",
		waitFor(function()
			return backend.data[KEY] and backend.data[KEY].lock == nil
		end)
	)
	local p2 = b.joinPlayer(1)
	check("rejoin on B available", ready(b, p2))
	local again = b.service.Get(p2)
	check(
		"owned items survived",
		again.owned.SkinRaider ~= nil
			and again.owned.SkinSand ~= nil
			and again.receipts["r-1"] == true
	)
	check(
		"receipt still blocks a duplicate on the other server",
		b.service.Grant(p2, "SkinSand", "Shop", "r-1") == "Duplicate"
	)
	check("B holds the lock", backend.data[KEY].lock.serverId == "B")

	-- 5. Lock takeover: A (stale) cannot overwrite B ------------------------------------------------------------------
	local c = newServer("C", backend)
	local p3 = c.joinPlayer(1)
	task.wait(0.6) -- LockWaitSeconds 0.3 passed
	check("a held lock keeps the second server without cosmetics", not c.service.IsAvailable(p3))
	check("nothing written by the blocked server", backend.data[KEY].lock.serverId == "B")
	check(
		"grant refused while unavailable",
		c.service.Grant(p3, "TrailSpark", "Test") == "Unavailable"
	)
	check(
		"snapshot says unavailable",
		c.lastSnapshot(p3) ~= nil and c.lastSnapshot(p3).available == false
	)
	c.fire("LoadoutSet", p3, "Skin", "SkinRaider")
	check(
		"loadout refused while unavailable",
		waitFor(function()
			local r = c.lastResult(p3)
			return r and r.reason == "Unavailable"
		end)
	)
	-- another server takes the lock over (B looked stale to it): B must stop writing and overwrite nothing
	backend.data[KEY].lock = { serverId = "Z", at = os.time() }
	local snapshot = deepClone(backend.data[KEY])
	b.service.Grant(p2, "TrailSpark", "Test")
	check("B's save is refused after losing the lock", b.service.Flush(p2) == false)
	check(
		"record of the new lock holder untouched",
		backend.data[KEY].lock.serverId == "Z"
			and backend.data[KEY].owned.TrailSpark == snapshot.owned.TrailSpark
	)
	check("B stops serving cosmetics", not b.service.IsAvailable(p2))
end

-- 6. Failed loads never overwrite -----------------------------------------------------------------------------
do
	local backend = newBackend()
	backend.data[KEY] = {
		schemaVersion = 1,
		owned = { SkinRaider = 5 },
		loadout = { skin = "SkinRaider", emotes = {} },
		receipts = {},
	}
	local original = deepClone(backend.data[KEY])
	local a = newServer("A", backend)
	backend.failNext = 3
	local p = a.joinPlayer(1)
	task.wait(0.5)
	check("DataStore failure: unavailable", not a.service.IsAvailable(p))
	check(
		"DataStore failure: record untouched",
		Harness.deepClone(backend.data[KEY]).owned.SkinRaider == 5 and backend.data[KEY].lock == nil
	)
	check(
		"DataStore failure: flush writes nothing",
		a.service.Flush(p) == false and backend.writes == 0
	)
	a.leave(p)
	task.wait(0.2)
	check(
		"DataStore failure: still nothing written after leaving",
		backend.writes == 0
			and backend.data[KEY].owned.SkinRaider == 5
			and backend.data[KEY].loadout.skin == "SkinRaider"
	)
	check(
		"original fields intact",
		deepClone(original).loadout.skin == backend.data[KEY].loadout.skin
	)

	-- newer schema
	local b = newServer("B", backend)
	backend.data[KEY] = { schemaVersion = 99, owned = { Future = 1 }, hello = "from the future" }
	local p2 = b.joinPlayer(1)
	task.wait(0.4)
	check("newer schema: unavailable", not b.service.IsAvailable(p2))
	check(
		"newer schema: untouched",
		backend.data[KEY].schemaVersion == 99
			and backend.data[KEY].hello == "from the future"
			and backend.data[KEY].lock == nil
	)
	b.leave(p2)

	-- garbled record
	local c = newServer("C", backend)
	backend.data[KEY] = "garbage"
	local p3 = c.joinPlayer(1)
	task.wait(0.4)
	check(
		"garbled: unavailable and untouched",
		not c.service.IsAvailable(p3) and backend.data[KEY] == "garbage"
	)
end

-- 7. Unknown fields + old loadout cleanup survive a save ---------------------------------------------------------
do
	local backend = newBackend()
	backend.data[KEY] = {
		schemaVersion = 1,
		owned = { SkinRaider = 5, FutureItem = 6 },
		loadout = { skin = "SkinApex", emotes = {} }, -- not owned: dropped on load
		receipts = {},
		newField = { a = 1 },
	}
	local a = newServer("A", backend)
	local p = a.joinPlayer(1)
	check("loads", ready(a, p))
	check("unowned loadout entry dropped", a.service.Get(p).loadout.skin == nil)
	a.service.Grant(p, "TrailSpark", "Shop", "r-9")
	check("flush", a.service.Flush(p))
	check(
		"unknown top-level field kept",
		backend.data[KEY].newField ~= nil and backend.data[KEY].newField.a == 1
	)
	check("unknown item id kept", backend.data[KEY].owned.FutureItem == 6)
	check(
		"new item saved",
		backend.data[KEY].owned.TrailSpark ~= nil and backend.data[KEY].receipts["r-9"] == true
	)
end

-- 8. Entitlements from progression ---------------------------------------------------------------------------------
do
	local backend = newBackend()
	local a = newServer("A", backend)
	a.control.progression[1] = { level = 4, achievements = {} }
	local p = a.joinPlayer(1)
	check("available", ready(a, p))
	task.wait(0.2)
	check("level 4 earns nothing", next(a.service.Get(p).owned) == nil)
	a.control.progression[1] = { level = 20, achievements = { FirstNight = 1, Escapist = 2 } }
	a.control.granted:Fire(p, {}) -- a payment happened
	check(
		"level 20 + achievements are granted",
		waitFor(function()
			local d = a.service.Get(p)
			return d.owned.EmoteCheer
				and d.owned.TagScavenger
				and d.owned.TrailEmber
				and d.owned.TagNightOwl
				and d.owned.TagEscapist
		end)
	)
	check(
		"higher rewards not granted yet",
		not a.service.Owns(p, "SkinRaider") and not a.service.Owns(p, "TagWarden")
	)
	local snapshotBefore = backend.writes
	a.control.granted:Fire(p, {})
	task.wait(0.15)
	check(
		"re-sync is idempotent",
		a.service.Get(p).owned.TrailEmber ~= nil
			and a.service.Flush(p)
			and backend.writes >= snapshotBefore
	)
	a.control.progression[1] = { level = 50, achievements = {} }
	a.control.loaded:Fire(p)
	check(
		"level 50 grants the top rewards",
		waitFor(function()
			return a.service.Owns(p, "SkinApex")
				and a.service.Owns(p, "TrailAurora")
				and a.service.Owns(p, "SkinRaider")
				and a.service.Owns(p, "TagWarden")
		end)
	)
	check(
		"rewards never include shop items",
		not a.service.Owns(p, "SkinSand") and not a.service.Owns(p, "EmoteDance")
	)
	check("granted rewards are valid data", a.service.Get(p).loadout.nametag == "TagSurvivor")
	a.control.progression[1] = nil
	a.control.granted:Fire(p, {})
	task.wait(0.1)
	check("no progression data: nothing breaks", a.service.IsAvailable(p))
end

-- 9. Emotes -----------------------------------------------------------------------------------------------------------
do
	local backend = newBackend()
	local a = newServer("A", backend)
	local p = a.joinPlayer(1)
	check("available", ready(a, p))
	local health = 100
	p.Character = {
		FindFirstChildOfClass = function()
			return { Health = health }
		end,
	}
	a.fire("EmotePlay", p, 1)
	check(
		"emote in the loadout is broadcast",
		waitFor(function()
			local b = a.broadcasts[1]
			return b and b.remote == "EmotePlayed" and b.args[1] == 1 and b.args[2] == "EmoteWave"
		end)
	)
	a.fire("EmotePlay", p, 1)
	task.wait(0.1)
	check("cooldown blocks a second emote", #a.broadcasts == 1)
	task.wait(0.35)
	a.fire("EmotePlay", p, 2)
	a.fire("EmotePlay", p, 0)
	a.fire("EmotePlay", p, "1")
	a.fire("EmotePlay", p, 1.5)
	a.fire("EmotePlay", p, 99)
	task.wait(0.1)
	check("empty slot / bad index / bad type are ignored", #a.broadcasts == 1)
	health = 0
	a.fire("EmotePlay", p, 1)
	task.wait(0.1)
	check("a dead player cannot emote", #a.broadcasts == 1)
	health = 100
	p.Character = nil
	a.fire("EmotePlay", p, 1)
	task.wait(0.1)
	check("no character, no emote", #a.broadcasts == 1)
end

-- 10. BindToClose saves and releases the lock -------------------------------------------------------------------------
do
	local backend = newBackend()
	local a = newServer("A", backend)
	local p = a.joinPlayer(1)
	check("available", ready(a, p))
	a.service.Grant(p, "TrailSpark", "Test")
	a.close()
	check(
		"BindToClose saved the item and released the lock",
		waitFor(function()
			return backend.data[KEY]
				and backend.data[KEY].owned.TrailSpark ~= nil
				and backend.data[KEY].lock == nil
		end)
	)
end

print(`cosmetic_service: {passed} passed, {failed} failed`)
process.exit(if failed > 0 then 1 else 0) -- the services' autosave loops would keep Lune alive
