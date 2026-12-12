--!strict
-- Building piece data and grid math (GDD Bab 9.2, 9.3, 24.1). Pure functions only, no Instances:
-- the server validates with it and the client uses the same snapping for the ghost preview, so the
-- preview and the real placement can never disagree about which slot a position maps to.
-- HP is the wood tier from the GDD table; costs are PROPOSED (the GDD gives none for pieces).
-- Phase 2/3 pieces (Window, Stairs, Fence, Watchtower, Trap) are added here with their milestones.
-- Storage is part of the MVP table but needs StorageService, so it is NOT in M7.
--
-- Grid: cells are GridSize x GridSize on the world XZ plane (cell gx covers x in [gx*G, (gx+1)*G)).
-- Foundation and Roof take a cell. Wall and Door take an edge between two cells:
--   axis "X": the edge runs along X on the line z = gz*G, from x = gx*G to (gx+1)*G
--   axis "Z": the edge runs along Z on the line x = gx*G, from z = gz*G to (gz+1)*G

local GameConfig = require(script.Parent.GameConfig)

export type PieceType = "Foundation" | "Wall" | "Door" | "Roof"

export type PieceDef = {
	Id: PieceType,
	Slot: "Cell" | "Edge",
	Health: number, -- wood tier, PROPOSED
	Cost: { [string]: number }, -- itemId -> quantity, PROPOSED
}

export type CellRef = { Gx: number, Gz: number }

export type EdgeRef = { Gx: number, Gz: number, Axis: "X" | "Z" }

export type Slot = {
	Kind: "Cell" | "Edge",
	Gx: number,
	Gz: number,
	Axis: ("X" | "Z")?, -- edges only
}

local PIECES: { [string]: PieceDef } = {
	Foundation = {
		Id = "Foundation",
		Slot = "Cell",
		Health = 300,
		Cost = { Wood = 10, Stone = 6 },
	},
	Wall = {
		Id = "Wall",
		Slot = "Edge",
		Health = 250,
		Cost = { Wood = 8 },
	},
	Door = {
		Id = "Door",
		Slot = "Edge",
		Health = 150,
		Cost = { Wood = 6, Fiber = 2 },
	},
	Roof = {
		Id = "Roof",
		Slot = "Cell",
		Health = 200,
		Cost = { Wood = 6, Fiber = 3 },
	},
}

-- Display order for the build menu (dictionaries have no order).
local ORDER: { PieceType } = { "Foundation", "Wall", "Door", "Roof" }

for _, def in PIECES do
	table.freeze(def.Cost)
	table.freeze(def)
end
table.freeze(PIECES)
table.freeze(ORDER)

local GRID = GameConfig.Building.GridSize

local BuildingConfig = {}

BuildingConfig.Pieces = PIECES
BuildingConfig.Order = ORDER

function BuildingConfig.Get(pieceType: string): PieceDef?
	return PIECES[pieceType]
end

-- Snaps a world position to the slot a piece of this def would occupy.
function BuildingConfig.Snap(def: PieceDef, position: Vector3): Slot
	local fx = position.X / GRID
	local fz = position.Z / GRID
	if def.Slot == "Cell" then
		return { Kind = "Cell", Gx = math.floor(fx), Gz = math.floor(fz) }
	end
	-- Edge: the nearest grid line on either axis wins.
	local lineZ = math.round(fz)
	local lineX = math.round(fx)
	if math.abs(fz - lineZ) <= math.abs(fx - lineX) then
		return { Kind = "Edge", Gx = math.floor(fx), Gz = lineZ, Axis = "X" }
	end
	return { Kind = "Edge", Gx = lineX, Gz = math.floor(fz), Axis = "Z" }
end

-- Unique key of the slot a piece occupies. Wall and Door share the edge key, so an edge holds
-- one or the other; Foundation and Roof use separate keys because they sit on different layers.
function BuildingConfig.Key(def: PieceDef, slot: Slot): string
	if slot.Kind == "Edge" then
		return `E:{slot.Gx}:{slot.Gz}:{slot.Axis}`
	end
	local prefix = if def.Id == "Foundation" then "F" else "R"
	return `{prefix}:{slot.Gx}:{slot.Gz}`
end

function BuildingConfig.FoundationKey(gx: number, gz: number): string
	return `F:{gx}:{gz}`
end

function BuildingConfig.EdgeKey(gx: number, gz: number, axis: "X" | "Z"): string
	return `E:{gx}:{gz}:{axis}`
end

function BuildingConfig.RoofKey(gx: number, gz: number): string
	return `R:{gx}:{gz}`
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

return BuildingConfig
