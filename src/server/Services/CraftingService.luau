--!strict
-- CraftingService (GDD Bab 6.5, 19.3.9): validates and executes recipes from RecipeConfig. There
-- is no per-recipe logic here. Remote handlers follow the ladder: type -> rate limit -> state ->
-- rules -> execute.
-- A craft takes Recipe.Time seconds (x GameConfig.Crafting.TimeScale). Nothing is taken from the
-- bag when it starts: the rules are checked again when the timer ends and the swap of ingredients
-- for the result is one atomic InventoryService.Exchange, so a craft can fail but can never
-- duplicate or destroy items. One craft per player at a time; the player may cancel.
-- Workbench recipes need an Instance tagged `CraftingStation` with attribute StationType =
-- "Workbench" within GameConfig.Crafting.StationRange; StationService (M5 stand-in) and later
-- BuildingService (M7) create those. SessionService commands this service (SetOpen / Reset).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local ClassMath = require(ReplicatedStorage.Shared.ClassMath)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local RecipeConfig = require(ReplicatedStorage.Shared.RecipeConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local ClassModifiers = require(ServerScriptService.Systems.ClassModifiers)
local ActionAnim = require(ServerScriptService.Systems.ActionAnim)
local GroupService = require(ServerScriptService.Services.GroupService)
local InventoryService = require(ServerScriptService.Services.InventoryService)

type PendingCraft = { recipeId: string, token: number }

local config = GameConfig.Crafting

local pending: { [Player]: PendingCraft } = {}
local tokenCounter = 0
local open = false
local limiter = RateLimiter.new(config.RateLimit.Max, config.RateLimit.Window)
local cancelLimiter = RateLimiter.new(4, 5)
local resultRemote: RemoteEvent

local CraftingService = {}

-- Fires (player: Player, recipeId: string, resultItem: string, qty: number) after a completed
-- craft. Quests / stats can listen later.
CraftingService.Crafted = Signal.new()

local function respond(player: Player, payload: Types.CraftResultPayload)
	resultRemote:FireClient(player, payload)
end

local function fail(player: Player, recipeId: string?, reason: string)
	respond(player, { event = "Failed", recipeId = recipeId, reason = reason })
end

local function aliveRoot(player: Player): BasePart?
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return nil
	end
	return root
end

local function nearStation(root: BasePart, stationType: string): boolean
	for _, instance in CollectionService:GetTagged("CraftingStation") do
		if instance:GetAttribute("StationType") == stationType then
			local position = if instance:IsA("Model")
				then instance:GetPivot().Position
				elseif instance:IsA("BasePart") then instance.Position
				else nil
			if position and (position - root.Position).Magnitude <= config.StationRange then
				return true
			end
		end
	end
	return false
end

-- Rules shared by the request (early rejection) and the completion (final check).
-- Returns (true, nil) or (false, reasonCode).
-- L12: Builder level 3 needs fewer materials for the Claim Flag.
local function ingredientsFor(player: Player, recipe: RecipeConfig.Recipe): { [string]: number }
	if recipe.Id == "ClaimFlag" then
		return ClassMath.Discount(
			recipe.Ingredients,
			ClassModifiers.Get(player, "FlagCostReduction")
		)
	end
	return recipe.Ingredients
end

function CraftingService.CanCraft(player: Player, recipeId: string): (boolean, string?)
	if not open then
		return false, "NotInSession"
	end
	-- Spectators (late joiners without a group) cannot craft.
	if GroupService.GetGroupOf(player) == nil then
		return false, "NoGroup"
	end
	local recipe = RecipeConfig.Get(recipeId)
	if not recipe then
		return false, "UnknownRecipe"
	end
	local root = aliveRoot(player)
	if not root then
		return false, "NoCharacter"
	end
	if recipe.Station ~= "Hand" and not nearStation(root, recipe.Station) then
		return false, "NeedStation"
	end
	return InventoryService.CanExchange(
		player,
		ingredientsFor(player, recipe),
		recipe.ResultItem,
		recipe.ResultQty
	)
end

local function finish(player: Player, entry: PendingCraft)
	if pending[player] ~= entry then
		return -- cancelled, reset or replaced
	end
	pending[player] = nil
	if player.Parent ~= Players then
		return
	end
	local recipe = RecipeConfig.Get(entry.recipeId)
	if not recipe then
		return
	end

	local ok, reason = CraftingService.CanCraft(player, entry.recipeId)
	if not ok then
		fail(player, entry.recipeId, reason or "Unknown")
		return
	end
	local swapped, swapReason = InventoryService.Exchange(
		player,
		ingredientsFor(player, recipe),
		recipe.ResultItem,
		recipe.ResultQty
	)
	if not swapped then
		fail(player, entry.recipeId, swapReason or "Unknown")
		return
	end
	respond(player, { event = "Completed", recipeId = entry.recipeId })
	ActionAnim.Player(player, "CraftDone") -- replaces the loop with a short finish nod
	CraftingService.Crafted:Fire(player, entry.recipeId, recipe.ResultItem, recipe.ResultQty)
end

-- Validates and starts a timed craft. Returns (false, reason) when it cannot start.
function CraftingService.StartCraft(player: Player, recipeId: string): (boolean, string?)
	if pending[player] then
		return false, "Busy"
	end
	local ok, reason = CraftingService.CanCraft(player, recipeId)
	if not ok then
		return false, reason
	end
	local recipe = RecipeConfig.Get(recipeId)
	if not recipe then
		return false, "UnknownRecipe"
	end

	tokenCounter += 1
	local entry: PendingCraft = { recipeId = recipeId, token = tokenCounter }
	pending[player] = entry
	local duration = math.max(0, recipe.Time * config.TimeScale)
	if recipe.Id == "Bandage" then
		duration *= 1 - ClassModifiers.Get(player, "BandageCraftSpeed") -- L12 Medic
	end
	respond(player, {
		event = "Started",
		recipeId = recipeId,
		startedAt = workspace:GetServerTimeNow(),
		duration = duration,
	})
	ActionAnim.Player(player, "Craft", { duration = duration })
	task.delay(duration, finish, player, entry)
	return true, nil
end

function CraftingService.CancelCraft(player: Player): boolean
	local entry = pending[player]
	if not entry then
		return false
	end
	pending[player] = nil
	respond(player, { event = "Cancelled", recipeId = entry.recipeId })
	ActionAnim.Player(player, "CancelCraft")
	return true, nil
end

function CraftingService.IsCrafting(player: Player): boolean
	return pending[player] ~= nil
end

function CraftingService.Init()
	resultRemote = Remotes.get("CraftResult")
end

function CraftingService.Start()
	local requestRemote = Remotes.get("CraftRequest")
	local cancelRemote = Remotes.get("CraftCancel")

	requestRemote.OnServerEvent:Connect(function(player: Player, recipeId: unknown)
		if typeof(recipeId) ~= "string" or #recipeId > 32 then
			return
		end
		if not limiter:check(player) then
			return
		end
		local ok, reason = CraftingService.StartCraft(player, recipeId)
		if not ok then
			fail(player, recipeId, reason or "Unknown")
		end
	end)

	cancelRemote.OnServerEvent:Connect(function(player: Player)
		if not cancelLimiter:check(player) then
			return
		end
		CraftingService.CancelCraft(player)
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		limiter:clear(player)
		cancelLimiter:clear(player)
		pending[player] = nil
	end)
end

-- Opened by SessionService when a session starts, closed when it ends. Closing drops running
-- crafts (their timers become no-ops).
function CraftingService.SetOpen(isOpen: boolean)
	open = isOpen
	if not isOpen then
		for player, entry in pending do
			respond(player, { event = "Cancelled", recipeId = entry.recipeId })
			ActionAnim.Player(player, "CancelCraft")
		end
		table.clear(pending)
	end
end

-- Session wipe.
function CraftingService.Reset()
	open = false
	table.clear(pending)
end

return CraftingService
