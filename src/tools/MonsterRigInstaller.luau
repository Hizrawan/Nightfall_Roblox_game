--!strict
-- Studio-only monster rig installer: builds ServerStorage.MonsterModels.<Id> templates that
-- MonsterService.buildModel() clones at runtime (needs Humanoid + HumanoidRootPart, otherwise
-- it falls back to the graybox). Run in EDIT mode from the command bar:
--
--   require(game.ServerStorage.Tools.MonsterRigInstaller).install("WildBoar")
--   require(game.ServerStorage.Tools.MonsterRigInstaller).install("FeralLynx")
--   require(game.ServerStorage.Tools.MonsterRigInstaller).install("Goblin")
--   require(game.ServerStorage.Tools.MonsterRigInstaller).install("RaptorLizard")
--
-- Prerequisite: the Blender mesh must already be in ServerStorage.MonsterMeshes.<Id>
-- (File > Import 3D on assets/monsters/<Id>.fbx, then add its SurfaceAppearance textures from
-- assets/monsters/<Id>_Color.png / _Normal.png / _Rough.png if the import comes in grey).
-- The installer keeps the imported mesh untouched: it only wraps it, adds HumanoidRootPart +
-- Humanoid (same settings as the graybox rig), welds mesh parts to the root so the model moves
-- as one, and turns *Glow* parts Neon so the baked emissive colours read in-game. Idempotent:
-- re-running replaces the template (the previous one is kept under MonsterModels_Backup).
--
-- Skinned imports (bones -> Motor6D) are treated differently: they are already a rig, so nothing
-- is welded and nothing is rescaled - only the humanoid wrapper is added and the top of the
-- joint chain is tied to a fresh HumanoidRootPart. See docs/MONSTER_ANIMATIONS.md.
--
-- WildBoar, FeralLynx and Goblin are Bone rigs (BONE_RIGS below): import assets/monsters/<Id>.glb
-- (File > Import 3D), move the result to ServerStorage.MonsterMeshes.<Id>_Rig, then install(). The import
-- is copied, not consumed. See docs/MONSTER_RIGS.md.

local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local MonsterRigInstaller = {}

