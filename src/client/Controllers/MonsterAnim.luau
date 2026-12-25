--!strict
-- MonsterAnim: everything the player SEES of a monster.
--
-- Two modes, decided per monster:
--
--  * AnimationTracks: the body has real joints (Motor6D or Bone) AND MonsterConfig lists AnimationIds
--    for it. The tracks are played on the real body, so the skeleton animates. Nothing is hidden,
--    except when there is no Death clip: the dying body is then swapped for a clone that falls.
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
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local CombatMath = require(ReplicatedStorage.Shared.CombatMath)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local MonsterConfig = require(ReplicatedStorage.Shared.MonsterConfig)
local SoundConfig = require(ReplicatedStorage.Shared.SoundConfig)
local DragonFx = require(script.Parent.DragonFx)
local WorldSound = require(script.Parent.WorldSound)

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
local DEATH_DURATION = 0.65 -- the server keeps the body for GameConfig.Monsters.CorpseSeconds, so the fall always finishes
local TRACK_FADE = 0.15
local RUN_FRACTION = 0.65 -- share of MonsterDef.Speed above which the run clip replaces the walk clip
local HURT_CRY_GAP = 2.5 -- seconds between two cries of a boss that is hit all the time
local ENTRANCE_WINDOW = 2 -- a boss seen this soon after it appeared still lands and roars
local LEAP_WINDOW = 0.6 -- an attack this soon after running is a leap
local MIN_RATE, MAX_RATE = 0.6, 1.4 -- playback speed limits when matching the ground speed

type Hidden = { part: BasePart, ltm: number, castShadow: boolean }

type Tracks = {
	idle: AnimationTrack?,
	walk: AnimationTrack?,
	run: AnimationTrack?,
	charge: AnimationTrack?,
	leap: AnimationTrack?,
	slam: AnimationTrack?,
	fly: AnimationTrack?,
	takeOff: AnimationTrack?,
	land: AnimationTrack?,
	roar: AnimationTrack?,
	attack: AnimationTrack?,
	hurt: AnimationTrack?,
	death: AnimationTrack?,
	topSpeed: number, -- MonsterDef.Speed
	rate: number, -- playback speed set last
	ranAt: number, -- os.clock() of the last running frame
	deathShown: boolean,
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
	flying: boolean, -- a dragon on its way
	nextCry: number,
	nextStep: number, -- os.clock() of the next footstep, wing beat or breath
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
		if descendant:IsA("Motor6D") or descendant:IsA("Bone") then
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
	animationId: number?,
	anims: { Animation }
): AnimationTrack?
	if not animationId or animationId <= 0 then
		return nil
	end
	local animation = Instance.new("Animation")
	animation.AnimationId = `rbxassetid://{animationId}`
	table.insert(anims, animation)
	local ok, track = pcall(function(): AnimationTrack
		return animator:LoadAnimation(animation)
	end)
	-- typeof() of any Instance is "Instance", so the class has to be checked with IsA.
	if not ok or typeof(track) ~= "Instance" or not track:IsA("AnimationTrack") then
		warn(`[RAX] cannot load monster animation {animationId}: {track}`)
		return nil
	end
	return track
end

-- AnimationTracks only when the body really has joints and at least an idle, walk or run clip is
-- configured; otherwise the caller falls back to the procedural clone.
local function loadTracks(source: Model): Tracks?
	local defId = source:GetAttribute("DefId")
	if type(defId) ~= "string" then
		return nil
	end
	local def = MonsterConfig.Defs[defId]
	local ids = if def then def.Animations else nil
	local canMove = ids and (ids.Idle > 0 or ids.Walk > 0 or (ids.Run or 0) > 0)
	if not ids or not canMove or not hasJoints(source) then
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
		run = loadTrack(animator, ids.Run, anims),
		charge = loadTrack(animator, ids.Charge, anims),
		leap = loadTrack(animator, ids.Leap, anims),
		slam = loadTrack(animator, ids.Slam, anims),
		fly = loadTrack(animator, ids.Fly, anims),
		takeOff = loadTrack(animator, ids.TakeOff, anims),
		land = loadTrack(animator, ids.Land, anims),
		roar = loadTrack(animator, ids.Roar, anims),
		attack = loadTrack(animator, ids.Attack, anims),
		hurt = loadTrack(animator, ids.Hurt, anims),
		death = loadTrack(animator, ids.Death, anims),
		topSpeed = def.Speed,
		rate = 1,
		ranAt = 0,
		deathShown = false,
		anims = anims,
	}
	if tracks.idle == nil and tracks.walk == nil and tracks.run == nil then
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
	-- One by one: a table constructor with a missing clip has holes.
	local function hide(track: AnimationTrack?)
		if track and track ~= wanted and track.IsPlaying then
			track:Stop(TRACK_FADE)
		end
	end
	hide(tracks.idle)
	hide(tracks.walk)
	hide(tracks.run)
	hide(tracks.charge)
	hide(tracks.fly)
	if wanted and not wanted.IsPlaying then
		wanted:Play(TRACK_FADE)
		tracks.rate = 1
	end
