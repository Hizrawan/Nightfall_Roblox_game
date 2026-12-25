--!strict
-- BuildingConfig tests (Phase 3 P3.5 Advanced Building). Pure grid / layer / rule logic, no
-- Roblox APIs: run from the project root with `lune run tests/building_config`.
-- Covers piece definitions and category ordering, slot keys (layer-qualified), snapping,
-- direction helpers, support rules for every piece kind, stair landings, ladder spans and the
-- watchtower volume.

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local GameConfig = require("../src/shared/GameConfig")

local source = fs.readFile("src/shared/BuildingConfig.luau")
local chunk = luau.load(source, {
	debugName = "BuildingConfig",
	environment = setmetatable({
		script = { Parent = { GameConfig = GameConfig } },
		require = function(target: any): any
			return target
		end,
	}, { __index = _G }),
})
local BuildingConfig = chunk()

local passed, failed = 0, 0
local function check(name: string, condition: boolean)
	if condition then
		passed += 1
	else
		failed += 1
		print("FAIL: " .. name)
	end
end

local GRID = BuildingConfig.GridSize
local MAX_LAYERS = BuildingConfig.MaxLayers
local STORY = BuildingConfig.StoryHeight
check("grid size 8", GRID == 8)
check("story height 8", STORY == 8)
check("at least 3 layers", MAX_LAYERS >= 3)

