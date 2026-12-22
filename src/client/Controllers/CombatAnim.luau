--!strict
-- CombatAnim: client-side action animation for every accepted player action (attacks, gather,
-- craft, build, eat/drink, hurt, death, interactions...) and monster presentation effects.
-- Presentation only: every event is fired by the server AFTER it decided the outcome, and this
-- module never changes damage, cooldown or hit detection.
--
-- Clips are authored in code as pose curves (pose language: radians per body part, same axes as
-- the procedural version) and baked at 60 fps into a KeyframeSequence, registered once per rig
-- type through AnimationClipProvider and played with Animator:LoadAnimation at Action priority.
-- Nothing is uploaded: this works on modern R15 rigs (AnimationConstraint) and on R6 (Motor6D),
-- because the built-in Animator drives the rig instead of us writing transforms under it.

local AnimationClipProvider = game:GetService("AnimationClipProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local KenneyAnimConfig = require(ReplicatedStorage.Shared.KenneyAnimConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local MonsterAnim = require(script.Parent.MonsterAnim)

type Angles = { number } -- { pitch (about character right), roll (about forward), yaw (about up) } in radians
type Pose = { [string]: Angles }
type RigName = "R15" | "R6"
type RigPose = { [string]: Angles }
type PoseFn = (alpha: number) -> Pose
type ActiveClip = {
	token: number,
	kind: string,
	track: AnimationTrack,
	props: { Instance },
}

local FPS = 60
local CARRY_DURATION = 1.4

local CombatAnim = {}

-- ---------------------------------------------------------------------------
-- Math helpers
-- ---------------------------------------------------------------------------

local function a(pitch: number, roll: number?, yaw: number?): Angles
	return { pitch, roll or 0, yaw or 0 }
end

local function easeOut(alpha: number): number
	return 1 - (1 - math.clamp(alpha, 0, 1)) ^ 3
end

local function smooth(alpha: number): number
	local t = math.clamp(alpha, 0, 1)
	return t * t * (3 - 2 * t)
end

local function pulse(alpha: number): number
	return math.sin(math.clamp(alpha, 0, 1) * math.pi)
end

local function mix(from: Pose, to: Pose, t: number): Pose
	local out: Pose = {}
	for key, value in from do
		local target = to[key]
		local tp = if target then target[1] else 0
		local tr = if target then target[2] else 0
		local ty = if target then target[3] else 0
		out[key] = {
			value[1] + (tp - value[1]) * t,
			value[2] + (tr - value[2]) * t,
			value[3] + (ty - value[3]) * t,
		}
	end
	for key, value in to do
		if out[key] == nil then
			out[key] = { value[1] * t, value[2] * t, value[3] * t }
		end
	end
	return out
end

-- Rest -> anticipation (0..windup) -> strike (2 frames) -> hitstop hold -> recover.
local function swingPose(
	alpha: number,
	windupSeconds: number,
	duration: number,
	windup: Pose,
	strike: Pose
): Pose
	local w = math.clamp(windupSeconds / duration, 0.08, 0.6)
	local hit = math.min(0.92, w + 2 / FPS / duration)
	local hold = math.min(0.96, hit + 3 / FPS / duration)
	if alpha < w then
		return mix({}, windup, easeOut(alpha / w))
	elseif alpha < hit then
		return mix(windup, strike, smooth((alpha - w) / (hit - w)))
	elseif alpha < hold then
		return strike
	else
		return mix(strike, {}, smooth((alpha - hold) / (1 - hold)))
	end
end

-- ---------------------------------------------------------------------------
-- Rig pose language -> KeyframeSequence poses
-- ---------------------------------------------------------------------------

-- Logical joint key -> real R15/R6 pose (part) name. R6 has no elbows / knees, so those entries
-- are dropped there exactly like the old procedural rig did.
local R15_MAP: { [string]: string } = {
	root = "LowerTorso",
	waist = "UpperTorso",
	neck = "Head",
	rshoulder = "RightUpperArm",
	lshoulder = "LeftUpperArm",
	relbow = "RightLowerArm",
	lelbow = "LeftLowerArm",
	rhand = "RightHand",
	lhand = "LeftHand",
	rhip = "RightUpperLeg",
	lhip = "LeftUpperLeg",
	rknee = "RightLowerLeg",
	lknee = "LeftLowerLeg",
	rankle = "RightFoot",
	lankle = "LeftFoot",
}

local R6_MAP: { [string]: string } = {
	root = "Torso",
	waist = "Torso",
	neck = "Head",
	rshoulder = "Right Arm",
	lshoulder = "Left Arm",
	rhip = "Right Leg",
	lhip = "Left Leg",
}

local R15_PARENT: { [string]: string } = {
	LowerTorso = "HumanoidRootPart",
	UpperTorso = "LowerTorso",
	Head = "UpperTorso",
	RightUpperArm = "UpperTorso",
	RightLowerArm = "RightUpperArm",
	RightHand = "RightLowerArm",
	LeftUpperArm = "UpperTorso",
	LeftLowerArm = "LeftUpperArm",
	LeftHand = "LeftLowerArm",
	RightUpperLeg = "LowerTorso",
	RightLowerLeg = "RightUpperLeg",
	RightFoot = "RightLowerLeg",
	LeftUpperLeg = "LowerTorso",
	LeftLowerLeg = "LeftUpperLeg",
	LeftFoot = "LeftLowerLeg",
}

local R6_PARENT: { [string]: string } = {
	Torso = "HumanoidRootPart",
	Head = "Torso",
	["Right Arm"] = "Torso",
	["Left Arm"] = "Torso",
	["Right Leg"] = "Torso",
	["Left Leg"] = "Torso",
}

-- R6 Motor6D C0 rotations (from the fwjelaa AnimKit rig): the pose CFrame is expressed in the
-- joint frame, so the rig's C0 rotation has to be conjugated around it.
local R6_ROOT = CFrame.new(0, 0, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0)
local R6_RIGHT = CFrame.new(0, 0, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0)
local R6_LEFT = CFrame.new(0, 0, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0)
local R6_ROT: { [string]: CFrame } = {
	Torso = R6_ROOT,
	Head = R6_ROOT,
	["Right Arm"] = R6_RIGHT,
	["Left Arm"] = R6_LEFT,
	["Right Leg"] = R6_RIGHT,
	["Left Leg"] = R6_LEFT,
}

local function toRigPose(logical: Pose, rigName: RigName): RigPose
	local map = if rigName == "R6" then R6_MAP else R15_MAP
	local out: RigPose = {}
	for key, angles in logical do
		local part = map[key]
		if part then
			local existing = out[part]
			if existing then
				for i = 1, 3 do
					existing[i] = (existing[i] or 0) + (angles[i] or 0)
				end
				for i = 4, 6 do
					local extra = angles[i]
					if extra then
						existing[i] = (existing[i] or 0) + extra
					end
				end
			else
				local copy: Angles = { angles[1] or 0, angles[2] or 0, angles[3] or 0 }
				for i = 4, 6 do
					local extra = angles[i]
					if extra then
						copy[i] = extra
					end
				end
				out[part] = copy
			end
		end
	end
	return out
end

local function poseCFrame(rigName: RigName, part: string, value: Angles): CFrame
	local localFrame = CFrame.new(value[4] or 0, value[5] or 0, value[6] or 0)
		* CFrame.Angles(value[1] or 0, value[2] or 0, value[3] or 0)
	if rigName == "R15" then
		return localFrame
	end
	local rot = R6_ROT[part]
	if not rot then
		return localFrame
	end
	return rot:Inverse() * localFrame * rot
end

-- Bakes a pose curve into a KeyframeSequence: every frame carries every joint that moves at any
-- point of the clip (missing values are rest), with linear easing between the 60 fps samples.
local function buildKeyframeSequence(
	rigName: RigName,
	key: string,
	duration: number,
	loop: boolean,
	poseFn: PoseFn
): KeyframeSequence
	local count = math.max(2, math.ceil(duration * FPS))
	local samples: { [number]: RigPose } = {}
	local keys: { [string]: boolean } = {}
	for i = 0, count do
		local framePose = toRigPose(poseFn(i / count), rigName)
		samples[i] = framePose
		for part in framePose do
			keys[part] = true
		end
	end
	local parentOf = if rigName == "R6" then R6_PARENT else R15_PARENT
	local kfs = Instance.new("KeyframeSequence")
	kfs.Name = key
	kfs.Loop = loop
	kfs.Priority = Enum.AnimationPriority.Action
	for i = 0, count do
		local kf = Instance.new("Keyframe")
		kf.Time = i * duration / count
		kf.Parent = kfs
		local made: { [string]: Instance } = {}
		local function poseFor(part: string): Instance
			local existing = made[part]
			if existing then
				return existing
			end
			local pose = Instance.new("Pose")
			pose.Name = part
			pose.Weight = 0 -- placeholder ancestors are ignored by playback
			local parent = if part == "HumanoidRootPart" then nil else parentOf[part]
			pose.Parent = if parent then poseFor(parent) else kf
			made[part] = pose
			return pose
		end
		local framePose = samples[i]
		local any = false
		for part in keys do
			local pose = poseFor(part)
			pose.CFrame = poseCFrame(rigName, part, framePose[part] or { 0, 0, 0 })
			pose.Weight = 1
			pose.EasingStyle = Enum.PoseEasingStyle.Linear
			pose.EasingDirection = Enum.PoseEasingDirection.In
			any = true
		end
		if any then
			poseFor("HumanoidRootPart")
		end
	end
	return kfs
end

local registeredIds: { [string]: string } = {}
local animations: { [string]: Animation } = {}

local function getAnimation(
	rigName: RigName,
	key: string,
	duration: number,
	loop: boolean,
	poseFn: PoseFn
): Animation
	local cacheKey = rigName .. "|" .. key
	local cached = animations[cacheKey]
	if cached then
		return cached
	end
	local id = registeredIds[cacheKey]
	if not id then
		local kfs = buildKeyframeSequence(rigName, key, duration, loop, poseFn)
		id = AnimationClipProvider:RegisterAnimationClip(kfs)
		kfs:Destroy()
		registeredIds[cacheKey] = id
	end
	local anim = Instance.new("Animation")
	anim.Name = key
	anim.AnimationId = id
	animations[cacheKey] = anim
	return anim
end

-- ---------------------------------------------------------------------------
-- Playback state
-- ---------------------------------------------------------------------------

local active: { [Model]: ActiveClip } = setmetatable({}, { __mode = "k" }) :: any
local tokens: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any

local function rigNameOf(character: Model): RigName?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid:IsA("Humanoid") and humanoid.RigType == Enum.HumanoidRigType.R6 then
		return "R6"
	end
	if character:FindFirstChild("LowerTorso") then
		return "R15"
	end
	if character:FindFirstChild("Torso") then
		return "R6"
	end
	return nil
end

local function destroyProps(props: { Instance })
	for _, prop in props do
		pcall(function()
			prop:Destroy()
		end)
	end
end

local function stopClip(character: Model, fade: number?)
	local clip = active[character]
	if not clip then
		return
	end
	active[character] = nil
	tokens[character] = (tokens[character] or 0) + 1
	pcall(function()
		clip.track:Stop(fade or 0.05)
	end)
	destroyProps(clip.props)
end

local function playClip(
	character: Model,
	key: string,
	duration: number,
	loop: boolean,
	poseFn: PoseFn,
	props: { Instance }?,
	stopAfter: number?
)
	local ownedProps = props or {}
	local humanoidInstance = character:FindFirstChildOfClass("Humanoid")
	local humanoid: Humanoid? = if humanoidInstance and humanoidInstance:IsA("Humanoid")
		then humanoidInstance
		else nil
	local rigName = if humanoid then rigNameOf(character) else nil
	if not humanoid or not rigName then
		destroyProps(ownedProps)
		return
	end
	local foundAnimator = humanoid:FindFirstChildOfClass("Animator")
	local animator: Animator = if foundAnimator and foundAnimator:IsA("Animator")
		then foundAnimator
		else Instance.new("Animator")
	animator.Parent = humanoid
	stopClip(character, 0.06)
	local token = (tokens[character] or 0) + 1
	tokens[character] = token
	local anim = getAnimation(rigName, key, duration, loop, poseFn)
	local track: AnimationTrack = animator:LoadAnimation(anim)
	track.Priority = Enum.AnimationPriority.Action
	track.Looped = loop
	track:Play(0.06, 1, 1)
	local clip: ActiveClip = { token = token, kind = key, track = track, props = ownedProps }
	active[character] = clip
	local lifetime = if stopAfter then stopAfter elseif not loop then duration else nil
	if lifetime then
		task.delay(lifetime + 0.08, function()
			if active[character] == clip and tokens[character] == token then
				active[character] = nil
				pcall(function()
					track:Stop(0.08)
				end)
				destroyProps(ownedProps)
			end
		end)
	end
end

-- ---------------------------------------------------------------------------
-- Tool props (temporary, client-side, welded to the right hand while an action plays)
-- ---------------------------------------------------------------------------

local function weldPart(
	hand: BasePart,
	size: Vector3,
	offset: CFrame,
	color: Color3,
	material: Enum.Material
): Part
	local part = Instance.new("Part")
	part.Name = "ActionProp"
	part.Anchored = false
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	part.Size = size
	part.Color = color
	part.Material = material
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.CFrame = hand.CFrame * offset
	local weld = Instance.new("Weld")
	weld.Part0 = hand
	weld.Part1 = part
	weld.C0 = offset
	weld.Parent = part
	part.Parent = hand.Parent
	return part
end

-- Hand the tool is held in: the bow is shot from the left arm (the draw pose extends the left
-- arm forward and pulls the string with the right hand), every other tool uses the right hand.
local function toolHandOf(character: Model, weaponId: string): (BasePart?, boolean)
	local isR15 = character:FindFirstChild("RightHand") ~= nil
	local handName: string
	if weaponId == "HuntingBow" then
		handName = if isR15 then "LeftHand" else "Left Arm"
	else
		handName = if isR15 then "RightHand" else "Right Arm"
	end
	local hand = character:FindFirstChild(handName)
	if hand and hand:IsA("BasePart") then
		return hand, isR15
	end
	return nil, isR15
end

-- A template in ReplicatedStorage.WeaponModels (PropModelInstaller; pivot at the grip, tool
-- extends forward) is cloned, welded to the hand and handed back as loose parts, so the existing
-- destroyProps cleanup works unchanged. No template -> the graybox parts below.
local function buildTemplateTool(weaponId: string, hand: BasePart, drop: number): { Instance }
	local folder = ReplicatedStorage:FindFirstChild("WeaponModels")
	local template = folder and folder:FindFirstChild(weaponId)
	if not template or not template:IsA("Model") then
		return {}
	end
	local clone = template:Clone()
	clone.Parent = hand.Parent
	local parts: { Instance } = {}
	for _, descendant in clone:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = false
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false
			descendant.Massless = true
			table.insert(parts, descendant)
		end
	end
	if #parts == 0 then
		clone:Destroy()
		return {}
	end
	clone:PivotTo(hand.CFrame * CFrame.new(0, drop, 0))
	for _, part in parts do
		part.Parent = hand.Parent
	end
	clone:Destroy() -- empty shell; the parts now live directly on the character
	for _, part in parts do
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = hand
		weld.Part1 = part :: BasePart
		weld.Parent = part
	end
	return parts
end

local function buildTool(weaponId: string, hand: BasePart, isR15: boolean): { Instance }
	local parts: { Instance } = {}
	local drop = if isR15 then -0.1 else -0.95
	local wood = Color3.fromRGB(122, 86, 52)
	local stone = Color3.fromRGB(150, 155, 160)
	local metal = Color3.fromRGB(190, 198, 210)

	local templateParts = buildTemplateTool(weaponId, hand, drop)
	if #templateParts > 0 then
		return templateParts
	end

	if weaponId == "Machete" then
		table.insert(
			parts,
			weldPart(
				hand,
				Vector3.new(0.2, 0.2, 0.75),
				CFrame.new(0, drop, -0.25),
				Color3.fromRGB(65, 55, 45),
				Enum.Material.SmoothPlastic
			)
		)
		table.insert(
			parts,
			weldPart(
				hand,
				Vector3.new(0.12, 0.55, 2.9),
				CFrame.new(0, drop, -1.95),
				metal,
				Enum.Material.Metal
			)
		)
	elseif weaponId == "WoodenSpear" then
		table.insert(
			parts,
			weldPart(
				hand,
				Vector3.new(0.16, 0.16, 5.4),
				CFrame.new(0, drop, -2.5),
				wood,
				Enum.Material.Wood
			)
		)
		table.insert(
			parts,
			weldPart(
				hand,
				Vector3.new(0.3, 0.3, 0.75),
				CFrame.new(0, drop, -5.55),
				stone,
				Enum.Material.Slate
			)
		)
	elseif weaponId == "WoodAxe" or weaponId == "StoneAxe" or weaponId == "IronAxe" then
		-- Lv1 Wood / Lv2 Stone / Lv3 Iron heads share one silhouette, tinted by material.
		local headColor = if string.sub(weaponId, 1, 4) == "Wood"
			then wood
			elseif string.sub(weaponId, 1, 4) == "Iron" then metal
			else stone
		local headMaterial = if string.sub(weaponId, 1, 4) == "Wood"
			then Enum.Material.Wood
			elseif string.sub(weaponId, 1, 4) == "Iron" then Enum.Material.Metal
			else Enum.Material.Slate
		table.insert(
			parts,
			weldPart(
				hand,
				Vector3.new(0.2, 0.2, 3.1),
				CFrame.new(0, drop, -1.35),
				wood,
				Enum.Material.Wood
			)
		)
		table.insert(
			parts,
			weldPart(
				hand,
				Vector3.new(0.45, 1.15, 0.42),
				CFrame.new(0.3, drop, -2.75),
				headColor,
				headMaterial
			)
		)
	elseif weaponId == "HuntingBow" then
		-- Graybox bow (the Blender HuntingBow template replaces it): two limb segments in the
		-- YZ plane plus the string on the hand side.
		table.insert(
			parts,
			weldPart(
				hand,
				Vector3.new(0.12, 2.1, 0.12),
				CFrame.new(0, drop + 0.95, 0.12) * CFrame.Angles(math.rad(-14), 0, 0),
				wood,
				Enum.Material.Wood
			)
		)
		table.insert(
			parts,
			weldPart(
				hand,
				Vector3.new(0.12, 2.1, 0.12),
				CFrame.new(0, drop - 0.95, 0.12) * CFrame.Angles(math.rad(14), 0, 0),
				wood,
				Enum.Material.Wood
			)
		)
		table.insert(
			parts,
			weldPart(
				hand,
				Vector3.new(0.05, 3.5, 0.05),
				CFrame.new(0, drop, 0.32),
				Color3.fromRGB(220, 210, 190),
				Enum.Material.SmoothPlastic
			)
		)
	elseif weaponId == "WoodPickaxe" or weaponId == "StonePickaxe" or weaponId == "IronPickaxe" then
		local headColor = if string.sub(weaponId, 1, 4) == "Wood"
			then wood
			elseif string.sub(weaponId, 1, 4) == "Iron" then metal
			else stone
		local headMaterial = if string.sub(weaponId, 1, 4) == "Wood"
			then Enum.Material.Wood
			elseif string.sub(weaponId, 1, 4) == "Iron" then Enum.Material.Metal
			else Enum.Material.Slate
		table.insert(
			parts,
			weldPart(
				hand,
				Vector3.new(0.2, 0.2, 3.1),
				CFrame.new(0, drop, -1.35),
				wood,
				Enum.Material.Wood
			)
		)
		table.insert(
			parts,
			weldPart(
				hand,
				Vector3.new(2.0, 0.38, 0.42),
				CFrame.new(0, drop, -2.8),
				headColor,
				headMaterial
			)
		)
	end
	return parts
end

-- Model -> the tool currently welded into its hand. Weak keys: a despawned character drops out.
-- Declared before propsFor, which must know whether the tool is already held.
local heldProps: { [Model]: { id: string, parts: { Instance } } } = setmetatable(
	{},
	{ __mode = "k" }
) :: any
local equippedItemId: string? = nil -- what the local player has selected, for respawns

local function propsFor(character: Model, weaponId: string?): { Instance }
	if not weaponId then
		return {}
	end
	-- The local player's equipped tool is already in hand (CombatAnim.SetHeld): the clip must not
	-- build a second copy of the same tool, and it must not destroy the held one when it ends.
	local entry = heldProps[character]
	if entry and entry.id == weaponId and character.Parent ~= nil then
		return {}
	end
	local hand, isR15 = toolHandOf(character, weaponId)
	if hand then
		return buildTool(weaponId, hand, isR15)
	end
	return {}
end

-- ---------------------------------------------------------------------------
-- Held tool (the equipped hotbar slot, kept in the right hand until it changes)
-- ---------------------------------------------------------------------------

local function clearHeld(character: Model?)
	if not character then
		return
	end
	local entry = heldProps[character]
	if entry then
		heldProps[character] = nil
		destroyProps(entry.parts)
	end
end

-- Equip (or with nil, put away) the tool in the local player's right hand. Called by InventoryUI
-- whenever the server confirms a new selection.
function CombatAnim.SetHeld(itemId: string?)
	local player = Players.LocalPlayer
	equippedItemId = itemId
	local character = player.Character
	for model in heldProps do
		if model ~= character then
			clearHeld(model)
		end
	end
	if not character or not itemId then
		clearHeld(character)
		return
	end
	local entry = heldProps[character]
	if entry and entry.id == itemId then
		return
	end
	clearHeld(character)
	local hand, isR15 = toolHandOf(character, itemId)
	if not hand then
		return
	end
	local parts = buildTool(itemId, hand, isR15)
	if #parts == 0 then
		-- Not a hand-held item (resources, placeables): nothing to show.
		return
	end
	heldProps[character] = { id = itemId, parts = parts }
end

-- ---------------------------------------------------------------------------
-- Player pose library (radians, same meaning on R15 and R6 via the mapping above)
-- ---------------------------------------------------------------------------

-- Pose library: every swing now carries the hips and legs too (root = lean / weight shift,
-- rhip/lhip/rknee/lknee = stance), so the strike reads with the whole body instead of only arms.
local SWING_POSES: { [string]: { windup: Pose, strike: Pose } } = {
	Punch = {
		windup = {
			root = a(-0.09, 0, 0.08), -- weight settles on the back foot
			rshoulder = a(0.75, -0.1, 0),
			relbow = a(1.7, 0, 0),
			lshoulder = a(0.95, 0.1, 0),
			lelbow = a(1.4, 0, 0),
			waist = a(0, 0, -0.25),
			neck = a(-0.05, 0, 0),
			rhip = a(-0.16, 0, 0),
			lhip = a(0.1, 0, 0),
			rknee = a(0.3, 0, 0),
			lknee = a(0.1, 0, 0),
		},
		strike = {
			root = a(0.1, 0, -0.05), -- weight drives forward into the punch
			rshoulder = a(1.55, -0.05, 0),
			relbow = a(0.08, 0, 0),
			lshoulder = a(0.9, 0.1, 0),
			lelbow = a(1.4, 0, 0),
			waist = a(-0.08, 0, 0.3),
			neck = a(-0.08, 0, 0),
			rhip = a(0.13, 0, 0),
			lhip = a(-0.09, 0, 0),
			rknee = a(0.05, 0, 0),
			lknee = a(0.24, 0, 0),
		},
	},
	Slash = {
		windup = {
			root = a(-0.06, 0, 0.1), -- coil away from the target, blade drawn back
			rshoulder = a(1.75, 1.0, 0.2),
			relbow = a(0.75, 0, 0),
			lshoulder = a(0.65, -0.2, 0),
			lelbow = a(1.0, 0, 0),
			waist = a(0.05, 0, -0.35),
			neck = a(-0.05, 0, -0.1),
			rhip = a(-0.14, 0, 0),
			lhip = a(0.08, 0, 0),
			rknee = a(0.26, 0, 0),
			lknee = a(0.1, 0, 0),
		},
		strike = {
			root = a(0.12, 0, -0.1), -- hips whip through the cut
			rshoulder = a(1.1, -0.5, 0.1),
			relbow = a(0.12, 0, 0),
			lshoulder = a(0.5, -0.2, 0),
			lelbow = a(1.0, 0, 0),
			waist = a(-0.25, 0, 0.45),
			neck = a(-0.12, 0, 0.1),
			rhip = a(0.16, 0, 0),
			lhip = a(-0.1, 0, 0),
			rknee = a(0.06, 0, 0),
			lknee = a(0.28, 0, 0),
		},
	},
	Chop = {
		windup = {
			root = a(0.14, 0, 0), -- arch back, axe overhead
			rshoulder = a(2.85, 0.1, 0),
			relbow = a(0.35, 0, 0),
			lshoulder = a(1.9, -0.25, 0),
			lelbow = a(0.85, 0, 0),
			waist = a(0.22, 0, 0),
			neck = a(0.05, 0, 0),
			rhip = a(-0.1, 0, 0),
			lhip = a(-0.06, 0, 0),
			rknee = a(0.18, 0, 0),
			lknee = a(0.14, 0, 0),
		},
		strike = {
			root = a(-0.2, 0, 0), -- slam the whole torso down with the swing
			rshoulder = a(0.75, 0.05, 0),
			relbow = a(0.12, 0, 0),
			lshoulder = a(1.15, -0.15, 0),
			lelbow = a(0.45, 0, 0),
			waist = a(-0.55, 0, 0),
			neck = a(-0.18, 0, 0),
			rhip = a(0.2, 0, 0),
			lhip = a(0.14, 0, 0),
			rknee = a(0.3, 0, 0),
			lknee = a(0.34, 0, 0),
		},
	},
	Mine = {
		windup = {
			root = a(0.15, 0, 0), -- pick raised behind the shoulder
			rshoulder = a(2.95, 0.18, 0),
			relbow = a(0.5, 0, 0),
			lshoulder = a(1.95, -0.28, 0),
			lelbow = a(1.0, 0, 0),
			waist = a(0.25, 0, 0),
			neck = a(0.05, 0, 0),
			rhip = a(-0.1, 0, 0),
			lhip = a(-0.06, 0, 0),
			rknee = a(0.2, 0, 0),
			lknee = a(0.14, 0, 0),
		},
		strike = {
			root = a(-0.22, 0, 0), -- drive down into the rock
			rshoulder = a(0.65, 0.0, 0),
			relbow = a(0.18, 0, 0),
			lshoulder = a(1.15, -0.18, 0),
			lelbow = a(0.5, 0, 0),
			waist = a(-0.65, 0, 0),
			neck = a(-0.22, 0, 0),
			rhip = a(0.22, 0, 0),
			lhip = a(0.15, 0, 0),
			rknee = a(0.34, 0, 0),
			lknee = a(0.36, 0, 0),
		},
	},
	Thrust = {
		windup = {
			root = a(-0.1, 0, 0.06), -- weight back, spear drawn in
			rshoulder = a(0.8, 0.3, -0.2),
			relbow = a(1.9, 0, 0),
			lshoulder = a(1.05, -0.2, 0),
			lelbow = a(0.45, 0, 0),
			waist = a(0.05, 0, -0.4),
			neck = a(-0.04, 0, -0.08),
			rhip = a(-0.18, 0, 0),
			lhip = a(0.12, 0, 0),
			rknee = a(0.3, 0, 0),
			lknee = a(0.1, 0, 0),
		},
		strike = {
			root = a(0.18, 0, -0.08), -- lunge off the back leg
			rshoulder = a(1.45, 0.05, 0.1),
			relbow = a(0.05, 0, 0),
			lshoulder = a(1.25, -0.1, 0),
			lelbow = a(0.2, 0, 0),
			waist = a(-0.25, 0, 0.35),
			neck = a(-0.08, 0, 0),
			rhip = a(0.24, 0, 0),
			lhip = a(-0.16, 0, 0),
			rknee = a(0.08, 0, 0),
			lknee = a(0.3, 0, 0),
		},
	},
	-- Hunting bow: windup = bow arm (left) extended forward with the bow upright and the string
	-- hand (right) pulled to the cheek; strike = the release (string hand snaps back, bow arm
	-- holds steady). Angles were solved against the R15 joint anchors so the left hand keeps the
	-- bow vertical at chest height and the right hand lands beside the head.
	Draw = {
		windup = {
			root = a(-0.03, 0, 0),
			waist = a(0.02, 0.08, 0),
			neck = a(-0.02, 0, 0),
			rshoulder = a(1.514, 0.618, 1.29),
			relbow = a(2.455, -1.2, 0),
			rhand = a(-0.967, -0.051, 0.145),
			lshoulder = a(1.997, 0.173, 0.525),
			lelbow = a(0.117, 0, 0),
			lhand = a(-2.164, 0.467, 0.078),
			rhip = a(0.1, 0, 0),
			lhip = a(-0.12, 0, 0),
			rknee = a(0.14, 0, 0),
			lknee = a(0.1, 0, 0),
		},
		strike = {
			root = a(-0.02, 0, 0),
			waist = a(-0.02, 0.05, 0),
			neck = a(-0.02, 0, 0),
			rshoulder = a(2.17, 0.545, 1.285),
			relbow = a(1.959, 1.2, 0),
			rhand = a(0.764, -0.193, -0.148),
			lshoulder = a(2.03, 0.175, 0.52),
			lelbow = a(0.1, 0, 0),
			lhand = a(-2.18, 0.47, 0.08),
			rhip = a(0.05, 0, 0),
			lhip = a(-0.06, 0, 0),
			rknee = a(0.08, 0, 0),
			lknee = a(0.06, 0, 0),
		},
	},
	-- Heavy attack: both hands wind up high behind the head, then the whole body slams down
	-- into a deep stance (longer wind-up + recovery than a light swing; the server lands it
	-- at HEAVY_ANIM.Windup and adds knockback / stagger on hit).
	Heavy = {
		windup = {
			root = a(0.22, 0, 0.06),
			rshoulder = a(2.95, 0.25, -0.1),
			relbow = a(0.55, 0, 0),
			lshoulder = a(2.75, -0.3, 0.1),
			lelbow = a(0.7, 0, 0),
			waist = a(0.32, 0, -0.15),
			neck = a(0.1, 0, 0),
			rhip = a(-0.18, 0, 0),
			lhip = a(-0.1, 0, 0),
			rknee = a(0.32, 0, 0),
			lknee = a(0.22, 0, 0),
		},
		strike = {
			root = a(-0.3, 0, -0.05),
			rshoulder = a(0.55, 0.08, 0),
			relbow = a(0.1, 0, 0),
			lshoulder = a(0.75, -0.12, 0),
			lelbow = a(0.22, 0, 0),
			waist = a(-0.72, 0, 0.1),
			neck = a(-0.26, 0, 0),
			rhip = a(0.3, 0, 0),
			lhip = a(0.22, 0, 0),
			rknee = a(0.46, 0, 0),
			lknee = a(0.5, 0, 0),
		},
	},
}

-- Kenney clips (KenneyAnimConfig): retargeted + uploaded Roblox animations. An empty
-- AnimationId means "not uploaded yet" and playKenney returns false, so the caller keeps the
-- procedural pose below. A filled id plays on the real rig through the Animator at Action
-- priority, time-stretched to fitTo seconds so it lands on the same frame the server resolved.
-- Presentation only, exactly like the procedural clips.
local kenneyAnimations: { [string]: Animation } = {}

local function playKenney(
	character: Model,
	clipId: string,
	fitTo: number?,
	props: { Instance }?
): boolean
	local clip = KenneyAnimConfig.Clips[clipId]
	local ownedProps = props or {}
	if not clip or clip.AnimationId == "" or clip.AnimationId == "rbxassetid://0" then
		destroyProps(ownedProps)
		return false
	end
	local humanoidInstance = character:FindFirstChildOfClass("Humanoid")
	local humanoid: Humanoid? = if humanoidInstance and humanoidInstance:IsA("Humanoid")
		then humanoidInstance
		else nil
	if not humanoid or rigNameOf(character) ~= "R15" then
		-- The uploaded clips are R15 KeyframeSequences; R6 characters keep the procedural poses.
		destroyProps(ownedProps)
		return false
	end
	local foundAnimator = humanoid:FindFirstChildOfClass("Animator")
	local animator: Animator = if foundAnimator and foundAnimator:IsA("Animator")
		then foundAnimator
		else Instance.new("Animator")
	animator.Parent = humanoid
	local anim = kenneyAnimations[clipId]
	if not anim then
		anim = Instance.new("Animation")
		anim.Name = "Kenney_" .. clipId
		anim.AnimationId = clip.AnimationId
		kenneyAnimations[clipId] = anim
	end
	local ok, loaded = pcall(function()
		return animator:LoadAnimation(anim)
	end)
	if not ok or not loaded then
		destroyProps(ownedProps)
		return false
	end
	local track = loaded :: AnimationTrack
	local length = math.max(track.Length, 0.1)
	stopClip(character, 0.06)
	local token = (tokens[character] or 0) + 1
	tokens[character] = token
	track.Priority = Enum.AnimationPriority.Action
	track.Looped = false
	if fitTo and fitTo > 0 then
		track:AdjustSpeed(math.clamp(length / fitTo, 0.25, 4))
	end
	track:Play(0.06, 1, 1)
	local activeClip: ActiveClip =
		{ token = token, kind = "Kenney_" .. clipId, track = track, props = ownedProps }
	active[character] = activeClip
	task.delay((fitTo or length) + 0.08, function()
		if active[character] == activeClip and tokens[character] == token then
			active[character] = nil
			pcall(function()
				track:Stop(0.08)
			end)
			destroyProps(ownedProps)
		end
	end)
	return true
end

local MIRROR_KEY: { [string]: string } = {
	rshoulder = "lshoulder",
	lshoulder = "rshoulder",
	relbow = "lelbow",
	lelbow = "relbow",
	rhand = "lhand",
	lhand = "rhand",
	rhip = "lhip",
	lhip = "rhip",
	rknee = "lknee",
	lknee = "rknee",
	rankle = "lankle",
	lankle = "rankle",
}

-- Swaps left and right limbs and flips the sideways twist (roll / yaw). Only used for bare-hand
-- combos: a held tool lives in the right hand, so a mirrored swing would swing the empty arm.
local function mirrorPose(pose: Pose): Pose
	local out: Pose = {}
	for key, angles in pose do
		local target = MIRROR_KEY[key] or key
		out[target] = {
			angles[1] or 0,
			-(angles[2] or 0),
			-(angles[3] or 0),
			-(angles[4] or 0),
			angles[5] or 0,
			angles[6] or 0,
		}
	end
	return out
end

local function scalePose(pose: Pose, factor: number): Pose
	local out: Pose = {}
	for key, angles in pose do
		out[key] = {
			(angles[1] or 0) * factor,
			(angles[2] or 0) * factor,
			(angles[3] or 0) * factor,
		}
	end
	return out
end

local function swingAction(attacker: Player, weaponId: string?, heavy: boolean?, step: number?)
	local character = attacker.Character
	if not character then
		return
	end
	local comboStep = if step and step >= 1 then math.floor(step) else 1
	local cfg = CombatConfig.GetSwingAnimation(weaponId, comboStep, heavy == true)
	-- A retargeted Kenney clip, when uploaded, replaces the procedural swing for this style.
	local kenneyClip = KenneyAnimConfig.SwingClip(cfg.Style)
	if
		kenneyClip
		and KenneyAnimConfig.IsReady(kenneyClip)
		and playKenney(character, kenneyClip, cfg.Duration, propsFor(character, weaponId))
	then
		return
	end
	local fallbackPoses = SWING_POSES.Punch :: { windup: Pose, strike: Pose }
	local poses: { windup: Pose, strike: Pose } = SWING_POSES[cfg.Style] or fallbackPoses
	local windup: Pose = poses.windup
	local strike: Pose = poses.strike
	local windupSeconds, duration = cfg.Windup, cfg.Duration
	-- Combo steps read differently: step 2 (bare hands) is a mirrored off-hand strike, while a
	-- finisher (step 3 / heavy) coils deeper and lands wider with a touch more recovery.
	if not heavy and comboStep == 2 and cfg.Style == "Punch" then
		windup, strike = mirrorPose(windup), mirrorPose(strike)
	elseif not heavy and comboStep >= 3 then
		windup, strike = scalePose(windup, 1.14), scalePose(strike, 1.12)
		windupSeconds += 0.03
		duration *= 1.08
	elseif not heavy and comboStep == 2 then
		windup, strike = scalePose(windup, 0.95), scalePose(strike, 1.04)
		windupSeconds *= 0.92
		duration *= 0.94
	end
	local key = string.format(
		"Swing_%s_%s_s%d_%d_%d",
		cfg.Style,
		if heavy then "H" else "L",
		comboStep,
		math.floor(windupSeconds * 100 + 0.5),
		math.floor(duration * 100 + 0.5)
	)
	local function poseFn(alpha: number): Pose
		return swingPose(alpha, windupSeconds, duration, windup :: Pose, strike :: Pose)
	end
	playClip(character, key, duration, false, poseFn, propsFor(character, weaponId))
end

-- Bow draw hold: the server's BowState remote starts a short rise into the full draw pose
-- (Draw.windup) followed by a looping hold with a small breathing sway; the release swing
-- (Draw style) or a cancel replaces / stops it. Held while the player slowly walks.
local BOW_DRAW_RISE = 0.22
local BOW_HOLD_DURATION = 1.8

-- Per-character flag: a BowState(true) is still active (the delayed hold clip checks it).
local bowHolding: { [Model]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function isBowClip(kind: string): boolean
	return kind == "BowDrawRise" or kind == "BowDrawHold"
end

local function stopBowHold(character: Model)
	bowHolding[character] = nil
	local clip = active[character]
	if clip and isBowClip(clip.kind) then
		stopClip(character, 0.08)
	end
end

local function onBowState(player: Player, drawing: boolean, weaponId: string?)
	local character = player.Character
	if not character then
		return
	end
	if not drawing then
		stopBowHold(character)
		return
	end
	local draw = SWING_POSES.Draw.windup
	local function risePose(alpha: number): Pose
		return mix({}, draw, easeOut(alpha))
	end
	bowHolding[character] = true
	playClip(
		character,
		"BowDrawRise",
		BOW_DRAW_RISE,
		false,
		risePose,
		propsFor(character, weaponId)
	)
	local token = tokens[character]
	task.delay(BOW_DRAW_RISE, function()
		if not bowHolding[character] or tokens[character] ~= token then
			return
		end
		local function holdPose(alpha: number): Pose
			-- pulse() is 0 at both ends of the cycle, so the loop is seamless.
			return mix({}, draw, 1 + 0.03 * pulse(alpha))
		end
		playClip(
			character,
			"BowDrawHold",
			BOW_HOLD_DURATION,
			true,
			holdPose,
			propsFor(character, weaponId)
		)
	end)
end

-- Arrow in flight: a slim neon shaft that travels from the bow's chest origin to the point the
-- server's ray resolved at the server's arrow speed, then flashes and fades. Cosmetic only.
local ARROW_SIZE = 2.4

local function fireArrow(origin: Vector3, endPos: Vector3, speed: number, charge: number)
	local delta = endPos - origin
	local length = delta.Magnitude
	if length < 0.5 then
		return
	end
	local direction = delta / length
	local color = if charge >= 0.99
		then Color3.fromRGB(255, 236, 160)
		else Color3.fromRGB(240, 214, 150)
	local travel = math.clamp(length / math.max(speed, 1), 0.03, 1.5)
	local models = ReplicatedStorage:FindFirstChild("WeaponModels")
	local template = models and models:FindFirstChild("Arrow")
	local source = template and template:FindFirstChild("Main")
	local turn = CFrame.new()
	local arrow: BasePart
	if source and source:IsA("BasePart") then
		arrow = source:Clone()
		turn = source.CFrame.Rotation
	else
		arrow = Instance.new("Part")
		arrow.Color = color
		arrow.Size = Vector3.new(0.12, 0.12, math.min(length, ARROW_SIZE))
	end
	arrow.Name = "ArrowInFlight"
	arrow.Anchored = true
	arrow.CanCollide = false
	arrow.CanQuery = false
	arrow.CanTouch = false
	arrow.CastShadow = false
	arrow.CFrame = CFrame.lookAt(origin, origin + direction) * turn
	arrow.Parent = workspace
	local tween = TweenService:Create(
		arrow,
		TweenInfo.new(travel, Enum.EasingStyle.Linear, Enum.EasingDirection.In),
		{ CFrame = CFrame.lookAt(endPos, endPos + direction) * turn }
	)
	tween:Play()
	tween.Completed:Connect(function()
		arrow:Destroy()
		if length < 6 then
			return
		end
		-- small impact flash at the end point
		local flash = Instance.new("Part")
		flash.Name = "ArrowImpact"
		flash.Anchored = true
		flash.CanCollide = false
		flash.CanQuery = false
		flash.CanTouch = false
		flash.CastShadow = false
		flash.Material = Enum.Material.Neon
		flash.Color = color
		flash.Size = Vector3.new(0.35, 0.35, 0.35)
		flash.CFrame = CFrame.new(endPos)
		flash.Parent = workspace
		local fade = TweenService:Create(
			flash,
			TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Size = Vector3.new(1.6, 1.6, 1.6), Transparency = 1 }
		)
		fade:Play()
		fade.Completed:Connect(function()
			flash:Destroy()
		end)
	end)
end

local GATHER_DURATION = 0.55
local GATHER_WINDUP = 0.21

local function gatherAction(character: Model, weaponId: string?, nodeType: string)
	local variant: string
	local windup: Pose
	local strike: Pose
	-- Any tier of axe/pickaxe gathers with the Chop/Mine poses (Lv1 Wood .. Lv3 Iron alike).
	local heldDef = if weaponId then ItemConfig.Get(weaponId) else nil
	if heldDef and heldDef.ToolClass == "Axe" then
		variant = "Chop"
		windup, strike = SWING_POSES.Chop.windup, SWING_POSES.Chop.strike
	elseif heldDef and heldDef.ToolClass == "Pickaxe" then
		variant = "Mine"
		windup, strike = SWING_POSES.Mine.windup, SWING_POSES.Mine.strike
	elseif nodeType == "Tree" then
		variant = "Tree"
		-- Bare hands: two-handed push/pull on the trunk.
		windup = {
			rshoulder = a(1.05, 0.12, 0),
			lshoulder = a(1.05, -0.12, 0),
			relbow = a(1.5, 0, 0),
			lelbow = a(1.5, 0, 0),
			waist = a(0.12, 0, 0),
		}
		strike = {
			rshoulder = a(1.5, 0, 0),
			lshoulder = a(1.5, 0, 0),
			relbow = a(0.12, 0, 0),
			lelbow = a(0.12, 0, 0),
			waist = a(-0.22, 0, 0),
			neck = a(-0.1, 0, 0),
		}
	elseif nodeType == "Rock" then
		variant = "Rock"
		-- Bare hands: double overhead smash on the rock.
		windup = {
			rshoulder = a(2.65, 0.12, 0),
			lshoulder = a(2.65, -0.12, 0),
			relbow = a(0.55, 0, 0),
			lelbow = a(0.55, 0, 0),
			waist = a(0.16, 0, 0),
		}
		strike = {
			rshoulder = a(0.7, 0.05, 0),
			lshoulder = a(0.7, -0.05, 0),
			relbow = a(0.15, 0, 0),
			lelbow = a(0.15, 0, 0),
			waist = a(-0.48, 0, 0),
			neck = a(-0.18, 0, 0),
		}
	else
		variant = "Other"
		-- Bushes, crates, springs: reach forward and pull back.
		windup = {
			rshoulder = a(0.55, 0.05, 0),
			lshoulder = a(0.55, -0.05, 0),
			relbow = a(0.9, 0, 0),
			lelbow = a(0.9, 0, 0),
		}
		strike = {
			rshoulder = a(1.35, 0, 0),
			lshoulder = a(1.35, 0, 0),
			relbow = a(0.25, 0, 0),
			lelbow = a(0.25, 0, 0),
			waist = a(-0.25, 0, 0),
			neck = a(-0.1, 0, 0),
		}
	end
	local w, s = windup, strike
	-- Bare-hand gathering bends to the ground: the retargeted Kenney InteractGround clip fits
	-- that better than the poses when it has been uploaded. Tool gathers keep Chop/Mine.
	if
		variant ~= "Chop"
		and variant ~= "Mine"
		and KenneyAnimConfig.IsReady("InteractGround")
		and playKenney(character, "InteractGround", GATHER_DURATION, propsFor(character, weaponId))
	then
		return
	end
	local function poseFn(alpha: number): Pose
		return swingPose(alpha, GATHER_WINDUP, GATHER_DURATION, w, s)
	end
	playClip(
		character,
		"Gather_" .. variant,
		GATHER_DURATION,
		false,
		poseFn,
		propsFor(character, weaponId)
	)
end

-- One hammer cycle, looped while the craft is in progress (stopped by CraftDone / CancelCraft or
-- after the server-provided duration).
local CRAFT_CYCLE = 0.42

local function craftPose(alpha: number): Pose
	local hammer = (1 - math.cos(alpha * 2 * math.pi)) * 0.5
	return {
		rshoulder = a(0.95 + 0.55 * hammer, 0.05, 0),
		relbow = a(1.25 - 0.6 * hammer, 0, 0),
		lshoulder = a(0.85 + 0.08 * hammer, -0.08, 0),
		lelbow = a(1.05, 0, 0),
		waist = a(-0.28 + 0.07 * hammer, 0, 0),
		neck = a(-0.15, 0, 0),
	}
end

local function carryPose(alpha: number): Pose
	-- Subtle breathing so the carry loop does not look frozen; seamless at alpha 0 / 1.
	local lift = (1 - math.cos(alpha * 2 * math.pi)) * 0.5
	return {
		rshoulder = a(1.2 + 0.04 * lift, 0.12, 0),
		lshoulder = a(1.2 + 0.04 * lift, -0.12, 0),
		relbow = a(0.6 - 0.05 * lift, 0, 0),
		lelbow = a(0.6 - 0.05 * lift, 0, 0),
		waist = a(0.05 - 0.03 * lift, 0, 0),
		neck = a(0.03 * lift, 0, 0),
	}
end

local SIMPLE_ACTIONS: { [string]: { duration: number, pose: PoseFn } } = {
	Hurt = {
		duration = 0.34,
		pose = function(alpha: number): Pose
			local s = pulse(alpha)
			return {
				waist = a(0.35 * s, 0, 0),
				neck = a(0.28 * s, 0, 0),
				rshoulder = a(-0.3 * s, 0.35 * s, 0),
				lshoulder = a(-0.3 * s, -0.35 * s, 0),
				relbow = a(0.5 * s, 0, 0),
				lelbow = a(0.5 * s, 0, 0),
			}
		end,
	},
	Death = {
		duration = 0.8,
		pose = function(alpha: number): Pose
			local s = easeOut(alpha)
			return {
				root = a(math.rad(-82) * s, math.rad(10) * s, 0),
				rshoulder = a(0, 0.5 * s, 0),
				lshoulder = a(0, -0.55 * s, 0),
				relbow = a(0.35 * s, 0, 0),
				lelbow = a(0.35 * s, 0, 0),
				neck = a(math.rad(-15) * s, 0, 0),
			}
		end,
	},
	CancelCraft = {
		duration = 0.22,
		pose = function(alpha: number): Pose
			local s = pulse(alpha)
			return {
				rshoulder = a(0.45 * s, 0.05, 0),
				lshoulder = a(0.45 * s, -0.05, 0),
				relbow = a(0.5 * s, 0, 0),
				lelbow = a(0.5 * s, 0, 0),
				waist = a(-0.12 * s, 0, 0),
			}
		end,
	},
	CraftDone = {
		duration = 0.32,
		pose = function(alpha: number): Pose
			local s = pulse(alpha)
			return {
				rshoulder = a(1.25 * s, 0.05, 0),
				relbow = a(1.1 * s, 0, 0),
				lshoulder = a(0.5 * s, -0.05, 0),
				lelbow = a(0.7 * s, 0, 0),
				waist = a(-0.14 * s, 0, 0),
				neck = a(-0.1 * s, 0, 0),
			}
		end,
	},
	Build = {
		duration = 0.5,
		pose = function(alpha: number): Pose
			local s = pulse(alpha)
			return {
				waist = a(-0.48 * s, 0, 0),
				neck = a(-0.22 * s, 0, 0),
				rshoulder = a(0.8 * s, 0.08 * s, 0),
				lshoulder = a(0.8 * s, -0.08 * s, 0),
				relbow = a(0.7 * s, 0, 0),
				lelbow = a(0.7 * s, 0, 0),
				rhip = a(-0.25 * s, 0, 0),
				lhip = a(-0.25 * s, 0, 0),
				rknee = a(0.45 * s, 0, 0),
				lknee = a(0.45 * s, 0, 0),
			}
		end,
	},
	Demolish = {
		duration = 0.45,
		pose = function(alpha: number): Pose
			local windup =
				{ rshoulder = a(2.5, 0.1, 0), relbow = a(0.5, 0, 0), waist = a(0.15, 0, 0) }
			local strike = {
				rshoulder = a(0.65, 0.05, 0),
				relbow = a(0.15, 0, 0),
				waist = a(-0.5, 0, 0),
				neck = a(-0.16, 0, 0),
			}
			return swingPose(alpha, 0.18, 0.45, windup, strike)
		end,
	},
	Interact = {
		duration = 0.45,
		pose = function(alpha: number): Pose
			local s = pulse(alpha)
			return {
				rshoulder = a(1.38 * s, -0.1 * s, 0),
				relbow = a(0.55 * (1 - s), 0, 0),
				lshoulder = a(0.35 * s, -0.05 * s, 0),
				lelbow = a(0.7 * s, 0, 0),
				waist = a(-0.14 * s, 0, 0),
				neck = a(-0.1 * s, 0, 0),
			}
		end,
	},
	Extract = {
		duration = 0.6,
		pose = function(alpha: number): Pose
			local s = pulse(alpha)
			return {
				rshoulder = a(1.38 * s, -0.1 * s, 0),
				relbow = a(0.55 * (1 - s), 0, 0),
				lshoulder = a(0.35 * s, -0.05 * s, 0),
				lelbow = a(0.7 * s, 0, 0),
				waist = a(-0.14 * s, 0, 0),
				neck = a(-0.1 * s, 0, 0),
			}
		end,
	},
	Claim = {
		duration = 0.72,
		pose = function(alpha: number): Pose
			local s = pulse(alpha)
			local lift = math.clamp((alpha - 0.45) / 0.55, 0, 1)
			return {
				waist = a(-0.35 * s + 0.12 * lift, 0, 0),
				rshoulder = a((1.15 * s) + 0.5 * lift, 0.06, 0),
				lshoulder = a((1.15 * s) + 0.5 * lift, -0.06, 0),
				relbow = a(0.45 * (1 - s * 0.5), 0, 0),
				lelbow = a(0.45 * (1 - s * 0.5), 0, 0),
				neck = a(-0.12 * s, 0, 0),
			}
		end,
	},
	Eat = {
		duration = 0.58,
		pose = function(alpha: number): Pose
			local s = pulse(alpha)
			local chew = math.sin(alpha * math.pi * 4) * 0.08
			return {
				rshoulder = a(1.25 * s, -0.16 * s, 0),
				relbow = a(1.9 * s + chew, 0, 0),
				lshoulder = a(0.35 * s, -0.05, 0),
				lelbow = a(0.5 * s, 0, 0),
				neck = a(0.12 * s, 0, 0),
				waist = a(0.02 * s, 0, 0),
			}
		end,
	},
	Drink = {
		duration = 0.58,
		pose = function(alpha: number): Pose
			local s = pulse(alpha)
			return {
				rshoulder = a(1.35 * s, -0.16 * s, 0),
				relbow = a(2.05 * s, 0, 0),
				lshoulder = a(0.35 * s, -0.05, 0),
				lelbow = a(0.5 * s, 0, 0),
				neck = a(0.26 * s, 0, 0),
				waist = a(0.06 * s, 0, 0),
			}
		end,
	},
	Bandage = {
		duration = 0.65,
		pose = function(alpha: number): Pose
			local s = pulse(alpha)
			local wrap = math.sin(alpha * math.pi * 3) * 0.14 * s
			return {
				rshoulder = a((1.05 + wrap) * s, -0.2 * s, 0),
				relbow = a(1.75 * s, 0, 0),
				lshoulder = a((1.05 - wrap) * s, 0.2 * s, 0),
				lelbow = a(1.75 * s, 0, 0),
				waist = a(-0.18 * s, 0, 0),
				neck = a(-0.22 * s, 0, 0),
			}
		end,
	},
	Bandaged = {
		duration = 0.36,
		pose = function(alpha: number): Pose
			local s = pulse(alpha)
			return {
				neck = a(-0.16 * s, 0, 0),
				waist = a(-0.08 * s, 0, 0),
				rshoulder = a(0.35 * s, 0.12 * s, 0),
				lshoulder = a(0.35 * s, -0.12 * s, 0),
				relbow = a(0.5 * s, 0, 0),
				lelbow = a(0.5 * s, 0, 0),
			}
		end,
	},
	Loot = {
		duration = 0.52,
		pose = function(alpha: number): Pose
			local s = pulse(alpha)
			return {
				waist = a(-0.62 * s, 0, 0),
				neck = a(0.18 * s, 0, 0),
				rshoulder = a(0.7 * s, 0.1 * s, 0),
				lshoulder = a(0.7 * s, -0.1 * s, 0),
				relbow = a(0.35 * s, 0, 0),
				lelbow = a(0.35 * s, 0, 0),
				rhip = a(-0.35 * s, 0, 0),
				lhip = a(-0.35 * s, 0, 0),
				rknee = a(0.6 * s, 0, 0),
				lknee = a(0.6 * s, 0, 0),
			}
		end,
	},
	Capture = {
		duration = 0.85,
		pose = function(alpha: number): Pose
			local s = pulse(alpha)
			return {
				rshoulder = a(2.55 * s, 0.22 * s, 0),
				lshoulder = a(2.55 * s, -0.22 * s, 0),
				relbow = a(0.25 * s, 0, 0),
				lelbow = a(0.25 * s, 0, 0),
				waist = a(0.16 * s, 0, 0),
				neck = a(0.16 * s, 0, 0),
			}
		end,
	},
}

-- ---------------------------------------------------------------------------
-- Monster presentation: forwarded to MonsterAnim, which owns the local visual clone, the
-- procedural gait, the attack/hurt effects and the death fall (see that module for why).
-- ---------------------------------------------------------------------------

local function monsterAction(monsterId: number, action: string)
	MonsterAnim.OnAction(monsterId, action)
end

-- ---------------------------------------------------------------------------
-- ActionAnimation dispatch (presentation only)
-- ---------------------------------------------------------------------------

local function onPlayerAction(player: Player, payload: Types.ActionAnimationPayload)
	local character = player.Character
	if not character then
		return
	end
	local action = payload.action

	if action == "Gather" then
		gatherAction(character, payload.weaponId, payload.nodeType or "")
	elseif action == "Craft" then
		playClip(character, "Craft", CRAFT_CYCLE, true, craftPose, nil, payload.duration or 1)
	elseif action == "CancelCraft" then
		local clip = active[character]
		if clip and clip.kind == "Craft" then
			stopClip(character, 0.05)
		end
		local def = SIMPLE_ACTIONS.CancelCraft
		playClip(character, "CancelCraft", def.duration, false, def.pose)
	elseif action == "CraftDone" then
		local clip = active[character]
		if clip and clip.kind == "Craft" then
			stopClip(character, 0.05)
		end
		local def = SIMPLE_ACTIONS.CraftDone
		playClip(character, "CraftDone", def.duration, false, def.pose)
	else
		local def = SIMPLE_ACTIONS[action]
		if def then
			-- Retargeted Kenney clips replace the matching simple actions once uploaded.
			local kenneyFor: { [string]: string } = {
				Death = "Death",
				Interact = "InteractStanding",
				Extract = "InteractStanding",
				Loot = "InteractGround",
			}
			local done = false
			local clipId = kenneyFor[action]
			if clipId and KenneyAnimConfig.IsReady(clipId) then
				done = playKenney(character, clipId, def.duration)
			end
			if not done then
				playClip(character, action, def.duration, false, def.pose)
			end
		end
	end
end

local function onAction(payload: Types.ActionAnimationPayload)
	if type(payload) ~= "table" or type(payload.action) ~= "string" then
		return
	end
	if payload.monsterId then
		monsterAction(payload.monsterId, payload.action)
		return
	end
	local userId = payload.userId
	if not userId then
		return
	end
	local player = Players:GetPlayerByUserId(userId)
	if player then
		onPlayerAction(player, payload)
	end
end

-- ---------------------------------------------------------------------------
-- Carry-flag loop (Heartbeat)
-- ---------------------------------------------------------------------------

local carryClock = 0

local function updateCarry(dt: number)
	carryClock += dt
	if carryClock < 0.1 then
		return
	end
	carryClock = 0
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character then
			if player:GetAttribute("CarryingFlag") == true then
				local humanoid = character:FindFirstChildOfClass("Humanoid")
				if humanoid and humanoid.Health > 0 and active[character] == nil then
					playClip(character, "CarryFlag", CARRY_DURATION, true, carryPose)
				end
			else
				local clip = active[character]
				if clip and clip.kind == "CarryFlag" then
					stopClip(character, 0.1)
				end
			end
		end
	end
end

-- Thin bright line along the path the server resolved for a ranged shot, fading out fast.
-- Presentation only: the hit was already decided before this remote fired.
local function drawTracer(origin: Vector3, endPos: Vector3)
	local delta = endPos - origin
	local length = delta.Magnitude
	if length < 1 then
		return
	end
	local beam = Instance.new("Part")
	beam.Anchored = true
	beam.CanCollide = false
	beam.CanQuery = false
	beam.CanTouch = false
	beam.CastShadow = false
	beam.Material = Enum.Material.Neon
	beam.Color = Color3.fromRGB(255, 236, 170)
	beam.Size = Vector3.new(0.1, 0.1, length)
	beam.CFrame = CFrame.lookAt(origin + delta * 0.5, endPos)
	beam.Parent = workspace
	local tween = TweenService:Create(
		beam,
		TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Transparency = 1 }
	)
	tween:Play()
	tween.Completed:Connect(function()
		beam:Destroy()
	end)
