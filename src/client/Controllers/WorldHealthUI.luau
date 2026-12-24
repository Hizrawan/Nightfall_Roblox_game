--!strict
-- WorldHealthUI: overhead health bars drawn on the client for everything that has health:
--  * resource nodes (trees, rocks, bushes, ...): shown while the cursor is on the node, when
--    it is close in front of the camera, or after it took damage. Health / MaxHealth come from
--    the node's replicated attributes.
--  * monsters (Wild Boar, Feral Lynx, Goblin): name + bar while alive. Health / MaxHealth / DefId
--    are attributes MonsterService already replicates.
--  * players: a small bar just below the title / name above the head.
-- Presentation only: the server owns every health value and never reads anything from here.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local PadInput = require(script.Parent.PadInput)

local CONFIG = GameConfig.HealthBars
local UPDATE_INTERVAL = 0.1

local COLOR_HIGH = Color3.fromRGB(104, 188, 134)
local COLOR_MID = Color3.fromRGB(236, 190, 96)
local COLOR_LOW = Color3.fromRGB(206, 88, 82)
local COLOR_BG = Color3.fromRGB(12, 19, 24)
local COLOR_EDGE = Color3.fromRGB(196, 159, 92)
local COLOR_TEXT = Color3.fromRGB(238, 231, 214)

type Bar = {
	gui: BillboardGui,
	fill: Frame,
	label: TextLabel?,
	lastScale: number,
	lastVisible: boolean?,
	lastColor: Color3?,
	lastText: string?,
}

local WorldHealthUI = {}

local function healthColor(ratio: number): Color3
	if ratio > 0.5 then
		return COLOR_HIGH
	elseif ratio > 0.25 then
		return COLOR_MID
	end
	return COLOR_LOW
end

local function createBar(
	adornee: BasePart,
	width: number,
	height: number,
	offset: Vector3,
	maxDistance: number,
	withLabel: boolean
): Bar
	local labelHeight = if withLabel then 16 else 0
	local gui = Instance.new("BillboardGui")
	gui.Name = "RAXHealthBar"
	gui.Adornee = adornee
	gui.AlwaysOnTop = false
	gui.LightInfluence = 0
	gui.MaxDistance = maxDistance
	gui.Size = UDim2.fromOffset(width, height + labelHeight)
	gui.StudsOffsetWorldSpace = offset
	gui.Enabled = false
	gui.Parent = adornee

	local label: TextLabel? = nil
	if withLabel then
		local text = Instance.new("TextLabel")
		text.Name = "Name"
		text.BackgroundTransparency = 1
		text.Size = UDim2.fromOffset(width, labelHeight)
		text.Position = UDim2.fromOffset(0, 0)
		text.Font = Enum.Font.BuilderSansBold
		text.TextSize = 12
		text.TextColor3 = COLOR_TEXT
		text.TextStrokeTransparency = 0.35
		text.TextTruncate = Enum.TextTruncate.AtEnd
		text.Text = ""
		text.Parent = gui
		label = text
	end

	local back = Instance.new("Frame")
	back.Name = "Back"
	back.BorderSizePixel = 0
	back.BackgroundColor3 = COLOR_BG
	back.BackgroundTransparency = 0.12
	back.Position = UDim2.fromOffset(0, labelHeight)
	back.Size = UDim2.fromOffset(width, height)
	back.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = back
	local stroke = Instance.new("UIStroke")
	stroke.Color = COLOR_EDGE
	stroke.Thickness = 1
	stroke.Transparency = 0.25
	stroke.Parent = back
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 1)
	padding.PaddingBottom = UDim.new(0, 1)
	padding.PaddingLeft = UDim.new(0, 1)
	padding.PaddingRight = UDim.new(0, 1)
	padding.Parent = back

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.BorderSizePixel = 0
	fill.BackgroundColor3 = COLOR_HIGH
	fill.Size = UDim2.fromScale(1, 1)
	fill.Parent = back
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(1, 0)
	fillCorner.Parent = fill

	return {
		gui = gui,
		fill = fill,
		label = label,
		lastScale = -1,
		lastVisible = nil,
		lastColor = nil,
		lastText = nil,
	}
end

