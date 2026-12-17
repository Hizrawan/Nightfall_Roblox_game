--!strict
-- BuildingService (GDD Bab 9.2, 9.3, 12.3, 19.3.10): modular base building. Server-authoritative:
-- the client sends a piece type and the world position the player is aiming at; the server snaps
-- it to the 8x8 grid (BuildingConfig.Snap, the same function the ghost preview uses) and checks
-- everything below with no yields between the checks and the changes, so two simultaneous
-- placements cannot both take the same slot or the same materials.
-- Pieces (M7 MVP): Foundation, Wall, Door, Roof. Storage needs StorageService (later); Campfire and
-- Workbench are still placed by StationService (see its header). Window/Stairs/Fence are Phase 2.
-- Placement rules: session running, player has a group and a living character within BuildReach,
-- the group's base is Active and the player is Builder or Owner on it, the piece centre is inside
-- the claim radius and outside Safe / NoBuild zones, the slot is free, the base is under
-- MaxPiecesPerBase, the materials are in the bag, and the piece is supported:
--   Foundation: dry ground, a flat enough 8x8 patch, no resource node / station on the cell, and
--               not more than MaxStepHeight higher or lower than a neighbouring foundation.
--   Wall, Door: at least one of the two cells beside the edge has a foundation.
--   Roof:       a foundation under the cell and at least one wall or door on its edges.
-- Destruction: a destroyed piece takes down what depended on it (foundation -> walls and roof,
-- wall -> roofs left without walls); collapsed pieces refund nothing. Demolish refunds
-- RefundFraction of the cost. Damage only lands during Raid Active (GDD 12.3) via DamagePiece,
-- which CombatService (M9) and the raid (M11) will call. Release (BaseService.Released) decays
-- every piece of the base by ReleaseDecayFraction of its max HP (GDD 8.5); whoever claims the
-- spot next adopts the standing pieces inside their claim radius (BaseService.Claimed).
-- Instances live under Workspace/Runtime/Structures, tagged `BuildingPiece`, with attributes
-- PieceId, PieceType, BaseId, OwnerGroupId, IslandId, GridKey, SurfaceY, Health, MaxHealth
-- (+ Open on doors). SessionService commands this service (SetOpen / Reset).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local ClassMath = require(ReplicatedStorage.Shared.ClassMath)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local GroundProbe = require(ServerScriptService.Systems.GroundProbe)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local ClassModifiers = require(ServerScriptService.Systems.ClassModifiers)
local ActionAnim = require(ServerScriptService.Systems.ActionAnim)
local BaseService = require(ServerScriptService.Services.BaseService)
local GroupService = require(ServerScriptService.Services.GroupService)
local InventoryService = require(ServerScriptService.Services.InventoryService)
local PhaseService = require(ServerScriptService.Services.PhaseService)

local TAG = "BuildingPiece"
local OBSTACLE_TAGS: { string } = { "ResourceNode", "CraftingStation" }

local config = GameConfig.Building
local GRID = config.GridSize

type Piece = {
	id: string,
	pieceType: string,
	def: BuildingConfig.PieceDef,
	key: string,
	slot: BuildingConfig.Slot,
	baseId: string,
	groupId: string,
	health: number,
	maxHealth: number,
	paid: { [string]: number },
	surfaceY: number, -- Foundation: top of the slab. Wall / Door: where the wall starts. Roof: its underside.
	model: Model,
	doorOpen: boolean,
	doorClosedCFrame: CFrame?,
	doorOpenCFrame: CFrame?,
	doorHinge: Vector3?, -- template doors: world point on the hinge axis (open = rotate closed about it)
}

type Plan = {
	def: BuildingConfig.PieceDef,
	cost: { [string]: number },
	slot: BuildingConfig.Slot,
	key: string,
	group: Types.GroupData,
	base: Types.BaseData,
	surfaceY: number,
	centerX: number,
	centerZ: number,
}

local pieces: { [string]: Piece } = {}
local pieceByKey: { [string]: string } = {} -- grid key -> piece id
local nextPieceNumber = 0
local open = false
local structureFolder: Folder? = nil
local lastNotice: { [string]: number } = {} -- baseId -> os.clock() of the last damage notice

