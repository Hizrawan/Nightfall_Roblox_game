--!strict
-- Studio-only monster rig installer: builds ServerStorage.MonsterModels.<Id> templates that
-- MonsterService.buildModel() clones at runtime (needs Humanoid + HumanoidRootPart, otherwise
-- it falls back to the graybox). Run in EDIT mode from the command bar:
--
--   require(game.ServerStorage.Tools.MonsterRigInstaller).install("WildBoar")
--   require(game.ServerStorage.Tools.MonsterRigInstaller).install("NightStalker")
--
-- Prerequisite: the Blender mesh must already be in ServerStorage.MonsterMeshes.<Id>
-- (File > Import 3D on assets/monsters/<Id>.fbx, then add its SurfaceAppearance textures from
-- assets/monsters/<Id>_Color.png / _Normal.png / _Rough.png if the import comes in grey).
-- The installer keeps the imported mesh untouched: it only wraps it, adds HumanoidRootPart +
-- Humanoid (same settings as the graybox rig), welds mesh parts to the root so the model moves
-- as one, and turns *Glow* parts Neon so the baked emissive colours read in-game. Idempotent:
-- re-running replaces the template (the previous one is kept under MonsterModels_Backup).

local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local MonsterRigInstaller = {}

local SPECS: { [string]: { HipHeight: number, RootSize: Vector3, TargetLen: number, WalkSpeed: number } } =
	{
		-- TargetLen: mesh length (Z) in studs from the Blender export bbox (assets/monsters/*_export.json).
		-- Import 3D often lands at 1cm=1stud (x28) or far too small, so install() rescales to this.
		WildBoar = {
			HipHeight = 0.5,
			RootSize = Vector3.new(2.4, 2.2, 4.4),
			TargetLen = 8.33,
			WalkSpeed = 16,
		},
		NightStalker = {
			HipHeight = 0.5,
			RootSize = Vector3.new(1.9, 3.4, 5),
			TargetLen = 8.22,
			WalkSpeed = 20,
		},
	}

-- World-space size of a mesh part: mesh.Size is the authored size, NOT affected by model
-- ScaleTo, and Model:GetBoundingBox includes the root/welds, so measure the 8 corners.
local function worldSizeOf(part: BasePart): (Vector3, Vector3)
	local mn = Vector3.new(math.huge, math.huge, math.huge)
	local mx = Vector3.new(-math.huge, -math.huge, -math.huge)
	local h = part.Size / 2
	for _, c in
		{
			Vector3.new(h.X, h.Y, h.Z),
			Vector3.new(-h.X, h.Y, h.Z),
			Vector3.new(h.X, -h.Y, h.Z),
			Vector3.new(h.X, h.Y, -h.Z),
			Vector3.new(-h.X, -h.Y, h.Z),
			Vector3.new(-h.X, h.Y, -h.Z),
			Vector3.new(h.X, -h.Y, -h.Z),
			Vector3.new(-h.X, -h.Y, -h.Z),
		}
	do
		local w = part.CFrame:PointToWorldSpace(c)
		mn = Vector3.new(math.min(mn.X, w.X), math.min(mn.Y, w.Y), math.min(mn.Z, w.Z))
		mx = Vector3.new(math.max(mx.X, w.X), math.max(mx.Y, w.Y), math.max(mx.Z, w.Z))
	end
	return mx - mn, (mn + mx) / 2
end

local function getOrCreateFolder(parent: Instance, name: string): Folder
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	return folder
end

function MonsterRigInstaller.install(id: string)
	assert(not RunService:IsRunning(), "MonsterRigInstaller runs in edit mode only")
	local spec = SPECS[id]
	assert(spec ~= nil, "unknown monster id: " .. id)
	local meshesFolder = ServerStorage:FindFirstChild("MonsterMeshes")
	local source = meshesFolder and meshesFolder:FindFirstChild(id)
	assert(
		source ~= nil,
		`MonsterMeshes.{id} not found: import assets/monsters/{id}.fbx (File > Import 3D), move it under ServerStorage/MonsterMeshes, then re-run`
	)
	-- Refuse empty sources: a previous run may have consumed the mesh. Re-import the FBX.
	assert(
		source ~= nil and #source:GetDescendants() > 0,
		`MonsterMeshes.{id} is empty (a previous install consumed it): re-import assets/monsters/{id}.fbx, then re-run`
	)

	local modelsFolder = getOrCreateFolder(ServerStorage, "MonsterModels")
	local backupFolder = getOrCreateFolder(ServerStorage, "MonsterModels_Backup")
	local old = modelsFolder:FindFirstChild(id)
	if old then
		local oldBackup = backupFolder:FindFirstChild(id)
		if oldBackup then
			oldBackup:Destroy()
		end
		old.Parent = backupFolder
	end

	local model = Instance.new("Model")
	model.Name = id

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = spec.RootSize
	root.Transparency = 1
	-- NOT anchored: MonsterService drives the Humanoid with MoveTo/pathfinding, which can
	-- never move an anchored root (the graybox rig leaves Anchored false for the same reason).
	root.Anchored = false
	root.CanCollide = true
	root.CanTouch = false
	root.CanQuery = false
	root.Massless = true
	root.Parent = model

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.HipHeight = spec.HipHeight
	humanoid.WalkSpeed = spec.WalkSpeed
	humanoid.UseJumpPower = true
	humanoid.JumpPower = 45
	humanoid.BreakJointsOnDeath = false
	humanoid.RequiresNeck = false
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	humanoid.Parent = model

	-- Collect first: reparenting while iterating GetDescendants can skip parts.
	local toMove: { BasePart } = {}
	for _, descendant in source:GetDescendants() do
		if descendant:IsA("BasePart") then
			table.insert(toMove, descendant :: BasePart)
		end
	end

	local meshCount = 0
	for _, part in toMove do
		part.Anchored = false -- welded to the root; the whole assembly must move as one
		part.Massless = true
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		if string.find(part.Name, "Glow", 1, true) then
			part.Material = Enum.Material.Neon
			part.CastShadow = false
		end
		part.Parent = model
		meshCount += 1
	end

	-- The mesh is moved (not copied): leave an empty shell under MonsterMeshes so a second
	-- run fails loudly (assert above) instead of silently building an invisible rig.
	if meshCount == 0 then
		model:Destroy()
		error(`[MonsterRigInstaller] no mesh parts found in MonsterMeshes.{id}; nothing installed`)
	end

	-- Normalize scale: Import 3D can arrive at 1cm=1stud or far too small. Rescale so the
	-- mesh length (Z) matches the Blender bbox, then rest the mesh on the root (same centre in
	-- X/Z, both bottoms on one plane). Everything is done by moving the mesh part itself: the
	-- old code PivotTo'd the whole model with a wrong delta, which parked the mesh at the world
	-- origin while the root stayed 126 studs away, so the monster's body never followed its AI.
	local meshPart: BasePart? = nil
	for _, part in toMove do
		meshPart = part
		break
	end
	if meshPart then
		for _ = 1, 3 do
			local sizeNow = worldSizeOf(meshPart :: BasePart)
			local f = spec.TargetLen / sizeNow.Z
			if math.abs(f - 1) < 0.03 then
				break
			end
			model:ScaleTo(model:GetScale() * f)
		end
		local sizeFinal, centerFinal = worldSizeOf(meshPart :: BasePart)
		local rootBottom = root.Position.Y - root.Size.Y / 2
		local meshBottom = centerFinal.Y - sizeFinal.Y / 2;
		(meshPart :: BasePart).CFrame = (meshPart :: BasePart).CFrame
			+ Vector3.new(
				root.Position.X - centerFinal.X,
				rootBottom - meshBottom,
				root.Position.Z - centerFinal.Z
			)
	end

	-- Welds come last: a WeldConstraint keeps the offset it was created with, so the parts must
	-- already sit in their final relative position.
	for _, part in toMove do
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = root
		weld.Part1 = part
		weld.Parent = part
	end

	model.PrimaryPart = root
	model.Parent = modelsFolder
	CollectionService:AddTag(model, "MonsterModel")
	print(
		`[MonsterRigInstaller] {id} rig ready ({meshCount} mesh parts welded, HipHeight {spec.HipHeight}). Save the place (Ctrl+S).`
	)
	return true
end

return MonsterRigInstaller
