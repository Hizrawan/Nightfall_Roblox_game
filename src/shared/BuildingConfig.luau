--!strict
-- Building piece data, vertical grid math and placement rules (GDD Bab 9.2, 9.3, 24.1; Phase 3
-- P3.5 Advanced Building). Pure functions only, no Instances: the server validates with it and the
-- client uses the same snapping / rule checks for the ghost preview, so the preview and the real
-- placement can never disagree about which slot a position maps to.
--
-- Grid (P3.5): cells are GridSize x GridSize on the world XZ plane and every slot carries a Layer
-- (0 = ground floor, 1..MaxLayers-1 = upper floors). StoryHeight = WallHeight = 8 studs. A slot's
-- `levelY` is the walking surface of its layer (floor top). Foundation top = levelY(0);
-- an upper Floor's top = foundationY + Layer * StoryHeight; a Roof sits on top of the walls of
-- its layer (underside = levelY + StoryHeight).
--
-- Slots:
--   Foundation: Cell, layer 0           key F:0:gx:gz
--   Floor:      Cell, layer >= 1        key U:layer:gx:gz
--   Roof:       Cell, any layer         key R:layer:gx:gz
--   Wall/Door/Window/Fence/Ladder: Edge key E:layer:gx:gz:axis (one edge piece per edge per layer)
--   Fixtures (Stairs, Ramp, SpikeTrap, TorchPost, Turret, Watchtower): Cell key X:layer:gx:gz
--     (one fixture per cell per layer; Stairs/Ramp/Turret also store a direction Dir 0..3).
--   Edge axis "X": runs along X on the line z = gz*G, from x = gx*G to (gx+1)*G
--   Edge axis "Z": runs along Z on the line x = gx*G, from z = gz*G to (gz+1)*G
--   Dir 0..3 rises / faces +Z, +X, -Z, -X.
--
-- The seven pieces that make a house cost ONLY wood, so a player never has to look a price up; stone and scrap are for
-- defenses. HP numbers follow the GDD table (wood tier); costs are PROPOSED (the GDD gives none for pieces).
-- StorageChest is in the asset pack but needs StorageService, so it is not a piece yet.
-- Phase 2/3 pieces (Window, Floor, Stairs, Fence, Watchtower, Turret, Trap...) are implemented in
-- P3.5; costs are tunable in this table.

local GameConfig = require(script.Parent.GameConfig)

export type PieceType =
	"Foundation"
	| "Floor"
	| "Wall"
	| "Door"
	| "Window"
	| "Roof"
	| "Stairs"
	| "Ramp"
	| "Ladder"
	| "Fence"
	| "SpikeTrap"
	| "TorchPost"
	| "Turret"
	| "Watchtower"
	| "DragonWall"

export type PieceKeyKind = "Foundation" | "Floor" | "Roof" | "Edge" | "Fixture"

export type Category = "Structure" | "Access" | "Defense" | "Utility"

export type PieceDef = {
	Id: PieceType,
	Slot: "Cell" | "Edge",
	KeyKind: PieceKeyKind,
	Category: Category,
	Health: number, -- wood tier, GDD table / PROPOSED
	Cost: { [string]: number }, -- itemId -> quantity, PROPOSED
	Directional: boolean?, -- uses Slot.Dir (Stairs, Ramp, Turret)
}

export type CellRef = { Gx: number, Gz: number }

export type EdgeRef = { Gx: number, Gz: number, Axis: "X" | "Z" }

export type Slot = {
	Kind: "Cell" | "Edge",
	Gx: number,
	Gz: number,
	Layer: number,
	Axis: ("X" | "Z")?, -- edges only
	Dir: number?, -- fixtures only (0..3)
}

-- Occupancy questions used by CheckRules. The server answers from its piece tables, the client
-- from the streamed-in models (grid keys + PieceType attribute).
export type Query = {
	Foundation: (gx: number, gz: number) -> boolean,
	Floor: (layer: number, gx: number, gz: number) -> boolean,
	Edge: (layer: number, gx: number, gz: number, axis: "X" | "Z") -> boolean,
	Roof: (layer: number, gx: number, gz: number) -> boolean,
	Fixture: (layer: number, gx: number, gz: number) -> string?, -- piece type of the fixture or nil
	FixtureDir: (layer: number, gx: number, gz: number) -> number?, -- Stairs/Ramp/Turret direction
}

