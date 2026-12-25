--!strict
-- BuildingService (GDD Bab 9.2, 9.3, 12.3, 19.3.10; Phase 3 P3.5 Advanced Building):
-- modular, multi-storey base building. Server-authoritative: the client sends a piece type, the
-- world position it is aiming at, the target layer and (for directional pieces) a direction; the
-- server snaps it with BuildingConfig.Snap (the same function the ghost preview uses) and checks
-- every rule with no yields between the checks and the changes, so two simultaneous placements
-- cannot both take the same slot or the same materials.
-- Pieces: Foundation, Floor (upper storey), Wall, Door, Window, Roof, Stairs, Ramp, Ladder, Fence,
-- SpikeTrap, TorchPost, Turret, Watchtower (StorageChest needs StorageService, not included).
-- Placement rules: session running, player has a group and a living character within BuildReach
-- and within MaxVerticalReach of the target floor, the group's base is Active and the player is
-- Builder or Owner on it, the piece centre is inside the claim radius and outside Safe / NoBuild
-- zones, the slot is free, the base is under MaxPiecesPerBase, the materials are in the bag, and
-- BuildingConfig.CheckRules accepts the slot (support, layer limits, stair landings, tower volume).
--   Foundation: dry ground, a flat enough 8x8 patch, no resource node / station on the cell, and
--               not more than MaxStepHeight higher or lower than a neighbouring foundation.
--   Floor:      layer >= 1 on a foundation cell, needs a wall/edge piece at the layer below and
--               no roof / stairwell below it.
--   Wall/Window/Door/Fence/Ladder: on an edge of a cell that has a floor at that layer; Ladder
--               also needs the upper floor on one side of the edge (it climbs to it).
--   Roof:       on top of the walls of its layer; needs that layer's floor and an edge piece.
--   Stairs/Ramp: sit on a floor cell and rise one storey to a Floor on the adjacent landing cell;
--               the landing edge must be free and the cell above the stairs open.
--   Fixtures (SpikeTrap, TorchPost, Turret, Watchtower): stand on a floor cell; one fixture per
--               cell per layer. A Watchtower fills layers 0..2 of its cell.
-- Destruction: a destroyed piece takes down everything that loses its support (cascade to a
-- fixpoint over the base); collapsed pieces refund nothing. Demolish refunds RefundFraction of
-- the paid cost. Damage only lands during Raid Active (GDD 12.3) via DamagePiece. Release
-- (BaseService.Released) decays every piece by ReleaseDecayFraction; whoever claims the spot next
-- adopts the standing pieces inside their claim radius (BaseService.Claimed).
-- Instances live under Workspace/Runtime/Structures, tagged `BuildingPiece`, with attributes
-- PieceId, PieceType, BaseId, OwnerGroupId, IslandId, GridKey, Layer, SurfaceY, Health, MaxHealth
-- (+ Open on doors, Dir on directional pieces, Ammo on turrets). TorchPost models are also tagged
-- `TorchPost` (MonsterService reads them as light sources). SessionService commands this service
-- (SetOpen / Reset). DefenseService reads Turret/SpikeTrap pieces through GetDefensePieces and
-- SetPieceAmmo.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local PieceGrid = require(ReplicatedStorage.Shared.PieceGrid)
local ClassMath = require(ReplicatedStorage.Shared.ClassMath)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local GroundProbe = require(ServerScriptService.Systems.GroundProbe)
local GroundCover = require(ServerScriptService.Systems.GroundCover)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local ClassModifiers = require(ServerScriptService.Systems.ClassModifiers)
local ActionAnim = require(ServerScriptService.Systems.ActionAnim)
local BaseService = require(ServerScriptService.Services.BaseService)
local GroupService = require(ServerScriptService.Services.GroupService)
local InventoryService = require(ServerScriptService.Services.InventoryService)
local PhaseService = require(ServerScriptService.Services.PhaseService)
local ResourceService = require(ServerScriptService.Services.ResourceService)

local TAG = "BuildingPiece"
local TORCH_TAG = "TorchPost"
local OBSTACLE_TAGS: { string } = { "ResourceNode", "CraftingStation" }

local config = GameConfig.Building
local defenseConfig = GameConfig.Defense
local GRID = config.GridSize
local STORY = config.WallHeight
local FOUNDATION_THICKNESS = config.FoundationThickness
local FLOOR_THICKNESS = config.FloorThickness
local ROOF_THICKNESS = config.RoofThickness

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
	layer: number,
	dir: number?,
	surfaceY: number, -- walking surface (floor top) of this piece's layer
	centerX: number,
	centerZ: number,
	model: Model,
	ammo: number, -- Turret only
	doorOpen: boolean,
	doorClosedCFrame: CFrame?,
	doorOpenCFrame: CFrame?,
	doorHinge: Vector3?,
}