local function setBar(bar: Bar, ratio: number, visible: boolean, text: string?)
	local clamped = math.clamp(ratio, 0, 1)
	if bar.lastScale ~= clamped then
		bar.lastScale = clamped
		bar.fill.Size = UDim2.fromScale(clamped, 1)
		local color = healthColor(clamped)
		if bar.lastColor ~= color then
			bar.lastColor = color
			bar.fill.BackgroundColor3 = color
		end
	end
	if bar.lastVisible ~= visible then
		bar.lastVisible = visible
		bar.gui.Enabled = visible
	end
	if text and bar.label and bar.lastText ~= text then
		bar.lastText = text
		bar.label.Text = text
	end
end

local function topPart(model: Model): BasePart?
	local part = model.PrimaryPart
	if part and part:IsA("BasePart") then
		return part
	end
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			return descendant
		end
	end
	return nil
end

-- ---------------------------------------------------------------------------
-- Players: small bar just below the title billboard (NametagOffset) above the head.
-- ---------------------------------------------------------------------------

local playerBars: { [Model]: Bar } = {}

local function playerBarFor(character: Model, head: BasePart): Bar
	local bar = playerBars[character]
	if bar and bar.gui.Parent == head then
		return bar
	end
	if bar then
		bar.gui:Destroy()
	end
	bar = createBar(head, 68, 7, Vector3.new(0, 2.02, 0), CONFIG.PlayerMaxDistance, false)
	playerBars[character] = bar
	return bar
end

local function updatePlayerBars()
	for character, bar in playerBars do
		if not character.Parent then
			bar.gui:Destroy()
			playerBars[character] = nil
		end
	end
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character then
			local head = character:FindFirstChild("Head")
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			if head and head:IsA("BasePart") and humanoid then
				local bar = playerBarFor(character, head)
				local ratio = humanoid.Health / math.max(1, humanoid.MaxHealth)
				setBar(bar, ratio, humanoid.Health > 0)
			end
		end
	end
end

-- ---------------------------------------------------------------------------
-- Monsters: name + bar above the model while alive.
-- ---------------------------------------------------------------------------

local monsterBars: { [Model]: Bar } = {}

local function monsterName(defId: string): string
	local key = "monster." .. defId
	local text = Locale.get(key)
	if text == key then
		return defId
	end
	return text
end

local function monsterBarFor(model: Model): Bar?
	local existing = monsterBars[model]
	if existing and existing.gui.Parent then
		return existing
	end
	local part = topPart(model)
	if not part then
		return nil
	end
	local box, size = model:GetBoundingBox()
	local top = box.Position.Y + size.Y * 0.5
	local offsetY = math.max(1.2, top - part.Position.Y + 0.7)
	local bar = createBar(part, 108, 9, Vector3.new(0, offsetY, 0), CONFIG.MonsterMaxDistance, true)
	monsterBars[model] = bar
	return bar
end

local function updateMonsterBars()
	for _, instance in CollectionService:GetTagged("Monster") do
		if instance:IsA("Model") and instance.Parent then
			local model = instance
			local health = model:GetAttribute("Health")
			local maxHealth = model:GetAttribute("MaxHealth")
			if typeof(health) == "number" and typeof(maxHealth) == "number" and maxHealth > 0 then
				local bar = monsterBarFor(model)
				if bar then
					local defId = model:GetAttribute("DefId")
					local name = if typeof(defId) == "string" then monsterName(defId) else ""
					local state = model:GetAttribute("State")
					local alive = health > 0 and state ~= "Dead"
					setBar(bar, health / maxHealth, alive, name)
				end
			end
		end
	end
	for model, bar in monsterBars do
		if not model.Parent or not CollectionService:HasTag(model, "Monster") then
			bar.gui:Destroy()
			monsterBars[model] = nil
		end
	end
end

-- ---------------------------------------------------------------------------
-- Resource nodes: shown when hovered with the cursor, close in front of the camera, or damaged.
-- ---------------------------------------------------------------------------

local nodeBars: { [Model]: Bar } = {}

