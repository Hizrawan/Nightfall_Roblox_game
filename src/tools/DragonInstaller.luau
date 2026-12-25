--!strict
-- Studio-only (edit mode): uploads what the dragon bosses need and the importer can not bring along.
-- Source: art/blender/monsters/dragons/export_roblox.py -> DragonMeshes/<Element>.json, MonsterClips/Dragon.json.
--
--   local installer = require(game.ServerStorage.Tools.DragonInstaller)
--   installer.effects("Fire")   -- effect meshes -> ReplicatedStorage.Assets.DragonFx.Fire
--   installer.clips()           -- animations -> ServerStorage.Dragon_Animations; put the ids in MonsterConfig
--
-- The rigs: MonsterRigInstaller.install("FireDragon"), see docs/BOSS_MONSTERS.md. Afterwards Ctrl+S.

local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local MonsterClipBuilder = require(script.Parent.MonsterClipBuilder)

-- V = x, y, z per vertex; F = vertex per corner; C = palette index per corner; P = colours
type Mesh = { V: { number }, F: { number }, C: { number }, P: { { number } } }

local SOLID = { Dust = 0.5, Debris = 0, RockSpike = 0 } :: { [string]: number } -- transparency; everything else glows

local DragonInstaller = {}

local function upload(object: any, kind: Enum.AssetType, name: string): number
	for attempt = 1, 4 do
		local ok, result, id = pcall(function(): (any, any)
			return (AssetService :: any):CreateAssetAsync(object, kind, {
				Name = name,
				Description = "RAX dragon",
				CreatorId = game.CreatorId,
				CreatorType = if game.CreatorType == Enum.CreatorType.Group
					then Enum.AssetCreatorType.Group
					else Enum.AssetCreatorType.User,
			})
		end)
		if ok and result == Enum.CreateAssetResult.Success then
			return id
		end
		assert(attempt < 4, `{name}: upload failed ({result}, {id})`)
		task.wait(3)
	end
	return 0
end

local function folder(parent: Instance, name: string): Instance
	local found = parent:FindFirstChild(name)
	if found then
		return found
	end
	local created = Instance.new("Folder")
	created.Name = name
	created.Parent = parent
	return created
end

local function buildMesh(element: string, name: string, data: Mesh): MeshPart
	local mesh = AssetService:CreateEditableMesh()
	local low = Vector3.one * math.huge
	local high = -low
	local points: { Vector3 } = {}
	for i = 1, #data.V, 3 do
		local point = Vector3.new(data.V[i], data.V[i + 1], data.V[i + 2])
		low, high = low:Min(point), high:Max(point)
		table.insert(points, point)
	end
	local center = (low + high) / 2 -- uploaded vertices are drawn relative to the part centre
	local vertices: { number } = {}
	for index, point in points do
		points[index] = point - center
		vertices[index] = mesh:AddVertex(points[index])
	end
	local colors: { number } = {}
	for index, rgb in data.P do
		colors[index] = mesh:AddColor(Color3.fromRGB(rgb[1], rgb[2], rgb[3]), 1)
	end
	local flatMesh = high.Y - low.Y < 0.4 -- rings, cracks, cuts, swirls: visible from both sides
	for i = 1, #data.F, 3 do
		local a, b, c = data.F[i] + 1, data.F[i + 1] + 1, data.F[i + 2] + 1
		local cross = (points[b] - points[a]):Cross(points[c] - points[a])
		if cross.Magnitude > 1e-6 then
			local ca, cb, cc =
				colors[data.C[i] + 1], colors[data.C[i + 1] + 1], colors[data.C[i + 2] + 1]
			local face = mesh:AddTriangle(vertices[a], vertices[b], vertices[c])
			local normal = mesh:AddNormal(cross.Unit)
			mesh:SetFaceNormals(face, { normal, normal, normal })
			mesh:SetFaceColors(face, { ca, cb, cc })
		end
	end
	local id = upload(mesh, Enum.AssetType.Mesh, `Dragon_{element}_{name}`)
	local part = AssetService:CreateMeshPartAsync(
		Content.fromAssetId(id),
		{ CollisionFidelity = Enum.CollisionFidelity.Box }
	)
	part.Name = name
	local kind = string.split(name, ".")[1]
	part.Material = if SOLID[kind] then Enum.Material.SmoothPlastic else Enum.Material.Neon
	part.Transparency = SOLID[kind] or 0
	part.Color = Color3.new(1, 1, 1)
	part.DoubleSided = flatMesh
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part:SetAttribute("Center", center)
	part:SetAttribute("AssetId", id)
	return part
end

-- Skips meshes that are already there, so an interrupted run can be repeated.
function DragonInstaller.effects(element: string): string
	local meshes = (require :: any)(
			(script.Parent :: any).DragonMeshes[element]
		) :: { [string]: Mesh }
	local target = folder(folder((ReplicatedStorage :: any).Assets, "DragonFx"), element)
	local running, made, problems = 0, 0, {} :: { string }
	for name, data in meshes do
		if target:FindFirstChild(name) then
			continue
		end
		while running >= 4 do
			task.wait(0.1)
		end
		running += 1
		task.spawn(function()
			local ok, result = pcall(buildMesh, element, name, data)
			if ok then
				(result :: MeshPart).Parent = target
				made += 1
			else
				table.insert(problems, `{name}: {result}`)
			end
			running -= 1
		end)
	end
	while running > 0 do
		task.wait(0.1)
	end
	return `{element}: {made} new, {#target:GetChildren()} in all. {table.concat(problems, "; ")}`
end

-- Any of the four rigs will do: they have the same bones.
function DragonInstaller.clips(): { [string]: number }
	local target = folder(ServerStorage, "Dragon_Animations")
	local ids: { [string]: number } = {}
	for _, clip in MonsterClipBuilder.clips("Dragon") do
		local sequence = target:FindFirstChild(`Dragon_{clip}`)
		if not sequence then
			local built = MonsterClipBuilder.build("FireDragon", clip, "Dragon")
			built.Name = `Dragon_{clip}`
			built:SetAttribute("AssetId", upload(built, Enum.AssetType.Animation, built.Name))
			built.Parent = target
			sequence = built
		end
		ids[clip] = (sequence :: Instance):GetAttribute("AssetId") :: number
	end
	return ids
end

return DragonInstaller