local placeLimiter = RateLimiter.new(config.PlaceRateLimit.Max, config.PlaceRateLimit.Window)
local demolishLimiter =
	RateLimiter.new(config.DemolishRateLimit.Max, config.DemolishRateLimit.Window)
local doorLimiter = RateLimiter.new(config.DoorRateLimit.Max, config.DoorRateLimit.Window)
local resultRemote: RemoteEvent
local stateRemote: RemoteEvent

local BuildingService = {}

-- Fires (pieceId: string, pieceType: string, baseId: string, builder: Player) after a piece is placed.
BuildingService.PiecePlaced = Signal.new()
-- Fires (pieceId: string, pieceType: string, baseId: string, reason: string) after a piece is
-- removed: Demolished, Damage, Collapsed. Storage (later) listens here to drop its contents.
BuildingService.PieceDestroyed = Signal.new()

local function respond(
	player: Player,
	action: "Place" | "Demolish" | "Door",
	ok: boolean,
	pieceType: string?,
	reason: string?
)
	local payload: Types.BuildResultPayload =
		{ action = action, ok = ok, pieceType = pieceType, reason = reason }
	resultRemote:FireClient(player, payload)
end

local function notifyGroup(groupId: string, payload: Types.PieceStatePayload)
	local group = GroupService.GetGroupById(groupId)
	if not group then
		return
	end
	for _, member in GroupService.GetMemberPlayers(group) do
		stateRemote:FireClient(member, payload)
	end
end

local function getFolder(): Folder
	local existing = structureFolder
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
	folder.Name = "Structures"
	folder.Parent = runtime
	structureFolder = folder
	return folder
end

local function pieceAtKey(key: string): Piece?
	local id = pieceByKey[key]
	return if id then pieces[id] else nil
end

local function foundationAt(gx: number, gz: number): Piece?
	return pieceAtKey(BuildingConfig.FoundationKey(gx, gz))
end

local function livingCharacter(player: Player): (Humanoid?, BasePart?)
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return nil, nil
	end
	return humanoid, root
end

local function flatDistance(a: Vector3, x: number, z: number): number
	return Vector3.new(a.X - x, 0, a.Z - z).Magnitude
end

-- A resource node or crafting station inside (or right beside) the cell blocks a foundation.
local function blockedByObstacle(centerX: number, centerZ: number): boolean
	local limit = GRID / 2 + config.ObstacleClearance
	for _, tag in OBSTACLE_TAGS do
		for _, instance in CollectionService:GetTagged(tag) do
			if instance:IsA("PVInstance") then
				local position = instance:GetPivot().Position
				if
					math.abs(position.X - centerX) < limit
					and math.abs(position.Z - centerZ) < limit
				then
					return true
				end
			end
		end
	end
	return false
end

-- Dry ground check for a foundation. Returns (surfaceY, nil) or (nil, reason).
local function foundationSurface(
	slot: BuildingConfig.Slot,
	centerX: number,
	centerZ: number
): (number?, string?)
	local half = GRID / 2
	local offsets: { Vector2 } = {
		Vector2.new(0, 0),
		Vector2.new(-half, -half),
		Vector2.new(half, -half),
		Vector2.new(-half, half),
		Vector2.new(half, half),
	}
	local lowest = math.huge
	local highest = -math.huge
	for _, offset in offsets do
		local hit = GroundProbe.Cast(centerX + offset.X, centerZ + offset.Y)
		if
			not hit
			or hit.Material == Enum.Material.Water
			or hit.Position.Y <= WorldConfig.SeaLevel + 1
		then
			return nil, "NoGround"
		end
		lowest = math.min(lowest, hit.Position.Y)
		highest = math.max(highest, hit.Position.Y)
	end
	if highest - lowest > config.MaxFoundationSpread then
		return nil, "TooUneven"
	end
	local surfaceY = highest + config.FoundationRise
	for _, step in { Vector2.new(1, 0), Vector2.new(-1, 0), Vector2.new(0, 1), Vector2.new(0, -1) } do
		local neighbour = foundationAt(slot.Gx + step.X, slot.Gz + step.Y)
		if neighbour and math.abs(neighbour.surfaceY - surfaceY) > config.MaxStepHeight then
			return nil, "TooUneven"
		end
	end
	if blockedByObstacle(centerX, centerZ) then
		return nil, "Blocked"
	end
	return surfaceY, nil