end

-- Moving clip for the current pace, played at the speed the feet actually travel.
local function showGait(visual: Visual, tracks: Tracks)
	local running = visual.speed > tracks.topSpeed * RUN_FRACTION
	local wanted = tracks.walk or tracks.run
	local pace = tracks.topSpeed
	if running then
		tracks.ranAt = os.clock()
		wanted = tracks.run or tracks.walk
		if tracks.charge and visual.source:GetAttribute("State") == "Chase" then
			wanted = tracks.charge
		end
	elseif tracks.walk and tracks.run then
		pace *= GameConfig.Monsters.PatrolSpeedFactor
	end
	showOnly(visual, wanted or tracks.idle)
	if wanted then
		local rate = math.clamp(visual.speed / math.max(pace, 1), MIN_RATE, MAX_RATE)
		if math.abs(rate - tracks.rate) > 0.05 then
			tracks.rate = rate
			wanted:AdjustSpeed(rate)
		end
	end
end

-- Plays the Death clip once and freezes it on its last pose: a finished track would let the body
-- stand up again before the server removes it.
local function showDeath(tracks: Tracks)
	local track = tracks.death
	if not track then
		return
	end
	if not tracks.deathShown then
		tracks.deathShown = true
		for _, name in { "attack", "leap", "slam", "hurt", "takeOff", "land", "roar" } do
			local other = (tracks :: any)[name] :: AnimationTrack?
			if other and other.IsPlaying then
				other:Stop(0.05)
			end
		end
		track:Play(0.05)
	elseif track.Length > 0 then
		local last = track.Length - 0.1
		if not track.IsPlaying then
			track:Play(0)
			track.TimePosition = last
			track:AdjustSpeed(0)
		elseif track.Speed > 0 and track.TimePosition >= last then
			track:AdjustSpeed(0)
		end
	end
end

-- One element clip with its sound (dragons).
local function perform(visual: Visual, track: AnimationTrack?, sound: string, clip: string?)
	playOnce(track)
	local defId = visual.source:GetAttribute("DefId") :: string
	local def = MonsterConfig.Defs[defId]
	local sounds: any = SoundConfig.Monsters[defId]
	local root = rootOf(visual.source)
	if sounds and sounds[sound] and root then
		WorldSound.PlaySpec(sounds[sound], root.Position)
	end
	if clip and def and def.Element then
		DragonFx.Play(visual.source, def.Element, clip)
	end
end

-- Take-off and landing when the server flips the attribute Flying; footsteps, wing beats and breath in between.
local function updateDragon(visual: Visual, tracks: Tracks)
	local flying = visual.source:GetAttribute("Flying") == true
	local now = os.clock()
	if flying ~= visual.flying then
		visual.flying = flying
		visual.nextStep = now + 1.4
		if flying then
			perform(visual, tracks.takeOff, "TakeOff", "TakeOff")
		else
			perform(visual, tracks.land, "Land", "Land")
		end
	elseif now >= visual.nextStep then
		-- Intervals of the Blender clips: Fly 36 frames, Run 9 per bound, Walk 10 per step, Idle 120.
		if flying then
			visual.nextStep = now + 1.2
			perform(visual, nil, "Flap")
		elseif visual.speed > tracks.topSpeed * RUN_FRACTION then
			visual.nextStep = now + 0.3 / tracks.rate
			perform(visual, nil, "Step")
		elseif visual.speed > WALK_SPEED then
			visual.nextStep = now + 0.333 / tracks.rate
			perform(visual, nil, "Step")
		else
			visual.nextStep = now + 4
			perform(visual, nil, "Breath")
		end
	end
