--!strict
-- ResourceController: client side of gathering.
--  * relays the server's GatherFeedback to the UI;
--  * swaps server-tagged prompt text for the player's language;
--  * plays the node's visual response to NodeHit: shake on every strike, wood chips / stone
--    fragments / leaves particles, accumulating cracks at the hit point, a tree fall or a
--    shatter when the node is depleted, and a clean restore when it respawns.
-- Everything here is local presentation: the server already decided health, yield and depletion.

local CollectionService = game:GetService("CollectionService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)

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

type FxMode = "Shake" | "Fall" | "Shatter" | "Fade"

type FxState = {
	model: Model,
	nodeType: string,
	orig: { [BasePart]: CFrame },
	origSize: { [BasePart]: Vector3 },
	origTransparency: { [BasePart]: number },
	basePoint: Vector3,
	-- current effect
	mode: FxMode?,
	started: number,
	duration: number,
	amplitude: number, -- shake (radians) or fall angle / shatter strength
	axis: Vector3, -- fall / tumble axis
	cracks: { BasePart },
	ranks: number, -- hits taken so far (drives crack growth)
	listed: boolean,
}

local fxByModel: { [Model]: FxState } = {}
local activeFx: { [FxState]: boolean } = {}
local updatesConnected = false

local CHIP_COLORS: { [string]: Color3 } = {
	Tree = Color3.fromRGB(150, 108, 66),
	PineTree = Color3.fromRGB(140, 104, 62),
	Rock = Color3.fromRGB(158, 158, 166),
	Bush = Color3.fromRGB(92, 168, 86),
	BerryBush = Color3.fromRGB(92, 168, 86),
	ScrapPile = Color3.fromRGB(160, 134, 104),
	FuelDrum = Color3.fromRGB(196, 92, 70),
	RadioCrate = Color3.fromRGB(86, 132, 110),
	MedCrate = Color3.fromRGB(220, 220, 222),
	WaterSpring = Color3.fromRGB(130, 190, 246),
}

local function chipColor(nodeType: string): Color3
	return CHIP_COLORS[nodeType] or Color3.fromRGB(150, 140, 120)
end

local function spawnBurst(
	point: Vector3,
	color: Color3,
	count: number,
	speed: number,
	size: number,
	gravity: number
)
	local holder = Instance.new("Part")
	holder.Name = "GatherFx"
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.CastShadow = false
	holder.Transparency = 1
	holder.Size = Vector3.new(0.2, 0.2, 0.2)
	holder.Position = point
	holder.Parent = workspace

	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = ColorSequence.new(color, color:Lerp(Color3.new(1, 1, 1), 0.18))
	emitter.Lifetime = NumberRange.new(0.35, 0.72)
	emitter.Speed = NumberRange.new(speed * 0.45, speed)
	emitter.SpreadAngle = Vector2.new(150, 150)
	emitter.Acceleration = Vector3.new(0, -gravity, 0)
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, size),
		NumberSequenceKeypoint.new(0.7, size * 0.75),
		NumberSequenceKeypoint.new(1, size * 0.2),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.05),
		NumberSequenceKeypoint.new(0.75, 0.35),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Rotation = NumberRange.new(0, 360)
	emitter.RotSpeed = NumberRange.new(-420, 420)
	emitter.LightEmission = 0
	emitter.Drag = 1.5
	emitter.Parent = holder
	emitter:Emit(math.max(1, math.floor(count + 0.5)))
	task.delay(1.25, function()
		holder:Destroy()
	end)
end

-- Small dark slashes stuck at the hit point; they accumulate per strike so damage is visible.
local function addCracks(state: FxState, point: Vector3, depleted: boolean)
	local count = if depleted then 5 else 2
	for _ = 1, count do
		local crack = Instance.new("Part")
		crack.Name = "GatherCrack"
		crack.Anchored = true
		crack.CanCollide = false
		crack.CanQuery = false
		crack.CanTouch = false
		crack.CastShadow = false
		crack.Material = Enum.Material.Slate
		crack.Color = chipColor(state.nodeType):Lerp(Color3.new(0, 0, 0), 0.72)
		crack.Size = Vector3.new(0.07, 0.07, math.random(6, 14) / 10)
		local offset = Vector3.new(
			math.random(-35, 35) / 100,
			math.random(-35, 35) / 100,
			math.random(-35, 35) / 100
		)
		crack.CFrame = CFrame.new(point + offset)
			* CFrame.Angles(math.random() * 6.28, math.random() * 6.28, math.random() * 6.28)
		crack.Parent = workspace
		table.insert(state.cracks, crack)
	end
end

local function clearCracks(state: FxState)
	for _, crack in state.cracks do
		crack:Destroy()
	end
	table.clear(state.cracks)
end

local function ensureListed(state: FxState)
	if not state.listed then
		state.listed = true
		activeFx[state] = true
	end
end

