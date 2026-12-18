--!strict
-- MonsterAnim: everything the player SEES of a monster.
--
-- Two modes, decided per monster:
--
--  * AnimationTracks: the body has real joints (Motor6D) AND MonsterConfig lists AnimationIds
--    for it. The tracks are played on the real body, so the skeleton animates. Nothing is hidden.
--  * Procedural clone: everything else (the graybox, a static mesh). The server owns the body
--    (MonsterService sets SetNetworkOwner(nil)), so a CFrame written on the replicated model is
--    overwritten on the next replication tick. Instead the monster gets a LOCAL clone - anchored,
--    no collision, no tags, no Humanoid - which this module drives every frame, while the real
--    body is hidden with LocalTransparencyModifier (client-only: the server, the other players
--    and the hitboxes are untouched, raycasts still hit the real body).
--
-- Procedural motion is a stride bob/sway driven by the movement speed, breathing when idle, a
-- lunge on the server's attack event, a flinch when hurt and the death fall. Nothing here is
-- gameplay: this module never changes damage, cooldown, position or state.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local MonsterConfig = require(ReplicatedStorage.Shared.MonsterConfig)

local TAG = "Monster"
local FOLDER_NAME = "MonsterVisuals"
local SCAN_INTERVAL = 0.25 -- seconds between two searches for new monsters

-- Procedural gait tuning (presentation only).
local STRIDE = 0.8 -- radians of walk phase per stud travelled: 16 studs/s ~= 2 steps/s
local BOB = 0.14 -- studs of vertical bob at full walk speed
local SWAY = 0.06 -- radians of roll at full walk speed
local PITCH = 0.045 -- radians of pitch at full walk speed
local TURN_RATE = 6 -- how fast the body turns towards its heading (per second)
local TELEPORT_DISTANCE = 25 -- a jump larger than this is a respawn/pool reuse, not a stride
local WALK_SPEED = 1 -- studs/s above which the walk clip replaces the idle clip

-- Event timing.
local LUNGE_DURATION = 0.35
local LUNGE_DISTANCE = 0.7
local LUNGE_PITCH = 0.22
local FLINCH_DURATION = 0.16
local FLINCH_PITCH = 0.18
local DEATH_DURATION = 0.65 -- the server keeps the body for 0.75 s, so the fall always finishes
local TRACK_FADE = 0.15

type Hidden = { part: BasePart, ltm: number, castShadow: boolean }

type Tracks = {
	idle: AnimationTrack?,
	walk: AnimationTrack?,
	attack: AnimationTrack?,
	hurt: AnimationTrack?,
	death: AnimationTrack?,
	anims: { Animation }, -- kept alive on purpose: a collected Animation stops its track
}

type Death = {
	started: number,
	base: CFrame,
	duration: number,
	drop: number,
	pitch: number,
	roll: number,
}

type Visual = {
	source: Model,
	model: Model, -- the clone we drive, or the source itself in AnimationTracks mode
	ownsModel: boolean, -- false: model is the replicated body and must never be destroyed
	tracks: Tracks?,
	hidden: { Hidden }, -- how to give the real body back
	phase: number,
	speed: number,
	lastPos: Vector3,
	yaw: number,
	lungeAt: number?,
	flinchAt: number?,
	death: Death?,
	disposed: boolean,
}

local visuals: { [Model]: Visual } = {}
local failed: { [Model]: boolean } = {}
local order: { Visual } = {}
local folder: Folder? = nil
local scanClock = 0

local MonsterAnim = {}

--------------------------------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------------------------------

local function easeOut(alpha: number): number
	return 1 - (1 - math.clamp(alpha, 0, 1)) ^ 3
end

-- Yaw that makes -Z point along `direction` (same convention as CFrame.lookAt).
local function yawOf(direction: Vector3): number
	return math.atan2(-direction.X, -direction.Z)
end

local function wrapAngle(angle: number): number
	return (angle + math.pi) % (2 * math.pi) - math.pi
end

local function getFolder(): Folder
	local existing = folder
	if existing and existing.Parent then
		return existing
	end
	local created = Instance.new("Folder")
	created.Name = FOLDER_NAME
	-- Not under Workspace/Runtime: ScoutMarkers reads that folder for monsters and must not see
	-- the clones twice.
	created.Parent = workspace
	folder = created
	return created
end

local function rootOf(model: Model): BasePart?
	local root = model:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function hasJoints(instance: Instance): boolean
	for _, descendant in instance:GetDescendants() do
		if descendant:IsA("Motor6D") then
			return true
		end
	end
	return false
end

local function findByMonsterId(monsterId: number): Visual?
	for _, visual in order do
		if not visual.disposed and visual.source:GetAttribute("MonsterId") == monsterId then
			return visual
		end
	end
	return nil
