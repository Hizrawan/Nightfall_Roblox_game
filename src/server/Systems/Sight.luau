--!strict
-- Sight: server-side line-of-sight check shared by combat and monster AI. Only terrain, the
-- map (Workspace/World) and placed structures block a ray; characters, loot and resource
-- nodes do not.
--
-- One RaycastParams is reused for every call (the AI loop calls Clear hundreds of times per second).
-- The include list is rebuilt only when World or Runtime/Structures appear, change or are destroyed.

local Sight = {}

local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Include

local cachedWorld: Instance? = nil
local cachedStructures: Instance? = nil
local initialised = false

local function refreshFilter()
	local world = workspace:FindFirstChild("World")
	local runtime = workspace:FindFirstChild("Runtime")
	local structures = if runtime then runtime:FindFirstChild("Structures") else nil
	if initialised and world == cachedWorld and structures == cachedStructures then
		return
	end
	initialised = true
	cachedWorld = world
	cachedStructures = structures
	local include: { Instance } = { workspace.Terrain }
	if world then
		table.insert(include, world)
	end
	if structures then
		table.insert(include, structures)
	end
	params.FilterDescendantsInstances = include
end

local function clearWith(from: Vector3, to: Vector3, ignore: Instance?): boolean
	refreshFilter()
	local delta = to - from
	local remaining = delta.Magnitude
	if remaining <= 1e-4 then
		return true
	end
	local direction = delta / remaining
	local origin = from
	-- A ray that starts inside (or crosses) the ignored instance (a turret's own model) skips
	-- past it and keeps testing the rest of the path.
	for _ = 1, 8 do
		local result = workspace:Raycast(origin, direction * remaining, params)
		if not result then
			return true
		end
		if not ignore or result.Instance == ignore or result.Instance:IsDescendantOf(ignore) then
			local advance = result.Distance + 0.05
			if advance >= remaining then
				return true
			end
			origin += direction * advance
			remaining -= advance
		else
			return false
		end
	end
	return false
end

-- True if nothing solid is between the two points.
function Sight.Clear(from: Vector3, to: Vector3): boolean
	return clearWith(from, to, nil)
end

-- Sight.Clear, except hits on `ignore` (and its descendants) never block the ray. Used by
-- DefenseService so a turret does not shoot its own model.
function Sight.ClearIgnoring(from: Vector3, to: Vector3, ignore: Instance?): boolean
	return clearWith(from, to, ignore)
end

return Sight
