--!strict
-- ResourceController: client side of gathering.
--  * relays the server's GatherFeedback to the UI;
--  * swaps server-tagged prompt text for the player's language;
--  * plays the node's response to NodeHit: chips, sparks and leaves, a notch that deepens, a sway, sound,
--    hit-stop and camera kick for the one who struck; a tree falls away from the blow, a rock bursts;
--  * flies collected items to the player with a "+N" over the head.
-- Everything here is local presentation: the server already decided health, yield and depletion.

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local ResourceConfig = require(ReplicatedStorage.Shared.ResourceConfig)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local CombatAnim = require(script.Parent.CombatAnim)
local UIKit = require(script.Parent.UIKit)
local WorldSound = require(script.Parent.WorldSound)

local TAG = "ResourceNode"

local ResourceController = {}

-- Fires (payload: GatherFeedbackPayload) for every server answer to a gather attempt.
ResourceController.Feedback = Signal.new()

-- Human-readable line for a feedback payload ("+3 Wood" or the failure reason).
function ResourceController.Describe(payload: Types.GatherFeedbackPayload): string
	if payload.ok then
		local itemId = payload.itemId or ""
		return Locale.format("gather.gained", payload.qty or 0, Locale.get("item." .. itemId))
	end
	local key = "gather.err." .. (payload.reason or "Unknown")
	local text = Locale.get(key)
	if text == key then
		text = Locale.get("gather.err.Unknown")
	end
	return text
end

-- ---------------------------------------------------------------------------
-- Node visual response
-- ---------------------------------------------------------------------------

-- Sway: struck. Fall: a tree tips over its stump, away from the blow. Pop: swells and is gone.
-- Grow: comes back. Every mode moves the original parts around the node's base point.
type FxMode = "Sway" | "Fall" | "Pop" | "Grow"

type FxState = {
	model: Model,
	orig: { [BasePart]: CFrame }, -- moving parts only; Remains (stump, rubble) never move
	origSize: { [BasePart]: Vector3 },
	origAlpha: { [BasePart]: number },
	base: Vector3,
	scale: number,
	mode: FxMode?,
	started: number,
	duration: number,
	amplitude: number,
	axis: Vector3, -- turns the top along the blow
	marks: { BasePart }, -- the notch in a trunk
	crashed: boolean,
}

local localPlayer = Players.LocalPlayer
local rng = Random.new()
local fxByModel: { [Model]: FxState } = {}
local activeFx: { [FxState]: boolean } = {}
local SOUNDS = GameConfig.Resources.Sounds
local STUMP_TOP = 1.35 -- studs above the ground where a trunk breaks (art/blender/resources)
local FALL_ANGLE = math.rad(84)
local CRASH_AT = 0.86 -- fraction of the fall when the crown reaches the ground

local WOOD = Color3.fromRGB(202, 152, 98)
local BARK = Color3.fromRGB(82, 58, 48)
local STONE = Color3.fromRGB(142, 136, 138)
local LEAVES = Color3.fromRGB(96, 134, 72)
local DUST = Color3.fromRGB(150, 138, 118)

-- What a node taken by hand scatters, and its sound.
local TAKE_FX: { [string]: { color: Color3, sound: string, volume: number } } = {
	Bush = { color = Color3.fromRGB(150, 100, 240), sound = SOUNDS.Rustle, volume = 0.6 },
	BerryBush = { color = Color3.fromRGB(206, 36, 58), sound = SOUNDS.Rustle, volume = 0.6 },
	ScrapPile = { color = Color3.fromRGB(178, 186, 198), sound = SOUNDS.Metal, volume = 0.5 },
	FuelDrum = { color = Color3.fromRGB(240, 138, 36), sound = SOUNDS.Metal, volume = 0.5 },
	RadioCrate = { color = Color3.fromRGB(70, 176, 235), sound = SOUNDS.Metal, volume = 0.5 },
	MedCrate = { color = Color3.fromRGB(64, 205, 165), sound = SOUNDS.Metal, volume = 0.5 },
	WaterSpring = { color = Color3.fromRGB(86, 178, 226), sound = SOUNDS.Water, volume = 0.6 },
}

local function plain(part: BasePart)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
end

type Burst = {
	color: Color3,
	count: number,
	speed: number,
	size: number,
	gravity: number,
	life: number?,
	glow: number?,
	spread: number?,
}