end

--------------------------------------------------------------------------------------------------
-- AnimationTracks mode
--------------------------------------------------------------------------------------------------

local function animatorOf(source: Model): Animator?
	local humanoid = source:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return nil
	end
	local found = humanoid:FindFirstChildOfClass("Animator")
	if found then
		return found
	end
	-- A humanoid that has never played anything may not carry one yet; create it locally.
	local created = Instance.new("Animator")
	created.Parent = humanoid
	return created
end

local function loadTrack(
	animator: Animator,
	animationId: number,
	anims: { Animation }
): AnimationTrack?
	if animationId <= 0 then
		return nil
	end
	local animation = Instance.new("Animation")
	animation.AnimationId = `rbxassetid://{animationId}`
	table.insert(anims, animation)
	local ok, track = pcall(function(): AnimationTrack
		return animator:LoadAnimation(animation)
	end)
	if not ok or typeof(track) ~= "AnimationTrack" then
		warn(`[Nightfall] cannot load monster animation {animationId}: {track}`)
		return nil
	end
	return track
end

-- AnimationTracks only when the body really has joints and at least a walk or idle clip is
-- configured; otherwise the caller falls back to the procedural clone.
local function loadTracks(source: Model): Tracks?
	local defId = source:GetAttribute("DefId")
	if type(defId) ~= "string" then
		return nil
	end
	local def = MonsterConfig.Defs[defId]
	local ids = if def then def.Animations else nil
	if not ids or (ids.Walk <= 0 and ids.Idle <= 0) or not hasJoints(source) then
		return nil
	end
	local animator = animatorOf(source)
	if not animator then
		return nil
	end
	local anims: { Animation } = {}
	local tracks: Tracks = {
		idle = loadTrack(animator, ids.Idle, anims),
		walk = loadTrack(animator, ids.Walk, anims),
		attack = loadTrack(animator, ids.Attack, anims),
		hurt = loadTrack(animator, ids.Hurt, anims),
		death = loadTrack(animator, ids.Death, anims),
		anims = anims,
	}
	if tracks.idle == nil and tracks.walk == nil then
		return nil
	end
	return tracks
end

local function playOnce(track: AnimationTrack?)
	if track == nil or track.IsPlaying then
		return
	end
	track:Play(0.05)
	local length = track.Length
	if length > 0 then
		task.delay(length, function()
			if track.IsPlaying then
				track:Stop(0.1)
			end
		end)
	end
end

local function showOnly(visual: Visual, wanted: AnimationTrack?)
	local tracks = visual.tracks
	if tracks == nil then
		return
	end
	for _, track in { tracks.idle, tracks.walk } do
		if track and track ~= wanted then
			track:Stop(TRACK_FADE)
		end
	end
	if wanted and not wanted.IsPlaying then
		wanted:Play(TRACK_FADE)
	end
end

local function updateTracks(visual: Visual)
	local tracks = visual.tracks
	if tracks == nil then
		return
	end
	if visual.death then
		-- Never stopped: stopping would snap the body back to its rest pose before it is removed.
		showOnly(visual, nil)
		if tracks.death and not tracks.death.IsPlaying then
			tracks.death:Play(0.05)
		end
	elseif visual.speed > WALK_SPEED then
		showOnly(visual, tracks.walk or tracks.idle)
	else
		showOnly(visual, tracks.idle or tracks.walk)
	end
end

--------------------------------------------------------------------------------------------------
-- Create / destroy the local visual
--------------------------------------------------------------------------------------------------

local function hideSource(source: Model): { Hidden }
	local hidden: { Hidden } = {}
	for _, descendant in source:GetDescendants() do
		if descendant:IsA("BasePart") then
			table.insert(hidden, {
				part = descendant,
				ltm = descendant.LocalTransparencyModifier,
				castShadow = descendant.CastShadow,
			})
			descendant.LocalTransparencyModifier = 1
			descendant.CastShadow = false
		end
	end
	return hidden
end

local function showSource(visual: Visual)
	for _, entry in visual.hidden do
		if entry.part.Parent then
			entry.part.LocalTransparencyModifier = entry.ltm
			entry.part.CastShadow = entry.castShadow
		end
	end
end

local function destroyVisual(visual: Visual)
	if visual.disposed then
		return
	end
	visual.disposed = true
	if visual.ownsModel and visual.model.Parent then
		visual.model:Destroy()
	end
	showSource(visual)
	visuals[visual.source] = nil
end

