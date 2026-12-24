--!nocheck
-- L12 scenario tests: the REAL ClassService on the REAL ProgressionService and ShopService. Mocks: Session,
-- Inventory, Cosmetic, Telemetry, MarketplaceService. Run: lune run tests/class_service
local process = require("@lune/process")
local task = require("@lune/task")
local Harness = require("./support/ServiceHarness")
local ClassMath = require("../src/shared/ClassMath")
local RealConfig = require("../src/shared/ClassConfig")

local passed, failed = 0, 0
local function check(name, condition)
	if condition then
		passed += 1
	else
		failed += 1
		print("FAIL: " .. name)
	end
end

-- pure rules and the config itself
for classId, def in RealConfig.Classes do
	for level = 1, 3 do
		for stat, value in ClassMath.Modifiers(def.Levels, level, RealConfig.Caps) do
			check(`{classId} {level} {stat} within cap`, value <= RealConfig.Caps[stat])
		end
		for stat in def.Levels[level].Modifiers do
			check(`{classId} {stat} has a cap`, RealConfig.Caps[stat] ~= nil)
		end
	end
end
local forager = RealConfig.Classes.Forager.Levels
check(
	"later level replaces, never adds",
	ClassMath.Modifiers(forager, 3, RealConfig.Caps).GatherYield == 0.20
)
check(
	"over-cap value is clamped",
	ClassMath.Modifiers({ { Modifiers = { GatherYield = 9 } } }, 1, RealConfig.Caps).GatherYield
		== 0.25
)
check(
	"no skipping",
	ClassMath.CheckStep(0, 2, 3) == "BadLevel" and ClassMath.CheckStep(1, 3, 3) == "BadLevel"
)
check("no rebuy", ClassMath.CheckStep(2, 2, 3) == "Owned")
check("next level ok", ClassMath.CheckStep(2, 3, 3) == nil)
check(
	"discount",
	ClassMath.Discount({ Wood = 10 }, 0.2).Wood == 8
		and ClassMath.Discount({ Wood = 1 }, 0.25).Wood == 1
)
for _, full in { 4, 5, 6, 8, 16, 28 } do -- the Wood costs of BuildingConfig
	local one = ClassMath.Discount({ Wood = full }, 0.10).Wood
	check(
		`Builder pays less for {full} wood`,
		one < full and ClassMath.Discount({ Wood = full }, 0.25).Wood <= one
	)
end
check("Builder level 3 beats level 1 on a wall", ClassMath.Discount({ Wood = 6 }, 0.25).Wood == 4)
check("round chance", ClassMath.RoundChance(2.2, 0.1) == 3 and ClassMath.RoundChance(2.2, 0.5) == 2)

local config = Harness.deepClone(RealConfig)
config.Classes.Forager.Levels[1].ProductId = 501
config.Classes.Forager.Levels[2].ProductId = 502

local function newServer(jobId, backend)
	local session = { state = "Lobby", StateChanged = Harness.signalMock() }
	session.GetState = function()
		return session.state
	end
	session.IsSpectator = function()
		return false
	end
	session.GetSessionId = function()
		return "S1"
	end
	local marketplace = { prompts = 0 }
	function marketplace:PromptProductPurchase()
		marketplace.prompts += 1
	end
	local server = Harness.newServer(jobId, backend, {
		config = {
			Progression = {
				AutosaveSeconds = 999,
				BackoffSeconds = 0.02,
				LockWaitSeconds = 0.3,
				LockRetrySeconds = 0.05,
				PushDebounceSeconds = 0.02,
			},
		},
		services = { "ProgressionService", "ShopService", "ClassService" },
		sharedModules = { ClassConfig = config },
		gameServices = { MarketplaceService = marketplace },
		mocks = {
			SessionService = session,
			InventoryService = { SendSnapshot = function() end },
			CosmeticService = {},
			TelemetryService = { Log = function() end },
		},
	})
	server.session = session
	server.marketplace = marketplace
	server.progression = server.services.ProgressionService
	server.class = server.services.ClassService
	function server.setState(state)
		session.state = state
		session.StateChanged:Fire(state)
		task.wait(0.05)
	end
	function server.enter(userId)
		local attributes = {}
		local player = server.join(userId, {
			SetAttribute = function(_, key, value)
				attributes[key] = value
			end,
		})
		player.attributes = attributes
		assert(
			Harness.waitFor(function()
				return server.progression.IsAvailable(player)
			end),
			"load"
		)
		return player
	end
	function server.send(name, player, ...)
		server.remotes[name].OnServerEvent:Fire(player, ...)
		task.wait(0.05)
	end
	function server.give(player, coins, level)
		server.progression.Mutate(player, function(data)
			data.coins = coins
			data.level = level
			return true
		end)
	end
	function server.receipt(player, purchaseId, productId)
		return marketplace.ProcessReceipt({
			PurchaseId = purchaseId,
			ProductId = productId,
			PlayerId = player.UserId,
		})
	end
	function server.data(player)
		return server.progression.Get(player)
	end
	return server
