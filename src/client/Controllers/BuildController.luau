--!strict
-- BuildController: client side of building (GDD Bab 9.3, 19.3.10). Build mode shows a ghost of the
-- selected piece at the grid slot under the cursor (green = the client thinks it fits, red = it
-- does not) and sends PlacePieceRequest / DemolishPiece on click. The ghost is only a hint: it
-- uses the same BuildingConfig.Snap as the server, but the server alone decides (ownership,
-- radius, ground, overlap, materials), so a green ghost can still be refused and the reason
-- comes back in BuildResult.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local ClassController = require(script.Parent.ClassController)
local BaseController = require(script.Parent.BaseController)
local InventoryController = require(script.Parent.InventoryController)

local TAG = "BuildingPiece"
local AIM_DISTANCE = 140 -- studs the cursor ray reaches
local MAX_SKIPS = 6 -- walls / roofs the cursor ray may pass through to reach the floor

local config = GameConfig.Building
local GRID = config.GridSize

local GREEN = Color3.fromRGB(90, 200, 120)
local RED = Color3.fromRGB(220, 80, 80)

local active = false
local selected: string = "Foundation"
local demolishMode = false

local occupied: { [string]: Model } = {} -- grid key -> piece model (only what has streamed in)
local keyOf: { [Instance]: string } = {}
local ghost: Part? = nil
local highlight: Highlight? = nil
local renderConnection: RBXScriptConnection? = nil
local aimPosition: Vector3? = nil
local aimPieceId: string? = nil

local placeRemote: RemoteEvent? = nil
local demolishRemote: RemoteEvent? = nil

local BuildController = {}

-- Fires () when build mode, the selected piece or the demolish toggle changes.
BuildController.Changed = Signal.new()
-- Fires (payload: BuildResultPayload) for every server answer to a place / demolish / door action.
BuildController.Result = Signal.new()
-- Fires (payload: PieceStatePayload) when a piece of the group's base is destroyed or hit.
BuildController.PieceState = Signal.new()

function BuildController.IsActive(): boolean
	return active
end

function BuildController.GetSelected(): string
	return selected
end

function BuildController.IsDemolish(): boolean
	return demolishMode
end

-- How many of an item the local bag holds (display only).
function BuildController.CountItem(itemId: string): number
	local state = InventoryController.GetState()
	local total = 0
	for _, stack in state.slots do
		if type(stack) == "table" and stack.id == itemId then
			total += stack.qty
		end
	end
	for _, stack in state.hotbar do
		if type(stack) == "table" and stack.id == itemId then
			total += stack.qty
		end
	end
	return total
end

function BuildController.CanAfford(pieceType: string): boolean
	local def = BuildingConfig.Get(pieceType)
	if not def then
		return false
	end
	for itemId, qty in ClassController.Cost(def.Cost, "BuildCostReduction") do
		if BuildController.CountItem(itemId) < qty then
			return false
		end
	end
	return true
end

local function track(instance: Instance)
	if not instance:IsA("Model") then
		return
	end
	local key = instance:GetAttribute("GridKey")
	if typeof(key) == "string" then
		occupied[key] = instance
		keyOf[instance] = key
	end
end

local function untrack(instance: Instance)
	local key = keyOf[instance]
	if key then
		if occupied[key] == instance then
			occupied[key] = nil
		end
		keyOf[instance] = nil
	end
end

local function pieceModelOf(instance: Instance): Model?
	local model = instance:FindFirstAncestorOfClass("Model")
	if model and CollectionService:HasTag(model, TAG) then
		return model
	end
	return nil
end

local function ensureGhost(): Part
	local existing = ghost
	if existing and existing.Parent then
		return existing
	end
	local part = Instance.new("Part")
	part.Name = "NightfallBuildGhost"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.ForceField
	part.Transparency = 0.35
	part.Parent = workspace.CurrentCamera
	ghost = part
	return part
end

local function ensureHighlight(): Highlight
	local existing = highlight
	if existing and existing.Parent then
		return existing
	end
	local light = Instance.new("Highlight")
	light.Name = "NightfallDemolishTarget"
	light.FillColor = RED
	light.OutlineColor = RED
	light.FillTransparency = 0.5
	light.Parent = workspace.CurrentCamera
	highlight = light
	return light
end

local function hideVisuals()
	if ghost then
		ghost.Parent = nil
	end
	if highlight then
		highlight.Adornee = nil
	end
	aimPosition = nil
	aimPieceId = nil
