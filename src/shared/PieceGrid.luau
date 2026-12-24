--!strict
-- Building pieces sorted into square areas of the island, so a search looks at the few areas around a point instead of
-- at every piece of every base. Pure (tests/piece_grid). Positions are those at placement: a piece never moves.

export type Entry = { id: string, x: number, z: number }
export type Grid = {
	cells: { [number]: { [string]: Entry } },
	where: { [string]: number }, -- piece id -> cell
}

local CELL = 32 -- studs
local ROW = 65536 -- more cells than the island has in one row

local PieceGrid = {}

function PieceGrid.New(): Grid
	return { cells = {}, where = {} }
end

local function key(cx: number, cz: number): number
	return cx * ROW + cz
end

function PieceGrid.Remove(grid: Grid, id: string)
	local at = grid.where[id]
	local cell = if at then grid.cells[at] else nil
	if at and cell then
		grid.where[id] = nil
		cell[id] = nil
		if next(cell) == nil then
			grid.cells[at] = nil
		end
	end
end

function PieceGrid.Add(grid: Grid, id: string, x: number, z: number)
	PieceGrid.Remove(grid, id)
	local at = key(x // CELL, z // CELL)
	local cell = grid.cells[at]
	if not cell then
		cell = {}
		grid.cells[at] = cell
	end
	cell[id] = { id = id, x = x, z = z }
	grid.where[id] = at
end

-- Calls `visit` for every piece whose centre is within `radius`, in no particular order.
local function each(grid: Grid, x: number, z: number, radius: number, visit: (Entry, number) -> ())
	for cx = (x - radius) // CELL, (x + radius) // CELL do
		for cz = (z - radius) // CELL, (z + radius) // CELL do
			local cell = grid.cells[key(cx, cz)]
			if cell then
				for _, entry in cell do
					local dx, dz = entry.x - x, entry.z - z
					local squared = dx * dx + dz * dz
					if squared <= radius * radius then
						visit(entry, squared)
					end
				end
			end
		end
	end
end

function PieceGrid.Within(grid: Grid, x: number, z: number, radius: number): { string }
	local out: { string } = {}
	each(grid, x, z, radius, function(entry)
		table.insert(out, entry.id)
	end)
	return out
end

function PieceGrid.Nearest(grid: Grid, x: number, z: number, radius: number): string?
	local best: string? = nil
	local bestSquared = math.huge
	each(grid, x, z, radius, function(entry, squared)
		if squared < bestSquared then
			best, bestSquared = entry.id, squared
		end
	end)
	return best
end

return PieceGrid
