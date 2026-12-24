--!strict
-- WeaponPoses: the R15 combat animations, authored as key poses and solved with two-bone IK.
--
-- A key says where things ARE in the character's own space (x right, y up, -z forward, origin at the root
-- centre): the grip of each hand, where the tool points, which way its edge faces, how hips and chest turn
-- and where the feet stand. The solver turns that into joint rotations, so an arm really reaches the
-- place it should and knees and elbows can only bend the right way. CombatAnim bakes the result.
--
-- A tool extends along the hand's -Z and its edge looks along the hand's -Y (tools/PropMeshBuilder).
-- Contact in every swing is at CombatConfig's Windup, the moment the server checks the hit.

local GatherPoses = require(script.Parent.GatherPoses)

local WeaponPoses = {}

export type Frame = { [string]: CFrame } -- R15 part name -> joint transform

type Key = {
	t: number, -- seconds
	hip: Vector3?, -- hip offset, studs
	hipRot: Vector3?, -- degrees: pitch (+ leans back), yaw (+ turns left), roll
	chest: Vector3?, -- degrees, on top of the hips
	head: Vector3?, -- degrees, on top of the chest; nil keeps looking ahead
	r: Vector3, -- right grip
	rDir: Vector3?, -- where the tool points; nil = hand in line with the forearm (fist)
	rEdge: Vector3?,
	l: Vector3,
	lDir: Vector3?,
	lEdge: Vector3?,
	lf: Vector3?, -- foot offsets from standing straight
	rf: Vector3?,
}

export type Clip = { duration: number, keys: { Key } }

-- A body: joint offsets in studs, right side (the left one is the mirror image).
export type Rig = {
	key: string,
	root: Vector3, -- root part centre -> root joint
	waist: Vector3, -- root joint -> waist joint
	shoulder: Vector3, -- waist joint -> shoulder joint
	upperArm: Vector3, -- shoulder -> elbow
	forearm: Vector3, -- elbow -> wrist
	grip: Vector3, -- wrist -> grip
	hip: Vector3, -- root joint -> hip joint
	thigh: Vector3,
	shin: Vector3,
}

-- The body every key below is written for: standard blocky R15. Other avatars get the same motion fitted to
-- their own shoulders, arms and legs (fitRig), so both hands still meet on the handle.
local STANDARD: Rig = {
	key = "Standard",
	root = Vector3.new(0, -1, 0),
	waist = Vector3.new(0, 0.4, 0),
	shoulder = Vector3.new(0.972, 1.447, 0),
	upperArm = Vector3.new(0.5, -0.774, 0),
	forearm = Vector3.new(0, -0.807, 0),
	grip = Vector3.new(0, -0.29, 0),
	hip = Vector3.new(0.498, 0, 0),
	thigh = Vector3.new(0, -0.92, 0),
	shin = Vector3.new(0, -1.01, 0),
}

local function v(x: number, y: number, z: number): Vector3
	return Vector3.new(x, y, z)
end

local function armLength(rig: Rig): number
	return rig.upperArm.Magnitude + rig.forearm.Magnitude + rig.grip.Magnitude
end

local function legLength(rig: Rig): number
	return rig.thigh.Magnitude + rig.shin.Magnitude
end

