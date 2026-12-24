--!strict
-- Studio-only: uploads the clips of the down / carry system as Animation assets.
-- Source: scene RAX_Match in art/blender/map/RAX_Map.blend (actions Match_*), written to MatchClips.json:
-- per key { time, { [R15 part] = { qx, qy, qz, qw, x?, y?, z? } } } in Roblox axes.
--
--   print(require(game.ServerStorage.Tools.MatchClipBuilder).uploadAll()) -- then put the ids in MatchAnimConfig

local AssetService = game:GetService("AssetService")

local PARENT: { [string]: string } = {
	LowerTorso = "HumanoidRootPart",
	UpperTorso = "LowerTorso",
	Head = "UpperTorso",
}
for _, side in { "Left", "Right" } do
	PARENT[side .. "UpperArm"] = "UpperTorso"
	PARENT[side .. "LowerArm"] = side .. "UpperArm"
	PARENT[side .. "Hand"] = side .. "LowerArm"
	PARENT[side .. "UpperLeg"] = "LowerTorso"
	PARENT[side .. "LowerLeg"] = side .. "UpperLeg"
	PARENT[side .. "Foot"] = side .. "LowerLeg"
end

local MatchClipBuilder = {}

function MatchClipBuilder.build(id: string): KeyframeSequence
	local clip = (require :: any)((script.Parent :: any).MatchClips)[id]
	local sequence = Instance.new("KeyframeSequence")
	sequence.Name = "Match_" .. id
	sequence.Loop = clip.Loop
	sequence.Priority = Enum.AnimationPriority.Action4
	for _, key in clip.Keys do
		local frame = Instance.new("Keyframe")
		frame.Time = key[1]
		local poses: { [string]: Pose } = {}
		local function poseOf(part: string): Pose
			local pose = poses[part]
			if not pose then
				pose = Instance.new("Pose")
				pose.Name = part
				pose.Weight = 0 -- parts that are only on the way to an animated one keep their own motion
				poses[part] = pose
				local parent = PARENT[part]
				if parent then
					poseOf(parent):AddSubPose(pose)
				else
					frame:AddPose(pose)
				end
			end
			return pose
		end
		for part, v in key[2] do
			local pose = poseOf(part)
			pose.Weight = 1
			pose.CFrame = CFrame.new(v[5] or 0, v[6] or 0, v[7] or 0, v[1], v[2], v[3], v[4])
		end
		sequence:AddKeyframe(frame)
	end
	return sequence
end

function MatchClipBuilder.uploadAll(): string
	local ids: { string } = {}
	for _, id in { "Down", "Carry", "Carried", "Grab", "Revive" } do
		local sequence = MatchClipBuilder.build(id)
		for attempt = 1, 4 do
			local ok, result, assetId = pcall(function()
				return (AssetService :: any):CreateAssetAsync(sequence, Enum.AssetType.Animation, {
					Name = "RAX_Match_" .. id,
					Description = "RAX down and carry animation",
				})
			end)
			if ok and result == Enum.CreateAssetResult.Success then
				table.insert(ids, `{id} = "rbxassetid://{assetId}",`)
				break
			end
			assert(attempt < 4, `{id}: upload failed ({result})`)
			task.wait(3)
		end
	end
	return table.concat(ids, "\n")
end

return MatchClipBuilder