type Plan = {
	def: BuildingConfig.PieceDef,
	cost: { [string]: number },
	slot: BuildingConfig.Slot,
	key: string,
	group: Types.GroupData,
	base: Types.BaseData,
	surfaceY: number, -- levelY: floor top of the piece's layer
	layer: number,
	dir: number?,
	centerX: number,
	centerZ: number,
}

export type DefensePiece = {
	id: string,
	pieceType: string,
	baseId: string,
	groupId: string,
	model: Model,
	center: Vector3, -- cell centre on the walking surface of the piece's layer
	surfaceY: number,
	layer: number,
	dir: number,
}

local pieces: { [string]: Piece } = {}
local pieceGrid = PieceGrid.New() -- the same pieces by area, for searches around a point
local pieceByKey: { [string]: string } = {} -- grid key -> piece id
local nextPieceNumber = 0
local open = false
local structureFolder: Folder? = nil
local lastNotice: { [string]: number } = {} -- baseId -> os.clock() of the last damage notice

local placeLimiter = RateLimiter.new(config.PlaceRateLimit.Max, config.PlaceRateLimit.Window)
local demolishLimiter =
	RateLimiter.new(config.DemolishRateLimit.Max, config.DemolishRateLimit.Window)
local doorLimiter = RateLimiter.new(config.DoorRateLimit.Max, config.DoorRateLimit.Window)
local turretLoadLimiter = RateLimiter.new(
	defenseConfig.Turret.LoadRateLimit.Max,
	defenseConfig.Turret.LoadRateLimit.Window
)
local resultRemote: RemoteEvent
local stateRemote: RemoteEvent

local BuildingService = {}

-- Fires (pieceId: string, pieceType: string, baseId: string, builder: Player) after a piece is placed.
BuildingService.PiecePlaced = Signal.new()
-- Fires (pieceId: string, pieceType: string, baseId: string, reason: string) after a piece is
-- removed: Demolished, Damage, Collapsed. Storage (later) listens here to drop its contents.
BuildingService.PieceDestroyed = Signal.new()

type BuildAction = "Place" | "Demolish" | "Door" | "LoadAmmo"

