--!strict
-- ChestService: loot chests spread over the island (LootConfig). SessionService spawns them at session
-- start and clears them at the wipe. Opening one is a server ProximityPrompt; its content is rolled at that
-- moment and drops as a normal loot bag, so pickup rules stay in LootService.
-- Model: ServerStorage.PropModels.LootChest ("Base" + "Lid", tools/PropMeshBuilder), else plain parts.
-- Chests live under Workspace/Runtime/Chests, tagged `LootChest`, attributes ChestKind, Opened, IslandId.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local LootConfig = require(ReplicatedStorage.Shared.LootConfig)
local LootMath = require(ReplicatedStorage.Shared.LootMath)
local Types = require(ReplicatedStorage.Shared.Types)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local PromptAnchor = require(ServerScriptService.Systems.PromptAnchor)
local ActionAnim = require(ServerScriptService.Systems.ActionAnim)
local GroundProbe = require(ServerScriptService.Systems.GroundProbe)
local GroupService = require(ServerScriptService.Services.GroupService)
local LootService = require(ServerScriptService.Services.LootService)
local PhaseService = require(ServerScriptService.Services.PhaseService)

local CONFIG = GameConfig.Chests
local LID_HINGE = CFrame.new(0, 1.25, 0.95) -- back edge of the chest, in model space
local LID_OPEN = CFrame.Angles(math.rad(105), 0, 0)
local METAL_COLOR = Color3.fromRGB(84, 90, 100)

type Chest = {
	model: Model,
	kind: LootConfig.ChestKind,
	frame: CFrame,
	prompt: ProximityPrompt,
	opened: boolean,
}

local chests: { Chest } = {}
local rng = Random.new()

local ChestService = {}

local function roll(): number
	return rng:NextNumber()
end

local function getFolder(): Folder
	local runtime = workspace:FindFirstChild("Runtime") :: Instance
	local folder = runtime:FindFirstChild("Chests")
	if not folder then
		local created = Instance.new("Folder")
		created.Name = "Chests"
		created.Parent = runtime
		return created
	end
	return folder :: Folder
end

local function plainPart(parent: Instance, size: Vector3, y: number, color: Color3)
	local part = Instance.new("Part")
	part.Size = size
	part.Color = color
	part.Material = Enum.Material.Wood
	part.CFrame = CFrame.new(0, y, 0)
	part.Parent = parent
end

local function buildModel(): Model
	local folder = ServerStorage:FindFirstChild("PropModels")
	local template = folder and folder:FindFirstChild("LootChest")
	local model: Model
	if template and template:IsA("Model") and template:FindFirstChild("Lid") then
		model = template:Clone()
	else
		model = Instance.new("Model")
		for name, spec in
			{
				Base = { size = Vector3.new(3.2, 1.2, 2), y = 0.6 },
				Lid = { size = Vector3.new(3.3, 0.7, 2.1), y = 1.6 },
			}
		do
			local piece = Instance.new("Model")
			piece.Name = name
			plainPart(piece, spec.size, spec.y, Color3.fromRGB(143, 98, 58))
			piece.WorldPivot = CFrame.identity
			piece.Parent = model
		end
		model.WorldPivot = CFrame.identity
	end
	model.Name = "LootChest"
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
			descendant.CanQuery = false
			descendant.CanTouch = false
		end
	end
	-- One simple box blocks players; the detailed parts stay out of physics.
	local solid = Instance.new("Part")
	solid.Name = "Solid"
	solid.Size = Vector3.new(3.3, 1.9, 2)
	solid.CFrame = CFrame.new(0, 0.95, 0)
	solid.Transparency = 1
	solid.Color = METAL_COLOR
	solid.Anchored = true
	solid.Parent = model
	return model
end

local function setLid(chest: Chest, open: boolean)
	local lid = chest.model:FindFirstChild("Lid")
	if lid and lid:IsA("Model") then
		local swing = if open then LID_HINGE * LID_OPEN * LID_HINGE:Inverse() else CFrame.identity
		lid:PivotTo(chest.frame * swing)
	end
	chest.opened = open
	chest.prompt.Enabled = not open
	chest.model:SetAttribute("Opened", open)
end