export type CategoryInfo = { Id: Category, NameKey: string, Pieces: { PieceType } }

local PIECES: { [string]: PieceDef } = {
	Foundation = {
		Id = "Foundation",
		Slot = "Cell",
		KeyKind = "Foundation",
		Category = "Structure",
		Health = 300,
		Cost = { Wood = 6 },
	},
	Floor = {
		Id = "Floor",
		Slot = "Cell",
		KeyKind = "Floor",
		Category = "Structure",
		Health = 200,
		Cost = { Wood = 6 },
	},
	Wall = {
		Id = "Wall",
		Slot = "Edge",
		KeyKind = "Edge",
		Category = "Structure",
		Health = 250,
		Cost = { Wood = 6 },
	},
	Roof = {
		Id = "Roof",
		Slot = "Cell",
		KeyKind = "Roof",
		Category = "Structure",
		Health = 200,
		Cost = { Wood = 6 },
	},
	Door = {
		Id = "Door",
		Slot = "Edge",
		KeyKind = "Edge",
		Category = "Access",
		Health = 150,
		Cost = { Wood = 8 },
	},
	Window = {
		Id = "Window",
		Slot = "Edge",
		KeyKind = "Edge",
		Category = "Access",
		Health = 120,
		Cost = { Wood = 6 },
	},
	Ladder = {
		Id = "Ladder",
		Slot = "Edge",
		KeyKind = "Edge",
		Category = "Access",
		Health = 100,
		Cost = { Wood = 5 },
	},
	Stairs = {
		Id = "Stairs",
		Slot = "Cell",
		KeyKind = "Fixture",
		Category = "Access",
		Health = 180,
		Cost = { Wood = 8 },
		Directional = true,
	},
	Ramp = {
		Id = "Ramp",
		Slot = "Cell",
		KeyKind = "Fixture",
		Category = "Access",
		Health = 160,
		Cost = { Wood = 8 },
		Directional = true,
	},
	Fence = {
		Id = "Fence",
		Slot = "Edge",
		KeyKind = "Edge",
		Category = "Defense",
		Health = 120,
		Cost = { Wood = 4 },
	},
	SpikeTrap = {
		Id = "SpikeTrap",
		Slot = "Cell",
		KeyKind = "Fixture",
		Category = "Defense",
		Health = 60,
		Cost = { Wood = 4, Stone = 6 },
	},
	Turret = {
		Id = "Turret",
		Slot = "Cell",
		KeyKind = "Fixture",
		Category = "Defense",
		Health = 250,
		Cost = { Wood = 16, Stone = 8, Scrap = 6 },
		Directional = true,
	},
	Watchtower = {
		Id = "Watchtower",
		Slot = "Cell",
		KeyKind = "Fixture",
		Category = "Defense",
		Health = 400,
		Cost = { Wood = 28, Stone = 14 },
	},
	-- Costs dragon bricks (Stone Core of the earth dragon): four times as strong as a wooden wall.
	DragonWall = {
		Id = "DragonWall",
		Slot = "Edge",
		KeyKind = "Edge",
		Category = "Defense",
		Health = 1000,
		Cost = { DragonBrick = 1 },
	},
	TorchPost = {
		Id = "TorchPost",
		Slot = "Cell",
		KeyKind = "Fixture",
		Category = "Utility",
		Health = 80,
		Cost = { Wood = 4 },
	},
}

-- Display order for the build menu and tests (dictionaries have no order).
local ORDER: { PieceType } = {
	"Foundation",
	"Floor",
	"Wall",
	"Roof",
	"Door",
	"Window",
	"Ladder",
	"Stairs",
	"Ramp",
	"Fence",
	"SpikeTrap",
	"Turret",
	"Watchtower",
	"TorchPost",
	"DragonWall",
}

local CATEGORIES: { CategoryInfo } = {
	{
		Id = "Structure",
		NameKey = "build.cat.Structure",
		Pieces = { "Foundation", "Floor", "Wall", "Roof" },
	},
	{
		Id = "Access",
		NameKey = "build.cat.Access",
		Pieces = { "Door", "Window", "Ladder", "Stairs", "Ramp" },
	},
	{
		Id = "Defense",
		NameKey = "build.cat.Defense",
		Pieces = { "Fence", "SpikeTrap", "Turret", "Watchtower", "DragonWall" },
	},
	{ Id = "Utility", NameKey = "build.cat.Utility", Pieces = { "TorchPost" } },
}