end

-- Every rule for one placement, without changing anything. Returns (plan, nil) or (nil, reason).
function BuildingService.ValidatePlacement(
	player: Player,
	pieceType: string,
	position: Vector3
): (Plan?, string?)
	if not open then
		return nil, "NotInSession"
	end
	local group = GroupService.GetGroupOf(player)
	if group == nil then
		return nil, "NoGroup"
	end
	if player:GetAttribute("CarryingFlag") == true then
		return nil, "CarryingFlag" -- set by CaptureFlagService (M14): carriers cannot build
	end
	local def = BuildingConfig.Get(pieceType)
	if not def then
		return nil, "UnknownPiece"
	end
	-- NaN and infinity both fail this comparison; so does a position far outside the world.
	if not (position.Magnitude < 100000) then
		return nil, "InvalidPosition"
	end
	local _, root = livingCharacter(player)
	if not root then
		return nil, "NoCharacter"
	end

	local slot = BuildingConfig.Snap(def, position)
	local key = BuildingConfig.Key(def, slot)
	if pieceByKey[key] ~= nil then
		return nil, "Occupied"
	end
	local centerX, centerZ = BuildingConfig.CenterXZ(slot)
	if flatDistance(root.Position, centerX, centerZ) > config.BuildReach then
		return nil, "TooFar"
	end
	local zone = WorldConfig.ZoneAt(centerX, centerZ)
	if zone and (zone.Safe or zone.NoBuild) then
		return nil, "NoBuildZone"
	end

	local base = BaseService.GetBaseOf(group)
	if not base then
		return nil, "NoBase"
	end
	if not BaseService.HasPermission(player, base, "Builder") then
		return nil, "NoPermission"
	end
	if flatDistance(base.claimPosition, centerX, centerZ) > base.claimRadius then
		return nil, "OutsideBase"
	end
	local covering = BaseService.GetBaseAt(Vector3.new(centerX, base.claimPosition.Y, centerZ))
	if covering and covering.id ~= base.id then
		return nil, "OutsideBase"
	end
	if #base.pieceIds >= config.MaxPiecesPerBase then
		return nil, "LimitReached"
	end

	local surfaceY: number
	if def.Id == "Foundation" then
		local y, reason = foundationSurface(slot, centerX, centerZ)
		if not y then
			return nil, reason
		end
		surfaceY = y
	elseif def.Slot == "Edge" then
		local best: number? = nil
		for _, cell in BuildingConfig.CellsOfEdge(slot) do
			local foundation = foundationAt(cell.Gx, cell.Gz)
			if foundation and (best == nil or foundation.surfaceY > best) then
				best = foundation.surfaceY
			end
		end
		if best == nil then
			return nil, "NeedFoundation"
		end
		surfaceY = best
	else -- Roof
		local foundation = foundationAt(slot.Gx, slot.Gz)
		if not foundation then
			return nil, "NeedFoundation"
		end
		local hasWall = false
		for _, edge in BuildingConfig.EdgesOfCell(slot.Gx, slot.Gz) do
			if pieceAtKey(BuildingConfig.EdgeKey(edge.Gx, edge.Gz, edge.Axis)) then
				hasWall = true
				break
			end
		end
		if not hasWall then
			return nil, "NeedWall"
		end
		surfaceY = foundation.surfaceY + config.WallHeight
	end

	local cost = ClassMath.Discount(def.Cost, ClassModifiers.Get(player, "BuildCostReduction"))
	if not InventoryService.HasItems(player, cost) then
		return nil, "MissingMaterials"
	end
	return {
		def = def,
		cost = cost,
		slot = slot,
		key = key,
		group = group,
		base = base,
		surfaceY = surfaceY,
		centerX = centerX,
		centerZ = centerZ,
	},
		nil
end