local function stateFor(model: Model): FxState?
	local existing = fxByModel[model]
	if existing then
		return existing
	end
	if not model.Parent or model:GetAttribute("NodeId") == nil then
		return nil
	end
	local orig: { [BasePart]: CFrame } = {}
	local origSize: { [BasePart]: Vector3 } = {}
	local origTransparency: { [BasePart]: number } = {}
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			orig[descendant] = descendant.CFrame
			origSize[descendant] = descendant.Size
			origTransparency[descendant] = descendant.Transparency
		end
	end
	local cframe, size = model:GetBoundingBox()
	local centre = cframe.Position
	local basePoint = Vector3.new(centre.X, cframe.Position.Y - size.Y * 0.5, centre.Z)
	local state: FxState = {
		model = model,
		nodeType = model:GetAttribute("NodeType") :: string? or "",
		orig = orig,
		origSize = origSize,
		origTransparency = origTransparency,
		basePoint = basePoint,
		mode = nil,
		started = 0,
		duration = 0,
		amplitude = 0,
		axis = Vector3.new(0, 0, 1),
		cracks = {},
		ranks = 0,
		listed = false,
	}
	fxByModel[model] = state
	return state
end

local function restoreOrig(state: FxState)
	for part, cframe in state.orig do
		if part.Parent then
			part.CFrame = cframe
			part.Size = state.origSize[part] or part.Size
			part.Transparency = state.origTransparency[part] or 0
		end
	end
	state.mode = nil
	state.amplitude = 0
end

local function dropState(model: Model)
	local state = fxByModel[model]
	if not state then
		return
	end
	clearCracks(state)
	activeFx[state] = nil
	fxByModel[model] = nil
end

local function fallAxisFor(nodeId: string): Vector3
	local hash = 17
	for i = 1, #nodeId do
		hash = (hash * 31 + string.byte(nodeId, i)) % 360
	end
	local yaw = math.rad(hash)
	local dir = Vector3.new(math.cos(yaw), 0, math.sin(yaw))
	return Vector3.new(dir.Z, 0, -dir.X)
end

local function startFall(state: FxState, nodeId: string, angle: number)
	state.mode = "Fall"
	state.started = os.clock()
	state.duration = math.max(0.35, GameConfig.Resources.BreakHideDelay - 0.08)
	state.amplitude = angle
	state.axis = fallAxisFor(nodeId)
	ensureListed(state)
end

local function startShatter(state: FxState, mode: FxMode, amplitude: number)
	state.mode = mode
	state.started = os.clock()
	state.duration = math.max(0.3, GameConfig.Resources.BreakHideDelay - 0.25)
	state.amplitude = amplitude
	state.axis = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5)
	if state.axis.Magnitude < 0.1 then
		state.axis = Vector3.new(1, 0, 0)
	end
	state.axis = state.axis.Unit
	ensureListed(state)
end

local function startShake(state: FxState, damageRatio: number)
	if state.mode == "Fall" or state.mode == "Shatter" or state.mode == "Fade" then
		return
	end
	if state.mode == "Shake" then
		-- keep the stronger of the two amplitudes and restart the timer
		state.amplitude = math.max(state.amplitude, 0.03 + 0.06 * damageRatio)
		state.started = os.clock()
		return
	end
	state.mode = "Shake"
	state.started = os.clock()
	state.duration = 0.24
	state.amplitude = 0.03 + 0.06 * damageRatio
	ensureListed(state)
end

local function updateFx(_dt: number)
	if next(activeFx) == nil then
		return
	end
	local now = os.clock()
	for state in activeFx do
		local model = state.model
		if not model.Parent then
			dropState(model)
			continue
		end
		local mode = state.mode
		if not mode then
			activeFx[state] = nil
			continue
		end
		local t = (now - state.started) / state.duration
		if t >= 1 then
			if mode == "Shake" then
				restoreOrig(state)
				activeFx[state] = nil
			else
				-- final pose is kept until the server hides the node or respawn restores it
				t = 1
				activeFx[state] = nil
			end
		end
		if mode == "Shake" then
			local env = 1 - math.clamp(t, 0, 1)
			local ang = math.sin((now - state.started) * 58) * state.amplitude * env
			local xf = CFrame.new(state.basePoint)
				* CFrame.Angles(ang * 0.35, 0, ang)
				* CFrame.new(-state.basePoint)
			for part, cframe in state.orig do
				if part.Parent then
					part.CFrame = xf * cframe
				end
			end
		elseif mode == "Fall" then
			local alpha = math.clamp(t, 0, 1)
			local eased = alpha * alpha -- accelerate like a chopped tree
			local xf = CFrame.new(state.basePoint)
				* CFrame.fromAxisAngle(state.axis, eased * state.amplitude)
				* CFrame.new(-state.basePoint)
			for part, cframe in state.orig do
				if part.Parent then
					part.CFrame = xf * cframe
				end
			end
		elseif mode == "Shatter" then
			local alpha = math.clamp(t, 0, 1)
			local eased = 1 - (1 - alpha) ^ 2
			for part, cframe in state.orig do
				if part.Parent then
					local size = state.origSize[part] or part.Size
					part.Size = size * math.max(0.12, 1 - 0.82 * eased)
					local tumble = CFrame.fromAxisAngle(state.axis, eased * state.amplitude * 2.2)
					part.CFrame = cframe * tumble * CFrame.new(0, -3.2 * eased, 0)
					local baseTransparency = state.origTransparency[part] or 0
					part.Transparency = baseTransparency
						+ (1 - baseTransparency) * math.clamp(eased * 0.85, 0, 0.9)
				end
			end
		elseif mode == "Fade" then
			local alpha = math.clamp(t, 0, 1)
			for part, _ in state.orig do
				if part.Parent then
					local baseTransparency = state.origTransparency[part] or 0
					part.Transparency = baseTransparency + (1 - baseTransparency) * alpha * 0.9
				end
			end
		end
	end