local function nodeBarFor(model: Model): Bar?
	local existing = nodeBars[model]
	if existing and existing.gui.Parent then
		return existing
	end
	local part = topPart(model)
	if not part then
		return nil
	end
	-- At eye height in front of the trunk: above the leaves nobody would see it.
	local offsetY = model:GetPivot().Position.Y + CONFIG.NodeBarHeight - part.Position.Y
	local bar = createBar(part, 104, 9, Vector3.new(0, offsetY, 0), CONFIG.NodeMaxDistance, false)
	-- Pulled toward the camera instead of AlwaysOnTop, which did not draw in the Studio playtest.
	bar.gui.StudsOffset = Vector3.new(0, 0, CONFIG.NodeBarForward)
	nodeBars[model] = bar
	return bar
end

local function hoveredNode(): Model?
	local camera = workspace.CurrentCamera
	if not camera then
		return nil
	end
	local character = Players.LocalPlayer.Character
	-- A controller looks through the middle of the screen.
	local location = if PadInput.isActive()
		then camera.ViewportSize / 2
		else UserInputService:GetMouseLocation()
	local ray = camera:ViewportPointToRay(location.X, location.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = if character then { character } else {}
	local result = workspace:Raycast(ray.Origin, ray.Direction * CONFIG.NodeAimDistance, params)
	if not result then
		return nil
	end
	local current: Instance? = result.Instance
	while current do
		if CollectionService:HasTag(current, "ResourceNode") and current:IsA("Model") then
			return current
		end
		current = current.Parent
	end
	return nil
end

local function updateNodeBars()
	local camera = workspace.CurrentCamera
	local camLook = if camera then camera.CFrame.LookVector else Vector3.new(0, 0, -1)
	local flatLook = Vector3.new(camLook.X, 0, camLook.Z)
	flatLook = if flatLook.Magnitude > 0.05 then flatLook.Unit else Vector3.new(0, 0, -1)
	local character = Players.LocalPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local rootPart: BasePart? = if root and root:IsA("BasePart") then root else nil
	local hovered = hoveredNode()

	for _, instance in CollectionService:GetTagged("ResourceNode") do
		if instance:IsA("Model") and instance.Parent then
			local model = instance
			-- Health bars only for wood (trees) and stone (rock); other resource nodes stay
			-- the plain prompt-less/hit nodes they were before.
			local nodeType = model:GetAttribute("NodeType")
			if nodeType ~= "Tree" and nodeType ~= "PineTree" and nodeType ~= "Rock" then
				local old = nodeBars[model]
				if old then
					old.gui:Destroy()
					nodeBars[model] = nil
				end
				continue
			end
			local health = model:GetAttribute("Health")
			local maxHealth = model:GetAttribute("MaxHealth")
			if typeof(health) == "number" and typeof(maxHealth) == "number" and maxHealth > 0 then
				local depleted = model:GetAttribute("Depleted") == true
				local ratio = health / maxHealth
				local visible = false
				if not depleted and health > 0 then
					if health < maxHealth or hovered == model then
						visible = true
					elseif rootPart then
						local box = model:GetBoundingBox()
						local dx = box.Position.X - rootPart.Position.X
						local dz = box.Position.Z - rootPart.Position.Z
						local dy = box.Position.Y - rootPart.Position.Y
						local nearRange = CONFIG.NodeNearDistance
						if dx * dx + dz * dz <= nearRange * nearRange and math.abs(dy) <= 10 then
							local flat = Vector3.new(dx, 0, dz)
							if
								flat.Magnitude > 0.05
								and flat.Unit:Dot(flatLook) >= CONFIG.NodeNearDot
							then
								visible = true
							end
						end
					end
				end
				if visible then
					local bar = nodeBarFor(model)
					if bar then
						setBar(bar, ratio, true)
					end
				else
					local bar = nodeBars[model]
					if bar then
						setBar(bar, ratio, false)
					end
				end
			end
		end
	end
	for model, bar in nodeBars do
		if not model.Parent or not CollectionService:HasTag(model, "ResourceNode") then
			bar.gui:Destroy()
			nodeBars[model] = nil
		end
	end
end

function WorldHealthUI.Start()
	local accumulator = 0
	RunService.Heartbeat:Connect(function(dt: number)
		accumulator += dt
		if accumulator < UPDATE_INTERVAL then
			return
		end
		accumulator = 0
		local ok, err = pcall(function()
			updatePlayerBars()
			updateMonsterBars()
			updateNodeBars()
		end)
		if not ok then
			warn(`[WorldHealthUI] update failed: {err}`)
		end
	end)
end

return WorldHealthUI