local function addPart(
	model: Model,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cframe
	part.Color = color
	part.Material = material
	part.Anchored = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = model
	return part
end

local WOOD = Color3.fromRGB(150, 110, 70)
local DARK_WOOD = Color3.fromRGB(105, 74, 48)
local STONE = Color3.fromRGB(122, 118, 110)

-- A designer template in ServerStorage.BuildingModels (PropModelInstaller) wins over the graybox.
-- Template pivots are authored: Foundation bottom-centre, Wall/Door the foundation-top line (the
-- skirt hangs below), Roof bottom-centre -- exactly the frames used here.
local function buildingTemplate(pieceId: string): Model?
	local folder = ServerStorage:FindFirstChild("BuildingModels")
	local template = folder and folder:FindFirstChild(pieceId)
	if template and template:IsA("Model") then
		return template
	end
	return nil
end

-- Graybox visuals; real models replace them later (GDD Bab 18.2). Returns the model and, for
-- doors, the panel's closed and open CFrames (templates return the hinge point instead of open).
local function buildModel(plan: Plan): (Model, CFrame?, CFrame?, Vector3?)
	local def = plan.def
	local slot = plan.slot
	local template = buildingTemplate(def.Id)
	if template then
		local clone = template:Clone()
		clone.Name = def.Id
		for _, descendant in clone:GetDescendants() do
			if descendant:IsA("BasePart") then
				descendant.Anchored = true
				descendant.CanTouch = false
			end
		end
		local frame: CFrame
		if def.Id == "Foundation" then
			frame =
				CFrame.new(plan.centerX, plan.surfaceY - config.FoundationThickness, plan.centerZ)
		elseif def.Id == "Roof" then
			frame = CFrame.new(plan.centerX, plan.surfaceY, plan.centerZ)
		else
			frame = CFrame.new(plan.centerX, plan.surfaceY, plan.centerZ)
				* (if slot.Axis == "Z" then CFrame.Angles(0, math.pi / 2, 0) else CFrame.new())
		end
		clone:PivotTo(frame)
		if def.Id == "Door" then
			local panel = clone:FindFirstChild("Panel")
			local hinge = frame * Vector3.new(-config.DoorWidth / 2, config.DoorHeight / 2, 0)
			if panel and panel:IsA("BasePart") then
				return clone, panel.CFrame, nil, hinge
			end
			warn("[BuildingService] Door template has no Panel part; using it as a static door")
			return clone, nil, nil, nil
		end
		return clone, nil, nil, nil
	end
	local model = Instance.new("Model")
	model.Name = def.Id
	local main: Part
	local closedCFrame: CFrame? = nil
	local openCFrame: CFrame? = nil

	if def.Id == "Foundation" then
		main = addPart(
			model,
			"Slab",
			Vector3.new(GRID, config.FoundationThickness, GRID),
			CFrame.new(plan.centerX, plan.surfaceY - config.FoundationThickness / 2, plan.centerZ),
			STONE,
			Enum.Material.Slate
		)
	elseif def.Id == "Roof" then
		main = addPart(
			model,
			"Roof",
			Vector3.new(GRID, config.RoofThickness, GRID),
			CFrame.new(plan.centerX, plan.surfaceY + config.RoofThickness / 2, plan.centerZ),
			DARK_WOOD,
			Enum.Material.Wood
		)
	else
		-- Walls and doors are built in a local frame (width along X, thickness along Z) and
		-- turned a quarter for edges that run along Z. The skirt reaches down into the lower
		-- of two neighbouring foundations so a height step never shows a gap.
		local frame = CFrame.new(plan.centerX, plan.surfaceY, plan.centerZ)
			* (if slot.Axis == "Z" then CFrame.Angles(0, math.pi / 2, 0) else CFrame.new())
		local height = config.WallHeight
		local skirt = config.MaxStepHeight
		local thickness = config.WallThickness
		local totalHeight = height + skirt
		local midY = (height - skirt) / 2
		if def.Id == "Wall" then
			main = addPart(
				model,
				"Wall",
				Vector3.new(GRID, totalHeight, thickness),
				frame * CFrame.new(0, midY, 0),
				WOOD,
				Enum.Material.WoodPlanks
			)
		else -- Door: two pillars, a lintel and the panel that opens
			local doorWidth = config.DoorWidth
			local doorHeight = config.DoorHeight
			local pillarWidth = (GRID - doorWidth) / 2
			for _, side in { -1, 1 } do
				addPart(
					model,
					"Pillar",
					Vector3.new(pillarWidth, totalHeight, thickness),
					frame * CFrame.new(side * (doorWidth + pillarWidth) / 2, midY, 0),
					WOOD,
					Enum.Material.WoodPlanks
				)
			end
			addPart(
				model,
				"Lintel",
				Vector3.new(doorWidth, height - doorHeight, thickness),
				frame * CFrame.new(0, doorHeight + (height - doorHeight) / 2, 0),
				WOOD,
				Enum.Material.WoodPlanks
			)
			closedCFrame = frame * CFrame.new(0, doorHeight / 2, 0)
			-- Swings a quarter turn about the hinge edge (visual only; an open door is not solid).
			openCFrame = frame
				* CFrame.new(-doorWidth / 2, 0, 0)
				* CFrame.Angles(0, -math.pi / 2, 0)
				* CFrame.new(doorWidth / 2, doorHeight / 2, 0)
			main = addPart(
				model,
				"Panel",
				Vector3.new(doorWidth - 0.1, doorHeight, thickness * 0.7),
				closedCFrame :: CFrame,
				DARK_WOOD,
				Enum.Material.Wood
			)
		end
	end
	model.PrimaryPart = main
	return model, closedCFrame, openCFrame
end

local function setHealth(piece: Piece, health: number)
	piece.health = health
	piece.model:SetAttribute("Health", health)
end

local function setDoorOpen(piece: Piece, isOpen: boolean)
	local panel = piece.model:FindFirstChild("Panel")
	local target = piece.doorClosedCFrame
	if isOpen then
		if piece.doorOpenCFrame then
			target = piece.doorOpenCFrame
		elseif piece.doorHinge and piece.doorClosedCFrame then
			-- Template doors swing the same way as the graybox: -90 degrees about the hinge line.
			local hinge = piece.doorHinge
			target = CFrame.new(hinge)
				* CFrame.Angles(0, -math.pi / 2, 0)
				* CFrame.new(-hinge)
				* piece.doorClosedCFrame
		end
	end
	if not panel or not panel:IsA("BasePart") or not target then
		return
	end
	piece.doorOpen = isOpen
	panel.CFrame = target
	panel.CanCollide = not isOpen
	piece.model:SetAttribute("Open", isOpen)
end

local function toggleDoor(player: Player, piece: Piece)
	if not doorLimiter:check(player) then
		return
	end
	if not open or pieces[piece.id] ~= piece then
		return
	end
	local _, root = livingCharacter(player)
	if not root then
		return
	end
	local pivot = piece.model:GetPivot().Position
	if flatDistance(root.Position, pivot.X, pivot.Z) > config.DoorReach then
		return
	end
	-- Owners' doors answer to Access and above; a Released base's doors answer to anyone.
	local base = BaseService.GetBaseById(piece.baseId)
	if
		base
		and base.state == "Active"
		and not BaseService.HasPermission(player, base, "Access")
	then
		respond(player, "Door", false, piece.pieceType, "NoPermission")
		return
	end
	setDoorOpen(piece, not piece.doorOpen)
	ActionAnim.Player(player, "Interact")
end

local function attachDoorPrompt(piece: Piece)
	local panel = piece.model:FindFirstChild("Panel")
	if not panel or not panel:IsA("BasePart") then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Open / close"
	prompt.ObjectText = "Door"
	-- The server cannot know the player's language: the client swaps in Locale text (see
	-- ResourceController, which rewrites prompts that carry these attributes).
	prompt:SetAttribute("ActionKey", "door.toggle")
	prompt:SetAttribute("NameKey", "piece.Door")
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = false
	prompt.Parent = panel
	prompt.Triggered:Connect(function(player: Player)
		toggleDoor(player, piece)
	end)