-- The build bar, in key order (1-9, 0, -, =). "Foundation" is the one Floor tile: BuildController lays a foundation on the
-- ground and an upper floor inside a house. Ramp and Ladder stay valid pieces but are not offered: Stairs do their job.
local BAR: { PieceType } = {
	"Foundation",
	"Wall",
	"Stairs",
	"Roof",
	"Door",
	"Window",
	"Fence",
	"SpikeTrap",
	"Turret",
	"Watchtower",
	"TorchPost",
	"DragonWall",
}
table.freeze(BAR)

for _, def in PIECES do
	table.freeze(def.Cost)
	table.freeze(def)
end
for _, info in CATEGORIES do
	table.freeze(info.Pieces)
	table.freeze(info)
end
table.freeze(PIECES)
table.freeze(ORDER)
table.freeze(CATEGORIES)

local GRID = GameConfig.Building.GridSize
local STORY = GameConfig.Building.WallHeight
local MAX_LAYERS = GameConfig.Building.MaxLayers
local FOUNDATION_THICKNESS = GameConfig.Building.FoundationThickness
local FLOOR_THICKNESS = GameConfig.Building.FloorThickness
local ROOF_THICKNESS = GameConfig.Building.RoofThickness
local WALL_THICKNESS = GameConfig.Building.WallThickness
local DOOR_WIDTH = GameConfig.Building.DoorWidth
local DOOR_HEIGHT = GameConfig.Building.DoorHeight

local BuildingConfig = {}

BuildingConfig.GridSize = GRID
BuildingConfig.StoryHeight = STORY
BuildingConfig.MaxLayers = MAX_LAYERS
BuildingConfig.FloorThickness = FLOOR_THICKNESS
BuildingConfig.Pieces = PIECES
BuildingConfig.Order = ORDER
BuildingConfig.Bar = BAR
BuildingConfig.Categories = CATEGORIES

function BuildingConfig.Get(pieceType: string): PieceDef?
	return PIECES[pieceType]
end

-- Layer a piece lands on when the aimed walking surface is `aimLayer`: Foundations always go on
-- the ground; an upper Floor is built one storey ABOVE the floor being aimed at; everything else
-- sits on the aimed layer.
function BuildingConfig.LayerFor(def: PieceDef, aimLayer: number): number
	if def.KeyKind == "Foundation" then
		return 0
	elseif def.KeyKind == "Floor" then
		return aimLayer + 1
	end
	return aimLayer
end

-- Direction helpers: 0 = +Z, 1 = +X, 2 = -Z, 3 = -X (quarter turns around Y).
function BuildingConfig.DirVector(dir: number): (number, number)
	local d = ((math.floor(dir) % 4) + 4) % 4
	if d == 0 then
		return 0, 1
	elseif d == 1 then
		return 1, 0
	elseif d == 2 then
		return 0, -1
	end
	return -1, 0
end

function BuildingConfig.DirYaw(dir: number): number
	return (((math.floor(dir) % 4) + 4) % 4) * (math.pi / 2)
end

-- Nearest direction index for a horizontal look vector (stairs face away from the builder).
function BuildingConfig.DirFromLook(lookX: number, lookZ: number): number
	if math.abs(lookZ) >= math.abs(lookX) then
		return if lookZ >= 0 then 0 else 2
	end
	return if lookX >= 0 then 1 else 3
end

-- Snaps a world position to the slot a piece of this def would occupy at `layer`.
function BuildingConfig.Snap(def: PieceDef, position: Vector3, layer: number?, dir: number?): Slot
	local L = BuildingConfig.LayerFor(def, math.floor(layer or 0))
	local fx = position.X / GRID
	local fz = position.Z / GRID
	if def.Slot == "Cell" then
		local d: number? = nil
		if def.Directional then
			d = ((math.floor(dir or 0) % 4) + 4) % 4
		end
		return { Kind = "Cell", Gx = math.floor(fx), Gz = math.floor(fz), Layer = L, Dir = d }
	end
	-- Edge: the nearest grid line on either axis wins.
	local lineZ = math.round(fz)
	local lineX = math.round(fx)
	if math.abs(fz - lineZ) <= math.abs(fx - lineX) then
		return {
			Kind = "Edge",
			Gx = math.floor(fx),
			Gz = lineZ,
			Layer = L,
			Axis = "X",
		}
	end
	return {
		Kind = "Edge",
		Gx = lineX,
		Gz = math.floor(fz),
		Layer = L,
		Axis = "Z",
	}