end

local function updateTracks(visual: Visual)
	local tracks = visual.tracks
	if tracks == nil then
		return
	end
	if visual.death then
		showOnly(visual, nil)
		showDeath(tracks)
		return
	end
	if tracks.fly then
		updateDragon(visual, tracks)
	end
	if visual.flying then
		showOnly(visual, tracks.fly)
	elseif visual.speed > WALK_SPEED then
		showGait(visual, tracks)
	else
		-- No idle clip: hold the rest pose rather than running on the spot.
		showOnly(visual, tracks.idle)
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
	DragonFx.Stop(visual.source)
	-- The body may come back (pooled by the server, or streamed in again) with a new visual: a clip
	-- left running here would keep playing under the new ones.
	if visual.tracks then
		for _, track in visual.tracks :: any do
			if typeof(track) == "Instance" then
				track:Stop(0)
				track:Destroy()
			end
		end
	end
	if visual.ownsModel and visual.model.Parent then
		visual.model:Destroy()
	end
	showSource(visual)
	visuals[visual.source] = nil
end

-- Anchored, scriptless copy of the body for this client to move.
local function cloneBody(source: Model): Model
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
	return clone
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
			flying = source:GetAttribute("Flying") == true,
			nextCry = 0,
			nextStep = os.clock() + 4,
			disposed = false,
		}
		if tracks ~= nil then
			return base
		end

		base.model = cloneBody(source)
		base.hidden = hideSource(source)
		return base
	end)
	if not ok then
		warn(`[RAX] cannot build a monster visual for {source.Name}: {result}`)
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

local function groundRing(position: Vector3, color: Color3): Part
	local ring = Instance.new("Part")
	ring.Name = "SlamFx"
	ring.Shape = Enum.PartType.Cylinder
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.CastShadow = false
	ring.Material = Enum.Material.Neon
	ring.Color = color
	ring.CFrame = CFrame.new(position) * CFrame.Angles(0, 0, math.pi / 2)
	ring.Parent = workspace
	return ring
end

-- A flat triangle prism between three points at one height, made of two wedges.
local function triangle(
	a: Vector3,
	b: Vector3,
	c: Vector3,
	thick: number,
	color: Color3
): { Part | WedgePart }
	local ab, ac, bc = b - a, c - a, c - b
	if ab:Dot(ab) > ac:Dot(ac) and ab:Dot(ab) > bc:Dot(bc) then
		c, a = a, c
	elseif ac:Dot(ac) > bc:Dot(bc) and ac:Dot(ac) > ab:Dot(ab) then
		a, b = b, a
	end
	ab, ac, bc = b - a, c - a, c - b
	local right = ac:Cross(ab).Unit
	local up = bc:Cross(right).Unit
	local back = bc.Unit
	local height = math.abs(ab:Dot(up))
	local out: { Part | WedgePart } = {}
	for side = 1, 2 do
		local wedge = Instance.new("WedgePart")
		wedge.Name = "SlamFx"
		wedge.Anchored = true
		wedge.CanCollide = false
		wedge.CanQuery = false
		wedge.CanTouch = false
		wedge.CastShadow = false
		wedge.Material = Enum.Material.Neon
		wedge.Color = color
		if side == 1 then
			wedge.Size = Vector3.new(thick, height, math.abs(ab:Dot(back)))
			wedge.CFrame = CFrame.fromMatrix((a + b) / 2, right, up, back)
		else
			wedge.Size = Vector3.new(thick, height, math.abs(ac:Dot(back)))
			wedge.CFrame = CFrame.fromMatrix((a + c) / 2, -right, up, -back)
		end
		wedge.Parent = workspace
		table.insert(out, wedge)
	end
	return out
end

