--!strict
-- Kenney animation clips wired into the game (see docs/KENNEY_ANIMATIONS.md for the full audit).
-- Source files live in assets/Animation/*.fbx (Kenney "Animated Characters Bundle" / "Animation"
-- pack, identical copies). Those FBXs animate Kenney's own blocky rig (armature "Root", bones
-- Hips/Spine/Chest/RightArm/...), NOT a Roblox R6/R15 rig. They were retargeted onto a Roblox
-- R15 rig (world-rotation deltas + rest-pose limb alignment, baked at 30 fps with linear keys,
-- root motion scaled to R15 hip height) and uploaded as R15 Animation assets; the ids below are
-- those uploads. A rest-pose mismatch means R6 characters fall back to the procedural poses
-- (CombatAnim only uses a Kenney clip on R15).
--
-- Durations were measured in Blender (30 fps action ranges).

export type KenneyClip = {
	Id: string,
	SourceFile: string, -- assets/Animation/<file>.fbx
	Duration: number, -- seconds, measured from the FBX action
	AnimationId: string, -- "" = not uploaded yet (procedural fallback plays instead)
	Use: string, -- where CombatAnim tries this clip first
}

local CLIPS: { [string]: KenneyClip } = {
	Attack = {
		Id = "Attack",
		SourceFile = "assets/Animation/attack.fbx",
		Duration = 1.0,
		AnimationId = "rbxassetid://102868345085135",
		Use = "Melee swings with a weapon (Slash/Chop/Mine/Thrust styles)",
	},
	Punch = {
		Id = "Punch",
		SourceFile = "assets/Animation/punch.fbx",
		Duration = 0.8,
		AnimationId = "rbxassetid://76514795693997",
		Use = "Bare-fist swings",
	},
	Shoot = {
		Id = "Shoot",
		SourceFile = "assets/Animation/shoot.fbx",
		Duration = 1.07,
		AnimationId = "rbxassetid://138740351604874",
		Use = "HuntingBow release (Draw style)",
	},
	Death = {
		Id = "Death",
		SourceFile = "assets/Animation/death.fbx",
		Duration = 0.73,
		AnimationId = "rbxassetid://84241443149958",
		Use = "Player death",
	},
	InteractStanding = {
		Id = "InteractStanding",
		SourceFile = "assets/Animation/interactStanding.fbx",
		Duration = 1.07,
		AnimationId = "rbxassetid://130879134305543",
		Use = "Interact and Extraction terminal actions",
	},
	InteractGround = {
		Id = "InteractGround",
		SourceFile = "assets/Animation/interactGround.fbx",
		Duration = 2.03,
		AnimationId = "rbxassetid://81358344845301",
		Use = "Bare-hand gathering and loot pickup (bent down)",
	},
}

local KenneyAnimConfig = {}

KenneyAnimConfig.Clips = CLIPS

-- True once a clip has been retargeted and uploaded (AnimationId filled in). Callers check this
-- before building any tool props, so an unuploaded clip costs nothing per swing.
function KenneyAnimConfig.IsReady(clipId: string): boolean
	local clip = CLIPS[clipId]
	return clip ~= nil and clip.AnimationId ~= "" and clip.AnimationId ~= "rbxassetid://0"
end

-- The clip CombatAnim tries for a swing style (nil = always procedural, e.g. unknown styles).
function KenneyAnimConfig.SwingClip(style: string): string?
	if style == "Punch" then
		return "Punch"
	elseif style == "Draw" then
		return "Shoot"
	elseif style ~= "" then
		return "Attack"
	end
	return nil
end

return KenneyAnimConfig
