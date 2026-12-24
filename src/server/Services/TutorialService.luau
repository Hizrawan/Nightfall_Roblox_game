--!strict
-- TutorialService (L9, GDD Phase 2 Bab 10): the beginner guide. LISTENS to core services (they never call it),
-- counts the steps of TutorialConfig per player and, when every step is done, pays the finishing reward ONCE.
--
-- What it is: a checklist that runs inside the player's real sessions (gather, craft, claim a base, build, first night
-- or first monster kill). It is NOT a separate practice server: SessionService owns exactly one session per server, so a
-- private no-PvP session would need a reserved server and a data-lock hand-off (see docs/L9_STUDIO_TEST.md, "Design note").
--
-- Rules (do not weaken):
--   * SERVER-SIDE PROGRESS. Steps advance only from core signals while `SessionService.IsInSession()`. The only remotes are
--     RequestTutorial, TutorialSkip and TutorialReplay, all without arguments; nothing the client sends can advance a step or pay.
--   * ONE REWARD PER ACCOUNT. Finishing pays `Tutorial.RewardCoins` through RewardService (id `Tutorial:done`, idempotent) and
--     grants `CosmeticConfig.TutorialRewards` through CosmeticService (receipt id `Tutorial:<itemId>`, idempotent), and only
--     THEN saves `tutorialDone = true`. Any failure leaves the guide unfinished and is retried, so a data hiccup can neither
--     lose the reward nor pay it twice. Skipping saves `tutorialDone = true` and pays nothing (GDD 10: "dapat dilewati").
--   * No tutorialDone => no skip-then-finish farming: once `tutorialDone` is true the paid guide never starts again.
--   * Replay (remote TutorialReplay, no arguments) runs the steps again as PRACTICE: it never pays, saves or fires Completed.
--   * Progress is kept in server memory for the visit (not in the DataStore: GDD 15.3 stores only `tutorialDone`); leaving the
--     server drops it.
-- Remotes: RequestTutorial / TutorialSkip (C->S, no arguments), TutorialUpdated (S->C, TutorialMath.Payload).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local CosmeticConfig = require(ReplicatedStorage.Shared.CosmeticConfig)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local MonsterConfig = require(ReplicatedStorage.Shared.MonsterConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local TutorialConfig = require(ReplicatedStorage.Shared.TutorialConfig)
local TutorialMath = require(ReplicatedStorage.Shared.TutorialMath)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local Services = ServerScriptService.Services
local LiveOpsService = require(Services.LiveOpsService)
local BuildingService = require(Services.BuildingService)
local CosmeticService = require(Services.CosmeticService)
local CraftingService = require(Services.CraftingService)
local MonsterService = require(Services.MonsterService)
local NightRecordService = require(Services.NightRecordService)
local ProgressionService = require(Services.ProgressionService)
local ResourceService = require(Services.ResourceService)
local RewardService = require(Services.RewardService)
local SessionService = require(Services.SessionService)
local TelemetryService = require(Services.TelemetryService)

export type Payload = TutorialMath.Payload

type Entry = {
	state: TutorialMath.State,
	run: TutorialMath.Run,
	startedAt: number,
	completing: boolean, -- a payment / save is running (it yields): blocks a second completion and a skip
	attempts: number, -- failed completions so far
	practice: boolean, -- a replay: nothing is paid or saved
}

local CONFIG = GameConfig.Tutorial
local STEPS = TutorialConfig.Steps

local TutorialService = {}

local updatedRemote: RemoteEvent
local requestRemote: RemoteEvent
local skipRemote: RemoteEvent
local requestLimiter = RateLimiter.new(CONFIG.RequestRateLimit.Max, CONFIG.RequestRateLimit.Window)
local skipLimiter = RateLimiter.new(CONFIG.SkipRateLimit.Max, CONFIG.SkipRateLimit.Window)

local entries: { [number]: Entry } = {}

-- Fires (player: Player, how: "Finished" | "Skipped") after tutorialDone was set to true.
TutorialService.Completed = Signal.new()

local function push(player: Player, entry: Entry?)
	if player.Parent == nil then
		return
	end
	local firstTime = false
	local payload: TutorialMath.Payload
	if entry then
		if entry.state == "Active" then
			-- Derived presentation flag, not a new stored field: brand-new / first WIB day = first-time copy.
			local data = ProgressionService.Get(player)
			firstTime = data ~= nil and TutorialMath.IsFirstTime(data.firstSeenAt, os.time())
		end
		payload = TutorialMath.Snapshot(entry.run, STEPS, entry.state, firstTime)
		payload.practice = entry.practice
	else
		payload = TutorialMath.Snapshot(nil, STEPS, "Unavailable", false)
	end
	updatedRemote:FireClient(player, payload)
end

local function isPaid(status: string): boolean
	return status == "Granted" or status == "Duplicate"
end

local function isOwned(status: string): boolean
	return status == "Granted" or status == "AlreadyOwned" or status == "Duplicate"
end

-- Creates the entry from the saved flag. Needs the player's progression data; false while it is not loaded.
local function begin(player: Player): Entry?
	local existing = entries[player.UserId]
	if existing then
		return existing
	end
	local data = ProgressionService.Get(player)
	if not data then
		return nil
	end
	local state: TutorialMath.State = "Active"
	if data.tutorialDone then
		state = "Done"
	elseif not CONFIG.Enabled then
		state = "Disabled"
	end
	local entry: Entry = {
		state = state,
		run = TutorialMath.NewRun(),
		startedAt = os.time(),
		completing = false,
		attempts = 0,
		practice = false,
	}
	entries[player.UserId] = entry
	push(player, entry)
	return entry
end

-- Pays and saves the finish. Returns true only when everything is stored; every step is idempotent, so a retry after a
-- partial failure never pays twice.
local function payAndSave(player: Player): boolean
	local rewardCoins = LiveOpsService.GetTunable("Tutorial.RewardCoins", CONFIG.RewardCoins)
	if rewardCoins > 0 then
		local paid = RewardService.Grant(player, {
			rewardId = CONFIG.RewardId,
			source = CONFIG.RewardSource,
			coins = rewardCoins,
		})
		if not isPaid(paid.status) then
			return false
		end
	end
	for _, itemId in CosmeticConfig.TutorialRewards do
		local status = CosmeticService.Grant(player, itemId, "Tutorial", `Tutorial:{itemId}`)
		if not isOwned(status) then
			return false
		end
	end
	-- the flag last: if anything above failed the guide stays unfinished and tries again
	ProgressionService.Mutate(player, function(data)
		if data.tutorialDone then
			return false
		end
		data.tutorialDone = true
		return true
	end)
	local after = ProgressionService.Get(player)
	if not after or not after.tutorialDone then
		return false
	end
	-- items first, the flag second: a crash in between re-runs this function and finds every receipt already used
	local itemsSaved = CosmeticService.Flush(player)
	local flagSaved = ProgressionService.Flush(player)
	return itemsSaved and flagSaved
end

local function complete(player: Player)
	local entry = entries[player.UserId]
	if not entry or entry.state ~= "Active" or entry.completing then
		return
	end
	if not TutorialMath.AllDone(entry.run, STEPS) then
		return
	end
	if entry.practice then
		entry.state = "Done"
		push(player, entry)
		return
	end
	entry.completing = true
	local ok, saved = pcall(payAndSave, player)
	entry.completing = false
	if entries[player.UserId] ~= entry then
		return -- the player left while we were saving
	end
	if ok and saved then
		entry.state = "Done"
		TelemetryService.Log("tutorial_done", {
			userId = player.UserId,
			seconds = os.time() - entry.startedAt,
		})
		push(player, entry)
		TutorialService.Completed:Fire(player, "Finished")
		return
	end
	if not ok then
		warn(`[TutorialService] completion failed for {player.Name}: {tostring(saved)}`)
	end
	entry.attempts += 1
	if entry.attempts <= CONFIG.CompletionRetries then
		task.delay(CONFIG.CompletionRetrySeconds, complete, player)
	else
		warn(`[TutorialService] giving up on the reward for {player.Name} until the next event`)
	end
end

-- One core event for one player. Ignored unless the guide is running and a session is on.
local function advance(player: Player, kind: string, amount: number)
	local entry = entries[player.UserId]
	if not entry or entry.state ~= "Active" or not SessionService.IsInSession() then
		return
	end
	local changed, finished =
		TutorialMath.Advance(entry.run, STEPS, kind, amount, CONFIG.MaxEventAmount)
	for _, stepId in finished do
		TelemetryService.Log("tutorial_step", { userId = player.UserId, step = stepId })
	end
	if changed then
		push(player, entry)
	end
	-- also covers a completion that gave up earlier: the next event (any kind) tries again
	if TutorialMath.AllDone(entry.run, STEPS) and not entry.completing then
		task.spawn(complete, player)
	end
end

-- Skipping: saves the flag, pays nothing. True when the guide is now skipped.
function TutorialService.Skip(player: Player): boolean
	local entry = entries[player.UserId]
	if not entry or entry.state ~= "Active" or entry.completing then
		return false
	end
	if entry.practice then
		entry.state = "Done"
		push(player, entry)
		return true
	end
	local saved = ProgressionService.Mutate(player, function(data)
		if data.tutorialDone then
			return false
		end
		data.tutorialDone = true
		return true
	end)
	if not saved then
		return false
	end
	entry.state = "Skipped"
	TelemetryService.Log("tutorial_skip", {
		userId = player.UserId,
		steps = TutorialMath.DoneCount(entry.run, STEPS),
	})
	push(player, entry)
	task.spawn(ProgressionService.Flush, player)
	TutorialService.Completed:Fire(player, "Skipped")
	return true
end

-- Plays a finished or skipped guide again, without a reward. True when it started.
function TutorialService.Replay(player: Player): boolean
	local entry = entries[player.UserId]
	if not entry or not CONFIG.Enabled or (entry.state ~= "Done" and entry.state ~= "Skipped") then
		return false
	end
	entry.state = "Active"
	entry.practice = true
	entry.run = TutorialMath.NewRun()
	push(player, entry)
	return true
end

-- The player's guide state ("Active" | "Done" | "Skipped" | "Disabled"), nil while their data is not loaded.
function TutorialService.GetState(player: Player): TutorialMath.State?
	local entry = entries[player.UserId]
	return if entry then entry.state else nil
end

function TutorialService.Init()
	updatedRemote = Remotes.get("TutorialUpdated")
	requestRemote = Remotes.get("RequestTutorial")
	skipRemote = Remotes.get("TutorialSkip")
end

function TutorialService.Start()
	requestRemote.OnServerEvent:Connect(function(player: Player)
		if not requestLimiter:check(player) then
			return
		end
		push(player, begin(player))
	end)
	skipRemote.OnServerEvent:Connect(function(player: Player)
		if not skipLimiter:check(player) then
			return
		end
		TutorialService.Skip(player)
	end)

	Remotes.get("TutorialReplay").OnServerEvent:Connect(function(player: Player)
		if skipLimiter:check(player) then
			TutorialService.Replay(player)
		end
	end)

	ProgressionService.Loaded:Connect(function(player: Player)
		begin(player)
	end)
	for _, player in Players:GetPlayers() do
		if ProgressionService.IsAvailable(player) then
			begin(player)
		end
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		requestLimiter:clear(player)
		skipLimiter:clear(player)
		entries[player.UserId] = nil
	end)

	ResourceService.Gathered:Connect(
		function(player: Player, _nodeType: string, _itemId: string, added: number)
			advance(player, "Gather", added)
		end
	)
	CraftingService.Crafted:Connect(function(player: Player)
		advance(player, "Craft", 1)
	end)
	BuildingService.PiecePlaced:Connect(
		function(_pieceId: string, _pieceType: string, _baseId: string, builder: Player?)
			if builder then
				advance(builder, "Piece", 1)
			end
		end
	)
	-- Wildlife does not count: the step is about the night monsters.
	MonsterService.MonsterKilled:Connect(function(defId: string, killer: Player?)
		local def = MonsterConfig.Get(defId)
		if killer and def and def.Kind == "Monster" then
			advance(killer, "Monster", 1)
		end
	end)
	NightRecordService.NightSurvived:Connect(function(player: Player)
		advance(player, "Night", 1)
	end)
end

return TutorialService
