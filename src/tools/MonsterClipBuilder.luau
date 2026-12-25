--!strict
-- Studio-only: turns the Blender clips in MonsterClips/<Id>.json into KeyframeSequences that fit the
-- skinned rig ServerStorage.MonsterModels.<Id>, whatever rest rotation the importer gave its bones.
-- Source: art/blender/monsters/RAX_Monsters.blend -> glb_to_clips.py -> MonsterClips/<Id>.json.
--
--   local kfs = require(game.ServerStorage.Tools.MonsterClipBuilder).build("AlphaBeast", "Idle")
--
-- Upload the result as an Animation asset and put its id in MonsterConfig (docs/BOSS_MONSTERS.md).

local ServerStorage = game:GetService("ServerStorage")

local MonsterClipBuilder = {}

type Key = { any } -- { time, { { qx, qy, qz, qw, tx?, ty?, tz? } per bone } }

local PRIORITY: { [string]: Enum.AnimationPriority } = {
	Idle = Enum.AnimationPriority.Idle,
	Walk = Enum.AnimationPriority.Movement,
	Run = Enum.AnimationPriority.Movement,
	Charge = Enum.AnimationPriority.Movement,
	Fly = Enum.AnimationPriority.Movement,
	Death = Enum.AnimationPriority.Action4,
}

local function dataOf(id: string): any
	return (require :: any)((script.Parent :: any).MonsterClips[id])
end

-- Importers may replace the dot or underscore in a bone name.
local function plain(name: string): string
	return (string.gsub(name, "[^%w]", ""))
end

-- `source`: the clip file when it is not named like the rig (the four dragons share MonsterClips/Dragon.json).
function MonsterClipBuilder.build(id: string, clip: string, source: string?): KeyframeSequence
	local data = dataOf(source or id)
	local mesh = (ServerStorage :: any).MonsterModels[id]:FindFirstChildWhichIsA(
			"MeshPart"
		) :: MeshPart
	local bones: { [string]: Bone } = {}
	for _, descendant in mesh:GetDescendants() do
		if descendant:IsA("Bone") then
			bones[plain(descendant.Name)] = descendant
		end
	end

	-- Studs per Blender unit, measured between the hips and the head.
	local at: { [string]: Vector3 } = {}
	for _, entry in data.Bones do
		at[entry[1]] = Vector3.new(entry[3][1], entry[3][2], entry[3][3])
	end
	local hips, head = bones.Hips, bones.Head
	assert(hips and head, `{id}: the rig has no Hips / Head bone`)
	local scale = (hips.WorldPosition - head.WorldPosition).Magnitude
		/ (at.Hips - at.Head).Magnitude

	-- The clips face -Z; an importer may have turned the mesh around.
	local backwards = mesh.CFrame:PointToObjectSpace(head.WorldPosition).Z
		> mesh.CFrame:PointToObjectSpace(hips.WorldPosition).Z
	local turn = CFrame.Angles(0, if backwards then math.pi else 0, 0)

	local spec = data.Clips[clip]
	assert(spec, `{id} has no clip {clip}`)
	local sequence = Instance.new("KeyframeSequence")
	sequence.Name = `{id}_{clip}`
	sequence.Loop = spec.Loop
	sequence.Priority = PRIORITY[clip] or Enum.AnimationPriority.Action
	for _, key: Key in spec.Keys do
		local keyframe = Instance.new("Keyframe")
		keyframe.Time = key[1]
		local top = Instance.new("Pose")
		top.Name = mesh.Name
		top.Weight = 0
		top.Parent = keyframe
		local poses: { [string]: Pose } = {}
		for index, entry in data.Bones do
			local bone = bones[plain(entry[1])]
			if not bone then
				continue -- the importer drops bones without weights (the dragons' Mouth marker)
			end
			local v = key[2][index]
			local move = CFrame.new(
				(v[5] or 0) * scale,
				(v[6] or 0) * scale,
				(v[7] or 0) * scale,
				v[1],
				v[2],
				v[3],
				v[4]
			)
			local rest = turn * mesh.CFrame:ToObjectSpace(bone.WorldCFrame).Rotation
			local pose = Instance.new("Pose")
			pose.Name = bone.Name
			pose.CFrame = rest:Inverse() * move * rest
			pose.Parent = poses[entry[2]] or top
			poses[entry[1]] = pose
		end
		keyframe.Parent = sequence
	end
	return sequence
end

-- Player clips (MonsterClips/Player.json, from art/blender/resources): the bones are the R15 parts with
-- world aligned joints, so the stored values are the joint transforms themselves.
function MonsterClipBuilder.buildPlayer(clip: string): KeyframeSequence
	local data = dataOf("Player")
	local sequence = Instance.new("KeyframeSequence")
	sequence.Name = `Player_{clip}`
	sequence.Loop = false
	sequence.Priority = Enum.AnimationPriority.Action
	for _, key: Key in data.Clips[clip].Keys do
		local keyframe = Instance.new("Keyframe")
		keyframe.Time = key[1]
		local root = Instance.new("Pose")
		root.Name = "HumanoidRootPart"
		root.Weight = 0
		root.Parent = keyframe
		local poses: { [string]: Pose } = {}
		for index, entry in data.Bones do
			local value = key[2][index]
			local pose = Instance.new("Pose")
			pose.Name = entry[1]
			-- Blender stores the joint's own place too; only the hips really move.
			local move = if entry[1] == "LowerTorso"
				then Vector3.new(value[5] or 0, value[6] or 0, value[7] or 0)
				else Vector3.zero
			pose.CFrame = CFrame.new(move.X, move.Y, move.Z, value[1], value[2], value[3], value[4])
			pose.Parent = poses[entry[2]] or root
			poses[entry[1]] = pose
		end
		keyframe.Parent = sequence
	end
	return sequence
end

function MonsterClipBuilder.clips(id: string): { string }
	local names = {}
	for name in dataOf(id).Clips do
		table.insert(names, name)
	end
	table.sort(names)
	return names
end

return MonsterClipBuilder