end

function BuildingConfig.FoundationKey(gx: number, gz: number): string
	return `F:0:{gx}:{gz}`
end

function BuildingConfig.FloorKey(layer: number, gx: number, gz: number): string
	return `U:{layer}:{gx}:{gz}`
end

function BuildingConfig.RoofKey(layer: number, gx: number, gz: number): string
	return `R:{layer}:{gx}:{gz}`
end

function BuildingConfig.EdgeKey(layer: number, gx: number, gz: number, axis: "X" | "Z"): string
	return `E:{layer}:{gx}:{gz}:{axis}`
end

function BuildingConfig.FixtureKey(layer: number, gx: number, gz: number): string
	return `X:{layer}:{gx}:{gz}`
end

-- Unique key of the slot a piece occupies (Foundation/Floor/Roof/Fixture cells and Edges all use
-- separate prefixes and include the layer, so a cell on floor 1 never collides with floor 0).
function BuildingConfig.Key(def: PieceDef, slot: Slot): string
	local kind = def.KeyKind
	if kind == "Foundation" then
		return BuildingConfig.FoundationKey(slot.Gx, slot.Gz)
	elseif kind == "Floor" then
		return BuildingConfig.FloorKey(slot.Layer, slot.Gx, slot.Gz)
	elseif kind == "Roof" then
		return BuildingConfig.RoofKey(slot.Layer, slot.Gx, slot.Gz)
	elseif kind == "Edge" then
		return BuildingConfig.EdgeKey(slot.Layer, slot.Gx, slot.Gz, slot.Axis or "X")
	end
	return BuildingConfig.FixtureKey(slot.Layer, slot.Gx, slot.Gz)
end

-- Centre of the slot on the XZ plane.
function BuildingConfig.CenterXZ(slot: Slot): (number, number)
	if slot.Kind == "Cell" then
		return (slot.Gx + 0.5) * GRID, (slot.Gz + 0.5) * GRID
	end
	if slot.Axis == "X" then
		return (slot.Gx + 0.5) * GRID, slot.Gz * GRID
	end
	return slot.Gx * GRID, (slot.Gz + 0.5) * GRID
end

-- The two cells an edge separates.
function BuildingConfig.CellsOfEdge(slot: Slot): { CellRef }
	if slot.Axis == "X" then
		return { { Gx = slot.Gx, Gz = slot.Gz - 1 }, { Gx = slot.Gx, Gz = slot.Gz } }
	end
	return { { Gx = slot.Gx - 1, Gz = slot.Gz }, { Gx = slot.Gx, Gz = slot.Gz } }
end

-- The four edges around a cell.
function BuildingConfig.EdgesOfCell(gx: number, gz: number): { EdgeRef }
	return {
		{ Gx = gx, Gz = gz, Axis = "X" },
		{ Gx = gx, Gz = gz + 1, Axis = "X" },
		{ Gx = gx, Gz = gz, Axis = "Z" },
		{ Gx = gx + 1, Gz = gz, Axis = "Z" },
	}
end

-- The edge shared by two side-adjacent cells.
function BuildingConfig.EdgeBetween(gx1: number, gz1: number, gx2: number, gz2: number): EdgeRef
	if gx1 == gx2 then
		return { Gx = gx1, Gz = math.max(gz1, gz2), Axis = "X" }
	end
	return { Gx = math.max(gx1, gx2), Gz = gz1, Axis = "Z" }
end

-- Walking surface height of a layer, anchored on the top of the cell's ground foundation.
function BuildingConfig.FloorTop(foundationY: number, layer: number): number
	return foundationY + layer * STORY
end

