--!strict
-- GroundCover: keeps grass from growing through floors. While a cell is covered, the Grass terrain under it is Ground (it
-- grows no blades) and small plants of the scenery that stand in it are hidden. Everything comes back when the
-- floor is gone. Used by BuildingService only; the changes live in the running server, never in the place file.

local Terrain = workspace.Terrain

local VOXEL = 4
local DEPTH = 12 -- studs below and above the floor that are looked at
local PLANTS: { [string]: boolean } =
	{ Grass = true, GrassWide = true, Flowers = true, Reeds = true, Pebbles = true }
local SPREAD = 0.35 -- share of a plant's width, from its middle, that must stay clear of a floor

type Cell = { region: Region3, changed: { Vector3 }, plants: { BasePart } } -- changed: voxel numbers of the whole world

local GroundCover = {}

local cells: { [string]: Cell } = {}
local hiddenBy: { [BasePart]: number } = {} -- how many covered cells hide this plant
local coveredBy: { [Vector3]: number } = {} -- the same for voxels: neighbouring floors share their rim
local plantsAt: { [string]: { BasePart } }? = nil

local function keyOf(gx: number, gz: number): string
	return `{gx}:{gz}`
end

-- Which plants reach into which cell; the scenery never changes, so this is made once.
local function indexPlants(size: number): { [string]: { BasePart } }
	local index: { [string]: { BasePart } } = {}
	local world = workspace:FindFirstChild("World")
	for _, item in if world then world:GetDescendants() else {} do
		if item:IsA("BasePart") and PLANTS[item.Name] then
			local at = item.Position
			local reach = math.max(item.Size.X, item.Size.Z) * SPREAD
			for gx = math.floor((at.X - reach) / size), math.floor((at.X + reach) / size) do
				for gz = math.floor((at.Z - reach) / size), math.floor((at.Z + reach) / size) do
					local key = keyOf(gx, gz)
					local list = index[key] or {}
					table.insert(list, item)
					index[key] = list
				end
			end
		end
	end
	return index
end

-- Number of the voxel before the first one of a region.
local function originOf(region: Region3): Vector3
	return (region.CFrame.Position - region.Size / 2) / VOXEL
end

-- Cell (gx, gz) of a grid of `size` studs now has a floor whose top is at `y`.
function GroundCover.Clear(gx: number, gz: number, size: number, y: number)
	local key = keyOf(gx, gz)
	if cells[key] then
		return
	end
	local low = math.floor((y - DEPTH) / VOXEL) * VOXEL
	local region = Region3.new(
		-- one voxel wider: blades at the rim lean over the floor
		Vector3.new(gx * size - VOXEL, low, gz * size - VOXEL),
		Vector3.new((gx + 1) * size + VOXEL, low + 2 * DEPTH, (gz + 1) * size + VOXEL)
	):ExpandToGrid(VOXEL)
	local cell: Cell = { region = region, changed = {}, plants = {} }
	local origin = originOf(region)
	local materials, occupancy = Terrain:ReadVoxels(region, VOXEL)
	local count = materials.Size -- not a plain table: it also has this field, so no "for in"
	for x = 1, count.X do
		for height = 1, count.Y do
			for z = 1, count.Z do
				local voxel = origin + Vector3.new(x, height, z)
				local users = coveredBy[voxel]
				if users or materials[x][height][z] == Enum.Material.Grass then
					coveredBy[voxel] = (users or 0) + 1
					table.insert(cell.changed, voxel)
					materials[x][height][z] = Enum.Material.Ground
				end
			end
		end
	end
	if #cell.changed > 0 then
		Terrain:WriteVoxels(region, VOXEL, materials, occupancy)
	end

	local index = plantsAt or indexPlants(size)
	plantsAt = index
	for _, plant in index[key] or {} do
		if math.abs(plant.Position.Y - y) < DEPTH then
			table.insert(cell.plants, plant)
			hiddenBy[plant] = (hiddenBy[plant] or 0) + 1
			plant.Transparency = 1
		end
	end
	cells[key] = cell
end

function GroundCover.Restore(gx: number, gz: number)
	local key = keyOf(gx, gz)
	local cell = cells[key]
	if not cell then
		return
	end
	cells[key] = nil
	if #cell.changed > 0 then
		local origin = originOf(cell.region)
		local materials, occupancy = Terrain:ReadVoxels(cell.region, VOXEL)
		for _, voxel in cell.changed do
			local users = coveredBy[voxel] - 1
			if users > 0 then
				coveredBy[voxel] = users
			else
				coveredBy[voxel] = nil
				local at = voxel - origin
				materials[at.X][at.Y][at.Z] = Enum.Material.Grass
			end
		end
		Terrain:WriteVoxels(cell.region, VOXEL, materials, occupancy)
	end
	for _, plant in cell.plants do
		local left = (hiddenBy[plant] or 1) - 1
		if left <= 0 then
			hiddenBy[plant] = nil
			plant.Transparency = 0
		else
			hiddenBy[plant] = left
		end
	end
end

function GroundCover.Reset()
	for key in table.clone(cells) do
		local gx, gz = string.match(key, "^(%-?%d+):(%-?%d+)$")
		GroundCover.Restore(tonumber(gx) :: number, tonumber(gz) :: number)
	end
end

return GroundCover