end

-- Ray from the cursor into the world. While placing, walls, doors and roofs are skipped so the
-- cursor reaches the floor behind them; while demolishing, any piece can be the target.
local aimParams = RaycastParams.new() -- reused every frame (no per-frame allocation)
aimParams.FilterType = Enum.RaycastFilterType.Exclude
local aimExclude: { Instance } = {}

local function castAim(): RaycastResult?
	local camera = workspace.CurrentCamera
	if not camera then
		return nil
	end
	local location = UserInputService:GetMouseLocation()
	local ray = camera:ViewportPointToRay(location.X, location.Y)
	local exclude = aimExclude
	table.clear(exclude)
	local character = Players.LocalPlayer.Character
	if character then
		table.insert(exclude, character)
	end
	if ghost then
		table.insert(exclude, ghost)
	end
	local params = aimParams
	params.FilterDescendantsInstances = exclude
	for _ = 1, MAX_SKIPS do
		local result = workspace:Raycast(ray.Origin, ray.Direction * AIM_DISTANCE, params)
		if not result then
			return nil
		end
		local model = pieceModelOf(result.Instance)
		if demolishMode or model == nil or model:GetAttribute("PieceType") == "Foundation" then
			return result
		end
		table.insert(exclude, model)
		params.FilterDescendantsInstances = exclude
	end
	return nil
end

local function surfaceOf(key: string): number?
	local model = occupied[key]
	local surface = if model then model:GetAttribute("SurfaceY") else nil
	return if typeof(surface) == "number" then surface else nil
end

-- Where the ghost goes and whether the client expects the server to accept it.
local function previewFor(
	def: BuildingConfig.PieceDef,
	slot: BuildingConfig.Slot,
	hitY: number
): (CFrame, Vector3, boolean)
	local cx, cz = BuildingConfig.CenterXZ(slot)
	local valid = true

	-- Placement estimates the server will confirm: base, permission, radius, reach, slot, support.
	local base = BaseController.GetBase()
	local root = Players.LocalPlayer.Character
		and Players.LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
	if not base or (base.myLevel ~= "Owner" and base.myLevel ~= "Builder") then
		valid = false
	elseif Vector3.new(base.position.X - cx, 0, base.position.Z - cz).Magnitude > base.radius then
		valid = false
	end
	if root and root:IsA("BasePart") then
		if
			Vector3.new(root.Position.X - cx, 0, root.Position.Z - cz).Magnitude > config.BuildReach
		then
			valid = false
		end
	end
	if occupied[BuildingConfig.Key(def, slot)] then
		valid = false
	end
	if not BuildController.CanAfford(def.Id) then
		valid = false
	end

	if def.Id == "Foundation" then
		local top = hitY + config.FoundationRise
		return CFrame.new(cx, top - config.FoundationThickness / 2, cz),
			Vector3.new(GRID, config.FoundationThickness, GRID),
			valid
	elseif def.Id == "Roof" then
		local floor = surfaceOf(BuildingConfig.FoundationKey(slot.Gx, slot.Gz))
		local hasWall = false
		for _, edge in BuildingConfig.EdgesOfCell(slot.Gx, slot.Gz) do
			if occupied[BuildingConfig.EdgeKey(edge.Gx, edge.Gz, edge.Axis)] then
				hasWall = true
			end
		end
		if floor == nil or not hasWall then
			valid = false
		end
		local underside = (floor or hitY) + config.WallHeight
		return CFrame.new(cx, underside + config.RoofThickness / 2, cz),
			Vector3.new(GRID, config.RoofThickness, GRID),
			valid
	end

	-- Wall / Door: stands on the higher of the foundations beside the edge.
	local floor: number? = nil
	for _, cell in BuildingConfig.CellsOfEdge(slot) do
		local surface = surfaceOf(BuildingConfig.FoundationKey(cell.Gx, cell.Gz))
		if surface and (floor == nil or surface > floor) then
			floor = surface
		end
	end
	if floor == nil then
		valid = false
	end
	local baseY = floor or hitY
	local frame = CFrame.new(cx, baseY + config.WallHeight / 2, cz)
		* (if slot.Axis == "Z" then CFrame.Angles(0, math.pi / 2, 0) else CFrame.new())
	return frame, Vector3.new(GRID, config.WallHeight, config.WallThickness), valid
end