end

local backend = Harness.newBackend()
local server = newServer("A", backend)
local p = server.enter(1)

server.send("ClassSelect", p, "Forager")
check("locked class cannot be selected", server.data(p).activeClass == nil)
server.send("ClassUnlock", p, "Forager", "Coins")
check("first class is free", server.data(p).classes.Forager == 1 and server.data(p).coins == 0)
check("first class becomes active", server.data(p).activeClass == "Forager")
server.send("ClassUnlock", p, "Builder", "Coins")
check("second class costs Coins", server.data(p).classes.Builder == nil)
server.give(p, 5000, 1)
server.send("ClassUpgrade", p, "Forager", 2, "Coins")
check("rank gate on Coins", server.data(p).classes.Forager == 1 and server.data(p).coins == 5000)
local level2Cost = config.Classes.Forager.Levels[2].CoinCost
check(
	"rank gate: receipt is consumed and refunded, not retried forever",
	server.receipt(p, "r-low", 502) == "PurchaseGranted"
		and server.data(p).classes.Forager == 1
		and server.data(p).coins == 5000 + level2Cost
)
check(
	"rank gate: receipt id stored so a replay pays nothing",
	backend.data.Player_1.classReceipts["RB:r-low"] ~= nil
		and server.receipt(p, "r-low", 502) == "PurchaseGranted"
		and server.data(p).coins == 5000 + level2Cost
)
server.give(p, 5000, 30)
server.send("ClassUpgrade", p, "Forager", 3, "Coins")
check(
	"level cannot be skipped",
	server.data(p).classes.Forager == 1 and server.data(p).coins == 5000
)

check("no modifier in the lobby", server.class.GetModifier(p, "GatherYield") == 0)
check("class visible in lobby", p.attributes.LobbyClass == "Forager")
server.setState("Starting")
check("modifier in session", server.class.GetModifier(p, "GatherYield") == 0.10)
check("inactive class gives nothing", server.class.GetModifier(p, "BuildCostReduction") == 0)
check("class hidden in session", p.attributes.LobbyClass == nil)
server.setState("InSession")
server.send("ClassUpgrade", p, "Forager", 2, "Coins")
check("no purchase during a session", server.data(p).classes.Forager == 1)
server.setState("Lobby")
check("modifiers end with the session", server.class.GetModifier(p, "GatherYield") == 0)

check("receipt grants the next level", server.receipt(p, "r1", 502) == "PurchaseGranted")
check(
	"Robux gives the same level",
	server.data(p).classes.Forager == 2 and server.data(p).coins == 5000
)
check("saved before granted", backend.data.Player_1.classes.Forager == 2)
check(
	"replay is harmless",
	server.receipt(p, "r1", 502) == "PurchaseGranted" and server.data(p).classes.Forager == 2
)
local beforeDup = server.data(p).coins
check(
	"duplicate purchase of an owned level is consumed and refunded",
	server.receipt(p, "r1-dup", 502) == "PurchaseGranted"
		and server.data(p).classes.Forager == 2
		and server.data(p).coins == beforeDup + level2Cost
)
check(
	"duplicate purchase replay pays nothing more",
	server.receipt(p, "r1-dup", 502) == "PurchaseGranted"
		and server.data(p).coins == beforeDup + level2Cost
)
server.send("ClassUpgrade", p, "Forager", 2, "Coins")
check("Coins cannot rebuy a Robux level", server.data(p).coins == 5000 + level2Cost)
server.send("ClassUpgrade", p, "Forager", 3, "Coins")
check(
	"Coins upgrade",
	server.data(p).classes.Forager == 3 and server.data(p).coins == 5000 + level2Cost - 2000
)