-- `along`: the way the burst flies (nil = all around).
local function burst(point: Vector3, along: Vector3?, spec: Burst)
	local holder = Instance.new("Part")
	holder.Name = "GatherFx"
	plain(holder)
	holder.Transparency = 1
	holder.Size = Vector3.one * 0.2
	holder.CFrame = if along then CFrame.lookAt(point, point + along) else CFrame.new(point)
	holder.Parent = workspace

	local life = spec.life or 0.7
	local emitter = Instance.new("ParticleEmitter")
	emitter.EmissionDirection = if along then Enum.NormalId.Front else Enum.NormalId.Top
	emitter.Color = ColorSequence.new(spec.color, spec.color:Lerp(Color3.new(1, 1, 1), 0.15))
	emitter.Lifetime = NumberRange.new(life * 0.5, life)
	emitter.Speed = NumberRange.new(spec.speed * 0.4, spec.speed)
	local spread = if along then spec.spread or 45 else 150
	emitter.SpreadAngle = Vector2.new(spread, spread)
	emitter.Acceleration = Vector3.new(0, -spec.gravity, 0)
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, spec.size),
		NumberSequenceKeypoint.new(0.7, spec.size * 0.75),
		NumberSequenceKeypoint.new(1, spec.size * 0.2),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.05),
		NumberSequenceKeypoint.new(0.75, 0.35),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Rotation = NumberRange.new(0, 360)
	emitter.RotSpeed = NumberRange.new(-420, 420)
	emitter.LightEmission = spec.glow or 0
	emitter.Drag = 1.5
	emitter.Parent = holder
	emitter:Emit(spec.count)
	task.delay(life + 0.3, function()
		holder:Destroy()
	end)
end

-- Solid pieces that tumble over the ground for a moment (local, they collide with the world only).
local function throwChunks(
	centre: Vector3,
	along: Vector3,
	color: Color3,
	count: number,
	size: number
)
	for _ = 1, count do
		local chunk = Instance.new("WedgePart")
		chunk.Name = "GatherChunk"
		chunk.Size = Vector3.new(
			size * rng:NextNumber(0.6, 1.3),
			size * rng:NextNumber(0.5, 1),
			size * rng:NextNumber(0.6, 1.3)
		)
		chunk.Color = color:Lerp(Color3.new(0, 0, 0), rng:NextNumber(0, 0.4))
		chunk.Material = Enum.Material.SmoothPlastic
		chunk.CanQuery = false
		chunk.CanTouch = false
		chunk.CollisionGroup = "Default"
		chunk.CFrame = CFrame.new(centre + rng:NextUnitVector() * 1.4)
			* CFrame.Angles(rng:NextNumber(0, 6), rng:NextNumber(0, 6), 0)
		chunk.Parent = workspace
		chunk.AssemblyLinearVelocity = along * rng:NextNumber(2, 12)
			+ rng:NextUnitVector() * 9
			+ Vector3.new(0, rng:NextNumber(14, 26), 0)
		chunk.AssemblyAngularVelocity = rng:NextUnitVector() * 14
		TweenService:Create(
			chunk,
			TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 1.1),
			{ Size = Vector3.one * 0.05 }
		):Play()
		Debris:AddItem(chunk, 1.7)
	end
end

-- Camera kick, only for the player it happens to.
local kick = 0
local function shakeCamera(strength: number)
	kick = math.max(kick, strength)
end

local function updateCamera(dt: number)
	if kick <= 0 then
		return
	end
	kick = math.max(0, kick - dt * 2.2)
	local character = localPlayer.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if humanoid then
		humanoid.CameraOffset = if kick > 0
			then rng:NextUnitVector() * kick * kick
			else Vector3.zero
	end
end

local function clearMarks(state: FxState)
	for _, mark in state.marks do
		mark:Destroy()
	end
	table.clear(state.marks)
end

-- Tree: one light notch that gets deeper with every blow. Rock: the ore inside burns brighter.
local function addMark(
	state: FxState,
	tree: boolean,
	point: Vector3,
	along: Vector3,
	damage: number
)
	if not tree then
		local light = state.model:FindFirstChildWhichIsA("PointLight", true)
		if light then
			light.Brightness = 0.7 + damage * 4
			light.Range = 9 + damage * 7
		end
		return
	end
	clearMarks(state)
	local mark = Instance.new("Part")
	mark.Name = "GatherMark"
	plain(mark)
	mark.Material = Enum.Material.SmoothPlastic
	mark.Color = WOOD
	mark.Size = Vector3.new(1.1 + damage * 0.6, 0.2 + damage * 0.7, 0.5 + damage * 0.8)
	mark.CFrame = CFrame.lookAt(point + along * 0.45, point + along * 2) * CFrame.Angles(0, 0, 0.12)
	mark.Parent = workspace
	table.insert(state.marks, mark)
end