local function update()
	local result = castAim()
	if not result then
		hideVisuals()
		return
	end

	if demolishMode then
		if ghost then
			ghost.Parent = nil
		end
		aimPosition = nil
		local model = pieceModelOf(result.Instance)
		local light = ensureHighlight()
		if model then
			light.Adornee = model
			local id = model:GetAttribute("PieceId")
			aimPieceId = if typeof(id) == "string" then id else nil
		else
			light.Adornee = nil
			aimPieceId = nil
		end
		return
	end

	if highlight then
		highlight.Adornee = nil
	end
	aimPieceId = nil
	local def = BuildingConfig.Get(selected)
	if not def then
		return
	end
	local slot = BuildingConfig.Snap(def, result.Position)
	local frame, size, valid = previewFor(def, slot, result.Position.Y)
	local part = ensureGhost()
	local camera = workspace.CurrentCamera
	if part.Parent ~= camera then
		part.Parent = camera
	end
	if part.Size ~= size then
		part.Size = size
	end
	if part.CFrame ~= frame then
		part.CFrame = frame
	end
	local color = if valid then GREEN else RED
	if part.Color ~= color then
		part.Color = color
	end
	aimPosition = result.Position
end

local function setRendering(on: boolean)
	if on and not renderConnection then
		renderConnection = RunService.RenderStepped:Connect(update)
	elseif not on then
		local connection = renderConnection
		if connection then
			connection:Disconnect()
			renderConnection = nil
		end
		hideVisuals()
	end
end

function BuildController.SetActive(on: boolean)
	if active == on then
		return
	end
	active = on
	setRendering(on)
	BuildController.Changed:Fire()
end

function BuildController.Toggle()
	BuildController.SetActive(not active)
end

function BuildController.Select(pieceType: string)
	if BuildingConfig.Get(pieceType) == nil then
		return
	end
	selected = pieceType
	demolishMode = false
	hideVisuals()
	BuildController.Changed:Fire()
end

function BuildController.SetDemolish(on: boolean)
	if demolishMode == on then
		return
	end
	demolishMode = on
	hideVisuals()
	BuildController.Changed:Fire()
end

-- Click / tap: place the selected piece at the aimed slot, or demolish the aimed piece.
function BuildController.Confirm()
	if not active then
		return
	end
	if demolishMode then
		local pieceId = aimPieceId
		if pieceId and demolishRemote then
			demolishRemote:FireServer(pieceId)
		end
		return
	end
	local position = aimPosition
	if position and placeRemote then
		placeRemote:FireServer(selected, position)
	end
end

-- Text for a BuildResult. Empty for a successful placement (the new piece is the feedback).
function BuildController.DescribeResult(payload: Types.BuildResultPayload): string
	if payload.ok then
		return if payload.action == "Demolish" then Locale.get("build.demolished") else ""
	end
	local key = "build.err." .. (payload.reason or "Unknown")
	local text = Locale.get(key)
	if text == key then
		text = Locale.get("build.err.Unknown")
	end
	return text
end

-- Text for a PieceStateChanged, or nil when there is nothing to say (Demolished is covered by the
-- BuildResult of the player who demolished).
function BuildController.DescribePieceState(payload: Types.PieceStatePayload): string?
	local name = Locale.get("piece." .. payload.pieceType)
	if payload.event == "Damaged" then
		return Locale.format("build.damaged", name)
	elseif payload.event == "Destroyed" then
		local key = if payload.reason == "Collapsed" then "build.collapsed" else "build.destroyed"
		return Locale.format(key, name)
	end
	return nil
end

function BuildController.Start()
	placeRemote = Remotes.get("PlacePieceRequest")
	demolishRemote = Remotes.get("DemolishPiece")

	Remotes.get("BuildResult").OnClientEvent:Connect(function(payload: Types.BuildResultPayload)
		BuildController.Result:Fire(payload)
	end)
	Remotes.get("PieceStateChanged").OnClientEvent
		:Connect(function(payload: Types.PieceStatePayload)
			BuildController.PieceState:Fire(payload)
		end)

	for _, instance in CollectionService:GetTagged(TAG) do
		track(instance)
	end
	CollectionService:GetInstanceAddedSignal(TAG):Connect(track)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(untrack)

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed or not active then
			return
		end
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
		then
			BuildController.Confirm()
		end
	end)
end

-- A new session wipes every structure: leave build mode and forget what was streamed in.
function BuildController.Clear()
	BuildController.SetActive(false)
	demolishMode = false
	table.clear(occupied)
	table.clear(keyOf)
end

return BuildController