end

function CombatAnim.Start()
	-- A respawn loses the welded tool with the old character: rebuild it on the new one.
	Players.LocalPlayer.CharacterAdded:Connect(function(character: Model)
		local itemId = equippedItemId
		if not itemId then
			return
		end
		task.spawn(function()
			for _ = 1, 30 do
				if
					character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")
				then
					break
				end
				task.wait(0.1)
			end
			if character.Parent and equippedItemId == itemId then
				CombatAnim.SetHeld(itemId)
			end
		end)
	end)
	Remotes.get("SwingAnimation").OnClientEvent
		:Connect(function(attacker: unknown, weaponId: unknown, heavy: unknown, step: unknown)
			if typeof(attacker) == "Instance" and attacker:IsA("Player") then
				swingAction(
					attacker,
					if type(weaponId) == "string" then weaponId else nil,
					heavy == true,
					if type(step) == "number" then step else 1
				)
			end
		end)
	Remotes.get("BowState").OnClientEvent
		:Connect(function(player: unknown, drawing: unknown, weaponId: unknown)
			if
				typeof(player) == "Instance"
				and player:IsA("Player")
				and typeof(drawing) == "boolean"
			then
				onBowState(
					player,
					drawing :: boolean,
					if type(weaponId) == "string" then weaponId else nil
				)
			end
		end)
	Remotes.get("RangedShot").OnClientEvent:Connect(
		function(
			_shooter: unknown,
			origin: unknown,
			endPos: unknown,
			_weaponId: unknown,
			speed: unknown,
			charge: unknown
		)
			if typeof(origin) == "Vector3" and typeof(endPos) == "Vector3" then
				fireArrow(
					origin :: Vector3,
					endPos :: Vector3,
					if type(speed) == "number" then speed else 110,
					if type(charge) == "number" then charge else 0.5
				)
			end
		end
	)
	-- P3.5: turret shots are server-resolved; the client only draws the tracer.
	Remotes.get("TurretShot").OnClientEvent:Connect(function(origin: unknown, target: unknown)
		if typeof(origin) == "Vector3" and typeof(target) == "Vector3" then
			drawTracer(origin :: Vector3, target :: Vector3)
		end
	end)
	Remotes.get("ActionAnimation").OnClientEvent:Connect(function(payload: unknown)
		onAction(payload :: Types.ActionAnimationPayload)
	end)
	RunService.Heartbeat:Connect(function(dt: number)
		updateCarry(dt)
	end)
end

return CombatAnim
