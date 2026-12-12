--!strict
-- Sight: server-side line-of-sight check shared by combat and monster AI. Only terrain, the
-- map (Workspace/World) and placed structures block a ray; characters, loot and resource
-- nodes do not.

local Sight = {}

-- True if nothing solid is between the two points.
function Sight.Clear(from: Vector3, to: Vector3): boolean
	local include: { Instance } = { workspace.Terrain }
	local world = workspace:FindFirstChild("World")
	if world then
		table.insert(include, world)
	end
	local runtime = workspace:FindFirstChild("Runtime")
	local structures = if runtime then runtime:FindFirstChild("Structures") else nil
	if structures then
		table.insert(include, structures)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = include
	return workspace:Raycast(from, to - from, params) == nil
end

return Sight