end

local function onNodeHit(payload: Types.NodeHitPayload)
	if type(payload) ~= "table" or type(payload.nodeId) ~= "string" then
		return
	end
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

	if payload.respawned or not payload.depleted and payload.health >= payload.maxHealth then
		local state = fxByModel[model]
		if state then
			restoreOrig(state)
			clearCracks(state)
			state.ranks = 0
		end
		return
	end

	local state = stateFor(model)
	if not state then
		return
	end
	if payload.nodeType ~= "" then
		state.nodeType = payload.nodeType
	end

	local box = model:GetBoundingBox()
	local centre = box.Position
	local point: Vector3 = payload.point or centre
	state.ranks += 1

	-- Immediate feedback on every strike: chips, cracks and a short shake.
	local color = chipColor(state.nodeType)
	local heavy = payload.depleted == true
	spawnBurst(
		point,
		color,
		if heavy then 22 else 9,
		if heavy then 20 else 13,
		if heavy then 0.34 else 0.24,
		34
	)
	addCracks(state, point, heavy)

	if heavy then
		local nodeType = state.nodeType
		if nodeType == "Tree" or nodeType == "PineTree" then
			startFall(state, payload.nodeId, math.rad(math.random(76, 88)))
			spawnBurst(centre + Vector3.new(0, 2, 0), Color3.fromRGB(80, 150, 76), 14, 12, 0.3, 16)
		elseif nodeType == "Bush" or nodeType == "BerryBush" then
			startShatter(state, "Shatter", 0.5)
			spawnBurst(
				centre + Vector3.new(0, 0.5, 0),
				Color3.fromRGB(86, 164, 80),
				16,
				15,
				0.26,
				18
			)
		elseif nodeType == "WaterSpring" then
			startShatter(state, "Fade", 0)
			spawnBurst(
				centre + Vector3.new(0, 0.6, 0),
				Color3.fromRGB(120, 190, 250),
				18,
				17,
				0.26,
				26
			)
		else
			startShatter(state, "Shatter", if nodeType == "Rock" then 1.1 else 0.75)
			spawnBurst(point, color, 16, 17, 0.3, 36)
		end
	else
		local maxHealth = math.max(1, payload.maxHealth)
		local damageRatio = math.clamp(1 - payload.health / maxHealth, 0.08, 1)
		startShake(state, damageRatio)
	end
end

-- ---------------------------------------------------------------------------
-- Wiring
-- ---------------------------------------------------------------------------

local function onTagRemoved(inst: Instance)
	if inst:IsA("Model") then
		dropState(inst)
	end
end

function ResourceController.Start()
	Remotes.get("GatherFeedback").OnClientEvent
		:Connect(function(payload: Types.GatherFeedbackPayload)
			ResourceController.Feedback:Fire(payload)
		end)
	Remotes.get("NodeHit").OnClientEvent:Connect(function(payload: Types.NodeHitPayload)
		local ok, err = pcall(onNodeHit, payload)
		if not ok then
			warn(`[ResourceController] NodeHit failed: {err}`)
		end
	end)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(onTagRemoved)

	-- The server cannot know the player's language, so it tags each prompt with locale keys
	-- and the client rewrites the visible text when the prompt appears (local change only).
	ProximityPromptService.PromptShown:Connect(function(prompt: ProximityPrompt)
		local actionKey = prompt:GetAttribute("ActionKey")
		if typeof(actionKey) == "string" then
			prompt.ActionText = Locale.get(actionKey)
		end
		local nameKey = prompt:GetAttribute("NameKey")
		if typeof(nameKey) == "string" then
			local name = Locale.get(nameKey)
			local count = prompt:GetAttribute("Count")
			if typeof(count) == "number" and count > 0 then
				prompt.ObjectText = Locale.format("drop.label", name, count)
			else
				prompt.ObjectText = name
			end
		end
	end)

	if not updatesConnected then
		updatesConnected = true
		RunService.Heartbeat:Connect(updateFx)
	end
end

return ResourceController