-- Measures an R15 character from its rig attachments; the standard body when one is missing.
function WeaponPoses.RigOf(character: Instance): Rig
	local function at(part: string, name: string): Vector3?
		local owner = character:FindFirstChild(part)
		local attachment = if owner then owner:FindFirstChild(name) else nil
		return if attachment and attachment:IsA("Attachment") then attachment.Position else nil
	end
	local function between(part: string, from: string, to: string): Vector3?
		local a, b = at(part, from), at(part, to)
		return if a and b then b - a else nil
	end
	local root = at("HumanoidRootPart", "RootRigAttachment")
	local waist = between("LowerTorso", "RootRigAttachment", "WaistRigAttachment")
	local shoulder = between("UpperTorso", "WaistRigAttachment", "RightShoulderRigAttachment")
	local upperArm =
		between("RightUpperArm", "RightShoulderRigAttachment", "RightElbowRigAttachment")
	local forearm = between("RightLowerArm", "RightElbowRigAttachment", "RightWristRigAttachment")
	local grip = between("RightHand", "RightWristRigAttachment", "RightGripAttachment")
	local hip = between("LowerTorso", "RootRigAttachment", "RightHipRigAttachment")
	local thigh = between("RightUpperLeg", "RightHipRigAttachment", "RightKneeRigAttachment")
	local shin = between("RightLowerLeg", "RightKneeRigAttachment", "RightAnkleRigAttachment")
	if
		not (root and waist and shoulder and upperArm and forearm)
		or not (grip and hip and thigh and shin)
	then
		return STANDARD
	end
	local parts = { root, waist, shoulder, upperArm, forearm, grip, hip, thigh, shin }
	local key = {}
	for _, part in parts do
		table.insert(key, string.format("%.2f,%.2f,%.2f", part.X, part.Y, part.Z))
	end
	return {
		key = table.concat(key, ";"),
		root = root,
		waist = waist,
		shoulder = shoulder,
		upperArm = upperArm,
		forearm = forearm,
		grip = grip,
		hip = hip,
		thigh = thigh,
		shin = shin,
	}
end

local function mirrored(offset: Vector3, sideSign: number): Vector3
	return Vector3.new(offset.X * sideSign, offset.Y, offset.Z)
end

local function turn(degrees: Vector3): CFrame
	return CFrame.fromEulerAnglesYXZ(math.rad(degrees.X), math.rad(degrees.Y), math.rad(degrees.Z))
end

-- Limb of two segments, both as joint-to-joint offsets in the rest pose; the middle joint is a hinge about X.
-- `bend` = 1 for an elbow, -1 for a knee. Returns the upper segment's rotation and the hinge rotation.
local function solveLimb(
	target: Vector3, -- from the first joint to the end
	first: Vector3,
	second: Vector3,
	bend: number,
	pole: Vector3 -- where the middle joint should point
): (CFrame, CFrame)
	-- |first + Rx(angle) * second|^2 = base + 2 * swing * cos(angle - phase)
	local base = first:Dot(first) + second:Dot(second) + 2 * first.X * second.X
	local along = first.Y * second.Y + first.Z * second.Z
	local across = first.Z * second.Y - first.Y * second.Z
	local swing = math.max(math.sqrt(along * along + across * across), 1e-4)
	local distance = math.max(target.Magnitude, 0.35)
	local cosine = math.clamp((distance * distance - base) / (2 * swing), -1, 1)
	local hinge = CFrame.Angles(math.atan2(across, along) + math.acos(cosine) * bend, 0, 0)
	local straight = first + hinge * second

	local function basis(direction: Vector3, hint: Vector3): CFrame
		local a = direction.Unit
		local b = hint - a * hint:Dot(a)
		b = if b.Magnitude > 1e-3 then b.Unit else a:Cross(Vector3.xAxis).Unit
		return CFrame.fromMatrix(Vector3.zero, a, b, a:Cross(b))
	end
	local upper = basis(target, pole) * basis(straight, Vector3.new(0, 0, bend)):Inverse()
	return upper.Rotation, hinge
end

local function solveArm(
	frame: Frame,
	rig: Rig,
	name: string,
	sideSign: number,
	chest: CFrame, -- at the waist joint
	grip: Vector3,
	dir: Vector3?,
	edge: Vector3?
)
	local shoulder = chest * mirrored(rig.shoulder, sideSign)
	local first = mirrored(rig.upperArm, sideSign)
	local forearm = mirrored(rig.forearm, sideSign)
	local gripOffset = mirrored(rig.grip, sideSign)
	local pole = chest.Rotation * v(sideSign * 0.7, -0.8, 0.75)
	if dir and edge then
		local hand = CFrame.lookAt(Vector3.zero, dir, -edge)
		local wrist = grip - hand * gripOffset
		local upper, hinge = solveLimb(wrist - shoulder, first, forearm, 1, pole)
		frame[name .. "UpperArm"] = chest.Rotation:Inverse() * upper
		frame[name .. "LowerArm"] = hinge
		frame[name .. "Hand"] = (upper * hinge):Inverse() * hand
	else
		local upper, hinge = solveLimb(grip - shoulder, first, forearm + gripOffset, 1, pole)
		frame[name .. "UpperArm"] = chest.Rotation:Inverse() * upper
		frame[name .. "LowerArm"] = hinge
		frame[name .. "Hand"] = CFrame.identity
	end
