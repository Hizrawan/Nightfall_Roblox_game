--!strict
-- Edit-mode tool: uploads the lobby meshes (art/blender/lobby/RAX_Lobby.blend) as Mesh assets of the
-- signed-in creator and keeps them as templates in ServerStorage.LobbyKit/<Model>/<Material>.
--
-- 1. python3 art/blender/lobby/glb_to_luau.py art/blender/lobby/RAX_Lobby.glb src/tools
-- 2. require(game.ServerStorage.Tools.LobbyKitBuilder).install()   (resumable: finished meshes are skipped)
--    The menu pictures work the same way: RAX_MenuIcons.glb, then .install(nil, false, 240, "MenuIcons").
-- 3. delete src/tools/LobbyMeshData again: 4 MB that the game never needs
-- 4. require(game.ServerStorage.Tools.LobbyDresser).build()
--
-- Vertices carry smooth normals and colours with baked ambient occlusion; the Roblox material adds the grain.

local AssetService = game:GetService("AssetService")
local EncodingService = game:GetService("EncodingService")
local ServerStorage = game:GetService("ServerStorage")

local LobbyKitBuilder = {}

local PARALLEL = 4
-- Seen from afar and up close at the same time: the automatic simplification would show.
local PRECISE = { Floor = true, Edge = true, Gate = true, D20 = true }

local function decode(): (buffer, { { any } })
	local data = (script.Parent :: Instance):FindFirstChild("LobbyMeshData")
	assert(data, "LobbyMeshData is missing: run glb_to_luau.py first")
	local index = (require :: any)(data:FindFirstChild("Index"))
	local text = table.create(index.Chunks)
	for i = 1, index.Chunks do
		text[i] = (require :: any)(data:FindFirstChild(string.format("D%03d", i)))
	end
	local raw = EncodingService:Base64Decode(buffer.fromstring(table.concat(text)))
	assert(buffer.len(raw) == index.Size, "mesh data is incomplete")
	return raw, index.Meshes
end

