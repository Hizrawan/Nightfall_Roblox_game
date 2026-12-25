--!strict
-- CombatAnim: client-side action animation for every accepted player action (attacks, gather,
-- craft, build, eat/drink, hurt, death, interactions...) and monster presentation effects.
-- Presentation only: every event is fired by the server AFTER it decided the outcome, and this
-- module never changes damage, cooldown or hit detection.
--
-- R15 combat (swings, bow) comes from WeaponPoses, which solves key poses with IK. Everything else, and
-- R6 as a whole, is authored here as pose curves (pose language: radians per body part, same axes as
-- the procedural version), baked at 60 fps and played by PosePlayer, which writes the joints itself after the
-- Animator. Nothing is uploaded. Do NOT go back to AnimationClipProvider:RegisterAnimationClip: its ids only play in
-- Studio, so in the published game every swing and gather looked like nothing happened.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local CosmeticConfig = require(ReplicatedStorage.Shared.CosmeticConfig)
local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local KenneyAnimConfig = require(ReplicatedStorage.Shared.KenneyAnimConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local SoundConfig = require(ReplicatedStorage.Shared.SoundConfig)
local Types = require(ReplicatedStorage.Shared.Types)
local MonsterAnim = require(script.Parent.MonsterAnim)
local PosePlayer = require(script.Parent.PosePlayer)
local WeaponPoses = require(script.Parent.WeaponPoses)
local WorldSound = require(script.Parent.WorldSound)

type Angles = { number } -- { pitch (about character right), roll (about forward), yaw (about up) } in radians
type Pose = { [string]: Angles }
type RigName = "R15" | "R6"
type RigPose = { [string]: Angles }
type PoseFn = (alpha: number) -> Pose
type FrameFn = (alpha: number) -> WeaponPoses.Frame -- joint transforms, already solved
type ActiveClip = {
	token: number,
	kind: string,
	track: any, -- PosePlayer.Track or AnimationTrack (Kenney clips): same methods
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

local LEG_KEYS: { [string]: boolean } = { rhip = true, lhip = true, rknee = true, lknee = true }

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
				if rigName == "R15" and LEG_KEYS[key] then
					-- The poses count bending as positive; on the rig that is a thigh going forward
					-- (+) with the shin going back (-).
					copy[1] = -copy[1]
				end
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

-- Bakes a pose curve: joint transforms of every part that moves, sampled at 60 fps. Built once per clip and rig.
local bakes: { [string]: PosePlayer.Bake } = {}

local function getBake(
	rigName: RigName,
	key: string,
	duration: number,
	poseFn: PoseFn?,
	frameFn: FrameFn?
): PosePlayer.Bake
	local cacheKey = rigName .. "|" .. key
	local cached = bakes[cacheKey]
	if cached then
		return cached
	end
	local count = math.max(2, math.ceil(duration * FPS))
	local frames: { { [string]: CFrame } } = {}
	local parts: { [string]: boolean } = {}
	for i = 0, count do
		local frame: { [string]: CFrame } = {}
		if frameFn then
			frame = frameFn(i / count)
		elseif poseFn then
			for part, angles in toRigPose(poseFn(i / count), rigName) do
				frame[part] = poseCFrame(rigName, part, angles)
			end
		end
		for part in frame do
			parts[part] = true
		end
		table.insert(frames, frame)
	end
	local bake: PosePlayer.Bake = { frames = frames, parts = parts, duration = duration }
	bakes[cacheKey] = bake
	return bake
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
	poseFn: PoseFn?,
	props: { Instance }?,
	stopAfter: number?,
	frameFn: FrameFn?,
	fadeOut: number?
): any
	local ownedProps = props or {}
	local humanoidInstance = character:FindFirstChildOfClass("Humanoid")
	local humanoid: Humanoid? = if humanoidInstance and humanoidInstance:IsA("Humanoid")
		then humanoidInstance
		else nil
	local rigName = if humanoid then rigNameOf(character) else nil
	if not humanoid or not rigName then
		destroyProps(ownedProps)
		return nil
	end
	stopClip(character, 0.06)
	local token = (tokens[character] or 0) + 1
	tokens[character] = token
	local track =
		PosePlayer.Play(character, getBake(rigName, key, duration, poseFn, frameFn), loop, 0.06)
	local clip: ActiveClip = { token = token, kind = key, track = track, props = ownedProps }
	active[character] = clip
	local lifetime = if stopAfter then stopAfter elseif not loop then duration else nil
	if lifetime then
		-- Fade out before the last frame: a track that ends by itself drops the pose in one frame.
		local fade = fadeOut or 0.08
		local early = if fadeOut then fade * 0.7 else -0.08
		task.delay(lifetime - early, function()
			if active[character] == clip and tokens[character] == token then
				active[character] = nil
				pcall(function()
					track:Stop(fade)
				end)
				destroyProps(ownedProps)
			end
		end)
	end
	return track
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

local function isBow(weaponId: string): boolean
	local spec = CombatConfig.Weapons[weaponId]
	return spec ~= nil and spec.Ranged == true
end

-- Hand the tool is held in: the bow is shot from the left arm (the draw pose extends the left
-- arm forward and pulls the string with the right hand), every other tool uses the right hand.
local function toolHandOf(character: Model, weaponId: string): (BasePart?, boolean)
	local isR15 = character:FindFirstChild("RightHand") ~= nil
	local handName: string
	if isBow(weaponId) then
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

-- Where a hand closes around a handle, in the hand's own space: the avatar's grip attachment (it sits in the
-- palm, which is not the middle of the hand on slim bodies).
local function gripOf(hand: BasePart): Vector3
	if hand.Name == "RightHand" or hand.Name == "LeftHand" then
		local side = if hand.Name == "RightHand" then "Right" else "Left"
		local attachment = hand:FindFirstChild(side .. "GripAttachment")
		return if attachment and attachment:IsA("Attachment")
			then attachment.Position
			else Vector3.new(0, -0.158, 0)
	end
	return Vector3.new(0, -0.95, 0) -- R6: the end of the arm
end

-- A template in ReplicatedStorage.WeaponModels (PropModelInstaller; pivot at the grip, tool
-- extends forward) is cloned, welded to the hand and handed back as loose parts, so the existing
-- destroyProps cleanup works unchanged. No template -> the graybox parts below.
-- The weapon skin its owner equipped in the Locker (attribute WeaponSkin<Slot>, set by CosmeticService), or nil.
local function skinOf(character: Instance?, weaponId: string): CosmeticConfig.Item?
	local slot = CosmeticConfig.WeaponSlotOf[weaponId]
	local player = if slot and character
		then Players:GetPlayerFromCharacter(character :: Model)
		else nil
	local id = if player then player:GetAttribute("WeaponSkin" .. slot) else nil
	return if type(id) == "string" then CosmeticConfig.ById[id] else nil
end

local function buildTemplateTool(weaponId: string, hand: BasePart): { Instance }
	local folder = ReplicatedStorage:FindFirstChild("WeaponModels")
	local skin = skinOf(hand.Parent, weaponId)
	local template = folder
		and (skin and folder:FindFirstChild(skin.Id) or folder:FindFirstChild(weaponId))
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
	clone:PivotTo(hand.CFrame * CFrame.new(gripOf(hand)))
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

	local templateParts = buildTemplateTool(weaponId, hand)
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
	elseif weaponId == "WoodenSpear" or weaponId == "IronSpear" then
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

-- ---------------------------------------------------------------------------
-- Bow string, nocked arrow and blade trail
-- ---------------------------------------------------------------------------

-- In the bow's own frame (tools/PropMeshBuilder HuntingBow): the string runs between these tips.
local BOW_TIPS = { Vector3.new(0, 1.98, 0.42), Vector3.new(0, -1.98, 0.42) }
local STRING_REST = Vector3.new(0, 0, 0.45)

type BowRig = { rest: Attachment, beams: { Beam }, arrow: { Instance } }
local bowRigs: { [Model]: BowRig } = setmetatable({}, { __mode = "k" }) :: any

local function buildBowString(character: Model, parts: { Instance }): { Instance }
	local bow = parts[1]
	local hand = character:FindFirstChild("LeftHand") or character:FindFirstChild("Left Arm")
	if not bow or not bow:IsA("BasePart") or not hand or not hand:IsA("BasePart") then
		return {}
	end
	local frame = hand.CFrame * CFrame.new(gripOf(hand))
	local function attach(name: string, point: Vector3): Attachment
		local attachment = Instance.new("Attachment")
		attachment.Name = name
		attachment.CFrame = bow.CFrame:ToObjectSpace(frame * CFrame.new(point))
		attachment.Parent = bow
		return attachment
	end
	local rest = attach("StringRest", STRING_REST)
	local pieces: { Instance } = { rest }
	local beams: { Beam } = {}
	for index, tip in BOW_TIPS do
		local beam = Instance.new("Beam")
		beam.Name = "BowString"
		beam.Attachment0 = attach("Tip" .. index, tip)
		beam.Attachment1 = rest
		beam.Width0 = 0.05
		beam.Width1 = 0.05
		beam.FaceCamera = true
		beam.LightInfluence = 1
		beam.Segments = 1
		beam.Color = ColorSequence.new(Color3.fromRGB(236, 226, 200))
		beam.Transparency = NumberSequence.new(0)
		beam.Parent = bow
		table.insert(beams, beam)
		table.insert(pieces, beam)
	end
	bowRigs[character] = { rest = rest, beams = beams, arrow = {} }
	return pieces
end

-- The string follows the right hand and an arrow lies on it, or both go back to rest.
local function setNocked(character: Model, nocked: boolean)
	local rig = bowRigs[character]
	if not rig or not rig.rest.Parent then
		return
	end
	destroyProps(rig.arrow)
	table.clear(rig.arrow)
	local target = rig.rest
	local hand = character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")
	if nocked and hand and hand:IsA("BasePart") then
		local nock = Instance.new("Attachment")
		nock.Name = "Nock"
		nock.Position = gripOf(hand)
		nock.Parent = hand
		target = nock
		table.insert(rig.arrow, nock)
		local models = ReplicatedStorage:FindFirstChild("WeaponModels")
		local template = if models then models:FindFirstChild("Arrow") else nil
		if template and template:IsA("Model") then
			for _, source in template:GetChildren() do
				if source:IsA("BasePart") then
					local piece = source:Clone()
					piece.Anchored = false
					piece.CanCollide = false
					piece.CanQuery = false
					piece.CanTouch = false
					piece.Massless = true
					local weld = Instance.new("Weld")
					weld.Part0 = hand
					weld.Part1 = piece
					-- 1.4 = half the arrow: its end sits on the string
					weld.C0 = CFrame.new(gripOf(hand) + Vector3.new(0, 0, -1.4)) * source.CFrame
					weld.Parent = piece
					piece.Parent = character
					table.insert(rig.arrow, piece)
				end
			end
		end
	end
	for _, beam in rig.beams do
		beam.Attachment1 = target
	end
end

-- Pale sweep behind the head of a melee weapon while it passes through the target.
local TRAIL_POINTS: { [string]: { Vector3 } } = {
	Axe = { Vector3.new(0, -1.1, -2.9), Vector3.new(0, 0.1, -2.2) },
	Pickaxe = { Vector3.new(0, -1.1, -2.6), Vector3.new(0, 0.2, -2.7) },
	Machete = { Vector3.new(0, 0, -3.5), Vector3.new(0, 0, -1.4) },
	AlphaBlade = { Vector3.new(0, 0.5, -3.9), Vector3.new(0, 0, -1.4) },
	EmberBlade = { Vector3.new(0, 0.4, -3.9), Vector3.new(0, 0, -1.4) },
	WaveTrident = { Vector3.new(0.12, 0, -5), Vector3.new(-0.12, 0, -3.6) },
	QuakeHammer = { Vector3.new(0, -1.3, -2.9), Vector3.new(0, 0.1, -2.6) },
	WoodenSpear = { Vector3.new(0.12, 0, -4.6), Vector3.new(-0.12, 0, -3.4) },
	IronSpear = { Vector3.new(0.12, 0, -4.6), Vector3.new(-0.12, 0, -3.4) },
}

local SWING_TINTS: { [string]: { number } } = {
	EmberBlade = { 255, 130, 40 },
	WaveTrident = { 120, 230, 255 },
	QuakeHammer = { 255, 190, 90 },
}

local function trailPointsOf(weaponId: string): { Vector3 }?
	local def = ItemConfig.Get(weaponId)
	return TRAIL_POINTS[weaponId]
		or (if def and def.ToolClass then TRAIL_POINTS[def.ToolClass] else nil)
end

local function playTrail(character: Model, weaponId: string?, from: number, seconds: number)
	local points = if weaponId then trailPointsOf(weaponId) else nil
	local hand = toolHandOf(character, weaponId or "")
	if not points or not hand then
		return
	end
	local grip = gripOf(hand)
	local made: { Attachment } = {}
	for index, point in points do
		local attachment = Instance.new("Attachment")
		attachment.Name = "SwingTrail" .. index
		attachment.Position = point + grip
		attachment.Parent = hand
		table.insert(made, attachment)
	end
	local trail = Instance.new("Trail")
	trail.Attachment0 = made[1]
	trail.Attachment1 = made[2]
	trail.Lifetime = 0.14
	trail.MinLength = 0.02
	trail.LightEmission = 0.4
	local skin = skinOf(character, weaponId or "")
	local tint = if skin and skin.Swing
		then skin.Swing
		else SWING_TINTS[weaponId or ""] or { 245, 248, 255 }
	trail.Color = ColorSequence.new(Color3.fromRGB(tint[1], tint[2], tint[3]))
	trail.Transparency = NumberSequence.new(0.55, 1)
	trail.Enabled = false
	trail.Parent = hand
	task.delay(from, function()
		trail.Enabled = true
	end)
	task.delay(from + seconds, function()
		trail.Enabled = false
	end)
	task.delay(from + seconds + 0.3, function()
		trail:Destroy()
		made[1]:Destroy()
		made[2]:Destroy()
	end)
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

-- Puts `itemId` (or nothing) in the hand of any character.
local function holdIn(character: Model, itemId: string?)
	local entry = heldProps[character]
	if entry and entry.id == itemId and entry.parts[1] and entry.parts[1].Parent ~= nil then
		return
	end
	clearHeld(character)
	if not itemId then
		return
	end
	local hand, isR15 = toolHandOf(character, itemId)
	if not hand then
		return
	end
	local parts = buildTool(itemId, hand, isR15)
	if #parts == 0 then
		-- Not a hand-held item (resources, placeables): nothing to show.
		return
	end
	if isBow(itemId) then
		for _, piece in buildBowString(character, parts) do
			table.insert(parts, piece)
		end
	end
	heldProps[character] = { id = itemId, parts = parts }
end

-- Equip (or with nil, put away) the tool in the local player's hand. Called by InventoryUI whenever the
-- server confirms a new selection; other players' tools follow their `HeldItem` attribute.
function CombatAnim.SetHeld(itemId: string?)
	equippedItemId = itemId
	local character = Players.LocalPlayer.Character
	if character then
		holdIn(character, itemId)
	end
end

local function watchHeld(player: Player)
	local function refresh()
		local character = player.Character
		if not character then
			return
		end
		task.spawn(function()
			-- A fresh character needs a moment until its hands exist.
			for _ = 1, 30 do
				if
					character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")
				then
					break
				end
				task.wait(0.1)
			end
			if character.Parent and player.Character == character then
				local held = if player == Players.LocalPlayer
					then equippedItemId
					else player:GetAttribute("HeldItem")
				holdIn(character, if type(held) == "string" then held else nil)
			end
		end)
	end
	player.CharacterAdded:Connect(refresh)
	if player ~= Players.LocalPlayer then
		player:GetAttributeChangedSignal("HeldItem"):Connect(refresh)
	end
	for _, slot in CosmeticConfig.WeaponSlots do
		player:GetAttributeChangedSignal("WeaponSkin" .. slot):Connect(function()
			clearHeld(player.Character) -- the same tool in another skin
			refresh()
		end)
	end
	refresh()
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
local failedClips: { [string]: boolean? } = {}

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
	if track.Length == 0 and failedClips[clipId] then
		destroyProps(ownedProps)
		return false
	end
	if track.Length == 0 then
		-- Still 0 after a while = the download failed: use the procedural pose from then on.
		failedClips[clipId] = nil
		task.delay(3, function()
			failedClips[clipId] = track.Length == 0
		end)
	end
	-- Length reads 0 until the asset has loaded; the measured duration is always right.
	local length = clip.Duration
	stopClip(character, 0.06)
	local token = (tokens[character] or 0) + 1
	tokens[character] = token
	track.Priority = Enum.AnimationPriority.Action
	track.Looped = false
	local rate = if fitTo and fitTo > 0 then math.clamp(length / fitTo, 0.25, 4) else 1
	track:Play(0.06, 1, rate)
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

-- Joint transforms of a solved clip, as the baker wants them.
local function framesOf(clip: WeaponPoses.Clip, moving: boolean, rig: WeaponPoses.Rig): FrameFn
	return function(alpha: number): WeaponPoses.Frame
		return WeaponPoses.Evaluate(clip, alpha, moving, rig)
	end
end

-- Walking or running: the legs keep their own animation, only the upper body swings.
local function isMoving(character: Model): boolean
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return false
	end
	local velocity = root.AssemblyLinearVelocity
	return Vector3.new(velocity.X, 0, velocity.Z).Magnitude > 2 or math.abs(velocity.Y) > 4
end

-- An axe swung at a tree or a pickaxe at a rock, standing still, uses its own gathering clip.
local GATHER_CLIPS: { [string]: { node: string, clip: string } } = {
	Chop = { node = "Tree", clip = "ChopTree" },
	Mine = { node = "Rock", clip = "MineRock" },
}

local function gatherClipFor(character: Model, style: string): string?
	local entry = GATHER_CLIPS[style]
	local root = character:FindFirstChild("HumanoidRootPart")
	if not entry or not root or not root:IsA("BasePart") or isMoving(character) then
		return nil
	end
	local look = root.CFrame.LookVector
	for _, node in CollectionService:GetTagged("ResourceNode") do
		if
			node:IsA("Model")
			and node:GetAttribute("NodeType") == entry.node
			and node:GetAttribute("Depleted") ~= true
		then
			local offset = (node:GetPivot().Position - root.Position) * Vector3.new(1, 0, 1)
			if offset.Magnitude < 9 and look:Dot(offset) > offset.Magnitude * 0.5 then
				return entry.clip
			end
		end
	end
	return nil
end

-- The tool bites: the swing freezes for a moment. Called when the server confirms the hit.
function CombatAnim.HitStop(player: Player, seconds: number)
	local character = player.Character
	local clip = if character then active[character] else nil
	local track = if clip then clip.track else nil
	if not clip or not track or track.Speed <= 0.1 then
		return
	end
	local speed = track.Speed
	track:AdjustSpeed(0.05)
	task.delay(seconds, function()
		if track.IsPlaying then
			track:AdjustSpeed(speed)
		end
	end)
end

local function swingAction(attacker: Player, weaponId: string?, heavy: boolean?, step: number?)
	local character = attacker.Character
	if not character then
		return
	end
	local comboStep = if step and step >= 1 then math.floor(step) else 1
	local cfg = CombatConfig.GetSwingAnimation(weaponId, comboStep, heavy == true)
	if cfg.Style == "Draw" then
		return -- the release is played by the RangedShot event
	end
	playTrail(character, weaponId, cfg.Windup * 0.75, cfg.Windup * 0.25 + 0.1)
	task.delay(cfg.Windup * 0.7, function()
		WorldSound.PlaySpec(
			if heavy then SoundConfig.Combat.HeavySwing else SoundConfig.Combat.Swing,
			character:GetPivot().Position
		)
	end)
	if rigNameOf(character) == "R15" then
		local gatherClip = gatherClipFor(character, cfg.Style)
		local clip = if gatherClip
			then WeaponPoses.Gather(gatherClip)
			else WeaponPoses.Swing(cfg.Style, comboStep, cfg.Windup, cfg.Duration)
		if clip then
			local moving = isMoving(character)
			local rig = WeaponPoses.RigOf(character)
			local name = gatherClip or `{cfg.Style}_{comboStep}`
			playClip(
				character,
				`Swing_{name}_{cfg.Windup}_{cfg.Duration}_{moving}_{rig.key}`,
				cfg.Duration,
				false,
				nil,
				propsFor(character, weaponId),
				nil,
				framesOf(clip, moving, rig),
				0.16
			)
			return
		end
	end
	local fallbackPoses = SWING_POSES.Punch :: { windup: Pose, strike: Pose }
	local poses: { windup: Pose, strike: Pose } = SWING_POSES[cfg.Style] or fallbackPoses
	local windup, strike = poses.windup, poses.strike
	if comboStep == 2 and cfg.Style == "Punch" then
		windup, strike = mirrorPose(windup), mirrorPose(strike)
	end
	local function poseFn(alpha: number): Pose
		return swingPose(alpha, cfg.Windup, cfg.Duration, windup, strike)
	end
	playClip(
		character,
		`Swing_{cfg.Style}_{comboStep}_{cfg.Windup}_{cfg.Duration}`,
		cfg.Duration,
		false,
		poseFn,
		propsFor(character, weaponId)
	)
end

-- Bow. BowState starts one clip that reaches full draw exactly when the server's charge does and then freezes
-- there; the RangedShot event (or a cancel) ends it.
local bowHolding: { [Model]: number } = setmetatable({}, { __mode = "k" }) :: any
local bowTicket = 0

local function stopBowHold(character: Model)
	bowHolding[character] = nil
	setNocked(character, false)
	local clip = active[character]
	if clip and string.sub(clip.kind, 1, 7) == "BowDraw" then
		stopClip(character, 0.15)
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
	bowTicket += 1
	local ticket = bowTicket
	bowHolding[character] = ticket
	local bowSpec = if weaponId then CombatConfig.Weapons[weaponId] else nil
	local fullDraw = if bowSpec and bowSpec.DrawSeconds
		then bowSpec.DrawSeconds
		else GameConfig.Combat.Bow.FullDrawSeconds
	local track: any = nil
	local length: number
	if rigNameOf(character) == "R15" then
		local clip = WeaponPoses.BowDraw(fullDraw)
		local moving = isMoving(character)
		local rig = WeaponPoses.RigOf(character)
		length = clip.duration
		track = playClip(
			character,
			`BowDraw_{moving}_{rig.key}_{fullDraw}`,
			length,
			false,
			nil,
			propsFor(character, weaponId),
			60,
			framesOf(clip, moving, rig)
		)
	else
		length = fullDraw + 0.1
		local draw = SWING_POSES.Draw.windup
		local function pose(alpha: number): Pose
			return mix({}, draw, easeOut(alpha * length / fullDraw))
		end
		track = playClip(
			character,
			"BowDraw_R6",
			length,
			false,
			pose,
			propsFor(character, weaponId),
			60
		)
	end
	task.delay(WeaponPoses.BowNockSeconds, function()
		if bowHolding[character] == ticket then
			setNocked(character, true)
		end
	end)
	task.delay(length - 0.05, function()
		if track and bowHolding[character] == ticket and track.IsPlaying then
			track:AdjustSpeed(0)
		end
	end)
end

local function bowRelease(character: Model, weaponId: string)
	bowHolding[character] = nil
	setNocked(character, false)
	if rigNameOf(character) ~= "R15" then
		stopClip(character, 0.15)
		return
	end
	local duration = CombatConfig.GetSwingAnimation(weaponId).Duration
	local moving = isMoving(character)
	local rig = WeaponPoses.RigOf(character)
	playClip(
		character,
		`BowRelease_{moving}_{rig.key}`,
		duration,
		false,
		nil,
		propsFor(character, weaponId),
		nil,
		framesOf(WeaponPoses.BowRelease(duration), moving, rig),
		0.18
	)
end

-- Arrows in flight. The client flies the same arc as the server (same launch values and gravity); the
-- first metres are drawn from the bow instead of the chest. RangedHit says where it really stopped.
type Arrow = {
	model: Model,
	position: Vector3,
	velocity: Vector3,
	gravity: number,
	offset: Vector3,
	age: number,
	stopped: boolean,
}

local ARROW_LIFE = 4
local STUCK_SECONDS = 6
local arrows: { [number]: Arrow } = {}

local function placeArrow(arrow: Arrow, position: Vector3)
	arrow.model:PivotTo(CFrame.lookAt(position, position + arrow.velocity))
end

local function buildArrow(fire: boolean): Model
	local models = ReplicatedStorage:FindFirstChild("WeaponModels")
	local template = if models
		then models:FindFirstChild(if fire then CombatConfig.FireAmmo else "Arrow")
		else nil
	local model: Model
	if template and template:IsA("Model") then
		model = template:Clone()
	else
		model = Instance.new("Model")
		local shaft = Instance.new("Part")
		shaft.Size = Vector3.new(0.12, 0.12, 2.8)
		shaft.Color = Color3.fromRGB(196, 156, 104)
		shaft.Parent = model
		model.WorldPivot = CFrame.identity
	end
	model.Name = "ArrowInFlight"
	local first: BasePart? = nil
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
			first = first or part
		end
	end
	if first then
		local top = Instance.new("Attachment")
		top.Position = Vector3.new(0, 0.07, 0.8)
		top.Parent = first
		local bottom = Instance.new("Attachment")
		bottom.Position = Vector3.new(0, -0.07, 0.8)
		bottom.Parent = first
		local trail = Instance.new("Trail")
		trail.Attachment0 = top
		trail.Attachment1 = bottom
		trail.Lifetime = 0.18
		trail.FaceCamera = true
		trail.LightEmission = 0.5
		trail.Color = ColorSequence.new(
			if fire then Color3.fromRGB(255, 130, 40) else Color3.fromRGB(255, 244, 214)
		)
		trail.Transparency = NumberSequence.new(0.35, 1)
		trail.Parent = first
	end
	return model
end

local function impactFlash(position: Vector3)
	local flash = Instance.new("Part")
	flash.Name = "ArrowImpact"
	flash.Shape = Enum.PartType.Ball
	flash.Anchored = true
	flash.CanCollide = false
	flash.CanQuery = false
	flash.CanTouch = false
	flash.CastShadow = false
	flash.Material = Enum.Material.Neon
	flash.Color = Color3.fromRGB(255, 236, 190)
	flash.Size = Vector3.one * 0.3
	flash.Position = position
	flash.Parent = workspace
	local fade = TweenService:Create(
		flash,
		TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = Vector3.one * 1.3, Transparency = 1 }
	)
	fade:Play()
	fade.Completed:Once(function()
		flash:Destroy()
	end)