server.leave(p)
task.wait(0.2)
local other = newServer("B", backend)
local again = other.enter(1)
check(
	"classes persist across rejoin",
	other.data(again).classes.Forager == 3 and other.data(again).activeClass == "Forager"
)
check(
	"replay on another server",
	other.receipt(again, "r1", 502) == "PurchaseGranted" and other.data(again).classes.Forager == 3
)

local q = other.enter(2)
backend.failNext = 10
check("failed save is not granted", other.receipt(q, "r2", 501) == "NotProcessedYet")
backend.failNext = 0
check("retry saves and grants", other.receipt(q, "r2", 501) == "PurchaseGranted")
check("granted once", backend.data.Player_2.classes.Forager == 1)

do
	-- A receipt that can not be applied because the previous level is missing is refunded too.
	local skip = other.enter(3)
	other.give(skip, 0, 30)
	check(
		"skipped previous level is refunded, class unchanged",
		other.receipt(skip, "r-skip", 502) == "PurchaseGranted"
			and other.data(skip).classes.Forager == nil
			and other.data(skip).coins == level2Cost
			and other.data(skip).classReceipts["RB:r-skip"] ~= nil
	)
	check(
		"skipped level replay pays nothing more",
		other.receipt(skip, "r-skip", 502) == "PurchaseGranted"
			and other.data(skip).coins == level2Cost
	)

	-- A failed save during a refund: NotProcessedYet, retry saves and pays exactly once.
	local retry = other.enter(4)
	backend.failNext = 10
	check(
		"saved refund failure answers NotProcessedYet",
		other.receipt(retry, "r-refund-retry", 502) == "NotProcessedYet"
	)
	backend.failNext = 0
	check(
		"refund retry is PurchaseGranted",
		other.receipt(retry, "r-refund-retry", 502) == "PurchaseGranted"
	)
	check(
		"refund retry paid and saved exactly once",
		other.data(retry).classes.Forager == nil
			and other.data(retry).coins == level2Cost
			and backend.data.Player_4.coins == level2Cost
			and backend.data.Player_4.classReceipts["RB:r-refund-retry"] ~= nil
	)
	check(
		"refund retry replay pays nothing more",
		other.receipt(retry, "r-refund-retry", 502) == "PurchaseGranted"
			and other.data(retry).coins == level2Cost
	)
end

-- Match server: the session starts while the lobby server still holds the player's data.
do
	local shared = Harness.newBackend()
	local lobby = newServer("lobby", shared)
	local mover = lobby.enter(7)
	lobby.progression.Mutate(mover, function(data)
		data.classes = { Forager = 2, Builder = 1 }
		data.activeClass = "Forager"
		return true
	end)
	local match = newServer("match", shared)
	local arriving = match.join(7, { SetAttribute = function() end })
	match.setState("Starting")
	check("not loaded yet: no class", match.class.GetModifier(arriving, "GatherYield") == 0)
	lobby.leave(mover)
	check(
		"class is locked when the data arrives",
		Harness.waitFor(function()
			return match.class.GetModifier(arriving, "BagSlots") == 2
		end)
	)
	match.setState("InSession")
	check("still locked in the session", match.class.GetModifier(arriving, "GatherYield") == 0.10)

	match.leave(arriving)
	task.wait(0.1)
	shared.data.Player_7.activeClass = "Builder"
	local back = match.enter(7)
	task.wait(0.05)
	check(
		"a rejoin keeps the class of the start",
		match.class.GetModifier(back, "BagSlots") == 2
			and match.class.GetModifier(back, "BuildCostReduction") == 0
	)

	shared.data.Player_8 = Harness.deepClone(shared.data.Player_7)
	shared.data.Player_8.lock = nil
	local late = match.enter(8)
	task.wait(0.05)
	check("late player gets a class", match.class.GetModifier(late, "BuildCostReduction") == 0.10)

	match.setState("Lobby")
	check("late class ends too", match.class.GetModifier(late, "BuildCostReduction") == 0)
	match.progression.Mutate(late, function(data)
		data.activeClass = "Forager"
		return true
	end)
	match.setState("Starting")
	check("next session locks again", match.class.GetModifier(late, "BagSlots") == 2)
end

print(`class_service: {passed} passed, {failed} failed`)
process.exit(if failed == 0 then 0 else 1)
