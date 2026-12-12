--!strict
-- GroundProbe: server-side "what ground is at this X/Z" raycast shared by everything that places
-- things on the terrain (stations, base flags, later building). Only Terrain and Workspace/World
-- are hit, so players, dropped items and Runtime instances never count as ground.

local GroundProbe = {}

function GroundProbe.Cast(x: number, z: number): RaycastResult?
	local include: { Instance } = { workspace.Terrain }
	local world = workspace:FindFirstChild("World")
	if world then
		table.insert(include, world)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = include
	return workspace:Raycast(Vector3.new(x, 400, z), Vector3.new(0, -800, 0), params)
end

return GroundProbe