local function stateFor(model: Model): FxState
	local existing = fxByModel[model]
	if existing then
		return existing
	end
	local state: FxState = {
		model = model,
		orig = {},
		origSize = {},
		origAlpha = {},
		base = model:GetPivot().Position,
		scale = model:GetScale(),
		mode = nil,
		started = 0,
		duration = 0,
		amplitude = 0,
		axis = Vector3.xAxis,
		marks = {},
		crashed = false,
	}
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part:GetAttribute("Remains") ~= true then
			state.orig[part] = part.CFrame
			state.origSize[part] = part.Size
			state.origAlpha[part] = (part:GetAttribute("Alpha") :: number?) or 0
		end
	end
	fxByModel[model] = state
	return state
end

local function place(state: FxState, transform: CFrame, size: number)
	for part, cframe in state.orig do
		if part.Parent then
			local offset = cframe.Position - state.base
			part.CFrame = transform * (CFrame.new(state.base + offset * size) * cframe.Rotation)
			if size ~= 1 or state.mode == nil or state.mode == "Grow" then
				part.Size = state.origSize[part] * size
			end
		end
	end
end

local function start(state: FxState, mode: FxMode, duration: number, amplitude: number)
	state.mode = mode
	state.started = os.clock()
	state.duration = duration
	state.amplitude = amplitude
	state.crashed = false
	activeFx[state] = true
end

local function rest(state: FxState)
	state.mode = nil
	activeFx[state] = nil
	place(state, CFrame.identity, 1)
end

local function dropState(model: Model)
	local state = fxByModel[model]
	if state then
		clearMarks(state)
		activeFx[state] = nil
		fxByModel[model] = nil
	end
end

local function near(position: Vector3): number
	local camera = workspace.CurrentCamera
	return if camera then (camera.CFrame.Position - position).Magnitude else math.huge
end

local function crash(state: FxState, pivot: Vector3)
	local along = state.axis:Cross(Vector3.yAxis)
	WorldSound.Play(SOUNDS.TreeFall, pivot + along * 6, 0.9, rng:NextNumber(0.9, 1.05))
	for step = 1, 4 do
		burst(pivot + along * step * 3.4, nil, {
			color = DUST,
			count = 7,
			speed = 9,
			size = 1.1,
			gravity = -2,
			life = 1.1,
		})
	end
	burst(pivot + along * 11, nil, {
		color = LEAVES,
		count = 36,
		speed = 20,
		size = 0.42,
		gravity = 16,
		life = 1.6,
	})
	local distance = near(pivot)
	if distance < 45 then
		shakeCamera(0.75 * (1 - distance / 60))
	end
end

local function updateFx(dt: number)
	updateCamera(dt)
	local now = os.clock()
	for state in activeFx do
		if not state.model.Parent then
			dropState(state.model)
			continue
		end
		local elapsed = now - state.started
		local t = math.clamp(elapsed / state.duration, 0, 1)
		local mode = state.mode
		if mode == "Sway" then
			local angle = math.sin(elapsed * 34) * state.amplitude * (1 - t) ^ 2
			place(
				state,
				CFrame.new(state.base)
					* CFrame.fromAxisAngle(state.axis, angle)
					* CFrame.new(-state.base),
				1
			)
			if t >= 1 then
				rest(state)
			end
		elseif mode == "Fall" then
			-- Leans slowly with a creak, then comes down fast and bounces once.
			local pivot = state.base + Vector3.new(0, STUMP_TOP * state.scale, 0)
			local angle: number
			if t < CRASH_AT then
				angle = FALL_ANGLE * (t / CRASH_AT) ^ 3
			else
				local after = (t - CRASH_AT) / (1 - CRASH_AT)
				angle = FALL_ANGLE - math.rad(4) * math.sin(after * math.pi)
				if not state.crashed then
					state.crashed = true
					crash(state, pivot)
				end
			end
			place(
				state,
				CFrame.new(pivot) * CFrame.fromAxisAngle(state.axis, angle) * CFrame.new(-pivot),
				1
			)
			if t >= 1 then
				activeFx[state] = nil -- the server hides it now
			end
		elseif mode == "Pop" then
			local size = if t < 0.3 then 1 + t * 0.6 else 1.18 * (1 - (t - 0.3) / 0.7) ^ 2
			place(state, CFrame.identity, math.max(size, 0.02))
			if t >= 1 then
				activeFx[state] = nil
			end
		else -- Grow
			local size = 1 - (1 - t) ^ 3 + math.sin(t * math.pi) * 0.12
			place(state, CFrame.identity, math.max(size, 0.02))
			if t >= 1 then
				rest(state)
			end
		end
	end
end

