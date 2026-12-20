--!strict
-- BuildController: client side of building (GDD Bab 9.3, 19.3.10; Phase 3 P3.5 Advanced
-- Building). Build mode shows a ghost of the selected piece at the grid slot under the cursor
-- (green = the client thinks it fits, red = it does not) and sends PlacePieceRequest /
-- DemolishPiece on click. The ghost is only a hint: it uses the same BuildingConfig.Snap /
-- CheckRules as the server, but the server alone decides (ownership, radius, ground, overlap,
-- materials), so a green ghost can still be refused and the reason comes back in BuildResult.
--
-- Multi-storey: the floor layer comes from whatever walking surface the cursor ray hits
-- (Foundation = layer 0, Floor = its own Layer attribute, ground = layer 0). Q / E rotate
-- directional pieces (Stairs, Ramp, Turret) by quarter turns; the chosen direction and the
-- aimed floor layer travel with the request.

local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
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
local MAX_SKIPS = 10 -- walls / roofs / fixtures the cursor ray may pass through to reach a floor
local WALKABLE_TYPES: { [string]: boolean } = { Foundation = true, Floor = true }

local config = GameConfig.Building

local GREEN = Color3.fromRGB(90, 200, 120)
local RED = Color3.fromRGB(220, 80, 80)

local active = false
local selected: string = "Foundation"
local demolishMode = false
local dir = 0 -- quarter-turn direction of directional pieces (0 = +Z, 1 = +X, 2 = -Z, 3 = -X)

local occupied: { [string]: Model } = {} -- grid key -> piece model (only what has streamed in)
local keyOf: { [Instance]: string } = {}
local ghost: Part? = nil
local highlight: Highlight? = nil
local renderConnection: RBXScriptConnection? = nil
local aimPosition: Vector3? = nil
local aimFloorLayer = 0
local aimPieceId: string? = nil
local hasPreview = false
local previewValid = false
local previewReason: string? = nil

local placeRemote: RemoteEvent? = nil
local demolishRemote: RemoteEvent? = nil

local BuildController = {}

-- Fires () when build mode, the selected piece, the rotation or the demolish toggle changes.
BuildController.Changed = Signal.new()
-- Fires (payload: BuildResultPayload) for every server answer to a place / demolish / door / ammo action.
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

function BuildController.GetDir(): number
	return dir
end

function BuildController.GetAimLayer(): number
	return aimFloorLayer
end

function BuildController.HasPreview(): boolean
	return active and not demolishMode and hasPreview
end

function BuildController.IsPreviewValid(): boolean
	return previewValid
end

-- Reason code of the last ghost preview (build.err.<Code>), nil when the ghost is green or no
-- preview is being shown. Presentation only: the server still answers every request.
function BuildController.GetPreviewReason(): string?
	return previewReason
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

local function numberAttr(instance: Instance?, name: string): number?
	if not instance then
		return nil
	end
	local value = instance:GetAttribute(name)
	return if typeof(value) == "number" then value else nil
end

local function stringAttr(instance: Instance?, name: string): string?
	if not instance then
		return nil
	end
	local value = instance:GetAttribute(name)
	return if typeof(value) == "string" then value else nil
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
	part.Name = "RAXBuildGhost"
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
	light.Name = "RAXDemolishTarget"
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
	hasPreview = false
	previewReason = nil
end

-- Ray from the cursor into the world. While placing, everything that is not a walking surface
-- (walls, doors, roofs, stairs, fixtures) is skipped so the cursor reaches the floor behind them;
-- while demolishing, any piece can be the target.
local aimParams = RaycastParams.new() -- reused every frame (no per-frame allocation)
aimParams.FilterType = Enum.RaycastFilterType.Exclude
local aimExclude: { Instance } = {}

local function castAim(): RaycastResult?
	local camera = workspace.CurrentCamera
	if not camera then
		return nil
	end
	local location = UserInputService:GetMouseLocation()
	local inset = GuiService:GetGuiInset()
	local ray = camera:ViewportPointToRay(location.X - inset.X, location.Y - inset.Y)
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
		if demolishMode or model == nil then
			return result
		end
		local pieceType = stringAttr(model, "PieceType")
		if pieceType and WALKABLE_TYPES[pieceType] then
			return result
		end
		table.insert(exclude, model)
		params.FilterDescendantsInstances = exclude
	end
	return nil
end

local function surfaceOfKey(key: string): number?
	return numberAttr(occupied[key], "SurfaceY")
end

local function floorSurfaceAt(layer: number, gx: number, gz: number): number?
	if layer == 0 then
		return surfaceOfKey(BuildingConfig.FoundationKey(gx, gz))
	end
	return surfaceOfKey(BuildingConfig.FloorKey(layer, gx, gz))
end

-- Occupancy view of the streamed-in models for BuildingConfig.CheckRules.
local function occupancyQuery(): BuildingConfig.Query
	return {
		Foundation = function(gx: number, gz: number): boolean
			return occupied[BuildingConfig.FoundationKey(gx, gz)] ~= nil
		end,
		Floor = function(layer: number, gx: number, gz: number): boolean
			return occupied[BuildingConfig.FloorKey(layer, gx, gz)] ~= nil
		end,
		Edge = function(layer: number, gx: number, gz: number, axis: "X" | "Z"): boolean
			return occupied[BuildingConfig.EdgeKey(layer, gx, gz, axis)] ~= nil
		end,
		Roof = function(layer: number, gx: number, gz: number): boolean
			return occupied[BuildingConfig.RoofKey(layer, gx, gz)] ~= nil
		end,
		Fixture = function(layer: number, gx: number, gz: number): string?
			return stringAttr(occupied[BuildingConfig.FixtureKey(layer, gx, gz)], "PieceType")
		end,
		FixtureDir = function(layer: number, gx: number, gz: number): number?
			return numberAttr(occupied[BuildingConfig.FixtureKey(layer, gx, gz)], "Dir")
		end,
	}