end

local function onRangedShot(
	shooter: Player,
	shotId: number,
	origin: Vector3,
	velocity: Vector3,
	gravity: number,
	_charge: number?,
	fire: boolean?
)
	local character = shooter.Character
	local from = origin
	if character then
		local held = shooter:GetAttribute("HeldItem")
		bowRelease(character, if type(held) == "string" and isBow(held) then held else "HuntingBow")
		local hand = character:FindFirstChild("LeftHand") or character:FindFirstChild("Left Arm")
		if hand and hand:IsA("BasePart") then
			from = hand.Position
		end
	end
	WorldSound.PlaySpec(SoundConfig.Combat.BowShot, from)
	local arrow: Arrow = {
		model = buildArrow(fire == true),
		position = origin,
		velocity = velocity,
		gravity = gravity,
		offset = from - origin,
		age = 0,
		stopped = false,
	}
	arrows[shotId] = arrow
	placeArrow(arrow, from)
	arrow.model.Parent = workspace
end

local function onRangedHit(shotId: number, position: Vector3, onBody: boolean)
	local arrow = arrows[shotId]
	if not arrow then
		return
	end
	arrows[shotId] = nil
	if onBody then
		impactFlash(position)
		arrow.model:Destroy()
		return
	end
	WorldSound.PlaySpec(SoundConfig.Combat.ArrowHit, position)
	-- Sticks out of whatever it hit: the tip is 1.75 studs ahead of the arrow's centre.
	placeArrow(arrow, position - arrow.velocity.Unit * 1.45)
	task.delay(STUCK_SECONDS, function()
		arrow.model:Destroy()
	end)
