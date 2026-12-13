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

-- True if nothing solid is between the two points.
function Sight.Clear(from: Vector3, to: Vector3): boolean
	refreshFilter()
	return workspace:Raycast(from, to - from, params) == nil
end

return Sight