-- Returns nil when the body cannot be mirrored; the model is then remembered as failed so we do
-- not warn four times a second.
local function makeVisual(source: Model): Visual?
	local ok, result = pcall(function(): Visual
		local pivot = source:GetPivot()
		local look = pivot.LookVector
		local tracks = loadTracks(source)
		local base: Visual = {
			source = source,
			model = source,
			ownsModel = tracks == nil,
			tracks = tracks,
			hidden = {},
			phase = 0,
			speed = 0,
			lastPos = pivot.Position,
			yaw = yawOf(look),
			disposed = false,
		}
		if tracks ~= nil then
			return base
		end

		local clone = source:Clone()
		-- The clone must never be mistaken for the real monster: no tags, no Humanoid, and it
		-- lives outside Workspace/Runtime so no other controller finds it twice.
		for _, tag in CollectionService:GetTags(clone) do
			CollectionService:RemoveTag(clone, tag)
		end
		local humanoid = clone:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid:Destroy()
		end
		clone.Name = source.Name .. "_Visual"
		for _, descendant in clone:GetDescendants() do
			if descendant:IsA("BasePart") then
				descendant.Anchored = true
				descendant.CanCollide = false
				descendant.CanQuery = false
				descendant.CanTouch = false
				descendant.Massless = true
			end
		end
		clone.Parent = getFolder()
		base.model = clone
		base.hidden = hideSource(source)
		return base
	end)
	if not ok then
		warn(`[Nightfall] cannot build a monster visual for {source.Name}: {result}`)
		return nil
	end
	return result
end

--------------------------------------------------------------------------------------------------
-- Effects (they colour whatever the player can see: the clone, or the body itself)
--------------------------------------------------------------------------------------------------

local function flash(visual: Visual, color: Color3, duration: number)
	for _, descendant in visual.model:GetDescendants() do
		if descendant:IsA("BasePart") and descendant.Name ~= "Accent" then
			local original = descendant.Color
			descendant.Color = color
			task.delay(duration, function()
				if descendant.Parent and not visual.disposed then
					descendant.Color = original
				end
			end)
		end
	end
end

-- Bright sweep in front of the body when the server decided an attack (presentation only).
local function attackEffect(visual: Visual)
	local root = rootOf(visual.model)
	if not root then
		return
	end
	local size = root.Size
	local reach = math.max(2.4, size.Z * 0.9)
	local slash = Instance.new("Part")
	slash.Name = "AttackFx"
	slash.Anchored = true
	slash.CanCollide = false
	slash.CanQuery = false
	slash.CanTouch = false
	slash.CastShadow = false
	slash.Material = Enum.Material.Neon
	slash.Color = if visual.source:GetAttribute("DefId") == "WildBoar"
		then Color3.fromRGB(255, 190, 140)
		else Color3.fromRGB(255, 90, 90)
	slash.Size = Vector3.new(0.2, math.min(2.6, size.Y * 0.75), reach)
	slash.Transparency = 0.15
	slash.Parent = workspace
	local base = root.CFrame
		* CFrame.new(size.X * 0.5, size.Y * 0.15, -size.Z * 0.55 - reach * 0.45)
	local started = os.clock()
	local connection: RBXScriptConnection
	connection = RunService.Heartbeat:Connect(function()
		local alpha = (os.clock() - started) / 0.24
		if alpha >= 1 or not slash.Parent then
			connection:Disconnect()
			slash:Destroy()
			return
		end
		local sweep = (alpha - 0.5) * 2.2
		slash.CFrame = base * CFrame.Angles(0, sweep, math.rad(-30 + alpha * 65))
		slash.Transparency = 0.15 + alpha * 0.8
	end)
end

local function startDeath(visual: Visual)
	if visual.death then
		return
	end
	local root = rootOf(visual.model)
	local height = if root then root.Size.Y else 3
	visual.death = {
		started = os.clock(),
		base = visual.model:GetPivot(),
		duration = DEATH_DURATION,
		drop = height * 0.35,
		pitch = math.rad(-78),
		roll = math.rad(14),
	}
end

--------------------------------------------------------------------------------------------------
-- Per-frame motion
--------------------------------------------------------------------------------------------------