end

local function updateArrows(dt: number)
	for shotId, arrow in arrows do
		arrow.age += dt
		if arrow.age > ARROW_LIFE then
			arrows[shotId] = nil
			arrow.model:Destroy()
		elseif not arrow.stopped then
			local delta = arrow.velocity * dt - Vector3.new(0, 0.5 * arrow.gravity * dt * dt, 0)
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Include
			params.FilterDescendantsInstances =
				{ workspace.Terrain, workspace:FindFirstChild("World") or workspace.Terrain }
			if workspace:Raycast(arrow.position, delta, params) then
				arrow.stopped = true -- wait for the server's word, but never fly through the ground
			else
				arrow.position += delta
				arrow.velocity -= Vector3.new(0, arrow.gravity * dt, 0)
				local blend = math.max(1 - arrow.age / 0.12, 0)
				placeArrow(arrow, arrow.position + arrow.offset * blend)
			end
		end
	end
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
	if (variant == "Chop" or variant == "Mine") and rigNameOf(character) == "R15" then
		local clip = WeaponPoses.Swing(variant, 1, GATHER_WINDUP, GATHER_DURATION)
		if clip then
			local moving = isMoving(character)
			local rig = WeaponPoses.RigOf(character)
			playTrail(character, weaponId, GATHER_WINDUP * 0.75, 0.15)
			playClip(
				character,
				`Gather_{variant}_{moving}_{rig.key}`,
				GATHER_DURATION,
				false,
				nil,
				propsFor(character, weaponId),
				nil,
				framesOf(clip, moving, rig),
				0.14
			)
			return
		end
	end
	-- Taking something by hand: bend down, grab it, stand up.
	local pickUp = WeaponPoses.Gather("PickUp")
	if variant == "Other" and pickUp and rigNameOf(character) == "R15" then
		local moving = isMoving(character)
		local rig = WeaponPoses.RigOf(character)
		playClip(
			character,
			`Gather_PickUp_{moving}_{rig.key}`,
			pickUp.duration,
			false,
			nil,
			nil,
			nil,
			framesOf(pickUp, moving, rig),
			0.14
		)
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

	if action == "Hurt" then
		local at = character:GetPivot().Position
		WorldSound.PlaySpec(SoundConfig.Combat.Hit, at)
		WorldSound.PlaySpec(SoundConfig.Combat.Hurt, at)
	end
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
	local assets: { [string]: string } = {}
	for _, sound in SoundConfig.Combat :: any do
		assets[sound.Asset] = sound.Asset
	end
	for _, set in SoundConfig.Monsters do
		for _, sound in set :: any do
			if type(sound) == "table" then -- a set also holds flags (SlamFromStart)
				assets[sound.Asset] = sound.Asset
			end
		end
	end
	WorldSound.Preload(assets)
	-- A respawn loses the welded tool with the old character: watchHeld rebuilds it on the new one.
	Players.PlayerAdded:Connect(watchHeld)
	for _, player in Players:GetPlayers() do
		watchHeld(player)
	end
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
			shooter: unknown,
			shotId: unknown,
			origin: unknown,
			velocity: unknown,
			gravity: unknown
		)
			if
				typeof(shooter) == "Instance"
				and shooter:IsA("Player")
				and type(shotId) == "number"
				and typeof(origin) == "Vector3"
				and typeof(velocity) == "Vector3"
				and type(gravity) == "number"
			then
				onRangedShot(shooter, shotId, origin, velocity, gravity)
			end
		end
	)
	Remotes.get("RangedHit").OnClientEvent
		:Connect(function(shotId: unknown, position: unknown, onBody: unknown)
			if type(shotId) == "number" and typeof(position) == "Vector3" then
				onRangedHit(shotId, position, onBody == true)
			end
		end)
	-- P3.5: turret shots are server-resolved; the client only draws the tracer.
	Remotes.get("TurretShot").OnClientEvent:Connect(function(origin: unknown, target: unknown)
		if typeof(origin) == "Vector3" and typeof(target) == "Vector3" then
			drawTracer(origin :: Vector3, target :: Vector3)
			WorldSound.PlaySpec(SoundConfig.Combat.BowShot, origin :: Vector3)
		end
	end)
	Remotes.get("ActionAnimation").OnClientEvent:Connect(function(payload: unknown)
		onAction(payload :: Types.ActionAnimationPayload)
	end)
	RunService.Heartbeat:Connect(function(dt: number)
		updateCarry(dt)
		updateArrows(dt)
	end)
end

return CombatAnim