local function walkable(q: Query, layer: number, gx: number, gz: number): boolean
	if layer == 0 then
		return q.Foundation(gx, gz)
	elseif layer < 0 then
		return false
	end
	return q.Floor(layer, gx, gz)
end

local function anyEdgeAround(q: Query, layer: number, gx: number, gz: number): boolean
	return q.Edge(layer, gx, gz, "X")
		or q.Edge(layer, gx, gz + 1, "X")
		or q.Edge(layer, gx, gz, "Z")
		or q.Edge(layer, gx + 1, gz, "Z")
end

local function isMover(pieceType: string?): boolean
	return pieceType == "Stairs" or pieceType == "Ramp"
end

local SIDES = { { 0, 1 }, { 1, 0 }, { 0, -1 }, { -1, 0 } }

-- Something under this cell holds an upper floor at `layer`: a wall below it, or stairs that arrive here.
local function heldFromBelow(q: Query, layer: number, gx: number, gz: number): boolean
	if anyEdgeAround(q, layer - 1, gx, gz) then
		return true
	end
	for _, side in SIDES do
		local sx, sz = gx + side[1], gz + side[2]
		if isMover(q.Fixture(layer - 1, sx, sz)) then
			local dx, dz = BuildingConfig.DirVector(q.FixtureDir(layer - 1, sx, sz) or 0)
			if sx + dx == gx and sz + dz == gz then
				return true
			end
		end
	end
	return false
end

-- An upper floor stands on walls or stairs, or sticks out ONE cell from a floor that does (so a balcony or a landing
-- works, but a floor can never hang on nothing). Placement and collapse both ask this.
function BuildingConfig.FloorHeld(q: Query, layer: number, gx: number, gz: number): boolean
	if heldFromBelow(q, layer, gx, gz) then
		return true
	end
	for _, side in SIDES do
		local nx, nz = gx + side[1], gz + side[2]
		if q.Floor(layer, nx, nz) and heldFromBelow(q, layer, nx, nz) then
			return true
		end
	end
	return false
end

-- Height of a new foundation from the ground under it. It takes the height of a neighbour whenever the ground allows, so
-- floors and walls line up on uneven ground. Returns (surfaceY, nil) or (nil, reason).
function BuildingConfig.FoundationTop(
	lowest: number,
	highest: number,
	neighbours: { number }
): (number?, string?)
	local settings = GameConfig.Building
	if highest - lowest > settings.MaxFoundationSpread then
		return nil, "TooUneven"
	end
	local own = highest + settings.FoundationRise
	local flush: number? = nil
	for _, y in neighbours do
		if math.abs(y - own) > settings.MaxStepHeight then
			return nil, "TooUneven"
		end
		-- Clear of the ground (grass would poke through), and the slab still reaches down to it.
		if
			y >= highest + settings.FoundationRise / 2
			and y - lowest <= settings.FoundationThickness
		then
			if flush == nil or math.abs(y - own) < math.abs(flush - own) then
				flush = y
			end
		end
	end
	return flush or own, nil
end

local function watchtowerAt(q: Query, gx: number, gz: number): boolean
	return q.Fixture(0, gx, gz) == "Watchtower"
end