local function respond(
	player: Player,
	action: BuildAction,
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

local function floorAt(layer: number, gx: number, gz: number): Piece?
	if layer == 0 then
		return foundationAt(gx, gz)
	end
	return pieceAtKey(BuildingConfig.FloorKey(layer, gx, gz))
end

-- Occupancy view of the internal tables for BuildingConfig.CheckRules / support checks.
local function occupancyQuery(): BuildingConfig.Query
	return {
		Foundation = function(gx: number, gz: number): boolean
			return foundationAt(gx, gz) ~= nil
		end,
		Floor = function(layer: number, gx: number, gz: number): boolean
			return pieceAtKey(BuildingConfig.FloorKey(layer, gx, gz)) ~= nil
		end,
		Edge = function(layer: number, gx: number, gz: number, axis: "X" | "Z"): boolean
			return pieceAtKey(BuildingConfig.EdgeKey(layer, gx, gz, axis)) ~= nil
		end,
		Roof = function(layer: number, gx: number, gz: number): boolean
			return pieceAtKey(BuildingConfig.RoofKey(layer, gx, gz)) ~= nil
		end,
		Fixture = function(layer: number, gx: number, gz: number): string?
			local piece = pieceAtKey(BuildingConfig.FixtureKey(layer, gx, gz))
			return if piece then piece.pieceType else nil
		end,
		FixtureDir = function(layer: number, gx: number, gz: number): number?
			local piece = pieceAtKey(BuildingConfig.FixtureKey(layer, gx, gz))
			return if piece then piece.dir else nil
		end,
	}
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
			-- Felled trees and broken rocks do not count: placing the foundation clears them.
			if instance:IsA("PVInstance") and instance:GetAttribute("Depleted") ~= true then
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
	local neighbours: { number } = {}
	for _, step in { Vector2.new(1, 0), Vector2.new(-1, 0), Vector2.new(0, 1), Vector2.new(0, -1) } do
		local neighbour = foundationAt(slot.Gx + step.X, slot.Gz + step.Y)
		if neighbour then
			table.insert(neighbours, neighbour.surfaceY)
		end
	end
	local surfaceY, reason = BuildingConfig.FoundationTop(lowest, highest, neighbours)
	if not surfaceY then
		return nil, reason
	end
	if blockedByObstacle(centerX, centerZ) then
		return nil, "Blocked"
	end
	return surfaceY, nil
end

-- Walking surface height of a validated slot (the top of the floor the piece stands on).
local function slotLevelY(def: BuildingConfig.PieceDef, slot: BuildingConfig.Slot): number?
	local layer = slot.Layer
	if def.KeyKind == "Foundation" then
		return nil -- computed by the ground probe in ValidatePlacement
	end
	if def.Slot == "Edge" then
		local best: number? = nil
		for _, cell in BuildingConfig.CellsOfEdge(slot) do
			local floor = floorAt(layer, cell.Gx, cell.Gz)
			if floor then
				local y = floor.surfaceY
				if best == nil or y > best then
					best = y
				end
			end
		end
		return best
	end
	local foundation = foundationAt(slot.Gx, slot.Gz)
	if not foundation then
		return nil
	end
	return foundation.surfaceY + layer * STORY
end

-- Every rule for one placement, without changing anything. Returns (plan, nil) or (nil, reason).
function BuildingService.ValidatePlacement(
	player: Player,
	pieceType: string,
	position: Vector3,
	layer: number?,
	dir: number?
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
	local requestedLayer = if typeof(layer) == "number" then layer else 0
	local requestedDir = if typeof(dir) == "number" then dir else 0
	if requestedLayer ~= requestedLayer or math.abs(requestedLayer) > 100 then
		return nil, "InvalidPosition"
	end
	if requestedDir ~= requestedDir or math.abs(requestedDir) > 1000 then
		return nil, "InvalidPosition"
	end
	local _, root = livingCharacter(player)
	if not root then
		return nil, "NoCharacter"
	end

	local slot = BuildingConfig.Snap(def, position, requestedLayer, requestedDir)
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

	local allowed, ruleReason = BuildingConfig.CheckRules(def, slot, occupancyQuery())
	if not allowed then
		return nil, ruleReason
	end

	local levelY: number
	if def.Id == "Foundation" then
		local y, reason = foundationSurface(slot, centerX, centerZ)
		if not y then
			return nil, reason
		end
		levelY = y
	else
		local y = slotLevelY(def, slot)
		if y == nil then
			return nil,
				if def.Slot == "Edge" and slot.Layer > 0 then "NeedFloor" else "NeedFoundation"
		end
		levelY = y :: number
	end
	-- P3.5: a builder can reach the target floor level, not only horizontally.
	if math.abs(root.Position.Y - levelY) > config.MaxVerticalReach then
		return nil, "TooFar"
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
		surfaceY = levelY,
		layer = slot.Layer,
		dir = slot.Dir,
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

local function addVisual(
	model: Model,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material
): Part
	local part = addPart(model, name, size, cframe, color, material)
	part.CanCollide = false
	return part
end

local WOOD = Color3.fromRGB(150, 110, 70)
local DARK_WOOD = Color3.fromRGB(105, 74, 48)
local STONE = Color3.fromRGB(122, 118, 110)
local IRON = Color3.fromRGB(96, 100, 108)
local CLOTH = Color3.fromRGB(150, 52, 44)
local GLOW = Color3.fromRGB(255, 150, 60)

-- A designer template in ServerStorage.BuildingModels (PropModelInstaller) wins over the graybox.
local function buildingTemplate(pieceId: string): Model?
	local folder = ServerStorage:FindFirstChild("BuildingModels")
	local template = folder and folder:FindFirstChild(pieceId)
	if template and template:IsA("Model") then
		return template
	end
	return nil
end

-- Scales a template vertically about its authored bottom origin (used to turn the Foundation
-- slab into a thin upper Floor and to double the half-height Ramp into a full-storey ramp).
local function scaleTemplateY(clone: Model, factor: number)
	for _, descendant in clone:GetDescendants() do
		if descendant:IsA("BasePart") then
			local position = descendant.CFrame.Position
			local size = descendant.Size
			descendant.Size = Vector3.new(size.X, size.Y * factor, size.Z)
			descendant.CFrame = CFrame.new(position.X, position.Y * factor, position.Z)
				* (descendant.CFrame - position)
		end
	end
end

local function addTorchLight(model: Model)
	local glow = model:FindFirstChild("Glow", true)
	if not glow or not glow:IsA("BasePart") then
		glow = model:FindFirstChildWhichIsA("BasePart", true)
	end
	if not glow or not glow:IsA("BasePart") then
		return
	end
	if not glow:FindFirstChildOfClass("PointLight") then
		local light = Instance.new("PointLight")
		light.Color = GLOW
		light.Range = defenseConfig.Torch.LightRange
		light.Brightness = defenseConfig.Torch.LightBrightness
		light.Parent = glow
	end
end

-- A smooth, walkable sloped slab for stairs / ramps: independent of the mesh collider so
-- traversal works the same with the Blender template or the graybox fallback.
local function rampColliderCFrame(frame: CFrame): CFrame
	local angle = math.atan2(STORY, GRID)
	return frame * CFrame.new(0, STORY / 2, 0) * CFrame.Angles(-angle, 0, 0)
end

local function rampColliderSize(): Vector3
	return Vector3.new(GRID, 0.5, math.sqrt(GRID * GRID + STORY * STORY))
end

local function addLadderClimb(model: Model, frame: CFrame)
	local truss = Instance.new("TrussPart")
	truss.Name = "Climb"
	truss.Size = Vector3.new(2.2, STORY + 0.6, 1)
	truss.CFrame = frame * CFrame.new(0, STORY / 2 + 0.3, 0)
	truss.Anchored = true
	truss.Transparency = 1
	truss.CanCollide = true
	truss.CanQuery = false
	truss.CanTouch = false
	truss.Parent = model
end

-- Graybox visuals; real models replace them when templates are installed (GDD Bab 18.2).
-- Returns the model and, for doors, the panel's closed and open CFrames / hinge point.
local function buildModel(plan: Plan): (Model, CFrame?, CFrame?, Vector3?)
	local def = plan.def
	local id = def.Id
	local slot = plan.slot
	local levelY = plan.surfaceY
	local cx, cz = plan.centerX, plan.centerZ
	local frame = BuildingConfig.PlacementCFrame(def, slot, levelY, cx, cz)
	local template = buildingTemplate(id)
	if not template and id == "Floor" then
		template = buildingTemplate("Foundation")
	end
	if template then
		local clone = template:Clone()
		clone.Name = id
		for _, descendant in clone:GetDescendants() do
			if descendant:IsA("BasePart") then
				descendant.Anchored = true
				descendant.CanTouch = false
			end
		end
		if id == "Floor" then
			scaleTemplateY(clone, FLOOR_THICKNESS / FOUNDATION_THICKNESS)
		elseif id == "Ramp" then
			scaleTemplateY(clone, STORY / 4)
		elseif id == "Ladder" or id == "Stairs" or id == "Ramp" then
			-- Ladder climbs through its invisible TrussPart; Stairs/Ramp walk on their smooth
			-- WalkCollider (template steps/treads stay visual only so feet never catch on them).
			for _, descendant in clone:GetDescendants() do
				if descendant:IsA("BasePart") then
					descendant.CanCollide = false
				end
			end
		end
		-- The Turret mesh was authored pointing along -Z (Blender front); turn it so its barrel
		-- points along the piece's Dir (+Z at Dir 0) like the graybox and the ghost.
		clone:PivotTo(if id == "Turret" then frame * CFrame.Angles(0, math.pi, 0) else frame)
		if id == "Stairs" or id == "Ramp" then
			local collider = addPart(
				clone,
				"WalkCollider",
				rampColliderSize(),
				rampColliderCFrame(frame),
				WOOD,
				Enum.Material.WoodPlanks
			)
			collider.Transparency = if id == "Stairs" then 1 else 0
			collider.CanQuery = false
		elseif id == "Ladder" then
			addLadderClimb(clone, frame)
		elseif id == "TorchPost" then
			addTorchLight(clone)
		elseif id == "Door" then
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
	model.Name = id
	local main: Part
	local closedCFrame: CFrame? = nil
	local openCFrame: CFrame? = nil

	if id == "Foundation" then
		main = addPart(
			model,
			"Slab",
			Vector3.new(GRID, FOUNDATION_THICKNESS, GRID),
			CFrame.new(cx, levelY - FOUNDATION_THICKNESS / 2, cz),
			STONE,
			Enum.Material.Slate
		)
	elseif id == "Floor" then
		main = addPart(
			model,
			"Deck",
			Vector3.new(GRID, FLOOR_THICKNESS, GRID),
			CFrame.new(cx, levelY - FLOOR_THICKNESS / 2, cz),
			WOOD,
			Enum.Material.WoodPlanks
		)
	elseif id == "Roof" then
		main = addPart(
			model,
			"Roof",
			Vector3.new(GRID, ROOF_THICKNESS, GRID),
			CFrame.new(cx, levelY + STORY + ROOF_THICKNESS / 2, cz),
			DARK_WOOD,
			Enum.Material.Wood
		)
	elseif def.Slot == "Edge" then
		-- Edge pieces are built in a local frame (width along X, thickness along Z) and turned a
		-- quarter for edges that run along Z. Wall/Door/Window carry the skirt down into a lower
		-- neighbouring foundation so a height step never shows a gap.
		local skirt = if id == "Wall"
				or id == "Door"
				or id == "Window"
			then config.MaxStepHeight
			else 0
		local height = if id == "Fence" then 4.8 else STORY
		local totalHeight = height + skirt
		local midY = (height - skirt) / 2
		local thickness = config.WallThickness
		if id == "Wall" or id == "DragonWall" then
			main = addPart(
				model,
				"Wall",
				Vector3.new(GRID, totalHeight, thickness),
				frame * CFrame.new(0, midY, 0),
				WOOD,
				Enum.Material.WoodPlanks
			)
		elseif id == "Door" then
			local doorWidth = config.DoorWidth
			local doorHeight = config.DoorHeight
			local pillarWidth = (GRID - doorWidth) / 2
			local pillarHeight = STORY + skirt
			local pillarMid = (STORY - skirt) / 2
			for _, side in { -1, 1 } do
				addPart(
					model,
					"Pillar",
					Vector3.new(pillarWidth, pillarHeight, thickness),
					frame * CFrame.new(side * (doorWidth + pillarWidth) / 2, pillarMid, 0),
					WOOD,
					Enum.Material.WoodPlanks
				)
			end
			addPart(
				model,
				"Lintel",
				Vector3.new(doorWidth, STORY - doorHeight, thickness),
				frame * CFrame.new(0, doorHeight + (STORY - doorHeight) / 2, 0),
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
		elseif id == "Window" then
			local opening = 3.6
			local sill = 2.4
			local lintelStart = sill + opening
			local sideWidth = (GRID - 4) / 2
			addPart(
				model,
				"Sill",
				Vector3.new(GRID, sill + skirt, thickness),
				frame * CFrame.new(0, (sill - skirt) / 2, 0),
				WOOD,
				Enum.Material.WoodPlanks
			)
			addPart(
				model,
				"Lintel",
				Vector3.new(GRID, STORY - lintelStart, thickness),
				frame * CFrame.new(0, lintelStart + (STORY - lintelStart) / 2, 0),
				WOOD,
				Enum.Material.WoodPlanks
			)
			for _, side in { -1, 1 } do
				addPart(
					model,
					"Post",
					Vector3.new(sideWidth, opening, thickness),
					frame * CFrame.new(side * (2 + sideWidth / 2), sill + opening / 2, 0),
					WOOD,
					Enum.Material.WoodPlanks
				)
			end
			addPart(
				model,
				"MullionV",
				Vector3.new(0.3, opening, thickness * 0.6),
				frame * CFrame.new(0, sill + opening / 2, 0),
				DARK_WOOD,
				Enum.Material.Wood
			)
			addPart(
				model,
				"MullionH",
				Vector3.new(4, 0.3, thickness * 0.6),
				frame * CFrame.new(0, sill + opening / 2, 0),
				DARK_WOOD,
				Enum.Material.Wood
			)
			main = addPart(
				model,
				"Glass",
				Vector3.new(4, opening, 0.2),
				frame * CFrame.new(0, sill + opening / 2, 0),
				Color3.fromRGB(160, 200, 220),
				Enum.Material.Glass
			)
			main.Transparency = 0.55
		elseif id == "Fence" then
			for _, x in { -3.6, -1.8, 0, 1.8, 3.6 } do
				addPart(
					model,
					"Post",
					Vector3.new(0.55, height, 0.55),
					frame * CFrame.new(x, height / 2, 0),
					DARK_WOOD,
					Enum.Material.Wood
				)
			end
			for _, y in { 1.5, 3.4 } do
				addPart(
					model,
					"Rail",
					Vector3.new(GRID, 0.3, 0.45),
					frame * CFrame.new(0, y, 0),
					WOOD,
					Enum.Material.WoodPlanks
				)
			end
			main = addPart(
				model,
				"RailMid",
				Vector3.new(GRID, 0.3, 0.45),
				frame * CFrame.new(0, 2.45, 0),
				WOOD,
				Enum.Material.WoodPlanks
			)
		else -- Ladder (visual only; the invisible truss does the climbing)
			for _, x in { -0.95, 0.95 } do
				addVisual(
					model,
					"Rail",
					Vector3.new(0.22, STORY + 0.8, 0.22),
					frame * CFrame.new(x, (STORY + 0.8) / 2, 0),
					WOOD,
					Enum.Material.Wood
				)
			end
			for i = 0, 7 do
				addVisual(
					model,
					"Rung",
					Vector3.new(2.1, 0.18, 0.18),
					frame * CFrame.new(0, 0.8 + i * 1.05, 0),
					DARK_WOOD,
					Enum.Material.Wood
				)
			end
			addLadderClimb(model, frame)
			main = addPart(
				model,
				"RailMain",
				Vector3.new(0.22, STORY + 0.8, 0.22),
				frame * CFrame.new(-0.95, (STORY + 0.8) / 2, 0),
				WOOD,
				Enum.Material.Wood
			)
			main.CanCollide = false
		end
	elseif id == "Stairs" or id == "Ramp" then
		local slopeCFrame = rampColliderCFrame(frame)
		local slopeSize = rampColliderSize()
		if id == "Stairs" then
			for i = 0, 7 do
				local stepHeight = (i + 1) * STORY / 8
				local stepZ = -GRID / 2 + (i + 0.5) * (GRID / 8)
				addVisual(
					model,
					"Step",
					Vector3.new(GRID, stepHeight, GRID / 8 + 0.05),
					frame * CFrame.new(0, stepHeight / 2, stepZ),
					if i % 2 == 0 then WOOD else DARK_WOOD,
					Enum.Material.WoodPlanks
				)
			end
		end
		main =
			addPart(model, "WalkCollider", slopeSize, slopeCFrame, WOOD, Enum.Material.WoodPlanks)
		main.Transparency = if id == "Stairs" then 1 else 0
		main.CanQuery = false
		if id == "Ramp" then
			main.CanCollide = true
		end
	elseif id == "SpikeTrap" then
		main = addPart(
			model,
			"Base",
			Vector3.new(GRID, 0.5, GRID),
			frame * CFrame.new(0, 0.25, 0),
			DARK_WOOD,
			Enum.Material.WoodPlanks
		)
		for ix = -2, 2 do
			for iz = -2, 2 do
				if not (ix == 0 and iz == 0) then
					addVisual(
						model,
						"Spike",
						Vector3.new(0.32, 1.8, 0.32),
						frame * CFrame.new(ix * 1.45, 1.2, iz * 1.45),
						IRON,
						Enum.Material.Metal
					)
				end
			end
		end
	elseif id == "TorchPost" then
		main = addPart(
			model,
			"Pole",
			Vector3.new(0.8, 7, 0.8),
			frame * CFrame.new(0, 3.5, 0),
			DARK_WOOD,
			Enum.Material.Wood
		)
		local glow = addVisual(
			model,
			"Glow",
			Vector3.new(1, 1.6, 1),
			frame * CFrame.new(0, 7.8, 0),
			GLOW,
			Enum.Material.Neon
		)
		glow.CastShadow = false
		addTorchLight(model)
	elseif id == "Turret" then
		main = addPart(
			model,
			"Base",
			Vector3.new(4.4, 1.2, 4.4),
			frame * CFrame.new(0, 0.6, 0),
			IRON,
			Enum.Material.Metal
		)
		addPart(
			model,
			"Head",
			Vector3.new(4, 2, 5),
			frame * CFrame.new(0, 2.4, 0),
			DARK_WOOD,
			Enum.Material.Wood
		)
		addPart(
			model,
			"Barrel",
			Vector3.new(0.6, 0.6, 3),
			frame * CFrame.new(0, 2.5, 2.6),
			IRON,
			Enum.Material.Metal
		)
	elseif id == "Watchtower" then
		for _, x in { -3, 3 } do
			for _, z in { -3, 3 } do
				addPart(
					model,
					"Post",
					Vector3.new(0.7, 13, 0.7),
					frame * CFrame.new(x, 6.5, z),
					DARK_WOOD,
					Enum.Material.Wood
				)
			end
		end
		main = addPart(
			model,
			"Platform",
			Vector3.new(7.6, 0.6, 7.6),
			frame * CFrame.new(0, 13.1, 0),
			WOOD,
			Enum.Material.WoodPlanks
		)
		addPart(
			model,
			"Roof",
			Vector3.new(8.8, 0.8, 8.8),
			frame * CFrame.new(0, 17.2, 0),
			CLOTH,
			Enum.Material.Fabric
		)
		for _, offset in
			{
				Vector3.new(0, 0, 3.8),
				Vector3.new(0, 0, -3.8),
				Vector3.new(3.8, 0, 0),
				Vector3.new(-3.8, 0, 0),
			}
		do
			addVisual(
				model,
				"Rail",
				Vector3.new(
					if offset.X ~= 0 then 0.3 else 7.6,
					1.3,
					if offset.Z ~= 0 then 0.3 else 7.6
				),
				frame * CFrame.new(offset.X, 14.05, offset.Z),
				DARK_WOOD,
				Enum.Material.Wood
			)
		end
	end
	model.PrimaryPart = main
	return model, closedCFrame, openCFrame, nil
end

local function setHealth(piece: Piece, health: number)
	piece.health = health
	piece.model:SetAttribute("Health", health)
end

local function setDoorOpen(piece: Piece, isOpen: boolean)
	local panel = piece.model:FindFirstChild("Panel")
	if not panel or not panel:IsA("BasePart") then
		return
	end
	local target: CFrame? = piece.doorClosedCFrame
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
	if target == nil then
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

local function loadTurretAmmo(player: Player, piece: Piece)
	if not open or pieces[piece.id] ~= piece or piece.pieceType ~= "Turret" then
		return
	end
	if not turretLoadLimiter:check(player) then
		return
	end
	local _, root = livingCharacter(player)
	if not root then
		respond(player, "LoadAmmo", false, piece.pieceType, "NoCharacter")
		return
	end
	local pivot = piece.model:GetPivot().Position
	if flatDistance(root.Position, pivot.X, pivot.Z) > defenseConfig.Turret.LoadReach then
		respond(player, "LoadAmmo", false, piece.pieceType, "TooFar")
		return
	end
	local base = BaseService.GetBaseById(piece.baseId)
	if
		base
		and base.state == "Active"
		and not BaseService.HasPermission(player, base, "Access")
	then
		respond(player, "LoadAmmo", false, piece.pieceType, "NoPermission")
		return
	end
	local need = defenseConfig.Turret.MaxAmmo - piece.ammo
	if need <= 0 then
		respond(player, "LoadAmmo", false, piece.pieceType, "AmmoFull")
		return
	end
	local itemId = defenseConfig.Turret.AmmoItem
	local have = InventoryService.CountItem(player, itemId)
	if have <= 0 then
		respond(player, "LoadAmmo", false, piece.pieceType, "MissingMaterials")
		return
	end
	local take = math.min(need, have)
	if not InventoryService.RemoveItem(player, itemId, take) then
		respond(player, "LoadAmmo", false, piece.pieceType, "MissingMaterials")
		return
	end
	piece.ammo += take
	piece.model:SetAttribute("Ammo", piece.ammo)
	ActionAnim.Player(player, "Interact")
	respond(player, "LoadAmmo", true, piece.pieceType, nil)
end

local function attachTurretPrompt(piece: Piece)
	local basePart = piece.model:FindFirstChild("Base")
	if not basePart or not basePart:IsA("BasePart") then
		basePart = piece.model:FindFirstChildWhichIsA("BasePart", true)
	end
	if not basePart or not basePart:IsA("BasePart") then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Load arrows"
	prompt.ObjectText = "Turret"
	prompt:SetAttribute("ActionKey", "turret.load")
	prompt:SetAttribute("NameKey", "piece.Turret")
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = defenseConfig.Turret.LoadReach
	prompt.RequiresLineOfSight = false
	prompt.Parent = basePart
	prompt.Triggered:Connect(function(player: Player)
		loadTurretAmmo(player, piece)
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
	model:SetAttribute("Layer", piece.layer)
	model:SetAttribute("SurfaceY", piece.surfaceY)
	model:SetAttribute("PlacedAt", workspace:GetServerTimeNow()) -- clients play the build effect only for a fresh piece
	model:SetAttribute("Health", piece.health)
	model:SetAttribute("MaxHealth", piece.maxHealth)
	if piece.dir ~= nil then
		model:SetAttribute("Dir", piece.dir)
	end
	if piece.pieceType == "Door" then
		model:SetAttribute("Open", piece.doorOpen)
	elseif piece.pieceType == "Turret" then
		model:SetAttribute("Ammo", piece.ammo)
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
	position: Vector3,
	layer: number?,
	dir: number?
): (boolean, string?)
	local plan, reason = BuildingService.ValidatePlacement(player, pieceType, position, layer, dir)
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
		layer = plan.layer,
		dir = plan.dir,
		surfaceY = plan.surfaceY,
		centerX = plan.centerX,
		centerZ = plan.centerZ,
		model = model,
		ammo = defenseConfig.Turret.StartAmmo,
		doorOpen = false,
		doorClosedCFrame = closed,
		doorOpenCFrame = openFrame,
		doorHinge = hinge,
	}
	stampModel(piece)
	CollectionService:AddTag(model, TAG)
	if piece.pieceType == "TorchPost" then
		CollectionService:AddTag(model, TORCH_TAG)
	end
	if piece.pieceType == "Foundation" then
		ResourceService.ClearDepletedAt(
			model:GetPivot().Position,
			GRID / 2 + config.ObstacleClearance
		)
	end
	if piece.pieceType == "Foundation" then
		GroundCover.Clear(piece.slot.Gx, piece.slot.Gz, GRID, piece.surfaceY)
	end
	pieces[piece.id] = piece
	local at = model:GetPivot().Position
	PieceGrid.Add(pieceGrid, piece.id, at.X, at.Z)
	pieceByKey[piece.key] = piece.id
	table.insert(plan.base.pieceIds, piece.id)
	if piece.pieceType == "Door" then
		attachDoorPrompt(piece)
	elseif piece.pieceType == "Turret" then
		attachTurretPrompt(piece)
	end
	model.Parent = getFolder()
	ActionAnim.Player(player, "Build")
	BuildingService.PiecePlaced:Fire(piece.id, piece.pieceType, piece.baseId, player)
	return true, nil
end

-- True while the piece still has what it stands on (P3.5 vertical support rules).
local function isSupported(piece: Piece): boolean
	local def = piece.def
	local slot = piece.slot
	local layer = slot.Layer
	local q = occupancyQuery()
	if def.KeyKind == "Foundation" then
		return true
	elseif def.KeyKind == "Floor" then
		if not q.Foundation(slot.Gx, slot.Gz) then
			return false
		end
		if layer > 1 and not q.Floor(layer - 1, slot.Gx, slot.Gz) then
			return false
		end
		return BuildingConfig.FloorHeld(q, layer, slot.Gx, slot.Gz)
	elseif def.KeyKind == "Roof" then
		local hasFloor = if layer == 0
			then q.Foundation(slot.Gx, slot.Gz)
			else q.Floor(layer, slot.Gx, slot.Gz)
		if not hasFloor then
			return false
		end
		for _, edge in BuildingConfig.EdgesOfCell(slot.Gx, slot.Gz) do
			if q.Edge(layer, edge.Gx, edge.Gz, edge.Axis) then
				return true
			end
		end
		return false
	elseif def.KeyKind == "Edge" then
		local function cellWalkable(l: number, gx: number, gz: number): boolean
			if l == 0 then
				return q.Foundation(gx, gz)
			end
			return q.Floor(l, gx, gz)
		end
		local bottom, top = false, false
		for _, cell in BuildingConfig.CellsOfEdge(slot) do
			if cellWalkable(layer, cell.Gx, cell.Gz) then
				bottom = true
			end
			if piece.pieceType == "Ladder" and cellWalkable(layer + 1, cell.Gx, cell.Gz) then
				top = true
			end
		end
		if piece.pieceType == "Ladder" then
			return bottom and top
		end
		return bottom
	elseif piece.pieceType == "Stairs" or piece.pieceType == "Ramp" then
		local hasBase = if layer == 0
			then q.Foundation(slot.Gx, slot.Gz)
			else q.Floor(layer, slot.Gx, slot.Gz)
		return hasBase
			and not q.Floor(layer + 1, slot.Gx, slot.Gz)
			and not q.Roof(layer, slot.Gx, slot.Gz)
	end
	-- SpikeTrap / TorchPost / Turret / Watchtower
	if layer == 0 then
		return q.Foundation(slot.Gx, slot.Gz)
	end
	return q.Floor(layer, slot.Gx, slot.Gz)
end

-- Removes one piece from every table and from the world (no cascade).
local function removePiece(piece: Piece, reason: string)
	pieces[piece.id] = nil
	PieceGrid.Remove(pieceGrid, piece.id)
	if piece.pieceType == "Foundation" then
		GroundCover.Restore(piece.slot.Gx, piece.slot.Gz)
	end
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
	local baseId = first.baseId
	local removedList: { Piece } = { first }
	removePiece(first, reason)
	local changed = true
	while changed do
		changed = false
		local base = BaseService.GetBaseById(baseId)
		if not base then
			break
		end
		local ids = table.clone(base.pieceIds)
		for _, id in ids do
			local candidate = pieces[id]
			if candidate and candidate.baseId == baseId and not isSupported(candidate) then
				table.insert(removedList, candidate)
				removePiece(candidate, "Collapsed")
				changed = true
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
	if math.abs(root.Position.Y - piece.surfaceY) > config.MaxVerticalReach then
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

export type NearPiece = { id: string, position: Vector3, reach: number }

-- Ids of the standing pieces whose edge is within `radius` studs on the ground plane (monster area attacks).
function BuildingService.GetPiecesNear(position: Vector3, radius: number): { string }
	return if open
		then PieceGrid.Within(pieceGrid, position.X, position.Z, radius + config.GridSize / 2)
		else {}
end

-- The closest of them. Monsters without a target ask this several times a second.
function BuildingService.GetNearestPiece(position: Vector3, radius: number): NearPiece?
	local reach = config.GridSize / 2
	local id = if open
		then PieceGrid.Nearest(pieceGrid, position.X, position.Z, radius + reach)
		else nil
	local piece = if id then pieces[id] else nil
	return if piece
		then { id = piece.id, position = piece.model:GetPivot().Position, reach = reach }
		else nil
end

-- DefenseService API: snapshot of Turret / SpikeTrap pieces (no internal tables exposed).
function BuildingService.GetDefensePieces(): { DefensePiece }
	local out: { DefensePiece } = {}
	if not open then
		return out
	end
	for _, piece in pieces do
		if piece.pieceType == "Turret" or piece.pieceType == "SpikeTrap" then
			table.insert(out, {
				id = piece.id,
				pieceType = piece.pieceType,
				baseId = piece.baseId,
				groupId = piece.groupId,
				model = piece.model,
				center = Vector3.new(piece.centerX, piece.surfaceY, piece.centerZ),
				surfaceY = piece.surfaceY,
				layer = piece.layer,
				dir = piece.dir or 0,
			})
		end
	end
	return out
end

function BuildingService.GetPieceAmmo(pieceId: string): number?
	local piece = pieces[pieceId]
	if not piece or piece.pieceType ~= "Turret" then
		return nil
	end
	return piece.ammo
end

function BuildingService.SetPieceAmmo(pieceId: string, ammo: number)
	local piece = pieces[pieceId]
	if not piece or piece.pieceType ~= "Turret" or ammo ~= ammo then
		return
	end
	piece.ammo = math.clamp(math.floor(ammo), 0, defenseConfig.Turret.MaxAmmo)
	piece.model:SetAttribute("Ammo", piece.ammo)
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
		function(
			player: Player,
			pieceType: unknown,
			position: unknown,
			layer: unknown,
			dir: unknown
		)
			if
				typeof(pieceType) ~= "string"
				or #pieceType > 16
				or typeof(position) ~= "Vector3"
			then
				return
			end
			if layer ~= nil and typeof(layer) ~= "number" then
				return
			end
			if dir ~= nil and typeof(dir) ~= "number" then
				return
			end
			if not placeLimiter:check(player) then
				return
			end
			local layerNumber = if typeof(layer) == "number" then layer else 0
			local dirNumber = if typeof(dir) == "number" then dir else 0
			local ok, reason =
				BuildingService.PlacePiece(player, pieceType, position, layerNumber, dirNumber)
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
		turretLoadLimiter:clear(player)
	end)
end

function BuildingService.SetOpen(isOpen: boolean)
	open = isOpen
end

-- Session wipe: forget every piece and remove the structures.
function BuildingService.Reset()
	open = false
	table.clear(pieces)
	GroundCover.Reset()
	pieceGrid = PieceGrid.New()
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