end

local function solveLeg(
	frame: Frame,
	rig: Rig,
	name: string,
	sideSign: number,
	hips: CFrame,
	foot: Vector3
)
	local hip = mirrored(rig.hip, sideSign)
	local thigh, shin = mirrored(rig.thigh, sideSign), mirrored(rig.shin, sideSign)
	local ankle = rig.root + hip + thigh + shin + foot
	local upper, hinge = solveLimb(ankle - hips * hip, thigh, shin, -1, v(sideSign * 0.15, 0, -1))
	frame[name .. "UpperLeg"] = hips.Rotation:Inverse() * upper
	frame[name .. "LowerLeg"] = hinge
	frame[name .. "Foot"] = (upper * hinge):Inverse() -- sole flat on the ground
end

-- `moving`: hips and legs are left to the walk / run animation, only the upper body fights.
local function solve(key: Key, moving: boolean, rig: Rig): Frame
	local frame: Frame = {}
	local legs = legLength(rig) / legLength(STANDARD)
	local arms = armLength(rig) / armLength(STANDARD)
	local hipMove = if moving then Vector3.zero else key.hip or Vector3.zero
	local hipTurn = turn(key.hipRot or Vector3.zero)
	local chestTurn = turn(key.chest or Vector3.zero)
	if moving then
		chestTurn = hipTurn * chestTurn
		hipTurn = CFrame.identity
	end
	local function chestOf(body: Rig, move: Vector3): (CFrame, CFrame)
		local hips = CFrame.new(body.root + move) * hipTurn
		return hips, hips * CFrame.new(body.waist) * chestTurn
	end
	local hips, chest = chestOf(rig, hipMove * legs)
	local _, written = chestOf(STANDARD, hipMove)
	-- Hand places are kept relative to the point between the shoulders and scaled with the arm.
	local from = written * v(0, STANDARD.shoulder.Y, STANDARD.shoulder.Z)
	local to = chest * v(0, rig.shoulder.Y, rig.shoulder.Z)
	local function fit(grip: Vector3): Vector3
		return to + (grip - from) * arms
	end
	frame.UpperTorso = chestTurn
	-- The head keeps facing the target whatever the body does.
	frame.Head = chest.Rotation:Inverse():Lerp(CFrame.identity, 0.15)
		* turn(key.head or Vector3.zero)
	if not moving then
		frame.LowerTorso = CFrame.new(hipMove * legs) * hipTurn
		solveLeg(frame, rig, "Right", 1, hips, (key.rf or Vector3.zero) * legs)
		solveLeg(frame, rig, "Left", -1, hips, (key.lf or Vector3.zero) * legs)
	end
	solveArm(frame, rig, "Right", 1, chest, fit(key.r), key.rDir, key.rEdge)
	solveArm(frame, rig, "Left", -1, chest, fit(key.l), key.lDir, key.lEdge)
	return frame
end

-- Smooth curve through the keys (Catmull-Rom with uneven key times).
local FIELDS =
	{ "hip", "hipRot", "chest", "head", "r", "rDir", "rEdge", "l", "lDir", "lEdge", "lf", "rf" }
local OPTIONAL_DIRECTION: { [string]: boolean } =
	{ rDir = true, rEdge = true, lDir = true, lEdge = true }