end

local function stampModel(piece: Piece)
	local model = piece.model
	model:SetAttribute("PieceId", piece.id)
	model:SetAttribute("PieceType", piece.pieceType)
	model:SetAttribute("BaseId", piece.baseId)
	model:SetAttribute("OwnerGroupId", piece.groupId)
	model:SetAttribute("IslandId", WorldConfig.IslandId)
	model:SetAttribute("GridKey", piece.key)
	model:SetAttribute("SurfaceY", piece.surfaceY)
	model:SetAttribute("Health", piece.health)
	model:SetAttribute("MaxHealth", piece.maxHealth)
	if piece.pieceType == "Door" then
		model:SetAttribute("Open", piece.doorOpen)
	end
end

-- Takes the cost from the bag. All-or-nothing: if anything is missing, what was already taken is
-- put back (it cannot fail after HasItems passed, because nothing yields in between).
local function charge(player: Player, cost: { [string]: number }): boolean
	local taken: { { itemId: string, qty: number } } = {}
	for itemId, qty in cost do
		if InventoryService.RemoveItem(player, itemId, qty) then
			table.insert(taken, { itemId = itemId, qty = qty })
		else
			for _, entry in taken do
				InventoryService.AddItem(player, entry.itemId, entry.qty)
			end
			return false
		end
	end
	return true