-- Definitions / ordering ------------------------------------------------
local expected = {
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
for _, id in expected do
	check(`piece {id} defined`, BuildingConfig.Get(id) ~= nil)
end
for _, id in BuildingConfig.Order do
	check(`order entry {id} defined`, BuildingConfig.Get(id) ~= nil)
end
check("order lists every piece", #BuildingConfig.Order == #expected)
local seenPieces: { [string]: boolean } = {}
for _, id in BuildingConfig.Order do
	seenPieces[id] = true
end
for _, id in expected do
	check(`order contains {id}`, seenPieces[id] == true)
end
local categorized: { [string]: boolean } = {}
for _, category in BuildingConfig.Categories do
	check(`category {category.Id} has a name key`, string.find(category.NameKey, "build.cat.") == 1)
	for _, id in category.Pieces do
		local def = BuildingConfig.Get(id)
		check(`category piece {id} exists`, def ~= nil)
		check(`category piece {id} matches`, def ~= nil and def.Category == category.Id)
		categorized[id] = true
	end
end
for _, id in expected do
	check(`piece {id} is in a category`, categorized[id] == true)
end
check("Stairs directional", BuildingConfig.Get("Stairs").Directional == true)
check("Ramp directional", BuildingConfig.Get("Ramp").Directional == true)
check("Turret directional", BuildingConfig.Get("Turret").Directional == true)
check("Wall not directional", not BuildingConfig.Get("Wall").Directional)
for _, id in expected do
	local def = BuildingConfig.Get(id)
	check(`piece {id} has positive cost`, next(def.Cost) ~= nil)
	for _, qty in def.Cost do
		check(`piece {id} cost positive integer`, qty > 0 and qty == math.floor(qty))
	end
	check(`piece {id} health positive`, def.Health > 0)
end

-- Layers ---------------------------------------------------------------
local foundationDef = BuildingConfig.Get("Foundation")
local floorDef = BuildingConfig.Get("Floor")
local wallDef = BuildingConfig.Get("Wall")
local roofDef = BuildingConfig.Get("Roof")
local ladderDef = BuildingConfig.Get("Ladder")
local stairsDef = BuildingConfig.Get("Stairs")
local rampDef = BuildingConfig.Get("Ramp")
local trapDef = BuildingConfig.Get("SpikeTrap")
local torchDef = BuildingConfig.Get("TorchPost")
local turretDef = BuildingConfig.Get("Turret")
local towerDef = BuildingConfig.Get("Watchtower")

check("Foundation layer always 0", BuildingConfig.LayerFor(foundationDef, 2) == 0)
check("Floor builds one layer above aim", BuildingConfig.LayerFor(floorDef, 0) == 1)
check("Floor on layer 2 aims layer 1", BuildingConfig.LayerFor(floorDef, 1) == 2)
check("Wall stays on aim layer", BuildingConfig.LayerFor(wallDef, 2) == 2)
check("Stairs stay on aim layer", BuildingConfig.LayerFor(stairsDef, 1) == 1)

-- Keys -----------------------------------------------------------------
check("FoundationKey", BuildingConfig.FoundationKey(3, -2) == "F:0:3:-2")
check("FloorKey", BuildingConfig.FloorKey(2, 3, 4) == "U:2:3:4")
check("RoofKey", BuildingConfig.RoofKey(1, 5, 6) == "R:1:5:6")
check("EdgeKey X", BuildingConfig.EdgeKey(1, 2, 3, "X") == "E:1:2:3:X")
check("EdgeKey Z", BuildingConfig.EdgeKey(0, 2, 3, "Z") == "E:0:2:3:Z")
check("FixtureKey", BuildingConfig.FixtureKey(2, 7, 8) == "X:2:7:8")
check(
	"same cell keys differ per layer",
	BuildingConfig.Key(wallDef, { Kind = "Edge", Gx = 1, Gz = 1, Layer = 0, Axis = "X" })
		~= BuildingConfig.Key(wallDef, { Kind = "Edge", Gx = 1, Gz = 1, Layer = 1, Axis = "X" })
)
check(
	"edge keys differ per axis",
	BuildingConfig.Key(wallDef, { Kind = "Edge", Gx = 2, Gz = 2, Layer = 1, Axis = "X" })
		~= BuildingConfig.Key(wallDef, { Kind = "Edge", Gx = 2, Gz = 2, Layer = 1, Axis = "Z" })
)
check(
	"floor and fixture keys differ",
	BuildingConfig.Key(floorDef, { Kind = "Cell", Gx = 2, Gz = 2, Layer = 1 })
		~= BuildingConfig.Key(turretDef, { Kind = "Cell", Gx = 2, Gz = 2, Layer = 1, Dir = 0 })
)

-- Snapping -------------------------------------------------------------
local function pos(x: number, z: number, y: number?): any
	return { X = x, Y = y or 0, Z = z }
end
do
	local slot = BuildingConfig.Snap(foundationDef, pos(12, -4), 3)
	check("foundation snap cell", slot.Kind == "Cell" and slot.Gx == 1 and slot.Gz == -1)
	check("foundation snap layer 0", slot.Layer == 0)

	local floorSlot = BuildingConfig.Snap(floorDef, pos(12, 20), 0)
	check(
		"floor snap layer is aim + 1",
		floorSlot.Layer == 1 and floorSlot.Gx == 1 and floorSlot.Gz == 2
	)

	local upperWall = BuildingConfig.Snap(wallDef, pos(13, 16.2), 2)
	check("wall snap edge layer 2", upperWall.Layer == 2 and upperWall.Kind == "Edge")
	check("wall snapped to nearest Z line", upperWall.Axis == "X")

	local wallSnap = BuildingConfig.Snap(wallDef, pos(16.3, 20), 1)
	check("wall snapped to nearest X line", wallSnap.Axis == "Z")
	check("wall snap edge coords", wallSnap.Gx == 2 and wallSnap.Gz == 2 and wallSnap.Layer == 1)

	local stairsSlot = BuildingConfig.Snap(stairsDef, pos(-12, 20), 1, 5)
	check("stairs direction wraps", stairsSlot.Dir == 1)
	check("stairs keeps aim layer", stairsSlot.Layer == 1 and stairsSlot.Kind == "Cell")
	check(
		"non-directional fixture has no dir",
		BuildingConfig.Snap(trapDef, pos(4, 4), 0).Dir == nil
	)
	check("foundation has no dir", BuildingConfig.Snap(foundationDef, pos(4, 4), 0, 2).Dir == nil)
end

-- Directions -----------------------------------------------------------
local dx, dz = BuildingConfig.DirVector(0)
check("dir 0 is +Z", dx == 0 and dz == 1)
dx, dz = BuildingConfig.DirVector(1)
check("dir 1 is +X", dx == 1 and dz == 0)
dx, dz = BuildingConfig.DirVector(2)
check("dir 2 is -Z", dx == 0 and dz == -1)
dx, dz = BuildingConfig.DirVector(3)
check("dir 3 is -X", dx == -1 and dz == 0)
dx, dz = BuildingConfig.DirVector(-1)
check("dir wraps negative", dx == -1 and dz == 0)
check("dir yaw quarter", math.abs(BuildingConfig.DirYaw(1) - math.pi / 2) < 1e-9)
check("DirFromLook +Z", BuildingConfig.DirFromLook(0.1, 1) == 0)
check("DirFromLook +X", BuildingConfig.DirFromLook(1, 0.1) == 1)
check("DirFromLook -Z", BuildingConfig.DirFromLook(-0.2, -1) == 2)
check("DirFromLook -X", BuildingConfig.DirFromLook(-1, 0) == 3)

-- Geometry -------------------------------------------------------------
check("FloorTop layer 0", BuildingConfig.FloorTop(10, 0) == 10)
check("FloorTop layer 2", BuildingConfig.FloorTop(10, 2) == 10 + 2 * STORY)
local cx, cz = BuildingConfig.CenterXZ({ Kind = "Cell", Gx = 2, Gz = -1, Layer = 0 })
check("CenterXZ cell", cx == 2.5 * GRID and cz == -0.5 * GRID)
cx, cz = BuildingConfig.CenterXZ({ Kind = "Edge", Gx = 1, Gz = 2, Layer = 0, Axis = "X" })
check("CenterXZ edge X", cx == 1.5 * GRID and cz == 2 * GRID)
cx, cz = BuildingConfig.CenterXZ({ Kind = "Edge", Gx = 1, Gz = 2, Layer = 0, Axis = "Z" })
check("CenterXZ edge Z", cx == 1 * GRID and cz == 2.5 * GRID)
local cells = BuildingConfig.CellsOfEdge({ Kind = "Edge", Gx = 1, Gz = 2, Layer = 0, Axis = "X" })
check("CellsOfEdge X", cells[1].Gz == 1 and cells[2].Gz == 2 and cells[1].Gx == 1)
cells = BuildingConfig.CellsOfEdge({ Kind = "Edge", Gx = 2, Gz = 3, Layer = 0, Axis = "Z" })
check("CellsOfEdge Z", cells[1].Gx == 1 and cells[2].Gx == 2 and cells[1].Gz == 3)
local edges = BuildingConfig.EdgesOfCell(4, 5)
check("EdgesOfCell count", #edges == 4)
local between = BuildingConfig.EdgeBetween(4, 5, 4, 6)
check("EdgeBetween +Z", between.Axis == "X" and between.Gz == 6 and between.Gx == 4)
between = BuildingConfig.EdgeBetween(4, 5, 3, 5)
check("EdgeBetween -X", between.Axis == "Z" and between.Gx == 4 and between.Gz == 5)

-- Query helpers ---------------------------------------------------------
type Spec = {
	foundation: { [string]: boolean },
	floors: { [string]: boolean },
	edges: { [string]: boolean },
	roofs: { [string]: boolean },
	fixtures: { [string]: string },
	fixtureDirs: { [string]: number },
}
local function newWorld(): Spec
	return {
		foundation = {},
		floors = {},
		edges = {},
		roofs = {},
		fixtures = {},
		fixtureDirs = {},
	}
end
local function addFoundation(w: Spec, gx: number, gz: number)
	w.foundation[BuildingConfig.FoundationKey(gx, gz)] = true
end
local function addFloor(w: Spec, layer: number, gx: number, gz: number)
	w.floors[BuildingConfig.FloorKey(layer, gx, gz)] = true
end
local function addEdge(w: Spec, layer: number, gx: number, gz: number, axis: "X" | "Z")
	w.edges[BuildingConfig.EdgeKey(layer, gx, gz, axis)] = true
end
local function addRoof(w: Spec, layer: number, gx: number, gz: number)
	w.roofs[BuildingConfig.RoofKey(layer, gx, gz)] = true
end
local function addFixture(
	w: Spec,
	layer: number,
	gx: number,
	gz: number,
	pieceType: string,
	dir: number?
)
	local key = BuildingConfig.FixtureKey(layer, gx, gz)
	w.fixtures[key] = pieceType
	w.fixtureDirs[key] = dir
end
local function makeQuery(w: Spec): any
	return {
		Foundation = function(gx: number, gz: number): boolean
			return w.foundation[BuildingConfig.FoundationKey(gx, gz)] == true
		end,
		Floor = function(layer: number, gx: number, gz: number): boolean
			return w.floors[BuildingConfig.FloorKey(layer, gx, gz)] == true
		end,
		Edge = function(layer: number, gx: number, gz: number, axis: "X" | "Z"): boolean
			return w.edges[BuildingConfig.EdgeKey(layer, gx, gz, axis)] == true
		end,
		Roof = function(layer: number, gx: number, gz: number): boolean
			return w.roofs[BuildingConfig.RoofKey(layer, gx, gz)] == true
		end,
		Fixture = function(layer: number, gx: number, gz: number): string?
			return w.fixtures[BuildingConfig.FixtureKey(layer, gx, gz)]
		end,
		FixtureDir = function(layer: number, gx: number, gz: number): number?
			return w.fixtureDirs[BuildingConfig.FixtureKey(layer, gx, gz)]
		end,
	}
end
local function cell(gx: number, gz: number, layer: number, dir: number?): any
	return { Kind = "Cell", Gx = gx, Gz = gz, Layer = layer, Dir = dir }
end
local function edgeSlot(gx: number, gz: number, layer: number, axis: "X" | "Z"): any
	return { Kind = "Edge", Gx = gx, Gz = gz, Layer = layer, Axis = axis }
end
local function checkRule(
	name: string,
	def: any,
	slot: any,
	w: Spec,
	expectedOk: boolean,
	expectedReason: string?
)
	local ok, reason = BuildingConfig.CheckRules(def, slot, makeQuery(w))
	if expectedOk then
		check(name, ok == true and reason == nil)
	else
		check(`{name} -> {expectedReason}`, ok == false and reason == expectedReason)
	end
end

-- Foundation -----------------------------------------------------------
do
	local w = newWorld()
	checkRule("foundation on empty ground ok", foundationDef, cell(0, 0, 0), w, true)
	checkRule("foundation layer > 0 rejected", foundationDef, cell(0, 0, 1), w, false, "TooHigh")
end

-- Floor ----------------------------------------------------------------
do
	local w = newWorld()
	checkRule("floor needs foundation", floorDef, cell(0, 0, 1), w, false, "NeedFoundation")
	addFoundation(w, 0, 0)
	checkRule("floor needs wall below", floorDef, cell(0, 0, 1), w, false, "NeedWall")
	addEdge(w, 0, 0, 0, "X")
	checkRule("floor with foundation and wall below ok", floorDef, cell(0, 0, 1), w, true)
	checkRule("floor at layer 0 rejected", floorDef, cell(0, 0, 0), w, false, "TooHigh")
	checkRule(
		"floor above max layers rejected",
		floorDef,
		cell(0, 0, MAX_LAYERS),
		w,
		false,
		"TooHigh"
	)

	addRoof(w, 0, 0, 0)
	checkRule("floor under a roof blocked", floorDef, cell(0, 0, 1), w, false, "Blocked")

	local w2 = newWorld()
	addFoundation(w2, 0, 0)
	addEdge(w2, 0, 0, 0, "X")
	addFixture(w2, 0, 0, 0, "Stairs")
	checkRule("floor above a stairwell blocked", floorDef, cell(0, 0, 1), w2, false, "Blocked")

	-- Third storey: needs the Floor of the storey below AND a wall on that storey.
	local w3 = newWorld()
	addFoundation(w3, 0, 0)
	addEdge(w3, 0, 0, 0, "X")
	addEdge(w3, 1, 0, 0, "X")
	checkRule("floor layer 2 needs layer-1 floor", floorDef, cell(0, 0, 2), w3, false, "NeedFloor")
	addFloor(w3, 1, 0, 0)
	checkRule("floor layer 2 with layer-1 floor and wall ok", floorDef, cell(0, 0, 2), w3, true)
	checkRule("floor layer 3 needs layer-2 floor", floorDef, cell(0, 0, 3), w3, false, "NeedFloor")
	addEdge(w3, 2, 0, 0, "X")
	addFloor(w3, 2, 0, 0)
	checkRule("floor layer 3 with layer-2 floor and wall ok", floorDef, cell(0, 0, 3), w3, true)
end

-- Roof -----------------------------------------------------------------
do
	local w = newWorld()
	checkRule("roof needs foundation", roofDef, cell(0, 0, 0), w, false, "NeedFoundation")
	checkRule("upper roof needs floor", roofDef, cell(0, 0, 1), w, false, "NeedFloor")
	addFoundation(w, 0, 0)
	checkRule("roof needs wall", roofDef, cell(0, 0, 0), w, false, "NeedWall")
	addEdge(w, 0, 0, 0, "X")
	checkRule("roof with wall ok", roofDef, cell(0, 0, 0), w, true)
	addFloor(w, 1, 0, 0)
	checkRule("roof under an upper floor blocked", roofDef, cell(0, 0, 0), w, false, "Blocked")

	local w2 = newWorld()
	addFoundation(w2, 0, 0)
	addFloor(w2, 1, 0, 0)
	addEdge(w2, 1, 0, 0, "X")
	checkRule("second-storey roof ok", roofDef, cell(0, 0, 1), w2, true)
	addFixture(w2, 1, 0, 0, "Stairs")
	checkRule("roof over a stairwell blocked", roofDef, cell(0, 0, 1), w2, false, "Blocked")
end

-- Edges: Wall, Door, Window, Fence -------------------------------------
for _, id in { "Wall", "Door", "Window", "Fence" } do
	local def = BuildingConfig.Get(id)
	local w = newWorld()
	checkRule(`{id} edge needs foundation`, def, edgeSlot(0, 0, 0, "X"), w, false, "NeedFoundation")
	addFoundation(w, 0, 0)
	checkRule(`{id} edge on foundation ok`, def, edgeSlot(0, 0, 0, "X"), w, true)
	checkRule(`{id} upper edge needs floor`, def, edgeSlot(0, 1, 1, "X"), w, false, "NeedFloor")
	addFloor(w, 1, 0, 1)
	checkRule(`{id} upper edge on floor ok`, def, edgeSlot(0, 1, 1, "X"), w, true)
	checkRule(
		`{id} above max layers rejected`,
		def,
		edgeSlot(0, 1, MAX_LAYERS, "X"),
		w,
		false,
		"TooHigh"
	)
end
do
	-- An edge spanning a foundation and a gap still stands (one walkable cell is enough).
	local w = newWorld()
	addFoundation(w, 0, 0)
	checkRule("wall on foundation boundary ok", wallDef, edgeSlot(0, 1, 0, "X"), w, true)

	-- Landing edge of a staircase on layer 0 must stay open for all four edge pieces.
	local stairsUp = newWorld()
	addFoundation(stairsUp, 0, 0)
	addFloor(stairsUp, 1, 0, 1)
	addFixture(stairsUp, 0, 0, 0, "Stairs", 0) -- rises +Z into (0, 1)
	checkRule(
		"wall on stair landing edge blocked",
		wallDef,
		edgeSlot(0, 1, 1, "X"),
		stairsUp,
		false,
		"Blocked"
	)
	checkRule(
		"door on stair landing edge blocked",
		BuildingConfig.Get("Door"),
		edgeSlot(0, 1, 1, "X"),
		stairsUp,
		false,
		"Blocked"
	)
	checkRule(
		"window on stair landing edge blocked",
		BuildingConfig.Get("Window"),
		edgeSlot(0, 1, 1, "X"),
		stairsUp,
		false,
		"Blocked"
	)
	checkRule(
		"fence on stair landing edge blocked",
		BuildingConfig.Get("Fence"),
		edgeSlot(0, 1, 1, "X"),
		stairsUp,
		false,
		"Blocked"
	)
	-- The opposite edge of the landing cell and other stair edges stay buildable.
	checkRule(
		"wall on far edge of landing cell ok",
		wallDef,
		edgeSlot(0, 2, 1, "X"),
		stairsUp,
		true
	)
	checkRule(
		"wall on side edge of stairs cell ok",
		wallDef,
		edgeSlot(0, 0, 0, "Z"),
		stairsUp,
		true
	)
end

-- Ladder ---------------------------------------------------------------
do
	local w = newWorld()
	checkRule(
		"ladder needs lower floor",
		ladderDef,
		edgeSlot(0, 0, 0, "X"),
		w,
		false,
		"NeedFoundation"
	)
	addFoundation(w, 0, 0)
	checkRule(
		"ladder needs upper floor",
		ladderDef,
		edgeSlot(0, 0, 0, "X"),
		w,
		false,
		"NeedUpperFloor"
	)
	addFloor(w, 1, 0, 0)
	checkRule("ladder with floor above ok", ladderDef, edgeSlot(0, 0, 0, "X"), w, true)
	checkRule(
		"ladder at top layer rejected",
		ladderDef,
		edgeSlot(0, 0, MAX_LAYERS - 1, "X"),
		w,
		false,
		"TooHigh"
	)

	local w2 = newWorld()
	addFloor(w2, 1, -1, 0)
	checkRule(
		"ladder with upper floor but no lower floor",
		ladderDef,
		edgeSlot(0, 0, 0, "Z"),
		w2,
		false,
		"NeedFoundation"
	)
	addFoundation(w2, 0, 0)
	checkRule(
		"ladder spanning ground cell and upper floor neighbour ok",
		ladderDef,
		edgeSlot(0, 0, 0, "Z"),
		w2,
		true
	)
end

-- Stairs and Ramp ------------------------------------------------------
for _, id in { "Stairs", "Ramp" } do
	local def = BuildingConfig.Get(id)
	local w = newWorld()
	checkRule(`{id} needs base foundation`, def, cell(0, 0, 0, 0), w, false, "NeedFoundation")
	addFoundation(w, 0, 0)
	checkRule(`{id} may come before the upper floor`, def, cell(0, 0, 0, 0), w, true)
	-- Landing in +Z (dir 0) is cell (0, 1) on layer 1.
	addFloor(w, 1, 0, 1)
	checkRule(`{id} with landing floor ok`, def, cell(0, 0, 0, 0), w, true)
	checkRule(`{id} at top layer rejected`, def, cell(0, 0, MAX_LAYERS - 1, 0), w, false, "TooHigh")
	addFloor(w, 1, 0, 0)
	checkRule(`{id} under its own upper floor blocked`, def, cell(0, 0, 0, 0), w, false, "Blocked")

	local w2 = newWorld()
	addFoundation(w2, 0, 0)
	addFloor(w2, 1, 0, 1)
	addEdge(w2, 1, 0, 1, "X") -- landing edge between (0,0) and (0,1)
	checkRule(`{id} landing edge occupied blocked`, def, cell(0, 0, 0, 0), w2, false, "Blocked")
	addRoof(w2, 0, 0, 0)
	local ok, reason = BuildingConfig.CheckRules(def, cell(0, 0, 0, 0), makeQuery(w2))
	check(`{id} roof above cell blocked`, ok == false and reason == "Blocked")
end
do
	-- Stairs carry the floor they arrive at, and only that one.
	local w = newWorld()
	for gz = 0, 3 do
		addFoundation(w, 0, gz)
	end
	addFixture(w, 0, 0, 0, "Stairs", 0) -- rises +Z into (0, 1)
	checkRule("floor at the top of the stairs ok", floorDef, cell(0, 1, 1), w, true)
	checkRule("floor two cells on needs support", floorDef, cell(0, 2, 1), w, false, "NeedWall")
	addFloor(w, 1, 0, 1)
	checkRule("floor one cell past a held floor ok", floorDef, cell(0, 2, 1), w, true)
	addFloor(w, 1, 0, 2)
	checkRule("floor two cells past it hangs", floorDef, cell(0, 3, 1), w, false, "NeedWall")
	local turned = newWorld()
	addFoundation(turned, 0, 0)
	addFoundation(turned, 0, 1)
	addFixture(turned, 0, 0, 0, "Stairs", 2)
	checkRule(
		"stairs that go the other way carry nothing",
		floorDef,
		cell(0, 1, 1),
		turned,
		false,
		"NeedWall"
	)
end
do
	-- Foundations line up with their neighbours when the ground allows it.
	local top = BuildingConfig.FoundationTop
	check("alone: just above the ground", math.abs(top(10, 11, {}) - 11.6) < 1e-6)
	check("takes the height of a higher neighbour", top(10, 11, { 12 }) == 12)
	check("never goes under the ground", math.abs(top(10, 11, { 10.5 }) - 11.6) < 1e-6)
	check("a gap below means its own height", math.abs(top(9, 11, { 12.5 }) - 11.6) < 1e-6)
	local _, steep = top(10, 13, {})
	check("too steep", steep == "TooUneven")
	local _, step = top(10, 10.5, { 14 })
	check("too high a step", step == "TooUneven")
end
do
	check(
		"bar: every piece exists once",
		(function()
			local seen = {}
			for _, id in BuildingConfig.Bar do
				if seen[id] or not BuildingConfig.Get(id) then
					return false
				end
				seen[id] = true
			end
			return true
		end)()
	)
	for index = 1, 7 do
		local cost = BuildingConfig.Get(BuildingConfig.Bar[index]).Cost
		check(
			`{BuildingConfig.Bar[index]} costs only wood`,
			cost.Wood ~= nil and next(cost, "Wood") == nil and next(cost) == "Wood"
		)
	end
end

-- Fixtures -------------------------------------------------------------
for _, def in { trapDef, torchDef, turretDef } do
	local w = newWorld()
	checkRule(`{def.Id} needs foundation`, def, cell(0, 0, 0), w, false, "NeedFoundation")
	addFoundation(w, 0, 0)
	checkRule(`{def.Id} on foundation ok`, def, cell(0, 0, 0), w, true)
	checkRule(`{def.Id} upper needs floor`, def, cell(0, 0, 1), w, false, "NeedFloor")
	addFloor(w, 1, 0, 0)
	checkRule(`{def.Id} on upper floor ok`, def, cell(0, 0, 1), w, true)
	checkRule(`{def.Id} above max layers`, def, cell(0, 0, MAX_LAYERS), w, false, "TooHigh")
end
do
	local w = newWorld()
	checkRule("watchtower needs foundation", towerDef, cell(0, 0, 0), w, false, "NeedFoundation")
	addFoundation(w, 0, 0)
	checkRule("watchtower on foundation ok", towerDef, cell(0, 0, 0), w, true)
	checkRule("watchtower layer > 0 rejected", towerDef, cell(0, 0, 1), w, false, "TooHigh")

	local occupied = newWorld()
	addFoundation(occupied, 0, 0)
	addFloor(occupied, 1, 0, 0)
	checkRule(
		"watchtower blocked by upper floor",
		towerDef,
		cell(0, 0, 0),
		occupied,
		false,
		"Blocked"
	)

	local occupied2 = newWorld()
	addFoundation(occupied2, 0, 0)
	addFloor(occupied2, 2, 0, 0)
	checkRule(
		"watchtower blocked by layer-2 floor",
		towerDef,
		cell(0, 0, 0),
		occupied2,
		false,
		"Blocked"
	)

	local occupied3 = newWorld()
	addFoundation(occupied3, 0, 0)
	addRoof(occupied3, 1, 0, 0)
	checkRule(
		"watchtower blocked by layer-1 roof",
		towerDef,
		cell(0, 0, 0),
		occupied3,
		false,
		"Blocked"
	)

	local occupied4 = newWorld()
	addFoundation(occupied4, 0, 0)
	addFixture(occupied4, 1, 0, 0, "SpikeTrap")
	checkRule(
		"watchtower blocked by layer-1 fixture",
		towerDef,
		cell(0, 0, 0),
		occupied4,
		false,
		"Blocked"
	)

	local occupied5 = newWorld()
	addFoundation(occupied5, 0, 0)
	addFixture(occupied5, 0, 0, 0, "Watchtower")
	checkRule(
		"floor blocked in watchtower cell",
		floorDef,
		cell(0, 0, 1),
		occupied5,
		false,
		"Blocked"
	)
	checkRule(
		"layer-1 trap needs a floor in the watchtower cell",
		trapDef,
		cell(0, 0, 1),
		occupied5,
		false,
		"NeedFloor"
	)
	checkRule(
		"roof blocked in watchtower cell",
		roofDef,
		cell(0, 0, 0),
		occupied5,
		false,
		"Blocked"
	)
	addFloor(occupied5, 1, 0, 0)
	checkRule(
		"spike trap blocked above watchtower",
		trapDef,
		cell(0, 0, 1),
		occupied5,
		false,
		"Blocked"
	)
end

print(`{passed} passed, {failed} failed`)
if failed > 0 then
	error("tests failed")
end