local function onNodeHit(payload: Types.NodeHitPayload)
	local model: Model? = nil
	for _, tagged in CollectionService:GetTagged(TAG) do
		if tagged:IsA("Model") and tagged:GetAttribute("NodeId") == payload.nodeId then
			model = tagged
			break
		end
	end
	if not model then
		return
	end

	if payload.respawned then
		local known = fxByModel[model]
		if known then
			clearMarks(known)
			addMark(known, false, Vector3.zero, Vector3.zero, 0)
			for part, alpha in known.origAlpha do
				part.Transparency = alpha
			end
			start(known, "Grow", 0.7, 0)
		end
		return
	end

	local spec = ResourceConfig.GetNode(payload.nodeType)
	if not spec then
		return
	end
	local state = stateFor(model)
	local along = payload.direction or Vector3.new(0, 0, -1)
	local point = payload.point or state.base
	state.axis = Vector3.new(0, 1, 0):Cross(along)
	local mine = payload.attackerId == localPlayer.UserId
	local damage = math.clamp(1 - payload.health / payload.maxHealth, 0, 1)

	local take = TAKE_FX[payload.nodeType]
	if take then
		start(state, "Pop", spec.BreakSeconds, 0)
		WorldSound.Play(take.sound, point, take.volume, rng:NextNumber(0.95, 1.1))
		burst(point, nil, {
			color = take.color,
			count = 16,
			speed = 13,
			size = 0.3,
			gravity = 22,
			glow = 0.4,
		})
		if payload.nodeType == "Bush" or payload.nodeType == "BerryBush" then
			burst(
				point,
				nil,
				{ color = LEAVES, count = 14, speed = 12, size = 0.34, gravity = 16, life = 1 }
			)
		end
		return
	end

	-- Trees and rocks: every blow bites, chips fly back at the player, and the sound climbs as it gives way.
	local tree = payload.nodeType ~= "Rock"
	local pitch = 0.88 + damage * 0.3 + rng:NextNumber(-0.03, 0.03)
	if mine then
		CombatAnim.HitStop(localPlayer, if payload.depleted then 0.11 else 0.06)
		shakeCamera(if payload.depleted then 0.6 else 0.38)
	end
	if tree then
		WorldSound.Play(SOUNDS.Chop, point, 0.9, pitch)
		burst(point, -along + Vector3.new(0, 0.5, 0), {
			color = WOOD,
			count = 12,
			speed = 20,
			size = 0.3,
			gravity = 42,
		})
		burst(point, -along, { color = BARK, count = 6, speed = 14, size = 0.24, gravity = 42 })
		burst(state.base + Vector3.new(0, 9 * state.scale, 0), nil, {
			color = LEAVES,
			count = if payload.depleted then 26 else 9,
			speed = 7,
			size = 0.34,
			gravity = 6,
			life = 2.2,
		})
	else
		WorldSound.Play(SOUNDS.Mine, point, 0.9, pitch)
		WorldSound.Play(SOUNDS.Ring, point, 0.22, pitch * 1.25)
		burst(point, -along + Vector3.new(0, 0.4, 0), {
			color = Color3.fromRGB(255, 206, 110),
			count = 12,
			speed = 30,
			size = 0.13,
			gravity = 40,
			life = 0.4,
			glow = 1,
		})
		burst(point, -along + Vector3.new(0, 0.5, 0), {
			color = STONE,
			count = 9,
			speed = 17,
			size = 0.3,
			gravity = 44,
		})
	end

	if not payload.depleted then
		addMark(state, tree, point, along, damage)
		start(state, "Sway", 0.42, (if tree then 0.035 else 0.03) * (1 + damage))
		return
	end
	clearMarks(state)
	if tree then
		start(state, "Fall", spec.BreakSeconds, 0)
	else
		WorldSound.Play(SOUNDS.RockBreak, point, 1, rng:NextNumber(0.85, 1))
		local centre = state.base + Vector3.new(0, 2, 0)
		throwChunks(centre, along, STONE, 11, 1.5 * state.scale)
		burst(
			centre,
			nil,
			{ color = DUST, count = 16, speed = 13, size = 1.4, gravity = -1, life = 1 }
		)
		start(state, "Pop", 0.01, 0)
		for part in state.orig do
			part.Transparency = 1
		end
	end
end

-- ---------------------------------------------------------------------------
-- Items fly to the player
-- ---------------------------------------------------------------------------