local SPECS: { [string]: { HipHeight: number, RootSize: Vector3, TargetLen: number, WalkSpeed: number } } =
	{
		-- TargetLen: mesh length (Z) in studs from the Blender export bbox (assets/monsters/*_export.json).
		-- Import 3D often lands at 1cm=1stud (x28) or far too small, so install() rescales to this.
		-- Skinned rig ~3x the other monsters (docs/RAPTOR_LIZARD.md). TargetLen is informational
		-- for jointed imports (install() never rescales them); if Studio imports the rig at a
		-- different size, scale the model in the importer so nose-to-tail is ~24.9 studs.
		RaptorLizard = {
			HipHeight = 0.5,
			RootSize = Vector3.new(4.2, 6, 10.5),
			TargetLen = 24.87,
			WalkSpeed = 24,
		},
	}

-- One MeshPart with Bones. Scale = studs per Blender unit; Root = size of the HumanoidRootPart, whose
-- bottom floats HIP_HEIGHT above the feet (the Humanoid carries it at that height).
local HIP_HEIGHT = 0.5
local BONE_RIGS: { [string]: { Scale: number, Root: Vector3 } } = {
	WildBoar = { Scale = 0.85, Root = Vector3.new(2.4, 2.6, 4.4) },
	FeralLynx = { Scale = 0.9, Root = Vector3.new(1.9, 2.6, 4.4) },
	Goblin = { Scale = 1, Root = Vector3.new(2, 3.6, 1.6) },
	FireDragon = { Scale = 1, Root = Vector3.new(8, 10, 18) },
	EarthDragon = { Scale = 1, Root = Vector3.new(8, 10, 18) },
	WindDragon = { Scale = 1, Root = Vector3.new(8, 10, 18) },
	WaterDragon = { Scale = 1, Root = Vector3.new(8, 10, 18) },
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

local function hasJoints(source: Instance): boolean
	for _, descendant in source:GetDescendants() do
		if descendant:IsA("Motor6D") then
			return true
		end
	end
	return false
end

-- Top of the joint chain: a part that is never the Part1 of a Motor6D (nothing drives it), and
-- that itself drives something. An imported HumanoidRootPart wins outright.
local function findSkeletonRoot(model: Instance): BasePart?
	local driven: { [BasePart]: boolean } = {}
	local drives: { [BasePart]: boolean } = {}
	local named: BasePart? = nil
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("Motor6D") then
			if descendant.Part1 then
				driven[descendant.Part1] = true
			end
			if descendant.Part0 then
				drives[descendant.Part0] = true
			end
		elseif descendant:IsA("BasePart") and descendant.Name == "HumanoidRootPart" then
			named = descendant
		end
	end
	if named then
		return named
	end
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") and drives[descendant] and not driven[descendant] then
			return descendant
		end
	end
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") and not driven[descendant] then
			return descendant
		end
	end
	return nil
end

local function installBoneRig(id: string)
	local spec = BONE_RIGS[id]
	local meshes = ServerStorage:FindFirstChild("MonsterMeshes")
	local source = meshes and meshes:FindFirstChild(id .. "_Rig")
	local imported = source and source:FindFirstChildWhichIsA("MeshPart", true)
	assert(imported, `MonsterMeshes.{id}_Rig not found: import assets/monsters/{id}.glb first`)

	local model = Instance.new("Model")
	model.Name = id
	local mesh = imported:Clone()
	mesh.Name = id
	mesh.Size *= spec.Scale / (mesh.Size.X / mesh.MeshSize.X)
	mesh.Anchored = false
	mesh.Massless = true
	mesh.CanCollide = false
	mesh.CanTouch = false
	mesh.CanQuery = false
	mesh.CFrame = CFrame.identity
	mesh.Parent = model

	-- The Root bone sits on the ground under the body. The importer may turn the mesh around.
	local rootBone = mesh:FindFirstChild("Root", true) :: Bone
	local hips = mesh:FindFirstChild("Hips", true) :: Bone
	local head = mesh:FindFirstChild("Head", true) :: Bone
	local backwards = head.WorldPosition.Z > hips.WorldPosition.Z
	local turn = CFrame.Angles(0, if backwards then math.pi else 0, 0)
	local origin = rootBone.WorldPosition
	mesh.CFrame = turn * CFrame.new(-origin)

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = spec.Root
	root.Transparency = 1
	root.CanQuery = false
	root.CFrame = CFrame.new(0, HIP_HEIGHT + spec.Root.Y / 2, 0)
	root.Parent = model
	model.PrimaryPart = root

	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = mesh
	weld.Parent = mesh

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15
	humanoid.HipHeight = HIP_HEIGHT
	humanoid.UseJumpPower = true
	humanoid.JumpPower = 45
	humanoid.BreakJointsOnDeath = false
	humanoid.RequiresNeck = false
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.Parent = model
	Instance.new("Animator").Parent = humanoid

	local models = getOrCreateFolder(ServerStorage, "MonsterModels")
	local old = models:FindFirstChild(id)
	if old then
		if old:FindFirstChildWhichIsA("Bone", true) then
			old:Destroy() -- an earlier run of this function
		else
			old.Parent = getOrCreateFolder(ServerStorage, "MonsterModels_Backup")
		end
	end
	model.Parent = models
	print(`[RAX] MonsterModels.{id} installed ({mesh.Size})`)
end

function MonsterRigInstaller.install(id: string)
	assert(not RunService:IsRunning(), "MonsterRigInstaller runs in edit mode only")
	if BONE_RIGS[id] then
		installBoneRig(id)
		return
	end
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
		part.Anchored = false -- the assembly is physics-driven: welded to the root, or jointed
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

	-- A skinned import already is a rig: welding it or shifting it would freeze the skeleton, so
	-- only the humanoid wrapper is added and the joint chain is tied to a HumanoidRootPart.
	local jointed = hasJoints(source)
	local skeletonRoot: BasePart? = if jointed then findSkeletonRoot(model) else nil
	if jointed and skeletonRoot == nil then
		warn(
			`[MonsterRigInstaller] {id} has joints but no skeleton root; wrapping it as a static mesh`
		)
	end

	-- NOT anchored: MonsterService drives the Humanoid with MoveTo/pathfinding, which can never
	-- move an anchored root (the graybox rig leaves Anchored false for the same reason).
	local root: BasePart
	if skeletonRoot and skeletonRoot.Name == "HumanoidRootPart" then
		root = skeletonRoot
		root.Anchored = false
		root.CanCollide = true
		root.CanTouch = false
		root.CanQuery = true
	elseif skeletonRoot then
		-- Invisible root that carries the humanoid and the collision, tied to the skeleton top
		-- so the imported parts keep their authored positions and joints.
		local shell = Instance.new("Part")
		shell.Name = "HumanoidRootPart"
		shell.Size = spec.RootSize
		shell.Transparency = 1
		shell.Anchored = false
		shell.CanCollide = true
		shell.CanTouch = false
		shell.CanQuery = true
		shell.Massless = true
		shell.CFrame = skeletonRoot.CFrame
		shell.Parent = model
		local joint = Instance.new("Motor6D")
		joint.Name = "Root"
		joint.Part0 = shell
		joint.Part1 = skeletonRoot
		joint.Parent = shell
		root = shell
	else
		local shell = Instance.new("Part")
		shell.Name = "HumanoidRootPart"
		shell.Size = spec.RootSize
		shell.Transparency = 1
		shell.Anchored = false
		shell.CanCollide = true
		shell.CanTouch = false
		shell.CanQuery = false
		shell.Massless = true
		shell.Parent = model
		root = shell
	end

	if skeletonRoot == nil then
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
			local meshBottom = centerFinal.Y - sizeFinal.Y / 2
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
	end

	model.PrimaryPart = root
	model.Parent = modelsFolder
	CollectionService:AddTag(model, "MonsterModel")
	local mode = if skeletonRoot then "skeleton kept" else `{meshCount} mesh parts welded`
	print(
		`[MonsterRigInstaller] {id} rig ready ({mode}, HipHeight {spec.HipHeight}). Save the place (Ctrl+S).`
	)
	return true
end

return MonsterRigInstaller