end

-- Places a piece for the player. Returns (true, nil) or (false, reasonCode).
function BuildingService.PlacePiece(
	player: Player,
	pieceType: string,
	position: Vector3
): (boolean, string?)
	local plan, reason = BuildingService.ValidatePlacement(player, pieceType, position)
	if not plan then
		return false, reason
	end
	-- Validated and nothing above yields: take the materials, then create the piece.
	if not charge(player, plan.cost) then
		return false, "MissingMaterials"
	end

	nextPieceNumber += 1
	local model, closed, openFrame, hinge = buildModel(plan)
	-- L12: Builder gives the pieces they place more HP.
	local health =
		math.floor(plan.def.Health * (1 + ClassModifiers.Get(player, "PieceHealth")) + 0.5)
	local piece: Piece = {
		id = `P{nextPieceNumber}`,
		pieceType = plan.def.Id,
		def = plan.def,
		key = plan.key,
		slot = plan.slot,
		baseId = plan.base.id,
		groupId = plan.group.id,
		health = health,
		maxHealth = health,
		paid = plan.cost,
		surfaceY = plan.surfaceY,
		model = model,
		doorOpen = false,
		doorClosedCFrame = closed,
		doorOpenCFrame = openFrame,
		doorHinge = hinge,
	}
	stampModel(piece)
	CollectionService:AddTag(model, TAG)
	pieces[piece.id] = piece
	pieceByKey[piece.key] = piece.id
	table.insert(plan.base.pieceIds, piece.id)
	if piece.pieceType == "Door" then
		attachDoorPrompt(piece)
	end
	model.Parent = getFolder()
	ActionAnim.Player(player, "Build")
	BuildingService.PiecePlaced:Fire(piece.id, piece.pieceType, piece.baseId, player)
	return true, nil
end

-- True while the piece still has what it stands on.
local function isSupported(piece: Piece): boolean
	local slot = piece.slot
	if piece.pieceType == "Foundation" then
		return true
	elseif piece.def.Slot == "Edge" then
		for _, cell in BuildingConfig.CellsOfEdge(slot) do
			if foundationAt(cell.Gx, cell.Gz) then
				return true
			end
		end
		return false
	end
	-- Roof
	if not foundationAt(slot.Gx, slot.Gz) then
		return false
	end
	for _, edge in BuildingConfig.EdgesOfCell(slot.Gx, slot.Gz) do
		if pieceAtKey(BuildingConfig.EdgeKey(edge.Gx, edge.Gz, edge.Axis)) then
			return true
		end
	end
	return false
end

-- Pieces that may have lost their support because `removed` is gone.
local function dependentsOf(removed: Piece): { Piece }
	local found: { Piece } = {}
	local slot = removed.slot
	local function add(piece: Piece?)
		if piece then
			table.insert(found, piece)
		end
	end
	if removed.pieceType == "Foundation" then
		for _, edge in BuildingConfig.EdgesOfCell(slot.Gx, slot.Gz) do
			add(pieceAtKey(BuildingConfig.EdgeKey(edge.Gx, edge.Gz, edge.Axis)))
		end
		add(pieceAtKey(BuildingConfig.RoofKey(slot.Gx, slot.Gz)))
	elseif removed.def.Slot == "Edge" then
		for _, cell in BuildingConfig.CellsOfEdge(slot) do
			add(pieceAtKey(BuildingConfig.RoofKey(cell.Gx, cell.Gz)))
		end
	end
	return found