local function updateVisual(visual: Visual, dt: number)
	local source = visual.source
	if visual.disposed or source.Parent == nil then
		destroyVisual(visual)
		return
	end

	local pivot = source:GetPivot()
	local position = pivot.Position
	local delta = position - visual.lastPos
	visual.lastPos = position
	local flat = Vector3.new(delta.X, 0, delta.Z)

	-- The server flags the body "Dead" right before it removes it; the ActionAnimation event is
	-- the normal trigger, this is the safety net in case it arrived before the monster was known.
	if not visual.death and source:GetAttribute("State") == "Dead" then
		startDeath(visual)
	end

	if flat.Magnitude > TELEPORT_DISTANCE then
		-- Pooled and reused, or teleported: do not turn the jump into one huge stride.
		visual.speed = 0
		visual.phase = 0
		visual.yaw = yawOf(pivot.LookVector)
	else
		local instant = if dt > 0 then flat.Magnitude / dt else 0
		visual.speed += (math.min(instant, 60) - visual.speed) * math.min(dt * 10, 1)
		visual.phase += visual.speed * dt * STRIDE
	end

	-- AnimationTracks: the skeleton does the moving, we only pick the clip.
	if visual.tracks then
		updateTracks(visual)
		return
	end

	-- Facing: the body follows its own heading, but turns towards the direction it is actually
	-- walking in, which smooths the humanoid's own turns.
	local targetYaw = yawOf(pivot.LookVector)
	if visual.speed > 0.6 and flat.Magnitude > 0.001 then
		targetYaw = yawOf(flat)
	end
	visual.yaw += wrapAngle(targetYaw - visual.yaw) * math.min(dt * TURN_RATE, 1)

	-- Death keeps the pose it had when the server announced it and finishes inside the 0.75 s the
	-- server keeps the body around.
	local death = visual.death
	if death then
		local alpha = math.clamp((os.clock() - death.started) / death.duration, 0, 1)
		local eased = easeOut(alpha)
		visual.model:PivotTo(
			death.base
				* CFrame.new(0, -death.drop * eased, 0)
				* CFrame.Angles(death.pitch * eased, 0, death.roll * eased)
		)
		return
	end

	local now = os.clock()
	local gait = math.clamp(visual.speed / 16, 0, 1)
	local bob = math.sin(visual.phase * 2) * BOB * gait
	local roll = math.sin(visual.phase) * SWAY * gait
	local pitch = math.sin(visual.phase * 2 + 1.2) * PITCH * gait
	-- Breathing, so a standing monster is not a statue.
	bob += math.sin(now * 2.1) * 0.02
	pitch += math.sin(now * 2.1 + 0.6) * 0.012

	local forward = 0
	local lungeAt = visual.lungeAt
	if lungeAt then
		local alpha = (now - lungeAt) / LUNGE_DURATION
		if alpha >= 1 then
			visual.lungeAt = nil
		else
			local pulse = math.sin(math.pi * alpha)
			forward = pulse * LUNGE_DISTANCE
			pitch += pulse * LUNGE_PITCH
		end
	end

	local flinchAt = visual.flinchAt
	if flinchAt then
		local alpha = (now - flinchAt) / FLINCH_DURATION
		if alpha >= 1 then
			visual.flinchAt = nil
		else
			pitch -= math.sin(math.pi * alpha) * FLINCH_PITCH
		end
	end

	local base = CFrame.new(position) * CFrame.Angles(0, visual.yaw, 0)
	visual.model:PivotTo(base * CFrame.new(0, bob, forward) * CFrame.Angles(pitch, 0, roll))
end

--------------------------------------------------------------------------------------------------
-- Discovery
--------------------------------------------------------------------------------------------------

local function scan()
	for _, instance in CollectionService:GetTagged(TAG) do
		if instance:IsA("Model") and visuals[instance] == nil and not failed[instance] then
			local visual = makeVisual(instance)
			if visual then
				visuals[instance] = visual
			else
				failed[instance] = true
			end
		end
	end

	local list: { Visual } = {}
	for source, visual in visuals do
		if source.Parent == nil then
			destroyVisual(visual)
		else
			table.insert(list, visual)
		end
	end
	order = list
end

local function update(dt: number)
	scanClock += dt
	if scanClock >= SCAN_INTERVAL then
		scanClock = 0
		scan()
	end
	for _, visual in order do
		updateVisual(visual, dt)
	end
end

--------------------------------------------------------------------------------------------------
-- Controller
--------------------------------------------------------------------------------------------------

function MonsterAnim.Init()
	getFolder()
end

function MonsterAnim.Start()
	RunService.Heartbeat:Connect(update)
end

-- Called by CombatAnim for every monster event the server fired after deciding the outcome.
function MonsterAnim.OnAction(monsterId: number, action: string)
	local visual = findByMonsterId(monsterId)
	if not visual then
		return
	end
	local tracks = visual.tracks
	if action == "MonsterAttack" then
		visual.lungeAt = os.clock()
		attackEffect(visual)
		if tracks then
			playOnce(tracks.attack)
		end
	elseif action == "MonsterHurt" then
		visual.flinchAt = os.clock()
		flash(visual, Color3.fromRGB(255, 235, 235), 0.12)
		if tracks then
			playOnce(tracks.hurt)
		end
	elseif action == "MonsterDeath" then
		flash(visual, Color3.fromRGB(255, 120, 120), 0.2)
		startDeath(visual)
		if tracks and tracks.death and not tracks.death.IsPlaying then
			tracks.death:Play(0.05)
		end
	end
end

return MonsterAnim