end

local function lookDirection(): number
	local camera = workspace.CurrentCamera
	local look = if camera then camera.CFrame.LookVector else Vector3.new(0, 0, -1)
	return BuildingConfig.DirFromLook(look.X, look.Z)
end

-- Where the ghost goes, whether the client expects the server to accept it, and why not.
local function previewFor(
	def: BuildingConfig.PieceDef,
	aimPos: Vector3,
	floorLayer: number
): (CFrame, Vector3, boolean, string?, number)
	local slot = BuildingConfig.Snap(def, aimPos, floorLayer, dir)
	local key = BuildingConfig.Key(def, slot)
	local cx, cz = BuildingConfig.CenterXZ(slot)
	local valid = true
	local reason: string? = nil
	local function fail(code: string?)
		if valid then
			valid = false
			reason = code
		end
	end

	-- Placement estimates the server will confirm: base, permission, radius, reach, slot, support.
	local base = BaseController.GetBase()
	if not base then
		fail("NoBase")
	elseif base.myLevel ~= "Owner" and base.myLevel ~= "Builder" then
		fail("NoPermission")
	elseif Vector3.new(base.position.X - cx, 0, base.position.Z - cz).Magnitude > base.radius then
		fail("OutsideBase")
	end
	if occupied[key] ~= nil then
		fail("Occupied")
	end

	local levelY: number
	if def.KeyKind == "Foundation" then
		-- Foundations only sit on the ground layer (the server probes the dry ground itself); an
		-- occupied cell is already refused above, so the aim point is ground.
		levelY = aimPos.Y + config.FoundationRise
	else
		local found: number? = nil
		if def.Slot == "Edge" then
			for _, cell in BuildingConfig.CellsOfEdge(slot) do
				local surface = floorSurfaceAt(slot.Layer, cell.Gx, cell.Gz)
				if surface and (found == nil or surface > found) then
					found = surface
				end
			end
		else
			local foundationSurface = surfaceOfKey(BuildingConfig.FoundationKey(slot.Gx, slot.Gz))
			if foundationSurface then
				found = foundationSurface + slot.Layer * BuildingConfig.StoryHeight
			end
		end
		levelY = found or aimPos.Y
	end

	local character = Players.LocalPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if root and root:IsA("BasePart") then
		if
			Vector3.new(root.Position.X - cx, 0, root.Position.Z - cz).Magnitude
				> config.BuildReach
			or math.abs(root.Position.Y - levelY) > config.MaxVerticalReach
		then
			fail("TooFar")
		end
	end

	local allowed, ruleReason = BuildingConfig.CheckRules(def, slot, occupancyQuery())
	if not allowed then
		fail(ruleReason or "Unknown")
	end
	if not BuildController.CanAfford(def.Id) then
		fail("MissingMaterials")
	end

	local frame, size = BuildingConfig.GhostShape(def, slot, levelY, cx, cz)
	return frame, size, valid, reason, levelY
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
		hasPreview = false
		previewReason = nil
		local model = pieceModelOf(result.Instance)
		local light = ensureHighlight()
		if model then
			light.Adornee = model
			aimPieceId = stringAttr(model, "PieceId")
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
	local hitModel = pieceModelOf(result.Instance)
	local floorLayer = 0
	if hitModel then
		local layer = numberAttr(hitModel, "Layer")
		if layer then
			floorLayer = math.floor(layer)
		end
	end
	local frame, size, valid, reason, _levelY = previewFor(def, result.Position, floorLayer)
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
	aimFloorLayer = floorLayer
	hasPreview = true
	previewValid = valid
	previewReason = reason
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
	if on then
		local def = BuildingConfig.Get(selected)
		if def and def.Directional then
			dir = lookDirection()
		end
	end
	setRendering(on)
	BuildController.Changed:Fire()
end

function BuildController.Toggle()
	BuildController.SetActive(not active)
end

function BuildController.Select(pieceType: string)
	local def = BuildingConfig.Get(pieceType)
	if def == nil then
		return
	end
	selected = pieceType
	demolishMode = false
	if def.Directional then
		dir = lookDirection()
	end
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

-- Quarter-turn the selected piece (Q = -1, E = +1). Only directional pieces react.
function BuildController.Rotate(step: number)
	if not active or demolishMode then
		return
	end
	local def = BuildingConfig.Get(selected)
	if not def or not def.Directional then
		return
	end
	dir = ((dir + math.floor(step)) % 4 + 4) % 4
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
		placeRemote:FireServer(selected, position, aimFloorLayer, dir)
	end
end

-- Text for a BuildResult. Empty for a successful placement (the new piece is the feedback).
function BuildController.DescribeResult(payload: Types.BuildResultPayload): string
	if payload.ok then
		if payload.action == "Demolish" then
			return Locale.get("build.demolished")
		elseif payload.action == "LoadAmmo" then
			return Locale.get("build.ammoLoaded")
		end
		return ""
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
		elseif input.KeyCode == Enum.KeyCode.Q then
			BuildController.Rotate(-1)
		elseif input.KeyCode == Enum.KeyCode.E then
			BuildController.Rotate(1)
		end
	end)
end

-- A new session wipes every structure: leave build mode and forget what was streamed in.
function BuildController.Clear()
	BuildController.SetActive(false)
	demolishMode = false
	table.clear(occupied)
	table.clear(keyOf)
	hasPreview = false
	previewReason = nil
end

return BuildController