local function sample(keys: { Key }, time: number): Key
	local index = 1
	while index < #keys - 1 and time >= keys[index + 1].t do
		index += 1
	end
	local k1 = keys[index]
	local k2 = keys[math.min(index + 1, #keys)]
	local k0 = keys[math.max(index - 1, 1)]
	local k3 = keys[math.min(index + 2, #keys)]
	local span = math.max(k2.t - k1.t, 1e-4)
	local u = math.clamp((time - k1.t) / span, 0, 1)
	local out: any = { t = time }
	for _, field in FIELDS do
		local function value(key: Key, fallback: Key): Vector3?
			local found = (key :: any)[field]
			if found == nil and OPTIONAL_DIRECTION[field] then
				found = (fallback :: any)[field]
			end
			return found
		end
		local p1, p2 = value(k1, k2), value(k2, k1)
		if p1 or p2 then
			local a, b = p1 or Vector3.zero, p2 or Vector3.zero
			local before, after = value(k0, k1) or Vector3.zero, value(k3, k2) or Vector3.zero
			local m1 = if index == 1
				then Vector3.zero
				else (b - before) / math.max(k2.t - k0.t, 1e-4) * span
			local m2 = if index + 1 >= #keys
				then Vector3.zero
				else (after - a) / math.max(k3.t - k1.t, 1e-4) * span
			local u2, u3 = u * u, u * u * u
			out[field] = a * (2 * u3 - 3 * u2 + 1)
				+ m1 * (u3 - 2 * u2 + u)
				+ b * (3 * u2 - 2 * u3)
				+ m2 * (u3 - u2)
		end
	end
	return out
end

function WeaponPoses.Evaluate(clip: Clip, alpha: number, moving: boolean, rig: Rig?): Frame
	return solve(sample(clip.keys, alpha * clip.duration), moving, rig or STANDARD)
end

-- Gathering clips made in Blender (GatherPoses): "ChopTree", "MineRock", "PickUp".
function WeaponPoses.Gather(name: string): Clip?
	return (GatherPoses :: any)[name]
end

--------------------------------------------------------------------------------------------------
-- Clips
--------------------------------------------------------------------------------------------------

local FWD = v(0, 0, -1)

-- Ready stance every melee swing starts from and returns to.
local function guard(t: number): Key
	return {
		t = t,
		hip = v(0, -0.06, 0),
		chest = v(-4, -8, 0),
		r = v(0.95, 0, -0.95),
		rDir = v(-0.1, 0.65, -0.75),
		rEdge = v(-0.1, -0.7, -0.7),
		l = v(-0.8, 0.05, -0.85),
		lf = v(-0.05, 0, -0.25),
		rf = v(0.05, 0, 0.25),
	}
end

local function fistGuard(t: number): Key
	return {
		t = t,
		hip = v(0, -0.08, 0),
		chest = v(-6, -10, 0),
		r = v(0.55, 0.55, -0.85),
		l = v(-0.5, 0.65, -1.05),
		lf = v(-0.05, 0, -0.3),
		rf = v(0.05, 0, 0.3),
	}
end

-- coil (wound up) -> contact at `w` -> follow-through -> guard.
local function swing(w: number, d: number, coil: Key, contact: Key, follow: Key): Clip
	local start = guard(0)
	coil.t = w * 0.62
	contact.t = w
	follow.t = w + math.min(0.09, (d - w) * 0.3)
	return { duration = d, keys = { start, coil, contact, follow, guard(d) } }
end

type Builder = (w: number, d: number) -> Clip

-- Right to left, falling diagonal.
local function slashDown(w: number, d: number): Clip
	return swing(w, d, {
		t = 0,
		hip = v(0.05, -0.08, 0.12),
		hipRot = v(0, -14, 0),
		chest = v(4, -38, -4),
		r = v(1.65, 1.45, 0.45),
		rDir = v(0.55, 0.7, 0.45),
		rEdge = v(0.3, 0.2, -0.9),
		l = v(-0.55, 0.45, -1.1),
		lf = v(-0.05, 0, -0.3),
		rf = v(0.1, 0, 0.35),
	}, {
		t = 0,
		hip = v(-0.05, -0.18, -0.22),
		hipRot = v(-5, 8, 0),
		chest = v(-10, 8, 0),
		r = v(0.45, 0.6, -1.65),
		rDir = v(0.15, 0.1, -1),
		rEdge = v(-0.85, -0.55, -0.1),
		l = v(-1.1, 0.1, -0.2),
		lf = v(-0.05, 0, -0.65),
		rf = v(0.1, 0, 0.45),
	}, {
		t = 0,
		hip = v(-0.1, -0.24, -0.28),
		hipRot = v(-6, 16, 0),
		chest = v(-14, 34, 4),
		r = v(-0.6, -0.15, -1.3),
		rDir = v(-0.8, -0.35, -0.5),
		rEdge = v(-0.45, -0.4, 0.8),
		l = v(-1.45, 0.1, 0.35),
		lf = v(-0.05, 0, -0.65),
		rf = v(0.1, 0, 0.45),
	})
end

-- Left to right backhand, level.
local function slashBack(w: number, d: number): Clip
	return swing(w, d, {
		t = 0,
		hip = v(-0.05, -0.12, 0.05),
		hipRot = v(0, 14, 0),
		chest = v(-2, 40, 2),
		r = v(-0.85, 0.75, -1.0),
		rDir = v(-0.8, 0.35, 0.35),
		rEdge = v(-0.3, -0.1, -0.95),
		l = v(-1.25, 0.2, 0.1),
		lf = v(-0.05, 0, -0.35),
		rf = v(0.1, 0, 0.35),
	}, {
		t = 0,
		hip = v(0.05, -0.2, -0.2),
		hipRot = v(-4, -4, 0),
		chest = v(-8, -4, 0),
		r = v(0.5, 0.55, -1.7),
		rDir = v(-0.15, 0.05, -1),
		rEdge = v(0.95, -0.2, -0.1),
		l = v(-1.05, 0.15, -0.35),
		lf = v(-0.1, 0, -0.5),
		rf = v(0.1, 0, 0.45),
	}, {
		t = 0,
		hip = v(0.1, -0.2, -0.2),
		hipRot = v(-3, -16, 0),
		chest = v(-6, -34, -3),
		r = v(1.75, 0.45, -0.75),
		rDir = v(0.9, 0.05, -0.35),
		rEdge = v(0.35, -0.25, 0.9),
		l = v(-0.75, 0.2, -0.95),
		lf = v(-0.1, 0, -0.5),
		rf = v(0.1, 0, 0.45),
	})
end

-- Two hands, straight down. `depth` 0..1 scales how far the body follows.
local function overhead(w: number, d: number, depth: number): Clip
	local up = v(0.1, 0.55, 0.85).Unit
	local down = v(0, -0.25, -1).Unit
	local low = v(0, -0.85, -0.6).Unit
	local top = v(0.3, 2.35, 0.1)
	local hit = v(0.15, 0.45, -1.55)
	local floor = v(0.05, -0.55 - 0.25 * depth, -1.35)
	return swing(w, d, {
		t = 0,
		hip = v(0, 0.02, 0.15),
		hipRot = v(6, -6, 0),
		chest = v(14, -10, 0),
		r = top,
		rDir = up,
		rEdge = v(0, 0.85, -0.55),
		l = top - up * 0.45,
		lf = v(-0.05, 0, -0.35),
		rf = v(0.05, 0, 0.35),
	}, {
		t = 0,
		hip = v(0, -0.2 - 0.15 * depth, -0.2),
		hipRot = v(-10, -4, 0),
		chest = v(-20 - 6 * depth, -8, 0),
		r = hit,
		rDir = down,
		rEdge = v(0, -1, 0.25),
		l = hit - down * 0.45,
		lf = v(-0.05, 0, -0.6 - 0.2 * depth),
		rf = v(0.05, 0, 0.5),
	}, {
		t = 0,
		hip = v(0, -0.32 - 0.3 * depth, -0.25),
		hipRot = v(-14, -2, 0),
		chest = v(-28 - 10 * depth, -6, 0),
		r = floor,
		rDir = low,
		rEdge = v(0, -0.6, 0.85),
		l = floor - low * 0.45,
		lf = v(-0.05, 0, -0.6 - 0.2 * depth),
		rf = v(0.05, 0, 0.5),
	})
end

local function thrust(w: number, d: number, height: number, lunge: number): Clip
	local clip = swing(w, d, {
		t = 0,
		hip = v(0.05, -0.12, 0.25),
		hipRot = v(0, -16, 0),
		chest = v(0, -34, 0),
		r = v(1.15, height - 0.35, 0.75),
		rDir = v(-0.12, 0.06, -1),
		rEdge = v(0, -1, 0),
		l = v(0.1, height - 0.1, -0.85),
		lf = v(-0.05, 0, -0.3),
		rf = v(0.1, 0, 0.45),
	}, {
		t = 0,
		hip = v(0, -0.18 - 0.2 * lunge, -0.35 - 0.3 * lunge),
		hipRot = v(-6, 8, 0),
		chest = v(-12 - 6 * lunge, 26, 0),
		r = v(0.35, height, -1.95),
		rDir = v(0, 0.02, -1),
		rEdge = v(0, -1, 0),
		l = v(-1.2, 0.05, 0.25),
		lf = v(-0.05, 0, -0.8 - 0.5 * lunge),
		rf = v(0.1, 0, 0.5),
	}, {
		t = 0,
		hip = v(0, -0.2 - 0.2 * lunge, -0.4 - 0.3 * lunge),
		hipRot = v(-6, 9, 0),
		chest = v(-13 - 6 * lunge, 28, 0),
		r = v(0.35, height, -2.0),
		rDir = v(0, 0.02, -1),
		rEdge = v(0, -1, 0),
		l = v(-1.25, 0.05, 0.3),
		lf = v(-0.05, 0, -0.8 - 0.5 * lunge),
		rf = v(0.1, 0, 0.5),
	})
	clip.keys[1].rDir = v(-0.1, 0.3, -0.95)
	clip.keys[5].rDir = v(-0.1, 0.3, -0.95)
	return clip
end

-- step 1 right straight, 2 left straight, 3 right hook.
local function punch(w: number, d: number, step: number): Clip
	local coil: Key
	local hit: Key
	if step == 2 then
		coil = {
			t = w * 0.55,
			hip = v(0, -0.1, 0.05),
			chest = v(-4, 26, 0),
			r = v(0.5, 0.6, -0.9),
			l = v(-0.95, 0.35, -0.1),
			lf = v(-0.05, 0, -0.35),
			rf = v(0.05, 0, 0.3),
		}
		hit = {
			t = w,
			hip = v(0, -0.14, -0.2),
			hipRot = v(-4, -10, 0),
			chest = v(-9, -30, 0),
			r = v(0.6, 0.6, -0.65),
			l = v(-0.1, 0.85, -2.1),
			lf = v(-0.05, 0, -0.55),
			rf = v(0.05, 0, 0.35),
		}
	else
		local hook = step >= 3
		coil = {
			t = w * 0.55,
			hip = v(0.05, -0.12, 0.12),
			hipRot = v(0, -10, 0),
			chest = v(-2, if hook then -44 else -28, 0),
			r = if hook then v(1.65, 0.65, 0.25) else v(0.95, 0.4, 0.1),
			l = v(-0.4, 0.75, -1.0),
			lf = v(-0.05, 0, -0.35),
			rf = v(0.05, 0, 0.35),
		}
		hit = {
			t = w,
			hip = v(0, -0.16, -0.25),
			hipRot = v(-5, 12, 0),
			chest = v(-10, if hook then 34 else 26, 0),
			r = if hook then v(-0.15, 0.85, -1.7) else v(0.1, 0.85, -2.1),
			l = v(-0.6, 0.6, -0.6),
			lf = v(-0.05, 0, -0.6),
			rf = v(0.05, 0, 0.45),
		}
	end
	local hold = table.clone(hit)
	hold.t = w + 0.06
	return { duration = d, keys = { fistGuard(0), coil, hit, hold, fistGuard(d) } }
end

local function heavy(w: number, d: number): Clip
	local clip = overhead(w, d, 1)
	-- Longer hold at the top and at the bottom: the weight of the blow.
	clip.keys[2].t = w * 0.45
	local top = table.clone(clip.keys[2])
	top.t = w * 0.78
	top.hip = v(0, 0.06, 0.2)
	table.insert(clip.keys, 3, top)
	clip.keys[5].t = w + 0.08
	local bottom = table.clone(clip.keys[5])
	bottom.t = w + 0.24
	table.insert(clip.keys, 6, bottom)
	return clip
end

local STYLES: { [string]: { Builder } } = {
	Slash = {
		slashDown,
		slashBack,
		function(w, d)
			return overhead(w, d, 0.5)
		end,
	},
	Chop = {
		slashDown,
		slashBack,
		function(w, d)
			return overhead(w, d, 0.7)
		end,
	},
	Mine = {
		function(w, d)
			return overhead(w, d, 0.3)
		end,
		function(w, d)
			return overhead(w, d, 0.5)
		end,
		function(w, d)
			return overhead(w, d, 0.8)
		end,
	},
	Thrust = {
		function(w, d)
			return thrust(w, d, 0.55, 0)
		end,
		function(w, d)
			return thrust(w, d, 0.85, 0.2)
		end,
		function(w, d)
			return thrust(w, d, 0.6, 1)
		end,
	},
	Punch = {
		function(w, d)
			return punch(w, d, 1)
		end,
		function(w, d)
			return punch(w, d, 2)
		end,
		function(w, d)
			return punch(w, d, 3)
		end,
	},
	Heavy = { heavy },
}

function WeaponPoses.Swing(style: string, step: number, windup: number, duration: number): Clip?
	local builders = STYLES[style]
	if not builders then
		return nil
	end
	return builders[math.clamp(step, 1, #builders)](windup, duration)
end

-- Bow. The body turns side-on while the left arm pushes the bow out and the right hand pulls the string under
-- the chin; both hands stay on one line, the line of the arrow.
WeaponPoses.BowNockSeconds = 0.2 -- the string hand is on the string from here on

local LEVEL = v(0, -1, 0)

local function bowKey(t: number, yaw: number, left: Vector3, right: Vector3): Key
	return {
		t = t,
		hip = v(0, -0.08, 0.05),
		hipRot = v(0, yaw * 0.35, 0),
		chest = v(0, yaw * 0.65, 0),
		l = left,
		lDir = FWD,
		lEdge = LEVEL,
		r = right,
		rDir = FWD,
		rEdge = LEVEL,
		lf = v(0.1, 0, -0.45),
		rf = v(-0.05, 0, 0.45),
	}
end

local BOW_FULL_LEFT = v(-0.06, 0.86, -2.6)
local BOW_FULL_RIGHT = v(0.02, 0.86, -0.5)

function WeaponPoses.BowDraw(fullDraw: number): Clip
	local start = bowKey(0, -8, v(-0.65, 0, -1.3), v(0.75, 0, -0.7))
	local nock = bowKey(WeaponPoses.BowNockSeconds, -24, v(-0.15, 0.72, -1.75), v(-0.1, 0.74, -1.3))
	local full = bowKey(fullDraw, -64, BOW_FULL_LEFT, BOW_FULL_RIGHT)
	local held = bowKey(fullDraw + 0.1, -64, BOW_FULL_LEFT, BOW_FULL_RIGHT)
	return { duration = fullDraw + 0.1, keys = { start, nock, full, held } }
end

function WeaponPoses.BowRelease(duration: number): Clip
	local from = bowKey(0, -64, BOW_FULL_LEFT, BOW_FULL_RIGHT)
	local loose = bowKey(0.07, -68, v(-0.06, 0.92, -2.6), v(0.5, 0.95, 0.3))
	local follow = bowKey(0.2, -62, v(-0.08, 0.84, -2.55), v(0.65, 0.8, 0.35))
	local rest = bowKey(duration, -10, v(-0.7, 0, -1.2), v(0.8, -0.1, -0.5))
	return { duration = duration, keys = { from, loose, follow, rest } }
end

return WeaponPoses