-- The danger zone of an attack that goes forward.
local function groundFan(
	floor: Vector3,
	look: Vector3,
	range: number,
	degrees: number,
	color: Color3
): { Part | WedgePart }
	local out: { Part | WedgePart } = {}
	local count = math.max(2, math.ceil(degrees / 15))
	local function edge(index: number): Vector3
		local angle = math.rad(degrees * (index / count - 0.5))
		return floor + CFrame.Angles(0, angle, 0) * (look * range)
	end
	for index = 1, count do
		for _, part in triangle(floor, edge(index - 1), edge(index), 4, color) do
			table.insert(out, part)
		end
	end
	return out
end

-- Area attack: a red disc fills up to the edge of the danger zone while the monster rears up; when it
-- lands a shock wave runs outwards and players still inside are thrown back (each client moves only itself).
local function slamEffect(visual: Visual)
	local def = MonsterConfig.Defs[visual.source:GetAttribute("DefId") :: string]
	local slam = if def then def.Slam else nil
	local root = rootOf(visual.source)
	if not slam or not root then
		return
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances =
		{ workspace.Terrain, workspace:FindFirstChild("World") or workspace.Terrain }
	local down = workspace:Raycast(root.Position, Vector3.new(0, -60, 0), params)
	local floor = (
		if down then down.Position else root.Position - Vector3.new(0, root.Size.Y / 2, 0)
	) + Vector3.new(0, 0.3, 0)
	local look = (root.CFrame.LookVector * Vector3.new(1, 0, 1)).Unit
	local wide = slam.Radius * 2
	local warning: { Part | WedgePart } = {}
	if wide > 0 then
		local edge = groundRing(floor, Color3.fromRGB(255, 70, 50))
		edge.Size = Vector3.new(6, wide, wide) -- tall enough to show on a slope
		edge.Transparency = 0.82
		local fill = groundRing(floor + Vector3.new(0, 0.1, 0), Color3.fromRGB(255, 96, 40))
		fill.Size = Vector3.new(0.3, 1, 1)
		fill.Transparency = 0.65
		TweenService:Create(
			fill,
			TweenInfo.new(slam.Windup, Enum.EasingStyle.Linear),
			{ Size = Vector3.new(0.3, wide, wide) }
		):Play()
		table.insert(warning, edge)
		table.insert(warning, fill)
	end
	local front = slam.Front
	if front then
		for _, part in
			groundFan(floor, look, front.Range, front.Degrees, Color3.fromRGB(255, 70, 50))
		do
			part.Transparency = 0.95
			TweenService:Create(
				part,
				TweenInfo.new(slam.Windup, Enum.EasingStyle.Linear),
				{ Transparency = 0.7 }
			):Play()
			table.insert(warning, part)
		end
	end
	local function hit(first: boolean)
		if first then
			for _, part in warning do
				part:Destroy()
			end
		end
		if visual.disposed or visual.death then
			return
		end
		if first and wide > 0 then
			local wave = groundRing(floor, Color3.fromRGB(255, 226, 190))
			wave.Size = Vector3.new(1.2, wide * 0.3, wide * 0.3)
			wave.Transparency = 0.35
			local spread = TweenService:Create(
				wave,
				TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Size = Vector3.new(0.2, wide * 1.1, wide * 1.1), Transparency = 1 }
			)
			spread:Play()
			spread.Completed:Once(function()
				wave:Destroy()
			end)
		end
		local character = Players.LocalPlayer.Character
		local own = if character then character:FindFirstChild("HumanoidRootPart") else nil
		local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
		if slam.Push > 0 and own and own:IsA("BasePart") and humanoid and humanoid.Health > 0 then
			local away = (own.Position - floor) * Vector3.new(1, 0, 1)
			local distance = away.Magnitude
			local inside = distance <= slam.Radius
				or (
					front ~= nil
					and distance <= front.Range
					and CombatMath.InArc(look.X, look.Z, away.X, away.Z, front.Degrees)
				)
			if inside and distance > 0.1 then
				own.AssemblyLinearVelocity = away.Unit * slam.Push
					+ Vector3.new(0, slam.Push * 0.5, 0)
			end
		end
	end
	for tick = 1, slam.Ticks or 1 do
		task.delay(slam.Windup + (tick - 1) * (slam.TickSeconds or 0), hit, tick == 1)
	end
end