-- Every structural rule for a slot, without touching the world (pure). Returns (ok, reasonCode).
-- Slot occupation is checked separately by the caller with Key(def, slot).
function BuildingConfig.CheckRules(def: PieceDef, slot: Slot, q: Query): (boolean, string?)
	local L, gx, gz = slot.Layer, slot.Gx, slot.Gz
	local id = def.Id
	if id == "Foundation" then
		if L ~= 0 then
			return false, "TooHigh"
		end
		return true, nil
	end
	if L < 0 or L >= MAX_LAYERS then
		return false, "TooHigh"
	end
	if id == "Floor" then
		if L < 1 then
			return false, "TooHigh"
		end
		if not q.Foundation(gx, gz) then
			return false, "NeedFoundation"
		end
		if L > 1 and not q.Floor(L - 1, gx, gz) then
			return false, "NeedFloor" -- third storey needs the floor of the storey below
		end
		if watchtowerAt(q, gx, gz) and L <= 2 then
			return false, "Blocked"
		end
		if q.Roof(L - 1, gx, gz) then
			return false, "Blocked"
		end
		if isMover(q.Fixture(L - 1, gx, gz)) then
			return false, "Blocked" -- stairwell must stay open above
		end
		if not BuildingConfig.FloorHeld(q, L, gx, gz) then
			return false, "NeedWall"
		end
		return true, nil
	elseif id == "Roof" then
		if not walkable(q, L, gx, gz) then
			return false, if L == 0 then "NeedFoundation" else "NeedFloor"
		end
		if q.Floor(L + 1, gx, gz) then
			return false, "Blocked"
		end
		if watchtowerAt(q, gx, gz) and L <= 1 then
			return false, "Blocked"
		end
		if isMover(q.Fixture(L, gx, gz)) then
			return false, "Blocked"
		end
		if not anyEdgeAround(q, L, gx, gz) then
			return false, "NeedWall"
		end
		return true, nil
	elseif def.Slot == "Edge" then
		local cells = BuildingConfig.CellsOfEdge(slot)
		if id == "Ladder" then
			if L >= MAX_LAYERS - 1 then
				return false, "TooHigh"
			end
			local bottom, top = false, false
			for _, c in cells do
				if walkable(q, L, c.Gx, c.Gz) then
					bottom = true
				end
				if walkable(q, L + 1, c.Gx, c.Gz) then
					top = true
				end
			end
			if not bottom then
				return false, if L == 0 then "NeedFoundation" else "NeedFloor"
			end
			if not top then
				return false, "NeedUpperFloor"
			end
			return true, nil
		end
		local hasFloor = false
		for _, c in cells do
			if walkable(q, L, c.Gx, c.Gz) then
				hasFloor = true
				break
			end
		end
		if not hasFloor then
			return false, if L == 0 then "NeedFoundation" else "NeedFloor"
		end
		-- A Stairs / Ramp on layer L-1 rises across the landing edge at layer L; no wall, door,
		-- window or fence may close that path (it would trap the staircase).
		if L >= 1 then
			local function risesAcross(from: CellRef, to: CellRef): boolean
				if not isMover(q.Fixture(L - 1, from.Gx, from.Gz)) then
					return false
				end
				local d = q.FixtureDir(L - 1, from.Gx, from.Gz) or 0
				local dx, dz = BuildingConfig.DirVector(d)
				return from.Gx + dx == to.Gx and from.Gz + dz == to.Gz
			end
			if risesAcross(cells[1], cells[2]) or risesAcross(cells[2], cells[1]) then
				return false, "Blocked"
			end
		end
		return true, nil
	elseif def.KeyKind == "Fixture" then
		if id == "Watchtower" then
			if L ~= 0 then
				return false, "TooHigh"
			end
			if not q.Foundation(gx, gz) then
				return false, "NeedFoundation"
			end
			if q.Floor(1, gx, gz) or q.Floor(2, gx, gz) then
				return false, "Blocked"
			end
			if q.Roof(0, gx, gz) or q.Roof(1, gx, gz) then
				return false, "Blocked"
			end
			if q.Fixture(1, gx, gz) or q.Fixture(2, gx, gz) then
				return false, "Blocked"
			end
			return true, nil
		elseif id == "Stairs" or id == "Ramp" then
			if L >= MAX_LAYERS - 1 then
				return false, "TooHigh"
			end
			if not walkable(q, L, gx, gz) then
				return false, if L == 0 then "NeedFoundation" else "NeedFloor"
			end
			if watchtowerAt(q, gx, gz) and L <= 2 then
				return false, "Blocked"
			end
			if q.Roof(L, gx, gz) then
				return false, "Blocked"
			end
			if q.Floor(L + 1, gx, gz) then
				return false, "Blocked"
			end
			local dx, dz = BuildingConfig.DirVector(slot.Dir or 0)
			local nx, nz = gx + dx, gz + dz
			local edge = BuildingConfig.EdgeBetween(gx, gz, nx, nz)
			if q.Edge(L + 1, edge.Gx, edge.Gz, edge.Axis) then
				return false, "Blocked" -- wall/door on the landing edge
			end
			return true, nil
		end
		-- SpikeTrap / TorchPost / Turret
		if not walkable(q, L, gx, gz) then
			return false, if L == 0 then "NeedFoundation" else "NeedFloor"
		end
		if watchtowerAt(q, gx, gz) and L >= 1 and L <= 2 then
			return false, "Blocked"
		end
		return true, nil
	end
	return false, "UnknownPiece"