local ITEM_COLORS: { [string]: Color3 } = {
	Wood = WOOD,
	Stone = STONE,
	Fiber = Color3.fromRGB(136, 172, 104),
	Food = Color3.fromRGB(206, 36, 58),
	Scrap = Color3.fromRGB(178, 186, 198),
	Fuel = Color3.fromRGB(240, 138, 36),
	Water = Color3.fromRGB(86, 178, 226),
	RadioPart = Color3.fromRGB(222, 176, 82),
	MedicalSupply = Color3.fromRGB(64, 205, 165),
}

local function floatText(root: BasePart, text: string, color: Color3)
	local gui = Instance.new("BillboardGui")
	gui.Name = "RAXGain"
	gui.Adornee = root
	gui.Size = UDim2.fromOffset(200, 34)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 3.4, 0)
	gui.StudsOffset = Vector3.new(0, 0, 3) -- in front of the character and the node
	gui.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.BuilderSansBold
	label.TextSize = 22
	label.TextColor3 = color:Lerp(Color3.new(1, 1, 1), 0.45)
	label.TextStrokeTransparency = 0.25
	label.Text = text
	label.Parent = gui
	gui.Parent = localPlayer:WaitForChild("PlayerGui")
	local info = TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(gui, info, { StudsOffsetWorldSpace = Vector3.new(0, 5.6, 0) }):Play()
	TweenService:Create(
		label,
		TweenInfo.new(0.5, Enum.EasingStyle.Linear, Enum.EasingDirection.In, 0, false, 0.7),
		{ TextTransparency = 1, TextStrokeTransparency = 1 }
	):Play()
	Debris:AddItem(gui, 1.3)
end

local function collectFx(payload: Types.GatherFeedbackPayload)
	local character = localPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not payload.point or not root or not root:IsA("BasePart") then
		return
	end
	local from = payload.point :: Vector3
	local color = ITEM_COLORS[payload.itemId or ""] or DUST
	for index = 1, math.clamp(payload.qty or 1, 1, 7) do
		task.delay(index * 0.05, function()
			local piece = Instance.new("Part")
			piece.Name = "GatherPiece"
			plain(piece)
			piece.Size = Vector3.one * 0.45
			piece.Color = color
			piece.Material = Enum.Material.Neon
			piece.Parent = workspace
			local side = rng:NextUnitVector() * 3 + Vector3.new(0, 4, 0)
			local begun = os.clock()
			local connection: RBXScriptConnection
			connection = RunService.Heartbeat:Connect(function()
				local t = (os.clock() - begun) / 0.45
				if t >= 1 or not root.Parent then
					connection:Disconnect()
					piece:Destroy()
					return
				end
				local arc = from:Lerp(root.Position, t * t) + side * math.sin(t * math.pi) * 0.6
				piece.CFrame = CFrame.new(arc) * CFrame.Angles(t * 9, t * 7, 0)
			end)
		end)
	end
	task.delay(0.4, function()
		if root.Parent then
			floatText(root, ResourceController.Describe(payload), color)
		end
	end)
end

-- ---------------------------------------------------------------------------
-- Wiring
-- ---------------------------------------------------------------------------

local function onTagRemoved(inst: Instance)
	if inst:IsA("Model") then
		dropState(inst)
	end
end

-- Phones and tablets: only nodes near the camera cast a shadow. Works through them a slice at a time.
local function cullShadows()
	local config = GameConfig.Visual.Shadows
	while true do
		for index, model in CollectionService:GetTagged(TAG) do
			if index % 100 == 0 then
				task.wait(0.1)
			end
			local camera = workspace.CurrentCamera
			if model:IsA("Model") and camera and model.Parent then
				local offset = model:GetPivot().Position - camera.CFrame.Position
				local close = offset.Magnitude <= config.TouchDistance
				for _, part in model:GetChildren() do
					if part:IsA("BasePart") then
						part.CastShadow = close
							and (
								part == model.PrimaryPart
								or math.max(part.Size.X, part.Size.Y, part.Size.Z)
									>= config.MinPartSize
							)
					end
				end
			end
		end
		task.wait(0.5)
	end
end

function ResourceController.Start()
	Remotes.get("GatherFeedback").OnClientEvent
		:Connect(function(payload: Types.GatherFeedbackPayload)
			ResourceController.Feedback:Fire(payload)
			if payload.ok then
				collectFx(payload)
			end
		end)
	Remotes.get("NodeHit").OnClientEvent:Connect(function(payload: Types.NodeHitPayload)
		local ok, err = pcall(onNodeHit, payload)
		if not ok then
			warn(`[ResourceController] NodeHit failed: {err}`)
		end
	end)
	WorldSound.Preload(SOUNDS)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(onTagRemoved)

	RunService.Heartbeat:Connect(updateFx)
	if UIKit.isTouch() then
		task.spawn(cullShadows)
	end
end

return ResourceController