local function buildPart(raw: buffer, model: string, material: string, at: number): MeshPart
	local vertexCount, triangleCount = buffer.readu32(raw, at), buffer.readu32(raw, at + 4)
	local function vector(offset: number): Vector3
		return Vector3.new(
			buffer.readf32(raw, offset),
			buffer.readf32(raw, offset + 4),
			buffer.readf32(raw, offset + 8)
		)
	end
	local low, high = vector(at + 8), vector(at + 20)
	local size, centre = high - low, (low + high) / 2
	local mesh = AssetService:CreateEditableMesh()
	local positions: { [string]: number } = {}
	local vertices = table.create(vertexCount, 0)
	local normals = table.create(vertexCount, 0)
	local colors = table.create(vertexCount, 0)
	local normalIds: { [string]: number } = {}
	local colorIds: { [string]: number } = {}
	local cursor = at + 32
	for i = 1, vertexCount do
		local key = buffer.readstring(raw, cursor, 6)
		if not positions[key] then
			local unit = Vector3.new(
				buffer.readu16(raw, cursor),
				buffer.readu16(raw, cursor + 2),
				buffer.readu16(raw, cursor + 4)
			) / 65535
			positions[key] = mesh:AddVertex(low + unit * size - centre)
		end
		vertices[i] = positions[key]
		key = buffer.readstring(raw, cursor + 6, 3)
		if not normalIds[key] then
			normalIds[key] = mesh:AddNormal(
				Vector3.new(
					buffer.readi8(raw, cursor + 6),
					buffer.readi8(raw, cursor + 7),
					buffer.readi8(raw, cursor + 8)
				).Unit
			)
		end
		normals[i] = normalIds[key]
		key = buffer.readstring(raw, cursor + 9, 3)
		if not colorIds[key] then
			colorIds[key] = mesh:AddColor(
				Color3.fromRGB(
					buffer.readu8(raw, cursor + 9),
					buffer.readu8(raw, cursor + 10),
					buffer.readu8(raw, cursor + 11)
				),
				1
			)
		end
		colors[i] = colorIds[key]
		cursor += 12
	end
	for _ = 1, triangleCount do
		local a = buffer.readu16(raw, cursor) + 1
		local b = buffer.readu16(raw, cursor + 2) + 1
		local c = buffer.readu16(raw, cursor + 4) + 1
		cursor += 6
		local ok, face = pcall(mesh.AddTriangle, mesh, vertices[a], vertices[b], vertices[c])
		if ok and face then
			mesh:SetFaceNormals(face, { normals[a], normals[b], normals[c] })
			mesh:SetFaceColors(face, { colors[a], colors[b], colors[c] })
		end
	end
	local name = `Lobby_{model}_{material}`
	local result, assetId
	for attempt = 1, 5 do
		local ok, err = pcall(function()
			result, assetId = (AssetService :: any):CreateAssetAsync(mesh, Enum.AssetType.Mesh, {
				Name = name,
				Description = "RAX lobby mesh",
				CreatorId = game.CreatorId,
				CreatorType = if game.CreatorType == Enum.CreatorType.Group
					then Enum.AssetCreatorType.Group
					else Enum.AssetCreatorType.User,
			})
		end)
		if ok and result == Enum.CreateAssetResult.Success then
			break
		end
		assert(attempt < 5, `{name}: upload failed ({result}, {err})`)
		task.wait(3 * attempt)
	end
	mesh:Destroy()
	local part = AssetService:CreateMeshPartAsync(Content.fromAssetId(assetId), {
		CollisionFidelity = Enum.CollisionFidelity.Box,
		RenderFidelity = if PRECISE[model] or string.find(model, "Dragon")
			then Enum.RenderFidelity.Precise
			else Enum.RenderFidelity.Automatic,
	})
	part.Name = material
	part.Material = (Enum.Material :: any)[material]
	part.Color = Color3.new(1, 1, 1)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = material ~= "Neon"
	-- The mesh is centred on its own box; this puts it back where Blender had it.
	part.CFrame = CFrame.new(centre)
	return part
end

-- Uploads what is still missing (all meshes when `force`). Returns the problems, empty when complete.
function LobbyKitBuilder.install(
	only: { string }?,
	force: boolean?,
	budgetSeconds: number?,
	folderName: string?
): ({ string }, number)
	local raw, meshes = decode()
	local target = folderName or "LobbyKit"
	local folder = ServerStorage:FindFirstChild(target)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = target
		folder.Parent = ServerStorage
	end
	assert(folder, "no kit folder")
	local queue: { { any } } = {}
	for _, entry in meshes do
		local model = folder:FindFirstChild(entry[1])
		if
			(not only or table.find(only, entry[1]))
			and (force or not (model and model:FindFirstChild(entry[2])))
		then
			table.insert(queue, entry)
		end
	end
	local problems: { string } = {}
	local deadline = os.clock() + (budgetSeconds or 240)
	local running, nextIndex = 0, 1
	local function work()
		while nextIndex <= #queue and os.clock() < deadline do
			local entry = queue[nextIndex]
			nextIndex += 1
			local ok, result = pcall(buildPart, raw, entry[1], entry[2], entry[3])
			if ok then
				local model = folder:FindFirstChild(entry[1])
				if not model then
					model = Instance.new("Model")
					model.Name = entry[1];
					(model :: Model).WorldPivot = CFrame.identity
					model.Parent = folder
				end
				assert(model, "no kit model")
				local old = model:FindFirstChild(entry[2])
				if old then
					old:Destroy()
				end
				(result :: MeshPart).Parent = model
			else
				table.insert(problems, tostring(result))
			end
			task.wait()
		end
		running -= 1
	end
	for _ = 1, PARALLEL do
		running += 1
		task.spawn(work)
	end
	while running > 0 do
		task.wait(0.2)
	end
	return problems, math.max(0, #queue - nextIndex + 1)
end

return LobbyKitBuilder
