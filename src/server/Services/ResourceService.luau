--!strict
-- ResourceService (GDD Bab 6.3): spawns resource nodes at session start, validates gathering on
-- the server and respawns depleted nodes. Nodes are Models tagged `ResourceNode` with the
-- attributes NodeType, Health, MaxHealth, Depleted, ZoneId and IslandId, parented under
-- Workspace/Runtime/Resources (cleared on Wipe). Gathering uses a server-created
-- ProximityPrompt: the client only presses the prompt; distance, tool, cooldown, capacity and
-- yield are all decided here, and the client never sends a quantity.
-- SessionService commands this service (SpawnNodes / SetGatheringOpen / Reset), like SpawnService.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local ClassMath = require(ReplicatedStorage.Shared.ClassMath)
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

type NodeState = { spec: ResourceConfig.NodeSpec, zoneId: string }

local TAG = "ResourceNode"
local SOFT_CAP_WINDOW = 60
local PLACEMENT_ATTEMPTS = 40
local DEPLETED_TRANSPARENCY = 0.8

local config = GameConfig.Resources
local rng = Random.new()

local nodes: { [Model]: NodeState } = {}
local lastGather: { [Player]: number } = {}
local softCap: { [Player]: { count: number, resetAt: number } } = {}
local limiter = RateLimiter.new(config.RateLimit.Max, config.RateLimit.Window)
local feedbackRemote: RemoteEvent
local gatheringOpen = false
local generation = 0 -- bumped on Reset so stale respawn timers do nothing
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
			descendant.Transparency = if depleted then DEPLETED_TRANSPARENCY else 0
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
-- Gathering
-- ---------------------------------------------------------------------------

local function respawnDelay(spec: ResourceConfig.NodeSpec): number
	local jitter = (rng:NextNumber() * 2 - 1) * config.RespawnJitter
	return math.clamp(spec.Respawn * (1 + jitter), config.Respawn.Min, config.Respawn.Max)
end

local function deplete(model: Model, spec: ResourceConfig.NodeSpec)
	model:SetAttribute("Health", 0)
	model:SetAttribute("Depleted", true)
	setDepletedVisual(model, true)

	local token = generation
	task.delay(respawnDelay(spec), function()
		if token ~= generation or model.Parent == nil then
			return
		end
		model:SetAttribute("Health", spec.MaxHealth)
		model:SetAttribute("Depleted", false)
		setDepletedVisual(model, false)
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

local function onTriggered(player: Player, model: Model)
	if not gatheringOpen then
		return
	end
	local state = nodes[model]
	if not state or model:GetAttribute("Depleted") == true then
		return
	end
	if not limiter:check(player) then
		return
	end
	-- Spectators (late joiners without a group) cannot gather.
	if GroupService.GetGroupOf(player) == nil then
		return
	end

	local spec = state.spec
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return
	end
	if (root.Position - model:GetPivot().Position).Magnitude > config.MaxGatherDistance then
		return
	end

	local now = os.clock()
	local last = lastGather[player]
	if
		last
		and now - last < config.GatherCooldown * (1 - ClassModifiers.Get(player, "GatherSpeed"))
	then
		return
	end

	-- Tool and tier: the correct tool must be HELD in the hand (equipped hotbar slot), owning it
	-- in the bag is not enough (GDD 6.3: bare hands only gather Fiber / Water). Nodes with a
	-- ToolClass therefore always need that class equipped; MinTier still checks the tool level.
	-- Two distinct failure codes so the client can say "you don't own one" vs "hold it first".
	local tier = 0
	local heldItemId: string? = nil
	if spec.ToolClass then
		local held = InventoryService.GetSelectedRef(player)
		local heldDef = if held then ItemConfig.Get(held.id) else nil
		if not heldDef or heldDef.ToolClass ~= spec.ToolClass then
			if InventoryService.GetBestToolTier(player, spec.ToolClass) == nil then
				sendFailure(player, spec.NodeType, "Need" .. spec.ToolClass)
			else
				sendFailure(player, spec.NodeType, "HoldTool")
			end
			return
		end
		tier = heldDef.Tier or 1
		if tier < spec.MinTier then
			sendFailure(player, spec.NodeType, "Need" .. spec.ToolClass)
			return
		end
		heldItemId = held and held.id or nil
	end
	local tierSpec = ResourceConfig.GetTier(tier) or ResourceConfig.GetTier(0)
	if not tierSpec then
		return
	end

	-- A full bag rejects the hit without hurting the node, so nothing is ever lost.
	local qty = yieldFor(player, spec, tierSpec.YieldMultiplier)
	if not InventoryService.CanAdd(player, spec.ItemId, qty) then
		sendFailure(player, spec.NodeType, "InventoryFull")
		return
	end
	local added = InventoryService.AddItem(player, spec.ItemId, qty)
	if added <= 0 then
		sendFailure(player, spec.NodeType, "InventoryFull")
		return
	end

	lastGather[player] = now
	local entry = softCap[player]
	if entry then
		entry.count += added
	end

	local currentHealth = model:GetAttribute("Health")
	local health = (if typeof(currentHealth) == "number" then currentHealth else spec.MaxHealth)
		- tierSpec.Power
	if health <= 0 then
		deplete(model, spec)
	else
		model:SetAttribute("Health", health)
	end

	local payload: Types.GatherFeedbackPayload =
		{ ok = true, nodeType = spec.NodeType, itemId = spec.ItemId, qty = added }
	feedbackRemote:FireClient(player, payload)
	ActionAnim.Player(player, "Gather", { nodeType = spec.NodeType, weaponId = heldItemId })
	ResourceService.Gathered:Fire(player, spec.NodeType, spec.ItemId, added)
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
	model:SetAttribute("NodeType", spec.NodeType)
	model:SetAttribute("Health", spec.MaxHealth)
	model:SetAttribute("MaxHealth", spec.MaxHealth)
	model:SetAttribute("Depleted", false)
	model:SetAttribute("ZoneId", zone.Id)
	model:SetAttribute("IslandId", WorldConfig.IslandId)

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = spec.NodeType
	prompt.ObjectText = spec.NodeType
	prompt.HoldDuration = config.PromptHoldDuration
	prompt.MaxActivationDistance = config.PromptDistance
	prompt.RequiresLineOfSight = false
	-- The client swaps these for localized text (ResourceController).
	prompt:SetAttribute("ActionKey", "gather.action." .. spec.NodeType)
	prompt:SetAttribute("NameKey", "node." .. spec.NodeType)
	prompt.Parent = anchor
	prompt.Triggered:Connect(function(player: Player)
		onTriggered(player, model)
	end)

	nodes[model] = { spec = spec, zoneId = zone.Id }
	CollectionService:AddTag(model, TAG)
	model.Parent = getFolder()
end

function ResourceService.Init()
	feedbackRemote = Remotes.get("GatherFeedback")
end

function ResourceService.Start()
	Players.PlayerRemoving:Connect(function(player: Player)
		limiter:clear(player)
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
	gatheringOpen = false
	for model in nodes do
		model:Destroy()
	end
	table.clear(nodes)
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
