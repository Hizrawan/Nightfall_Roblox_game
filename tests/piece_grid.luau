--!nocheck
-- PieceGrid against a plain search over every piece, plus the time both need on a full server.
-- Run: lune run tests/piece_grid

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")

local PieceGrid = luau.load(fs.readFile("src/shared/PieceGrid.luau"), { debugName = "PieceGrid" })()
local passed, failed = 0, 0
local function check(name, ok)
	if ok then
		passed += 1
	else
		failed += 1
		print("FAIL " .. name)
	end
end

local rng = Random and Random.new(7)
local seed = 7
local function number(low, high)
	if rng then
		return rng:NextNumber(low, high)
	end
	seed = (seed * 16807) % 2147483647
	return low + seed / 2147483647 * (high - low)
end

local grid = PieceGrid.New()
local all = {}
for i = 1, 12 * 400 do -- twelve bases at the piece limit, around the middle so x and z are negative too
	local base = i % 12
	local x = math.cos(base) * 550 + number(-55, 55)
	local z = math.sin(base) * 550 + number(-55, 55)
	all[`P{i}`] = { x = x, z = z }
	PieceGrid.Add(grid, `P{i}`, x, z)
end

local function plain(x, z, radius)
	local ids, best, bestDistance = {}, nil, math.huge
	for id, at in all do
		local distance = math.sqrt((at.x - x) ^ 2 + (at.z - z) ^ 2)
		if distance <= radius then
			ids[id] = true
			if distance < bestDistance then
				best, bestDistance = id, distance
			end
		end
	end
	return ids, best
end

local function compare(label)
	for i = 1, 150 do
		local x, z = number(-750, 750), number(-750, 750)
		local radius = number(4, 100)
		local ids, best = plain(x, z, radius)
		local same = true
		for _, id in PieceGrid.Within(grid, x, z, radius) do
			same = same and ids[id] == true
			ids[id] = nil
		end
		check(`{label} within {i}`, same and next(ids) == nil)
		check(`{label} nearest {i}`, PieceGrid.Nearest(grid, x, z, radius) == best)
	end
end

compare("full")
for i = 1, 12 * 400, 2 do
	all[`P{i}`] = nil
	PieceGrid.Remove(grid, `P{i}`)
end
compare("half destroyed")
PieceGrid.Add(grid, "P2", 0, 0)
all.P2 = { x = 0, z = 0 }
check("added again moves", PieceGrid.Nearest(grid, 1, 1, 5) == "P2")
compare("moved")
PieceGrid.Remove(grid, "nothing")
for id in all do
	PieceGrid.Remove(grid, id)
end
check("empty areas are dropped", next(grid.cells) == nil and next(grid.where) == nil)

print(`piece_grid: {passed} passed, {failed} failed`)
if failed > 0 then
	process.exit(1)
end
