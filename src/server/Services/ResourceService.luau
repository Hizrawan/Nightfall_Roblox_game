--!strict
-- ResourceService (GDD Bab 6.3): spawns resource nodes at session start, validates gathering on
-- the server and respawns depleted nodes. Nodes are Models tagged `ResourceNode` with the
-- attributes NodeId, NodeType, Health, MaxHealth, Depleted, ZoneId and IslandId, parented under
-- Workspace/Runtime/Resources (cleared on Wipe).
-- Gathering is an aimed swing (GatherRequest with the world point the cursor was on): the server
-- checks range, cone, the held tool + tier, cooldown, bag space and yield, applies tool power to
-- the node and broadcasts NodeHit so every client shakes / chips / cracks / falls the node the
-- same way. The client never sends a quantity or a node health.
-- SessionService commands this service (SpawnNodes / SetGatheringOpen / Reset), like SpawnService.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local ClassMath = require(ReplicatedStorage.Shared.ClassMath)
local CombatMath = require(ReplicatedStorage.Shared.CombatMath)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local ResourceConfig = require(ReplicatedStorage.Shared.ResourceConfig)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local ClassModifiers = require(ServerScriptService.Systems.ClassModifiers)
local ActionAnim = require(ServerScriptService.Systems.ActionAnim)
local GroupService = require(ServerScriptService.Services.GroupService)
local InventoryService = require(ServerScriptService.Services.InventoryService)

type NodeState = { spec: ResourceConfig.NodeSpec, zoneId: string, nodeId: string }

type PendingYield = { itemId: string, qty: number, nodeType: string }

type DropState = {
	dropId: string,
	model: Model,
	part: BasePart,
	prompt: ProximityPrompt,
	itemId: string,
	qty: number,
	nodeType: string,
	expiresAt: number,
}

local TAG = "ResourceNode"
local TAG_DROP = "ResourceDrop"
local SOFT_CAP_WINDOW = 60
local PLACEMENT_ATTEMPTS = 40
local MAX_AIM_DISTANCE = 700
-- Only wood (tree) and stone (rock) leave a physical bundle to collect; every other node keeps
-- the old behaviour of putting its yield straight into the bag on each hit.
local PHYSICAL_DROP_TYPES: { [string]: boolean } = {
	Tree = true,
	PineTree = true,
	Rock = true,
}

local config = GameConfig.Resources
local rng = Random.new()

local nodes: { [Model]: NodeState } = {}
local pendingYield: { [string]: PendingYield } = {}
local drops: { [Model]: DropState } = {}
local dropFolder: Folder? = nil
local dropCounter = 0
local lastGather: { [Player]: number } = {}
local softCap: { [Player]: { count: number, resetAt: number } } = {}
local limiter = RateLimiter.new(config.RateLimit.Max, config.RateLimit.Window)
local dropLimiter = RateLimiter.new(config.DropRateLimit.Max, config.DropRateLimit.Window)
local feedbackRemote: RemoteEvent
local gatherRemote: RemoteEvent
local nodeRemote: RemoteEvent
local gatheringOpen = false
local generation = 0 -- bumped on Reset so stale respawn / hide timers do nothing
local nodeCounter = 0
local resourceFolder: Folder? = nil

local ResourceService = {}

-- Fires (player: Player, nodeType: string, itemId: string, qty: number) after an accepted
-- gather. Night Record / PlayerStats (M16) will count resourcesGathered from this.
ResourceService.Gathered = Signal.new()

-- ---------------------------------------------------------------------------
-- Visuals (graybox: simple parts, replaced by real models later)
-- ---------------------------------------------------------------------------