end

-- Pivot frame (template origin) for a piece at (cx, cz), where `levelY` is the walking surface
-- of the piece's layer (Foundation = slab top; Floor = new floor top; Roof = floor top under it).
function BuildingConfig.PlacementCFrame(
	def: PieceDef,
	slot: Slot,
	levelY: number,
	cx: number,
	cz: number
): CFrame
	local kind = def.KeyKind
	if kind == "Foundation" then
		return CFrame.new(cx, levelY - FOUNDATION_THICKNESS, cz)
	elseif kind == "Floor" then
		return CFrame.new(cx, levelY - FLOOR_THICKNESS, cz)
	elseif kind == "Roof" then
		return CFrame.new(cx, levelY + STORY, cz)
	elseif kind == "Edge" then
		local yaw = if slot.Axis == "Z" then math.pi / 2 else 0
		return CFrame.new(cx, levelY, cz) * CFrame.Angles(0, yaw, 0)
	end
	-- Fixtures (Stairs/Ramp/Turret use Dir; symmetric ones use yaw 0).
	return CFrame.new(cx, levelY, cz) * CFrame.Angles(0, BuildingConfig.DirYaw(slot.Dir or 0), 0)
end

-- Box used for the client's ghost preview: (centre CFrame, size). Mirrors the real silhouette
-- closely enough to read direction (stairs/ramp are shown as a slope rising along Dir).
function BuildingConfig.GhostShape(
	def: PieceDef,
	slot: Slot,
	levelY: number,
	cx: number,
	cz: number
): (CFrame, Vector3)
	local id = def.Id
	if id == "Foundation" then
		return CFrame.new(cx, levelY - FOUNDATION_THICKNESS / 2, cz),
			Vector3.new(GRID, FOUNDATION_THICKNESS, GRID)
	elseif id == "Floor" then
		return CFrame.new(cx, levelY - FLOOR_THICKNESS / 2, cz),
			Vector3.new(GRID, FLOOR_THICKNESS, GRID)
	elseif id == "Roof" then
		return CFrame.new(cx, levelY + STORY + ROOF_THICKNESS / 2, cz),
			Vector3.new(GRID, ROOF_THICKNESS, GRID)
	end
	local frame = BuildingConfig.PlacementCFrame(def, slot, levelY, cx, cz)
	if id == "Wall" or id == "Window" or id == "DragonWall" then
		return frame * CFrame.new(0, STORY / 2, 0), Vector3.new(GRID, STORY, WALL_THICKNESS)
	elseif id == "Door" then
		return frame * CFrame.new(0, DOOR_HEIGHT / 2, 0),
			Vector3.new(DOOR_WIDTH, DOOR_HEIGHT, WALL_THICKNESS)
	elseif id == "Fence" then
		return frame * CFrame.new(0, 2.5, 0), Vector3.new(GRID, 5, WALL_THICKNESS)
	elseif id == "Ladder" then
		return frame * CFrame.new(0, STORY / 2, 0), Vector3.new(2.2, STORY, 0.9)
	elseif id == "Stairs" or id == "Ramp" then
		local angle = math.atan2(STORY, GRID)
		local length = math.sqrt(GRID * GRID + STORY * STORY)
		local slope = CFrame.new(cx, levelY + STORY / 2, cz)
			* CFrame.Angles(0, BuildingConfig.DirYaw(slot.Dir or 0), 0)
			* CFrame.Angles(-angle, 0, 0)
		return slope, Vector3.new(GRID, 0.5, length)
	elseif id == "SpikeTrap" then
		return frame * CFrame.new(0, 0.6, 0), Vector3.new(GRID, 1.2, GRID)
	elseif id == "TorchPost" then
		return frame * CFrame.new(0, 4.25, 0), Vector3.new(1.8, 8.5, 1.8)
	elseif id == "Turret" then
		return frame * CFrame.new(0, 2, 0), Vector3.new(5, 4, 5)
	elseif id == "Watchtower" then
		return frame * CFrame.new(0, 10, 0), Vector3.new(GRID, 20, GRID)
	end
	return frame * CFrame.new(0, 1, 0), Vector3.new(GRID, 2, GRID)
end

return BuildingConfig