local function openChest(player: Player, chest: Chest)
	if chest.opened or chest.model.Parent == nil or GroupService.GetGroupOf(player) == nil then
		return
	end
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if
		not humanoid
		or humanoid.Health <= 0
		or not root
		or not root:IsA("BasePart")
		or (root.Position - chest.frame.Position).Magnitude > CONFIG.MaxOpenDistance
	then
		return
	end
	setLid(chest, true)
	ActionAnim.Player(player, "Loot")
	local items: { Types.ItemStack } = {}
	for _, rolled in LootMath.Roll(chest.kind.Drops, roll) do
		local def = ItemConfig.Get(rolled.id)
		if def then
			local max = def.MaxDurability
			table.insert(items, {
				id = rolled.id,
				qty = rolled.qty,
				durability = if max
					then LootMath.FoundDurability(max, LootConfig.FoundDurabilityLow, roll())
					else nil,
			})
		end
	end
	local front = chest.frame * Vector3.new(0, 0, -2.6)
	local ground = GroundProbe.Cast(front.X, front.Z)
	LootService.Drop(if ground then ground.Position else front, items)
end

local function flatDistance(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

local function findSpot(zone: WorldConfig.Zone): CFrame?
	for _ = 1, CONFIG.Attempts do
		local angle = rng:NextNumber(0, math.pi * 2)
		local inner = ((zone.Inner or 0) / zone.Radius) ^ 2
		local radius = zone.Radius * 0.95 * math.sqrt(rng:NextNumber(inner, 1))
		local x = zone.Center.X + math.cos(angle) * radius
		local z = zone.Center.Y + math.sin(angle) * radius
		local ground = GroundProbe.Cast(x, z)
		local here = WorldConfig.ZoneAt(x, z)
		if
			ground
			and ground.Instance == workspace.Terrain
			and ground.Material ~= Enum.Material.Water
			and ground.Normal.Y >= CONFIG.MaxSlope
			and ground.Position.Y > WorldConfig.SeaLevel + 1
			and not (here and here.Safe)
		then
			local position = ground.Position
			local free = true
			for _, chest in chests do
				if flatDistance(chest.frame.Position, position) < CONFIG.MinSpacing then
					free = false
				end
			end
			for _, node in CollectionService:GetTagged("ResourceNode") do
				if
					node:IsA("Model")
					and node.Parent
					and flatDistance(node:GetPivot().Position, position) < 7
				then
					free = false
				end
			end
			if free then
				-- Lie flat on the slope, turned at random.
				local up = ground.Normal
				local side = up:Cross(Vector3.new(math.cos(angle * 7), 0, math.sin(angle * 7))).Unit
				return CFrame.fromMatrix(position, side, up)
			end
		end
	end
	return nil
end

local function place(kind: LootConfig.ChestKind, frame: CFrame)
	local model = buildModel()
	model:SetAttribute("ChestKind", kind.Id)
	model:SetAttribute("IslandId", WorldConfig.IslandId)
	model:PivotTo(frame)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ObjectText = Locale.get("chest.name")
	prompt.ActionText = Locale.get("chest.open")
	prompt.HoldDuration = CONFIG.OpenSeconds
	prompt.MaxActivationDistance = CONFIG.PromptDistance
	prompt.RequiresLineOfSight = false
	PromptAnchor.Above(prompt, model, model:FindFirstChild("Solid") :: BasePart)
	local chest: Chest =
		{ model = model, kind = kind, frame = frame, prompt = prompt, opened = false }
	table.insert(chests, chest)
	setLid(chest, false)
	prompt.Triggered:Connect(function(player: Player)
		openChest(player, chest)
	end)
	CollectionService:AddTag(model, "LootChest")
	model.Parent = getFolder()
end

-- Places every chest of LootConfig.ZoneChests (after ResourceService.SpawnNodes, so none hides in a tree).
function ChestService.Spawn()
	ChestService.Reset()
	for _, zone in WorldConfig.Zones do
		local counts = LootConfig.ZoneChests[zone.Kind]
		if counts then
			for kindId, count in counts do
				for _ = 1, count do
					local frame = findSpot(zone)
					if frame then
						place(LootConfig.Kinds[kindId], frame)
					end
				end
			end
		end
	end
	print(`[RAX] {#chests} loot chests placed`)
end

function ChestService.Start()
	PhaseService.PhaseChanged:Connect(function(phase: Types.PhaseState)
		if phase.name == "Day" and CONFIG.RefillOnDay then
			for _, chest in chests do
				if chest.opened then
					setLid(chest, false)
				end
			end
		end
	end)
end

function ChestService.Reset()
	for _, chest in chests do
		chest.model:Destroy()
	end
	table.clear(chests)
end

return ChestService