local function addPart(
	model: Model,
	name: string,
	shape: Enum.PartType,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material,
	solid: boolean
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Shape = shape
	part.Size = size
	part.CFrame = cframe
	part.Color = color
	part.Material = material
	part.Anchored = true
	part.CanCollide = solid
	part.CanTouch = false
	part:SetAttribute("Solid", solid)
	part.Parent = model
	return part
end

local function groundRaycast(x: number, z: number): RaycastResult?
	local include: { Instance } = { workspace.Terrain }
	local world = workspace:FindFirstChild("World")
	if world then
		table.insert(include, world)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = include
	return workspace:Raycast(Vector3.new(x, 400, z), Vector3.new(0, -800, 0), params)
end

-- Builds the node model standing on `ground`. Returns the model and its prompt anchor part.
-- A template in ServerStorage.ResourceModels (PropModelInstaller, pivot at the bottom-centre)
-- wins over the graybox; its parts carry the `Solid` attribute setDepletedVisual restores.
local function buildModel(nodeType: string, ground: Vector3, yaw: number): (Model, BasePart)
	local base = CFrame.new(ground) * CFrame.Angles(0, yaw, 0)
	local folder = ServerStorage:FindFirstChild("ResourceModels")
	local template = folder and folder:FindFirstChild(nodeType)
	if template and template:IsA("Model") then
		local clone = template:Clone()
		clone.Name = nodeType
		for _, descendant in clone:GetDescendants() do
			if descendant:IsA("BasePart") then
				descendant.Anchored = true
				descendant.CanTouch = false
				if descendant:GetAttribute("Solid") == nil then
					descendant:SetAttribute("Solid", descendant == clone.PrimaryPart)
				end
				descendant.CanCollide = descendant:GetAttribute("Solid") == true
			end
		end
		if nodeType == "Tree" or nodeType == "PineTree" then
			clone:ScaleTo(rng:NextNumber(0.88, 1.05)) -- the graybox randomizes trunk height too
		end
		clone:PivotTo(base)
		local main = clone.PrimaryPart
		if not main then
			for _, descendant in clone:GetDescendants() do
				if descendant:IsA("BasePart") then
					main = descendant
					break
				end
			end
		end
		clone.PrimaryPart = main
		return clone, main :: BasePart
	end
	local model = Instance.new("Model")
	model.Name = nodeType
	local block = Enum.PartType.Block
	local ball = Enum.PartType.Ball
	local cylinder = Enum.PartType.Cylinder
	local main: Part

	if nodeType == "Tree" then
		local height = rng:NextNumber(12, 16)
		-- Cylinders lie along X; rotate them upright.
		local upright = CFrame.Angles(0, 0, math.pi / 2)
		main = addPart(
			model,
			"Trunk",
			cylinder,
			Vector3.new(height, 2.4, 2.4),
			base * CFrame.new(0, height / 2, 0) * upright,
			Color3.fromRGB(110, 78, 50),
			Enum.Material.Wood,
			true
		)
		addPart(
			model,
			"Canopy",
			ball,
			Vector3.new(11, 11, 11),
			base * CFrame.new(0, height + 2, 0),
			Color3.fromRGB(60, 140, 70),
			Enum.Material.Grass,
			false
		)
	elseif nodeType == "Rock" then
		main = addPart(
			model,
			"Boulder",
			block,
			Vector3.new(6, 5, 6),
			base * CFrame.new(0, 2.5, 0) * CFrame.Angles(0, 0, rng:NextNumber(-0.2, 0.2)),
			Color3.fromRGB(125, 125, 135),
			Enum.Material.Slate,
			true
		)
	elseif nodeType == "Bush" or nodeType == "BerryBush" then
		main = addPart(
			model,
			"Foliage",
			ball,
			Vector3.new(4, 3.5, 4),
			base * CFrame.new(0, 1.7, 0),
			Color3.fromRGB(75, 150, 75),
			Enum.Material.Grass,
			false
		)
		if nodeType == "BerryBush" then
			for index = 1, 3 do
				local angle = index * 2.1
				addPart(
					model,
					"Berry",
					ball,
					Vector3.new(0.7, 0.7, 0.7),
					base * CFrame.new(math.cos(angle) * 1.5, 1.9, math.sin(angle) * 1.5),
					Color3.fromRGB(200, 50, 70),
					Enum.Material.SmoothPlastic,
					false
				)
			end
		end
	elseif nodeType == "ScrapPile" then
		main = addPart(
			model,
			"Scrap",
			block,
			Vector3.new(4, 2, 3.4),
			base * CFrame.new(0, 1, 0),
			Color3.fromRGB(95, 100, 110),
			Enum.Material.CorrodedMetal,
			true
		)
		addPart(
			model,
			"ScrapTop",
			block,
			Vector3.new(2.4, 1.6, 2),
			base * CFrame.new(0.4, 2.6, 0) * CFrame.Angles(0, 0.6, 0.2),
			Color3.fromRGB(140, 110, 80),
			Enum.Material.CorrodedMetal,
			false
		)
	elseif nodeType == "FuelDrum" or nodeType == "RadioCrate" or nodeType == "MedCrate" then
		local color = if nodeType == "FuelDrum"
			then Color3.fromRGB(190, 70, 50)
			elseif nodeType == "MedCrate" then Color3.fromRGB(230, 230, 230)
			else Color3.fromRGB(70, 110, 90)
		main = addPart(
			model,
			"Crate",
			block,
			Vector3.new(3, 3, 3),
			base * CFrame.new(0, 1.5, 0),
			color,
			Enum.Material.Metal,
			true
		)
	else -- WaterSpring
		main = addPart(
			model,
			"Pool",
			cylinder,
			Vector3.new(0.6, 7, 7),
			base * CFrame.new(0, 0.4, 0) * CFrame.Angles(0, 0, math.pi / 2),
			Color3.fromRGB(70, 140, 220),
			Enum.Material.Glass,
			false
		)
	end

	model.PrimaryPart = main
	return model, main
end

local function setDepletedVisual(model: Model, depleted: boolean)
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Transparency = if depleted then config.DepletedTransparency else 0
			descendant.CanCollide = not depleted and descendant:GetAttribute("Solid") == true
		elseif descendant:IsA("ProximityPrompt") then
			descendant.Enabled = not depleted
		end
	end
end

-- ---------------------------------------------------------------------------
-- Feedback
-- ---------------------------------------------------------------------------

local function sendFailure(player: Player, nodeType: string, reason: string)
	local payload: Types.GatherFeedbackPayload =
		{ ok = false, nodeType = nodeType, reason = reason }
	feedbackRemote:FireClient(player, payload)
end

-- ---------------------------------------------------------------------------
-- Loot drops: broken nodes leave a physical bundle on the ground; the items only enter the
-- bag when the player collects it through its ProximityPrompt.
-- ---------------------------------------------------------------------------

local function getDropFolder(): Folder
	local existing = dropFolder
	if existing and existing.Parent then
		return existing
	end
	local runtime = workspace:FindFirstChild("Runtime")
	if not runtime then
		local created = Instance.new("Folder")
		created.Name = "Runtime"
		created.Parent = workspace
		runtime = created
	end
	local folder = Instance.new("Folder")
	folder.Name = "ResourceDrops"
	folder.Parent = runtime
	dropFolder = folder
	return folder
end

local function addDropPart(
	model: Model,
	name: string,
	shape: Enum.PartType,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material,
	solid: boolean
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Shape = shape
	part.Size = size
	part.CFrame = cframe
	part.Color = color
	part.Material = material
	part.Anchored = true
	part.CanCollide = solid
	part.CanTouch = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = model
	return part
end

-- A small physical bundle shaped for the resource type: logs for trees, chunks for rock,
-- fiber / berries for bushes, scrap, fuel cans, crates, a water flask.
local function buildDropModel(
	nodeType: string,
	itemId: string,
	qty: number,
	base: CFrame
): (Model, BasePart)
	local model = Instance.new("Model")
	model.Name = "Drop_" .. itemId
	local block = Enum.PartType.Block
	local ball = Enum.PartType.Ball
	local cylinder = Enum.PartType.Cylinder
	local main: Part

	if nodeType == "Tree" or nodeType == "PineTree" then
		local length = math.clamp(2.4 + qty * 0.12, 2.6, 4.4)
		main = addDropPart(
			model,
			"Log",
			cylinder,
			Vector3.new(length, 1.1, 1.1),
			base * CFrame.new(0, 0.55, 0) * CFrame.Angles(0, 0.25, 0),
			Color3.fromRGB(122, 86, 54),
			Enum.Material.Wood,
			true
		)
		addDropPart(
			model,
			"Log2",
			cylinder,
			Vector3.new(length * 0.9, 0.95, 0.95),
			base * CFrame.new(0.2, 0.5, 1.05) * CFrame.Angles(0, -0.15, 0),
			Color3.fromRGB(140, 100, 62),
			Enum.Material.Wood,
			false
		)
		addDropPart(
			model,
			"Log3",
			cylinder,
			Vector3.new(length * 0.8, 0.9, 0.9),
			base * CFrame.new(-0.1, 1.4, 0.45) * CFrame.Angles(0, 0.55, 0),
			Color3.fromRGB(112, 78, 48),
			Enum.Material.Wood,
			false
		)
	elseif nodeType == "Rock" then
		main = addDropPart(
			model,
			"Stone",
			block,
			Vector3.new(1.7, 1.3, 1.5),
			base * CFrame.new(0, 0.65, 0) * CFrame.Angles(0.1, 0.3, 0.12),
			Color3.fromRGB(132, 132, 142),
			Enum.Material.Slate,
			true
		)
		addDropPart(
			model,
			"Stone2",
			block,
			Vector3.new(1.1, 0.9, 1.0),
			base * CFrame.new(1.0, 0.45, 0.55) * CFrame.Angles(-0.2, 0.9, 0.3),
			Color3.fromRGB(150, 150, 160),
			Enum.Material.Slate,
			false
		)
		addDropPart(
			model,
			"Stone3",
			block,
			Vector3.new(0.85, 0.7, 0.9),
			base * CFrame.new(-0.8, 0.35, 0.6) * CFrame.Angles(0.3, 0.2, -0.2),
			Color3.fromRGB(120, 120, 130),
			Enum.Material.Slate,
			false
		)
	elseif nodeType == "Bush" or nodeType == "BerryBush" then
		main = addDropPart(
			model,
			"Fiber",
			ball,
			Vector3.new(1.6, 1.3, 1.6),
			base * CFrame.new(0, 0.65, 0),
			Color3.fromRGB(88, 162, 82),
			Enum.Material.Grass,
			true
		)
		addDropPart(
			model,
			"Fiber2",
			ball,
			Vector3.new(1.0, 0.8, 1.0),
			base * CFrame.new(0.65, 0.4, 0.4),
			Color3.fromRGB(104, 176, 92),
			Enum.Material.Grass,
			false
		)
		if itemId == "Food" then
			for index = 1, 3 do
				local angle = index * 2.1
				addDropPart(
					model,
					"Berry",
					ball,
					Vector3.new(0.45, 0.45, 0.45),
					base
						* CFrame.new(
							math.cos(angle) * 0.55,
							1.15 + 0.12 * index,
							math.sin(angle) * 0.55
						),
					Color3.fromRGB(200, 52, 72),
					Enum.Material.SmoothPlastic,
					false
				)
			end
		end
	elseif nodeType == "ScrapPile" then
		main = addDropPart(
			model,
			"Scrap",
			block,
			Vector3.new(1.7, 1.1, 1.4),
			base * CFrame.new(0, 0.55, 0) * CFrame.Angles(0.08, 0.4, 0.1),
			Color3.fromRGB(102, 106, 114),
			Enum.Material.CorrodedMetal,
			true
		)
		addDropPart(
			model,
			"Scrap2",
			block,
			Vector3.new(1.0, 0.7, 0.9),
			base * CFrame.new(0.8, 0.9, 0.35) * CFrame.Angles(-0.2, 0.7, 0.25),
			Color3.fromRGB(150, 112, 78),
			Enum.Material.CorrodedMetal,
			false
		)
	elseif nodeType == "FuelDrum" then
		main = addDropPart(
			model,
			"FuelCan",
			cylinder,
			Vector3.new(1.7, 1.2, 1.2),
			base * CFrame.new(0, 0.85, 0) * CFrame.Angles(0, 0, math.pi / 2),
			Color3.fromRGB(190, 72, 54),
			Enum.Material.Metal,
			true
		)
		addDropPart(
			model,
			"Cap",
			cylinder,
			Vector3.new(0.3, 0.45, 0.45),
			base * CFrame.new(0.2, 1.82, 0) * CFrame.Angles(0, 0, math.pi / 2),
			Color3.fromRGB(224, 190, 96),
			Enum.Material.Metal,
			false
		)
	elseif nodeType == "RadioCrate" or nodeType == "MedCrate" then
		local body = if nodeType == "MedCrate"
			then Color3.fromRGB(228, 228, 228)
			else Color3.fromRGB(74, 114, 92)
		local stripe = if nodeType == "MedCrate"
			then Color3.fromRGB(200, 58, 62)
			else Color3.fromRGB(210, 170, 90)
		main = addDropPart(
			model,
			"Crate",
			block,
			Vector3.new(1.9, 1.4, 1.5),
			base * CFrame.new(0, 0.7, 0) * CFrame.Angles(0, 0.18, 0),
			body,
			Enum.Material.Metal,
			true
		)
		addDropPart(
			model,
			"Stripe",
			block,
			Vector3.new(1.95, 0.25, 1.55),
			base * CFrame.new(0, 0.95, 0) * CFrame.Angles(0, 0.18, 0),
			stripe,
			Enum.Material.SmoothPlastic,
			false
		)
	else -- WaterSpring
		main = addDropPart(
			model,
			"WaterFlask",
			ball,
			Vector3.new(1.5, 1.5, 1.5),
			base * CFrame.new(0, 0.75, 0),
			Color3.fromRGB(80, 156, 232),
			Enum.Material.Glass,
			true
		)
		main.Transparency = 0.15
		addDropPart(
			model,
			"Cap",
			cylinder,
			Vector3.new(0.35, 0.55, 0.55),
			base * CFrame.new(0, 1.55, 0) * CFrame.Angles(0, 0, math.pi / 2),
			Color3.fromRGB(220, 224, 230),
			Enum.Material.SmoothPlastic,
			false
		)
	end

	model.PrimaryPart = main
	return model, main
end

local function destroyDrop(drop: DropState)
	drops[drop.model] = nil
	if drop.model.Parent then
		drop.model:Destroy()
	end
end

local function pickupDrop(player: Player, drop: DropState)
	if not gatheringOpen or drops[drop.model] ~= drop then
		return
	end
	if not dropLimiter:check(player) then
		return
	end
	-- Spectators (late joiners without a group) cannot collect drops either.
	if GroupService.GetGroupOf(player) == nil then
		return
	end
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return
	end
	if not drop.model.Parent or not drop.part.Parent then
		destroyDrop(drop)
		return
	end
	if (drop.part.Position - root.Position).Magnitude > config.DropPickupDistance + 2 then
		return
	end
	if not InventoryService.CanAdd(player, drop.itemId, drop.qty) then
		sendFailure(player, drop.nodeType, "InventoryFull")
		return
	end
	local added = InventoryService.AddItem(player, drop.itemId, drop.qty)
	if added <= 0 then
		sendFailure(player, drop.nodeType, "InventoryFull")
		return
	end
	ActionAnim.Player(player, "Interact")
	local payload: Types.GatherFeedbackPayload =
		{ ok = true, nodeType = drop.nodeType, itemId = drop.itemId, qty = added }
	feedbackRemote:FireClient(player, payload)
	ResourceService.Gathered:Fire(player, drop.nodeType, drop.itemId, added)
	if added < drop.qty then
		drop.qty -= added
		drop.prompt:SetAttribute("Count", drop.qty)
	else
		destroyDrop(drop)
	end
end

local function spawnDrop(nodeModel: Model, state: NodeState, pending: PendingYield)
	-- The node's pivot is its centre (trunk / boulder centre), not the ground, so the drop
	-- is placed on the ground just outside the node's footprint via a downward raycast.
	local box, size = nodeModel:GetBoundingBox()
	local centre = box.Position
	local angle = rng:NextNumber(0, math.pi * 2)
	-- Trees: just outside the trunk (their box is mostly canopy). Rock: just outside the boulder.
	local radius = if state.spec.NodeType == "Tree" or state.spec.NodeType == "PineTree"
		then 2.6
		else math.clamp(math.max(size.X, size.Z) * 0.5 + 0.8, 2.6, 4.2)
	local x = centre.X + math.cos(angle) * radius
	local z = centre.Z + math.sin(angle) * radius
	local groundParams = RaycastParams.new()
	groundParams.FilterType = Enum.RaycastFilterType.Include
	groundParams.FilterDescendantsInstances = { workspace.Terrain }
	local hit = workspace:Raycast(Vector3.new(x, 400, z), Vector3.new(0, -800, 0), groundParams)
	-- Terrain only (never a world prop): the bundle must land on walkable ground at the node.
	local position = if hit and hit.Material ~= Enum.Material.Water
		then hit.Position
		else Vector3.new(x, centre.Y - size.Y * 0.5, z)
	local direction = Vector3.new(-math.cos(angle), 0, -math.sin(angle))
	local frame = CFrame.lookAt(position, position + direction)
	dropCounter += 1
	local dropId = `drop_{dropCounter}`
	local model, main = buildDropModel(state.spec.NodeType, pending.itemId, pending.qty, frame)
	model.Name = `Drop_{pending.itemId}_{dropCounter}`
	model:SetAttribute("DropId", dropId)
	model:SetAttribute("NodeType", state.spec.NodeType)
	model:SetAttribute("ItemId", pending.itemId)
	model:SetAttribute("Qty", pending.qty)
	model:SetAttribute("IslandId", WorldConfig.IslandId)

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Collect"
	prompt.ObjectText = `{pending.itemId} x{pending.qty}`
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = config.DropPickupDistance
	prompt.RequiresLineOfSight = false
	prompt:SetAttribute("ActionKey", "drop.collect")
	prompt:SetAttribute("NameKey", "item." .. pending.itemId)
	prompt:SetAttribute("Count", pending.qty)
	prompt.Parent = main

	local drop: DropState = {
		dropId = dropId,
		model = model,
		part = main,
		prompt = prompt,
		itemId = pending.itemId,
		qty = pending.qty,
		nodeType = state.spec.NodeType,
		expiresAt = os.clock() + config.DropLifetime,
	}
	drops[model] = drop
	CollectionService:AddTag(model, TAG_DROP)
	model.Parent = getDropFolder()
	prompt.Triggered:Connect(function(player: Player)
		pickupDrop(player, drop)
	end)
	local token = generation
	task.delay(config.DropLifetime, function()
		if token == generation and drops[model] == drop then
			destroyDrop(drop)
		end
	end)
	return drop
end

-- ---------------------------------------------------------------------------
-- Gathering
-- ---------------------------------------------------------------------------

local function respawnDelay(spec: ResourceConfig.NodeSpec): number
	local jitter = (rng:NextNumber() * 2 - 1) * config.RespawnJitter
	return math.clamp(spec.Respawn * (1 + jitter), config.Respawn.Min, config.Respawn.Max)
end

local function nodePayload(
	state: NodeState,
	health: number,
	depleted: boolean,
	respawned: boolean?,
	point: Vector3?
): Types.NodeHitPayload
	return {
		nodeId = state.nodeId,
		nodeType = state.spec.NodeType,
		health = math.max(0, health),
		maxHealth = state.spec.MaxHealth,
		depleted = depleted,
		respawned = respawned,
		point = point,
	}
end

-- Breaks a node: it stops being gatherable and loses collision at once, stays visible for
-- BreakHideDelay while clients play the fall / shatter, then the server hides it until respawn.
local function deplete(model: Model, state: NodeState)
	local spec = state.spec
	pendingYield[state.nodeId] = nil
	model:SetAttribute("Health", 0)
	model:SetAttribute("Depleted", true)
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.CanCollide = false
		elseif descendant:IsA("ProximityPrompt") then
			descendant.Enabled = false
		end
	end

	local brkToken = generation
	task.delay(config.BreakHideDelay, function()
		if brkToken ~= generation or model.Parent == nil then
			return
		end
		if model:GetAttribute("Depleted") == true then
			setDepletedVisual(model, true)
		end
	end)

	local respawnToken = generation
	task.delay(respawnDelay(spec), function()
		if respawnToken ~= generation or model.Parent == nil then
			return
		end
		model:SetAttribute("Health", spec.MaxHealth)
		model:SetAttribute("Depleted", false)
		setDepletedVisual(model, false)
		nodeRemote:FireAllClients(
			nodePayload(state, spec.MaxHealth, false, true, model:GetPivot().Position)
		)
	end)
end

local function yieldFor(player: Player, spec: ResourceConfig.NodeSpec, multiplier: number): number
	local qty = math.max(1, math.floor(spec.BaseYield * multiplier + 0.5))
	local now = os.clock()
	local entry = softCap[player]
	if entry == nil or now >= entry.resetAt then
		local fresh = { count = 0, resetAt = now + SOFT_CAP_WINDOW }
		softCap[player] = fresh
		entry = fresh
	end
	if entry.count >= config.SoftCap.PerMinute then
		qty = math.max(1, math.floor(qty * config.SoftCap.OverCapMultiplier))
	end
	-- L12: Forager yield, on Wood / Stone / Fiber only.
	local bonus = ClassModifiers.Get(player, "GatherYield")
	if
		bonus > 0 and (spec.ItemId == "Wood" or spec.ItemId == "Stone" or spec.ItemId == "Fiber")
	then
		qty = ClassMath.RoundChance(qty * (1 + bonus), rng:NextNumber())
	end
	return qty
end

-- Horizontal unit vector, or nil for a zero / invalid vector.
local function flatUnit(vector: Vector3): Vector3?
	local flat = Vector3.new(vector.X, 0, vector.Z)
	if flat.X == flat.X and flat.Z == flat.Z and flat.Magnitude > 0.05 then
		return flat.Unit
	end
	return nil
end

-- The node the player aimed at: inside MaxGatherDistance (horizontal) / MaxGatherHeight, inside
-- GatherArcDegrees around the aim direction (falling back to the character look), not depleted.
-- Among candidates the one nearest to the aim point (or the player) wins.
local function findTargetNode(root: BasePart, aim: unknown): (Model?, NodeState?)
	local look = flatUnit(root.CFrame.LookVector) or Vector3.new(0, 0, -1)
	local aimPoint: Vector3? = nil
	if typeof(aim) == "Vector3" then
		local candidate = aim :: Vector3
		if
			candidate.X == candidate.X
			and candidate.Y == candidate.Y
			and candidate.Z == candidate.Z
		then
			local delta = candidate - root.Position
			local magnitude = delta.Magnitude
			if magnitude > 0.05 and magnitude < MAX_AIM_DISTANCE then
				aimPoint = candidate
				local aimed = flatUnit(delta)
				if aimed then
					look = aimed
				end
			end
		end
	end

	local bestModel: Model? = nil
	local bestState: NodeState? = nil
	local bestScore = math.huge
	for model, state in nodes do
		if model.Parent and model:GetAttribute("Depleted") ~= true then
			local centre = model:GetBoundingBox().Position
			local pivot = model:GetPivot().Position
			local dx = centre.X - root.Position.X
			local dz = centre.Z - root.Position.Z
			local flatDistance = math.sqrt(dx * dx + dz * dz)
			if
				flatDistance <= config.MaxGatherDistance
				-- Vertical tolerance uses the model pivot (tree bases / rock centre), not the
				-- bounding-box centre: a tall canopy would push a tree out of reach.
				and math.abs(pivot.Y - root.Position.Y) <= config.MaxGatherHeight
				and CombatMath.InArc(look.X, look.Z, dx, dz, config.GatherArcDegrees)
			then
				-- Prefer the node under the cursor point; without one, the nearest node ahead.
				local score = if aimPoint
					then ((centre :: Vector3) - (aimPoint :: Vector3)).Magnitude
					else flatDistance
				if score < bestScore then
					bestScore = score
					bestModel = model
					bestState = state
				end
			end
		end
	end
	return bestModel, bestState
end

-- True when the client aim point is a sane world position close to the node (for particles).
local function aimPointNear(aim: unknown, centre: Vector3): boolean
	if typeof(aim) ~= "Vector3" then
		return false
	end
	local p = aim :: Vector3
	if p.X ~= p.X or p.Y ~= p.Y or p.Z ~= p.Z then
		return false
	end
	return (p - centre).Magnitude <= 16
end

-- Validates the tool HELD for a node. Returns ok, tier and the held item id; on failure sends
-- the GatherFeedback reason (NeedAxe / NeedPickaxe / HoldTool) and returns false.
local function nodeTool(player: Player, spec: ResourceConfig.NodeSpec): (boolean, number, string?)
	if spec.ToolClass then
		local held = InventoryService.GetSelectedRef(player)
		local heldDef = if held then ItemConfig.Get(held.id) else nil
		if not heldDef or heldDef.ToolClass ~= spec.ToolClass then
			if InventoryService.GetBestToolTier(player, spec.ToolClass) == nil then
				sendFailure(player, spec.NodeType, "Need" .. spec.ToolClass)
			else
				sendFailure(player, spec.NodeType, "HoldTool")
			end
			return false, 0, nil
		end
		local tier = heldDef.Tier or 1
		if tier < spec.MinTier then
			sendFailure(player, spec.NodeType, "Need" .. spec.ToolClass)
			return false, 0, nil
		end
		return true, tier, held and held.id or nil
	end
	return true, 0, nil
end

-- Applies one accepted hit to a node. The tool has already been validated and the cooldown
-- checked. Wood / stone only accumulate a physical drop (collected later); every other node
-- puts its yield straight into the bag. Returns the amount that entered the bag (0 for wood /
-- stone). `aimPoint` is only for the chip / shake focus.
local function applyNodeHit(
	player: Player,
	model: Model,
	nodeState: NodeState,
	aimPoint: Vector3?,
	tierSpec: ResourceConfig.TierSpec
): number
	local spec = nodeState.spec
	local physical = PHYSICAL_DROP_TYPES[spec.NodeType] == true
	local qty = yieldFor(player, spec, tierSpec.YieldMultiplier)
	local added = 0
	if not physical then
		if not InventoryService.CanAdd(player, spec.ItemId, qty) then
			sendFailure(player, spec.NodeType, "InventoryFull")
			return 0
		end
		added = InventoryService.AddItem(player, spec.ItemId, qty)
		if added <= 0 then
			sendFailure(player, spec.NodeType, "InventoryFull")
			return 0
		end
	end
	local entry = softCap[player]
	if entry then
		entry.count += if physical then qty else added
	end
	lastGather[player] = os.clock()

	local currentHealth = model:GetAttribute("Health")
	local health = (if typeof(currentHealth) == "number" then currentHealth else spec.MaxHealth)
		- tierSpec.Power
	local depleted = health <= 0

	if physical then
		local pending = pendingYield[nodeState.nodeId]
		if pending then
			pending.qty += qty
		else
			pending = { itemId = spec.ItemId, qty = qty, nodeType = spec.NodeType }
			pendingYield[nodeState.nodeId] = pending
		end
		if depleted then
			spawnDrop(model, nodeState, pending)
			pendingYield[nodeState.nodeId] = nil
			deplete(model, nodeState)
		else
			model:SetAttribute("Health", health)
		end
	else
		if depleted then
			deplete(model, nodeState)
		else
			model:SetAttribute("Health", health)
		end
		local payload: Types.GatherFeedbackPayload =
			{ ok = true, nodeType = spec.NodeType, itemId = spec.ItemId, qty = added }
		feedbackRemote:FireClient(player, payload)
	end

	-- Where the blow landed, for chips / shake focus: the aimed point when it is near the node,
	-- otherwise the node centre.
	local centre = model:GetBoundingBox().Position
	local point: Vector3 = centre
	if aimPoint and aimPointNear(aimPoint, centre) then
		point = aimPoint
	end
	nodeRemote:FireAllClients(nodePayload(nodeState, health, depleted, nil, point))
	if not physical then
		ResourceService.Gathered:Fire(player, spec.NodeType, spec.ItemId, added)
	end
	return added
end

-- Nearest tree / rock in front of the character (used by a normal weapon swing, not the cursor
-- aim). Only the physical nodes are attack targets: every other node keeps the gather click.
local function findAttackNode(
	root: BasePart,
	look: Vector3,
	range: number,
	arc: number
): (Model?, NodeState?)
	local bestModel: Model? = nil
	local bestState: NodeState? = nil
	local bestDistance = math.huge
	for model, state in nodes do
		if
			model.Parent
			and model:GetAttribute("Depleted") ~= true
			and PHYSICAL_DROP_TYPES[state.spec.NodeType] == true
		then
			local centre = model:GetBoundingBox().Position
			local pivot = model:GetPivot().Position
			local dx = centre.X - root.Position.X
			local dz = centre.Z - root.Position.Z
			local flatDistance = math.sqrt(dx * dx + dz * dz)
			if
				flatDistance <= range
				and math.abs(pivot.Y - root.Position.Y) <= config.MaxGatherHeight
				and CombatMath.InArc(look.X, look.Z, dx, dz, arc)
				and flatDistance < bestDistance
			then
				bestDistance = flatDistance
				bestModel = model
				bestState = state
			end
		end
	end
	return bestModel, bestState
end

-- A normal weapon swing (CombatService.AttackRequest) at a tree / rock: the swing animation is
-- the weapon's own attack, and the held tool still has to match the node (axe for wood, pickaxe
-- for stone). Returns true when a node was found and handled, including a refused tool, so the
-- combat resolver does not fall through to structures.
function ResourceService.AttackNode(
	player: Player,
	root: BasePart,
	look: Vector3,
	range: number,
	arc: number
): boolean
	if not gatheringOpen or GroupService.GetGroupOf(player) == nil then
		return false
	end
	local model, nodeState = findAttackNode(root, look, range, arc)
	if not model or not nodeState then
		return false
	end
	local spec = nodeState.spec
	local now = os.clock()
	local last = lastGather[player]
	if
		last
		and now - last < config.GatherCooldown * (1 - ClassModifiers.Get(player, "GatherSpeed"))
	then
		return true
	end
	local ok, tier, _heldItemId = nodeTool(player, spec)
	if not ok then
		return true
	end
	local tierSpec = ResourceConfig.GetTier(tier) or ResourceConfig.GetTier(0)
	if not tierSpec then
		return true
	end
	applyNodeHit(player, model, nodeState, nil, tierSpec)
	return true
end

-- One aimed gather swing (GatherRequest). Validation ladder: session open -> rate limit ->
-- roster -> living character -> node in reach / cone -> node not depleted -> cooldown -> tool
-- held + tier -> bag space. Only then is anything granted or the node damaged. This path stays
-- for the non-tree / non-rock nodes (bushes, water, crates, scrap); trees and rocks are attacked
-- through CombatService.AttackRequest -> ResourceService.AttackNode.
local function gatherAttempt(player: Player, aim: unknown, chosen: Model?)
	if not gatheringOpen then
		return
	end
	if not limiter:check(player) then
		return
	end
	-- Spectators (late joiners without a group) cannot gather.
	if GroupService.GetGroupOf(player) == nil then
		return
	end
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return
	end
	-- A ProximityPrompt names its node, so no aim cone: only reach and depletion are checked.
	local model: Model? = nil
	local nodeState: NodeState? = nil
	if chosen then
		local state = nodes[chosen]
		if state and chosen.Parent and chosen:GetAttribute("Depleted") ~= true then
			local offset = chosen:GetBoundingBox().Position - root.Position
			local flat = Vector3.new(offset.X, 0, offset.Z).Magnitude
			if
				flat <= config.MaxGatherDistance + 3
				and math.abs(chosen:GetPivot().Position.Y - root.Position.Y) <= config.MaxGatherHeight
			then
				model, nodeState = chosen, state
			end
		end
	else
		model, nodeState = findTargetNode(root, aim)
	end
	if not model or not nodeState then
		return
	end
	local spec = nodeState.spec

	local now = os.clock()
	local last = lastGather[player]
	if
		last
		and now - last < config.GatherCooldown * (1 - ClassModifiers.Get(player, "GatherSpeed"))
	then
		return
	end

	local ok, tier, heldItemId = true, 0, nil :: string?
	if not chosen then
		ok, tier, heldItemId = nodeTool(player, spec)
	elseif spec.ToolClass then
		-- One tap: owning a good enough tool is enough, it does not have to be in hand.
		local best = InventoryService.GetBestToolTier(player, spec.ToolClass)
		if best == nil or best < spec.MinTier then
			sendFailure(player, spec.NodeType, "Need" .. spec.ToolClass)
			return
		end
		tier = best
	end
	if not ok then
		return
	end
	local tierSpec = ResourceConfig.GetTier(tier) or ResourceConfig.GetTier(0)
	if not tierSpec then
		return
	end

	ActionAnim.Player(player, "Gather", { nodeType = spec.NodeType, weaponId = heldItemId })
	local centre = model:GetBoundingBox().Position
	local point: Vector3 = if aimPointNear(aim, centre) then aim :: Vector3 else centre
	if not chosen then
		applyNodeHit(player, model, nodeState, point, tierSpec)
		return
	end
	-- Prompt gather takes the whole node at once (stops early when the bag is full).
	for _ = 1, 20 do
		if applyNodeHit(player, model, nodeState, point, tierSpec) <= 0 then
			break
		end
		if model:GetAttribute("Depleted") == true then
			break
		end
	end
end

-- ---------------------------------------------------------------------------
-- Spawning
-- ---------------------------------------------------------------------------

local function getFolder(): Folder
	local existing = resourceFolder
	if existing and existing.Parent then
		return existing
	end
	local runtime = workspace:FindFirstChild("Runtime")
	if not runtime then
		local created = Instance.new("Folder")
		created.Name = "Runtime"
		created.Parent = workspace
		runtime = created
	end
	local folder = Instance.new("Folder")
	folder.Name = "Resources"
	folder.Parent = runtime
	resourceFolder = folder
	return folder
end

local function tooClose(positions: { Vector3 }, x: number, z: number, distance: number): boolean
	local limit = distance * distance
	for _, other in positions do
		local dx = other.X - x
		local dz = other.Z - z
		if dx * dx + dz * dz < limit then
			return true
		end
	end
	return false
end

-- Random dry-land point inside the zone, outside safe/no-build zones, away from beach spawns
-- and other nodes. Returns nil if no valid spot was found in a few attempts.
local function findSpot(
	zone: WorldConfig.Zone,
	placed: { Vector3 },
	spawnPoints: { Vector3 }
): Vector3?
	for _ = 1, PLACEMENT_ATTEMPTS do
		local radius = zone.Radius * math.sqrt(rng:NextNumber())
		local angle = rng:NextNumber(0, math.pi * 2)
		local x = zone.Center.X + math.cos(angle) * radius
		local z = zone.Center.Y + math.sin(angle) * radius

		local owner = WorldConfig.ZoneAt(x, z)
		if owner and (owner.Safe or owner.NoBuild) then
			continue
		end
		if tooClose(placed, x, z, config.MinNodeSpacing) then
			continue
		end
		if tooClose(spawnPoints, x, z, config.SpawnZoneClearance) then
			continue
		end
		local hit = groundRaycast(x, z)
		if
			hit
			and hit.Material ~= Enum.Material.Water
			and hit.Position.Y > WorldConfig.SeaLevel + 1
		then
			return hit.Position
		end
	end
	return nil
end

local function spawnNode(spec: ResourceConfig.NodeSpec, zone: WorldConfig.Zone, ground: Vector3)
	local model, anchor = buildModel(spec.NodeType, ground, rng:NextNumber(0, math.pi * 2))
	nodeCounter += 1
	local nodeId = `{spec.NodeType}_{nodeCounter}`
	model:SetAttribute("NodeId", nodeId)
	model:SetAttribute("NodeType", spec.NodeType)
	model:SetAttribute("Health", spec.MaxHealth)
	model:SetAttribute("MaxHealth", spec.MaxHealth)
	model:SetAttribute("Depleted", false)
	model:SetAttribute("ZoneId", zone.Id)
	model:SetAttribute("IslandId", WorldConfig.IslandId)

	nodes[model] = { spec = spec, zoneId = zone.Id, nodeId = nodeId }
	-- Trees and rocks are hit with the held tool. Every other node is gathered with a prompt:
	-- E on keyboard, X on gamepad, the on-screen prompt button on touch.
	if not PHYSICAL_DROP_TYPES[spec.NodeType] then
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Gather"
		prompt.ObjectText = spec.ItemId
		prompt.KeyboardKeyCode = Enum.KeyCode.E
		prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = config.MaxGatherDistance
		prompt.RequiresLineOfSight = false
		prompt:SetAttribute("ActionKey", "gather.action." .. spec.NodeType)
		prompt:SetAttribute("NameKey", "item." .. spec.ItemId)
		prompt.Parent = anchor
		prompt.Triggered:Connect(function(player: Player)
			local ok, err = pcall(gatherAttempt, player, nil, model)
			if not ok then
				warn(`[ResourceService] prompt gather failed: {err}`)
			end
		end)
	end
	CollectionService:AddTag(model, TAG)
	model.Parent = getFolder()
end

function ResourceService.Init()
	feedbackRemote = Remotes.get("GatherFeedback")
	gatherRemote = Remotes.get("GatherRequest")
	nodeRemote = Remotes.get("NodeHit")
end

function ResourceService.Start()
	gatherRemote.OnServerEvent:Connect(function(player: Player, aim: unknown)
		local ok, err = pcall(gatherAttempt, player, aim)
		if not ok then
			warn(`[ResourceService] gather request failed: {err}`)
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		limiter:clear(player)
		dropLimiter:clear(player)
		lastGather[player] = nil
		softCap[player] = nil
	end)
end

-- Spawns every zone's nodes (counts from ResourceConfig.ZoneNodes) and opens gathering.
-- Needs the graybox from WorldBuilder: zones come from the tagged ResourceZone markers.
function ResourceService.SpawnNodes(): number
	ResourceService.Reset()

	local spawnPoints: { Vector3 } = {}
	for _, instance in CollectionService:GetTagged("SpawnZone") do
		if instance:IsA("BasePart") then
			table.insert(spawnPoints, instance.Position)
		end
	end

	local placed: { Vector3 } = {}
	local total = 0
	for _, marker in CollectionService:GetTagged("ResourceZone") do
		local zoneId = marker:GetAttribute("ZoneId")
		if
			typeof(zoneId) ~= "string"
			or marker:GetAttribute("IslandId") ~= WorldConfig.IslandId
		then
			continue
		end
		local zone = WorldConfig.GetZone(zoneId)
		local counts = ResourceConfig.ZoneNodes[zoneId]
		if not zone or not counts then
			continue
		end
		for nodeType, count in counts do
			local spec = ResourceConfig.GetNode(nodeType)
			if not spec then
				warn(`[ResourceService] unknown node type "{nodeType}" in zone {zoneId}`)
				continue
			end
			for _ = 1, count do
				local ground = findSpot(zone, placed, spawnPoints)
				if ground then
					table.insert(placed, ground)
					spawnNode(spec, zone, ground)
					total += 1
				end
			end
		end
	end

	if total == 0 then
		warn("[ResourceService] no nodes spawned; build the graybox first (README, World graybox)")
	end
	gatheringOpen = true
	return total
end

-- Closed outside a running session (SessionService opens it with SpawnNodes, closes on End).
function ResourceService.SetGatheringOpen(open: boolean)
	gatheringOpen = open
end

-- Session wipe: destroys all nodes and drops caches. Pending respawn timers become no-ops.
function ResourceService.Reset()
	generation += 1
	nodeCounter = 0
	gatheringOpen = false
	for model in nodes do
		model:Destroy()
	end
	table.clear(nodes)
	table.clear(pendingYield)
	for _, drop in drops do
		drop.model:Destroy()
	end
	table.clear(drops)
	dropCounter = 0
	if dropFolder then
		dropFolder:Destroy()
		dropFolder = nil
	end
	local folder = resourceFolder
	if folder then
		folder:Destroy()
		resourceFolder = nil
	end
	table.clear(lastGather)
	table.clear(softCap)
end

function ResourceService.GetNodeCount(): number
	local count = 0
	for _ in nodes do
		count += 1
	end
	return count
end

return ResourceService