local function startDeath(visual: Visual)
	if visual.death then
		return
	end
	local tracks = visual.tracks
	if tracks and tracks.death == nil then
		-- Skinned body without a Death clip: finish on a clone with the procedural fall.
		showOnly(visual, nil)
		visual.model = cloneBody(visual.source)
		visual.ownsModel = true
		visual.tracks = nil
		visual.hidden = hideSource(visual.source)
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

	-- Death keeps the pose it had when the server announced it and finishes inside the time the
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

-- A dragon that has just appeared comes down from the sky and roars; the server holds it meanwhile (EntranceSeconds).
local function entrance(visual: Visual)
	local tracks = visual.tracks
	local at = visual.source:GetAttribute("Entrance")
	if
		not tracks
		or not tracks.land
		or type(at) ~= "number"
		or workspace:GetServerTimeNow() - at > ENTRANCE_WINDOW
	then
		return
	end
	perform(visual, tracks.land, "Land", "Land")
	task.delay(1.35, function()
		if not visual.disposed and not visual.death then
			perform(visual, tracks.roar, "Roar", "Roar")
		end
	end)
end

local function scan()
	for _, instance in CollectionService:GetTagged(TAG) do
		if instance:IsA("Model") and visuals[instance] == nil and not failed[instance] then
			local visual = makeVisual(instance)
			if visual then
				visuals[instance] = visual
				entrance(visual)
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
	local defId = visual.source:GetAttribute("DefId")
	local sounds = if type(defId) == "string" then SoundConfig.Monsters[defId] else nil
	local root = rootOf(visual.source) or rootOf(visual.model)
	local at = if root then root.Position else nil
	if at then
		if action == "MonsterHurt" or action == "MonsterDeath" then
			WorldSound.PlaySpec(SoundConfig.Combat.Hit, at)
		end
		if sounds and action == "MonsterAttack" then
			WorldSound.PlaySpec(sounds.Attack, at)
		elseif sounds and action == "MonsterDeath" then
			WorldSound.PlaySpec(sounds.Death, at)
		elseif sounds and sounds.Slam and action == "MonsterSlam" then
			local def = MonsterConfig.Defs[defId :: string]
			local windup = if def and def.Slam then def.Slam.Windup else 0
			if sounds.SlamFromStart then
				windup = 0
			end
			task.delay(windup, WorldSound.PlaySpec, sounds.Slam, at)
		elseif
			sounds
			and sounds.Hurt
			and action == "MonsterHurt"
			and os.clock() >= visual.nextCry
		then
			visual.nextCry = os.clock() + HURT_CRY_GAP
			WorldSound.PlaySpec(sounds.Hurt, at)
		end
	end
	local def = if type(defId) == "string" then MonsterConfig.Defs[defId] else nil
	local element = if def then def.Element else nil
	if action == "MonsterAttack" then
		if element then
			DragonFx.Play(visual.source, element, "Claw")
		end
		visual.lungeAt = os.clock()
		if tracks and tracks.attack then
			local leaping = tracks.leap ~= nil and os.clock() - tracks.ranAt < LEAP_WINDOW
			playOnce(if leaping then tracks.leap else tracks.attack)
		else
			attackEffect(visual)
		end
	elseif action == "MonsterSlam" then
		slamEffect(visual)
		if element then
			DragonFx.Play(visual.source, element, "Attack2")
		end
		if tracks then
			playOnce(tracks.slam)
		end
	elseif action == "MonsterHurt" then
		visual.flinchAt = os.clock()
		flash(visual, Color3.fromRGB(255, 235, 235), 0.12)
		-- A swing that is already under way stays readable: the hit lands either way.
		local swinging = tracks
			and (
				(tracks.attack and tracks.attack.IsPlaying)
				or (tracks.leap and tracks.leap.IsPlaying)
				or (tracks.slam and tracks.slam.IsPlaying)
				or (tracks.land and tracks.land.IsPlaying)
				or (tracks.roar and tracks.roar.IsPlaying)
				or visual.flying
			)
		if tracks and not swinging then
			playOnce(tracks.hurt)
		end
	elseif action == "MonsterDeath" then
		DragonFx.Stop(visual.source)
		flash(visual, Color3.fromRGB(255, 120, 120), 0.2)
		startDeath(visual)
		if tracks and tracks.death and not tracks.death.IsPlaying then
			tracks.death:Play(0.05)
		end
	end
end

return MonsterAnim