end

-- Removes one piece from every table and from the world (no cascade).
local function removePiece(piece: Piece, reason: string)
	pieces[piece.id] = nil
	if pieceByKey[piece.key] == piece.id then
		pieceByKey[piece.key] = nil
	end
	local base = BaseService.GetBaseById(piece.baseId)
	if base then
		local index = table.find(base.pieceIds, piece.id)
		if index then
			table.remove(base.pieceIds, index)
		end
	end
	piece.model:Destroy()
	BuildingService.PieceDestroyed:Fire(piece.id, piece.pieceType, piece.baseId, reason)
end

-- Destroys a piece and everything that collapses with it. `reason` is Demolished or Damage;
-- pieces that fall because their support went report Collapsed.
function BuildingService.DestroyPiece(pieceId: string, reason: string): boolean
	local first = pieces[pieceId]
	if not first then
		return false
	end
	local groupId = first.groupId
	local removedList: { Piece } = { first }
	removePiece(first, reason)
	local index = 1
	while index <= #removedList do
		local gone = removedList[index]
		index += 1
		for _, dependent in dependentsOf(gone) do
			if pieces[dependent.id] == dependent and not isSupported(dependent) then
				table.insert(removedList, dependent)
				removePiece(dependent, "Collapsed")
			end
		end
	end
	for position, piece in removedList do
		local payload: Types.PieceStatePayload = {
			event = if position == 1 and reason == "Demolished" then "Demolished" else "Destroyed",
			pieceId = piece.id,
			pieceType = piece.pieceType,
			reason = if position == 1 then reason else "Collapsed",
		}
		notifyGroup(groupId, payload)
	end
	return true
end

-- Structure damage (GDD 12.3): only valid during Raid Active. `_source` is the attacker for
-- later kill credit / raid statistics. Returns (true, remainingHealth) or (false, nil).
function BuildingService.DamagePiece(
	pieceId: string,
	amount: number,
	_source: Player?
): (boolean, number?)
	if not open or not PhaseService.IsRaidActive() then
		return false, nil
	end
	local piece = pieces[pieceId]
	if not piece or amount ~= amount or amount <= 0 then
		return false, nil
	end
	local remaining = math.max(0, piece.health - amount)
	if remaining <= 0 then
		BuildingService.DestroyPiece(pieceId, "Damage")
		return true, 0
	end
	setHealth(piece, remaining)
	-- Rate-limited "your base is under attack" notice (GDD 12.3).
	local now = os.clock()
	local last = lastNotice[piece.baseId]
	if last == nil or now - last >= config.DamageNoticeInterval then
		lastNotice[piece.baseId] = now
		notifyGroup(piece.groupId, {
			event = "Damaged",
			pieceId = piece.id,
			pieceType = piece.pieceType,
			health = remaining,
		})
	end
	return true, remaining
end

-- Restores HP up to the maximum. No remote yet: the repair tool is PROPOSED (GDD 12.3, a
-- hammer or the Workbench) and arrives with its item.
function BuildingService.RepairPiece(pieceId: string, amount: number): boolean
	local piece = pieces[pieceId]
	if not piece or amount ~= amount or amount <= 0 then
		return false
	end
	setHealth(piece, math.min(piece.maxHealth, piece.health + amount))
	return true
end

-- Builder / Owner removal of a piece of their base, with a partial refund.
function BuildingService.Demolish(player: Player, pieceId: string): (boolean, string?)
	if not open then
		return false, "NotInSession"
	end
	local group = GroupService.GetGroupOf(player)
	if group == nil then
		return false, "NoGroup"
	end
	if player:GetAttribute("CarryingFlag") == true then
		return false, "CarryingFlag"
	end
	local piece = pieces[pieceId]
	if not piece then
		return false, "NotFound"
	end
	local _, root = livingCharacter(player)
	if not root then
		return false, "NoCharacter"
	end
	local pivot = piece.model:GetPivot().Position
	if flatDistance(root.Position, pivot.X, pivot.Z) > config.BuildReach then
		return false, "TooFar"
	end
	local base = BaseService.GetBaseById(piece.baseId)
	if not base or not BaseService.HasPermission(player, base, "Builder") then
		return false, "NoPermission"
	end

	for itemId, qty in piece.paid do -- what was really paid, so a discount cannot be farmed
		local refund = math.floor(qty * config.RefundFraction)
		if refund > 0 then
			InventoryService.AddItem(player, itemId, refund) -- a full bag loses the overflow
		end
	end
	BuildingService.DestroyPiece(pieceId, "Demolished")
	ActionAnim.Player(player, "Demolish")
	return true, nil
end

-- Number of pieces standing for a base.
function BuildingService.GetPieceCount(baseId: string): number
	local base = BaseService.GetBaseById(baseId)
	return if base then #base.pieceIds else 0
end

-- GDD 8.5: a Released base's structures stay up but lose ReleaseDecayFraction of their max HP.
local function onBaseReleased(base: Types.BaseData, _reason: string)
	for _, pieceId in base.pieceIds do
		local piece = pieces[pieceId]
		if piece then
			local decayed = piece.health - piece.maxHealth * config.ReleaseDecayFraction
			setHealth(piece, math.max(1, decayed))
		end
	end
end

-- Whoever claims a spot next adopts the standing pieces of a Released base inside the new
-- claim radius (GDD 8.5: structures remain and the area can be claimed again).
local function onBaseClaimed(base: Types.BaseData)
	for _, piece in pieces do
		local old = BaseService.GetBaseById(piece.baseId)
		if old and old.id ~= base.id and old.state == "Released" then
			local pivot = piece.model:GetPivot().Position
			if flatDistance(base.claimPosition, pivot.X, pivot.Z) <= base.claimRadius then
				local index = table.find(old.pieceIds, piece.id)
				if index then
					table.remove(old.pieceIds, index)
				end
				table.insert(base.pieceIds, piece.id)
				piece.baseId = base.id
				piece.groupId = base.ownerGroupId
				piece.model:SetAttribute("BaseId", base.id)
				piece.model:SetAttribute("OwnerGroupId", base.ownerGroupId)
			end
		end
	end
end

function BuildingService.Init()
	resultRemote = Remotes.get("BuildResult")
	stateRemote = Remotes.get("PieceStateChanged")
end

function BuildingService.Start()
	local placeRemote = Remotes.get("PlacePieceRequest")
	local demolishRemote = Remotes.get("DemolishPiece")

	placeRemote.OnServerEvent:Connect(
		function(player: Player, pieceType: unknown, position: unknown)
			if
				typeof(pieceType) ~= "string"
				or #pieceType > 16
				or typeof(position) ~= "Vector3"
			then
				return
			end
			if not placeLimiter:check(player) then
				return
			end
			local ok, reason = BuildingService.PlacePiece(player, pieceType, position)
			respond(player, "Place", ok, pieceType, reason)
		end
	)

	demolishRemote.OnServerEvent:Connect(function(player: Player, pieceId: unknown)
		if typeof(pieceId) ~= "string" or #pieceId > 16 then
			return
		end
		if not demolishLimiter:check(player) then
			return
		end
		local ok, reason = BuildingService.Demolish(player, pieceId)
		respond(player, "Demolish", ok, nil, reason)
	end)

	BaseService.Released:Connect(onBaseReleased)
	BaseService.Claimed:Connect(onBaseClaimed)

	Players.PlayerRemoving:Connect(function(player: Player)
		placeLimiter:clear(player)
		demolishLimiter:clear(player)
		doorLimiter:clear(player)
	end)
end

function BuildingService.SetOpen(isOpen: boolean)
	open = isOpen
end

-- Session wipe: forget every piece and remove the structures.
function BuildingService.Reset()
	open = false
	table.clear(pieces)
	table.clear(pieceByKey)
	table.clear(lastNotice)
	nextPieceNumber = 0
	local folder = structureFolder
	if folder then
		folder:Destroy()
		structureFolder = nil
	end
end

return BuildingService
