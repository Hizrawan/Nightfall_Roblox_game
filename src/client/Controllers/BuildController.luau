--!strict
-- BuildController: client side of building. The player picks ONE piece and points; the ghost jumps by itself to the
-- nearest spot where that piece fits (blue), so nobody has to learn the grid. A click places it, holding the button
-- keeps placing while the pointer moves. Red = nothing fits here, with the reason in BuildUI.
--
-- How the spot is chosen (update): every slot of the piece around the pointer is scored by its distance to the point
-- the pointer hits, then the first one that passes the same rules as the server (BuildingConfig) wins. The one Floor
-- tile ("Foundation") covers two pieces: a foundation on open ground, an upper floor inside a house.
-- The ghost is only a hint: the server decides every request again and answers with BuildResult.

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
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local ClassController = require(script.Parent.ClassController)
local BaseController = require(script.Parent.BaseController)
local InventoryController = require(script.Parent.InventoryController)
local PadInput = require(script.Parent.PadInput)
local UIKit = require(script.Parent.UIKit)
local WorldSound = require(script.Parent.WorldSound)

local TAG = "BuildingPiece"
local AIM_DISTANCE = 300 -- studs the pointer ray reaches
local RETHINK = 0.05 -- seconds between two searches for the best spot; the ghost glides in between
local CELLS = 2 -- cells searched on each side of the pointer
local MAX_TESTED = 24 -- best candidates checked against the rules
local WALL_AHEAD = 1.2 -- studs of advantage for the wall in front of the player over the one behind
local STICKY = 0.4 -- studs of advantage for the current spot, so the ghost does not flicker
local GROUND_MEMORY = 1 -- seconds a ground check stays valid
local PENDING = 0.7 -- seconds a spot counts as taken after a click, until the server answers
local POP = 0.26 -- seconds a new piece takes to pop up
local FRESH = 3 -- a piece older than this just streamed in: no effect

local config = GameConfig.Building

local GRID = config.GridSize
local STORY = config.WallHeight

local BLUE = Color3.fromRGB(80, 170, 255)
local RED = Color3.fromRGB(220, 80, 80)

type Target = {
	def: BuildingConfig.PieceDef,
	slot: BuildingConfig.Slot,
	key: string,
	levelY: number,
	valid: boolean,
	reason: string?,
}

local active = false
local selected: string = "Foundation"
local demolishMode = false
local turn = 0 -- quarter turns the player added; directional pieces otherwise face where the camera looks

local occupied: { [string]: Model } = {} -- grid key -> piece model (only what has streamed in)
local keyOf: { [Instance]: string } = {}
local ghost: Model? = nil
local ghostId: string? = nil
local ghostLight: Highlight? = nil
local ghostGoal: CFrame? = nil
local highlight: Highlight? = nil
local renderConnection: RBXScriptConnection? = nil
local thinkClock = 0
local target: Target? = nil
local aimPieceId: string? = nil
local previewReason: string? = nil
local pendingKeys: { [string]: number } = {} -- grid key -> os.clock() when it stops counting as taken
local ground: { [string]: { surface: number?, reason: string?, at: number } } = {}
local holding = false
local nextRepeat = 0
local repeating = false -- the held button already placed one: do not jump to spots beside the pointer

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

function BuildController.HasPreview(): boolean
	return active and not demolishMode and target ~= nil
end

function BuildController.IsPreviewValid(): boolean
	return target ~= nil and target.valid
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

-- What is missing for one piece: { itemId = quantity }, empty when it can be paid.
function BuildController.Missing(pieceType: string): { [string]: number }
	local missing: { [string]: number } = {}
	local def = BuildingConfig.Get(pieceType)
	if def then
		for itemId, qty in ClassController.Cost(def.Cost, "BuildCostReduction") do
			local have = BuildController.CountItem(itemId)
			if have < qty then
				missing[itemId] = qty - have
			end
		end
	end
	return missing
end

function BuildController.CanAfford(pieceType: string): boolean
	local def = BuildingConfig.Get(pieceType)
	if not def then
		return false
	end
	return next(BuildController.Missing(pieceType)) == nil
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

-- A fresh piece springs up from the ground with dust and a knock; everybody near it sees it.
local function popUp(piece: Model)
	local camera = workspace.CurrentCamera
	if not piece.Parent or not camera then
		return
	end
	local pivot = piece:GetPivot()
	if (pivot.Position - camera.CFrame.Position).Magnitude > 160 then
		return
	end
	local stone = piece:GetAttribute("PieceType") == "Foundation"
	WorldSound.Play(
		GameConfig.Resources.Sounds.Chop,
		pivot.Position,
		0.7,
		(if stone then 0.8 else 1.25) + math.random() * 0.12
	)

	local double = Instance.new("Model")
	double.Name = "RAXBuildPop"
	double.WorldPivot = pivot
	local hidden: { BasePart } = {}
	for _, part in piece:GetDescendants() do
		if part:IsA("BasePart") and part.Transparency < 1 then
			local twin = part:Clone()
			twin.Anchored = true
			twin.CanCollide = false
			twin.CanQuery = false
			twin.CanTouch = false
			twin.Parent = double
			part.LocalTransparencyModifier = 1
			table.insert(hidden, part)
		end
	end
	double.Parent = camera

	local dust = Instance.new("Attachment")
	dust.Parent = workspace.Terrain
	dust.WorldPosition = pivot.Position + Vector3.new(0, 0.5, 0)
	local puff = Instance.new("ParticleEmitter")
	puff.Enabled = false
	puff.Texture = "rbxasset://textures/particles/smoke_main.dds"
	puff.Color = ColorSequence.new(Color3.fromRGB(214, 198, 168))
	puff.Size = NumberSequence.new(1.2, 3.6)
	puff.Transparency = NumberSequence.new(0.45, 1)
	puff.Lifetime = NumberRange.new(0.35, 0.65)
	puff.Speed = NumberRange.new(7, 12)
	puff.Drag = 5
	puff.SpreadAngle = Vector2.new(85, 85)
	puff.Parent = dust
	puff:Emit(14)

	local start = os.clock()
	while double.Parent do
		local share = math.min((os.clock() - start) / POP, 1)
		-- Overshoots a little and settles.
		local back = share - 1
		double:ScaleTo(math.max(0.05, 1 + 2.7 * back ^ 3 + 1.7 * back ^ 2))
		if share >= 1 then
			break
		end
		RunService.RenderStepped:Wait()
	end
	double:Destroy()
	for _, part in hidden do
		part.LocalTransparencyModifier = 0
	end
	task.wait(0.7)
	dust:Destroy()
end

local function track(instance: Instance)
	if not instance:IsA("Model") then
		return
	end
	local key = instance:GetAttribute("GridKey")
	if typeof(key) == "string" then
		occupied[key] = instance
		keyOf[instance] = key
		pendingKeys[key] = nil
		table.clear(ground) -- neighbours line up with the new piece
	end
	local placedAt = instance:GetAttribute("PlacedAt")
	if
		typeof(placedAt) == "number"
		and workspace:GetServerTimeNow() - placedAt < FRESH
		and instance:IsDescendantOf(workspace)
	then
		task.defer(popUp, instance)
	end
end

local function untrack(instance: Instance)
	table.clear(ground)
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

local function dropGhost()
	if ghost then
		ghost:Destroy()
	end
	ghost, ghostId, ghostGoal = nil, nil, nil
end

-- The real model of the piece, see-through. Its pivot is the pivot the server uses (IconService).
local function ensureGhost(def: BuildingConfig.PieceDef): Model
	if ghost and ghost.Parent and ghostId == def.Id then
		return ghost
	end
	dropGhost()
	local model = Instance.new("Model")
	model.Name = "RAXBuildGhost"
	local icons = ReplicatedStorage:FindFirstChild("ItemIcons")
	local source = if icons then icons:FindFirstChild(def.Id) else nil
	if source and source:IsA("Model") then
		for _, piece in source:GetChildren() do
			if piece:IsA("BasePart") then
				local part = piece:Clone()
				part:ClearAllChildren()
				if part:IsA("MeshPart") then
					part.TextureID = ""
				end
				part.Parent = model
			end
		end
		model.WorldPivot = source:GetPivot()
	else
		local frame, size =
			BuildingConfig.GhostShape(def, { Kind = def.Slot, Gx = 0, Gz = 0, Layer = 0 }, 0, 0, 0)
		local box = Instance.new("Part")
		box.Size = size
		box.CFrame = frame
		box.Parent = model
		model.WorldPivot = BuildingConfig.PlacementCFrame(
			def,
			{ Kind = def.Slot, Gx = 0, Gz = 0, Layer = 0 },
			0,
			0,
			0
		)
	end
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") then
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
			part.Material = Enum.Material.SmoothPlastic
			part.Transparency = 0.55
		end
	end
	local light = Instance.new("Highlight")
	light.DepthMode = Enum.HighlightDepthMode.Occluded
	light.FillTransparency = 0.7
	light.OutlineTransparency = 0
	light.Parent = model
	model.Parent = workspace.CurrentCamera
	ghost, ghostId, ghostLight = model, def.Id, light
	return model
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
	dropGhost()
	if highlight then
		highlight.Adornee = nil
	end
	target = nil
	aimPieceId = nil
	previewReason = nil
end

local aimParams = RaycastParams.new() -- reused (no allocation per search)
aimParams.FilterType = Enum.RaycastFilterType.Exclude

-- Mouse: through the cursor. Touch and controller: through the middle of the screen, so the thumbs stay on the buttons.
local function castAim(): (Ray?, RaycastResult?)
	local camera = workspace.CurrentCamera
	if not camera then
		return nil, nil
	end
	local ray: Ray
	if UIKit.isTouch() or PadInput.isActive() then
		local size = camera.ViewportSize
		ray = camera:ViewportPointToRay(size.X / 2, size.Y / 2)
	else
		-- Both count from the real top of the screen: do not subtract the top bar.
		local location = UserInputService:GetMouseLocation()
		ray = camera:ViewportPointToRay(location.X, location.Y)
	end
	local character = Players.LocalPlayer.Character
	aimParams.FilterDescendantsInstances = { character :: any, camera }
	return ray, workspace:Raycast(ray.Origin, ray.Direction * AIM_DISTANCE, aimParams)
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

local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Include

local OBSTACLE_TAGS = { "ResourceNode", "CraftingStation" }

-- Same answer as BuildingService.foundationSurface: height of a foundation in this cell, or why it does not fit.
local function groundOf(gx: number, gz: number): (number?, string?)
	local key = BuildingConfig.FoundationKey(gx, gz)
	local now = os.clock()
	local known = ground[key]
	if known and now - known.at < GROUND_MEMORY then
		return known.surface, known.reason
	end
	local function answer(surface: number?, reason: string?): (number?, string?)
		ground[key] = { surface = surface, reason = reason, at = now }
		return surface, reason
	end
	local cx, cz = (gx + 0.5) * GRID, (gz + 0.5) * GRID
	local half = GRID / 2
	groundParams.FilterDescendantsInstances =
		{ workspace.Terrain :: any, workspace:FindFirstChild("World") :: any }
	local lowest, highest = math.huge, -math.huge
	for _, offset in
		{ { 0, 0 }, { -half, -half }, { half, -half }, { -half, half }, { half, half } }
	do
		local hit = workspace:Raycast(
			Vector3.new(cx + offset[1], 400, cz + offset[2]),
			Vector3.new(0, -800, 0),
			groundParams
		)
		if
			not hit
			or hit.Material == Enum.Material.Water
			or hit.Position.Y <= WorldConfig.SeaLevel + 1
		then
			return answer(nil, "NoGround")
		end
		lowest = math.min(lowest, hit.Position.Y)
		highest = math.max(highest, hit.Position.Y)
	end
	local neighbours: { number } = {}
	for _, side in { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } } do
		local y = surfaceOfKey(BuildingConfig.FoundationKey(gx + side[1], gz + side[2]))
		if y then
			table.insert(neighbours, y)
		end
	end
	local surface, reason = BuildingConfig.FoundationTop(lowest, highest, neighbours)
	if not surface then
		return answer(nil, reason)
	end
	local limit = half + config.ObstacleClearance
	for _, tag in OBSTACLE_TAGS do
		for _, item in CollectionService:GetTagged(tag) do
			if item:IsA("PVInstance") and item:GetAttribute("Depleted") ~= true then
				local at = item:GetPivot().Position
				if math.abs(at.X - cx) < limit and math.abs(at.Z - cz) < limit then
					return answer(nil, "Blocked")
				end
			end
		end
	end
	return answer(surface, nil)
end

type Candidate = {
	def: BuildingConfig.PieceDef,
	slot: BuildingConfig.Slot,
	key: string,
	levelY: number,
	score: number,
}

local function outside(value: number, low: number, high: number): number
	return math.max(low - value, value - high, 0)
end

-- Every slot of `def` near the point, scored by how far the point is from it.
local function collect(
	def: BuildingConfig.PieceDef,
	point: Vector3,
	root: Vector3,
	look: Vector3,
	list: { Candidate }
)
	local pgx, pgz = math.floor(point.X / GRID), math.floor(point.Z / GRID)
	local facing = (lookDirection() + turn) % 4
	local function add(slot: BuildingConfig.Slot, levelY: number, gap: number, bias: number)
		if gap > (if repeating then config.HoldSnapDistance else config.SnapDistance) then
			return
		end
		local key = BuildingConfig.Key(def, slot)
		local cx, cz = BuildingConfig.CenterXZ(slot)
		local score = gap + bias + 0.03 * math.sqrt((root.X - cx) ^ 2 + (root.Z - cz) ^ 2)
		if target and target.key == key then
			score -= STICKY
		end
		table.insert(list, { def = def, slot = slot, key = key, levelY = levelY, score = score })
	end
	for gx = pgx - CELLS, pgx + CELLS do
		for gz = pgz - CELLS, pgz + CELLS do
			local base = surfaceOfKey(BuildingConfig.FoundationKey(gx, gz))
			local flatX = outside(point.X, gx * GRID, (gx + 1) * GRID)
			local flatZ = outside(point.Z, gz * GRID, (gz + 1) * GRID)
			if def.KeyKind == "Foundation" then
				if not base then
					add(
						{ Kind = "Cell", Gx = gx, Gz = gz, Layer = 0 },
						point.Y,
						math.sqrt(flatX * flatX + flatZ * flatZ),
						0
					)
				end
			elseif def.Slot == "Edge" then
				for layer = 0, config.MaxLayers - 1 do
					for _, axis in { "X", "Z" } :: { "X" | "Z" } do
						local slot: BuildingConfig.Slot =
							{ Kind = "Edge", Gx = gx, Gz = gz, Layer = layer, Axis = axis }
						local levelY: number? = nil
						for _, cell in BuildingConfig.CellsOfEdge(slot) do
							local y = floorSurfaceAt(layer, cell.Gx, cell.Gz)
							if y and (levelY == nil or y > levelY) then
								levelY = y
							end
						end
						if levelY then
							local alongX = if axis == "X"
								then flatX
								else math.abs(point.X - gx * GRID)
							local alongZ = if axis == "Z"
								then flatZ
								else math.abs(point.Z - gz * GRID)
							local up = outside(point.Y, levelY - 1.5, levelY + STORY)
							local cx, cz = BuildingConfig.CenterXZ(slot)
							local ahead = Vector3.new(cx - point.X, 0, cz - point.Z)
							local bias = if ahead.Magnitude > 0.1
								then -WALL_AHEAD * ahead.Unit:Dot(look)
								else 0
							add(
								slot,
								levelY,
								math.sqrt(alongX * alongX + alongZ * alongZ + up * up),
								bias
							)
						end
					end
				end
			elseif base then
				for layer = 0, config.MaxLayers - 1 do
					local slot: BuildingConfig.Slot = {
						Kind = "Cell",
						Gx = gx,
						Gz = gz,
						Layer = layer,
						Dir = if def.Directional then facing else nil,
					}
					local levelY = base + layer * STORY
					local up: number
					local standsOn = layer
					if def.KeyKind == "Floor" then
						-- Pointing at the room below means "a ceiling here".
						standsOn = layer - 1
						up = math.min(
							math.abs(point.Y - levelY),
							outside(point.Y, levelY - STORY - 1, levelY) + 0.5
						)
					elseif def.KeyKind == "Roof" then
						up = outside(point.Y, levelY - 1, levelY + STORY + 1)
					else
						up = math.abs(point.Y - levelY)
					end
					if standsOn >= 0 and floorSurfaceAt(standsOn, gx, gz) then
						add(slot, levelY, math.sqrt(flatX * flatX + flatZ * flatZ + up * up), 0)
					end
				end
			end
		end
	end
end

-- Placement estimates the server will confirm. For a foundation it also finds the height.
local function judge(
	candidate: Candidate,
	root: Vector3,
	query: BuildingConfig.Query
): (boolean, string?, number)
	local def, slot = candidate.def, candidate.slot
	local levelY = candidate.levelY
	local cx, cz = BuildingConfig.CenterXZ(slot)
	local base = BaseController.GetBase()
	if not base then
		return false, "NoBase", levelY
	elseif base.myLevel ~= "Owner" and base.myLevel ~= "Builder" then
		return false, "NoPermission", levelY
	end
	local fromBase = Vector3.new(base.position.X - cx, 0, base.position.Z - cz).Magnitude
	if fromBase > base.radius then
		return false, "OutsideBase", levelY
	end
	if occupied[candidate.key] or (pendingKeys[candidate.key] or 0) > os.clock() then
		return false, "Occupied", levelY
	end
	local zone = WorldConfig.ZoneAt(cx, cz)
	if zone and (zone.Safe or zone.NoBuild) then
		return false, "NoBuildZone", levelY
	end
	if Vector3.new(root.X - cx, 0, root.Z - cz).Magnitude > config.BuildReach then
		return false, "TooFar", levelY
	end
	local allowed, reason = BuildingConfig.CheckRules(def, slot, query)
	if not allowed then
		return false, reason or "Unknown", levelY
	end
	if def.KeyKind == "Foundation" then
		local surface, why = groundOf(slot.Gx, slot.Gz)
		if not surface then
			return false, why or "Unknown", levelY
		end
		levelY = surface
	end
	if math.abs(root.Y - levelY) > config.MaxVerticalReach then
		return false, "TooFar", levelY
	end
	return true, nil, levelY
end

local function defsOf(pieceType: string): { BuildingConfig.PieceDef }
	local list: { BuildingConfig.PieceDef } = {}
	local def = BuildingConfig.Get(pieceType)
	if def then
		table.insert(list, def)
	end
	if pieceType == "Foundation" then
		table.insert(list, BuildingConfig.Get("Floor") :: BuildingConfig.PieceDef)
	end
	return list
end

local function search(ray: Ray, result: RaycastResult?): (Target?, string?)
	local character = Players.LocalPlayer.Character
	local rootPart = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not rootPart or not rootPart:IsA("BasePart") then
		return nil, "NoCharacter"
	end
	local root = rootPart.Position
	local flat = Vector3.new(ray.Direction.X, 0, ray.Direction.Z)
	local look = if flat.Magnitude > 0.01 then flat.Unit else rootPart.CFrame.LookVector
	-- Pointing at the sky or far away: build right in front of the player.
	local point = if result then result.Position else nil
	if
		not point
		or Vector3.new(point.X - root.X, 0, point.Z - root.Z).Magnitude
			> config.BuildReach - GRID
	then
		point = root + look * GRID - Vector3.new(0, 2.8, 0)
	end
	local list: { Candidate } = {}
	for _, def in defsOf(selected) do
		collect(def, point :: Vector3, root, look, list)
	end
	if #list == 0 then
		if repeating then
			return nil, nil
		end
		return nil, if selected == "Foundation" then "NoGround" else "NeedFoundation"
	end
	table.sort(list, function(a: Candidate, b: Candidate): boolean
		return a.score < b.score
	end)
	local query = occupancyQuery()
	local first: Target? = nil
	for index = 1, math.min(#list, MAX_TESTED) do
		local candidate = list[index]
		local valid, reason, levelY = judge(candidate, root, query)
		local found: Target = {
			def = candidate.def,
			slot = candidate.slot,
			key = candidate.key,
			levelY = levelY,
			valid = valid,
			reason = reason,
		}
		if valid then
			if not BuildController.CanAfford(candidate.def.Id) then
				found.valid = false
				found.reason = "MissingMaterials"
			end
			return found, found.reason
		end
		first = first or found
	end
	return first, if first then first.reason else nil
end

local function think()
	local ray, result = castAim()
	if not ray then
		hideVisuals()
		return
	end
	if demolishMode then
		dropGhost()
		target = nil
		previewReason = nil
		local model = if result then pieceModelOf(result.Instance) else nil
		ensureHighlight().Adornee = model
		aimPieceId = stringAttr(model, "PieceId")
		return
	end
	if highlight then
		highlight.Adornee = nil
	end
	aimPieceId = nil
	target, previewReason = search(ray, result)
	local now = target
	if not now then
		dropGhost()
		return
	end
	local model = ensureGhost(now.def)
	local cx, cz = BuildingConfig.CenterXZ(now.slot)
	local goal = BuildingConfig.PlacementCFrame(now.def, now.slot, now.levelY, cx, cz)
	if now.def.Id == "Turret" then
		goal *= CFrame.Angles(0, math.pi, 0) -- its mesh was made facing the other way (BuildingService)
	end
	if ghostGoal == nil then
		model:PivotTo(goal)
	end
	ghostGoal = goal
	local color = if now.valid then BLUE else RED
	if ghostLight and ghostLight.FillColor ~= color then
		ghostLight.FillColor = color
		ghostLight.OutlineColor = color
		for _, part in model:GetChildren() do
			if part:IsA("BasePart") then
				part.Color = color
			end
		end
	end
end

local function update(dt: number)
	thinkClock += dt
	if thinkClock >= RETHINK then
		thinkClock = 0
		think()
	end
	if ghost and ghostGoal then
		ghost:PivotTo(ghost:GetPivot():Lerp(ghostGoal, 1 - math.exp(-28 * dt)))
	end
	if holding and os.clock() >= nextRepeat and target and target.valid then
		nextRepeat = os.clock() + config.HoldInterval
		BuildController.Confirm()
	end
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
	holding = false
	repeating = false
	thinkClock = RETHINK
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
	turn = 0
	hideVisuals()
	BuildController.Changed:Fire()
end

function BuildController.SetDemolish(on: boolean)
	if demolishMode == on then
		return
	end
	demolishMode = on
	holding = false
	repeating = false
	hideVisuals()
	BuildController.Changed:Fire()
end

-- Quarter-turn stairs and turrets; every other piece turns by itself.
function BuildController.Rotate()
	if active and not demolishMode then
		turn = (turn + 1) % 4
		thinkClock = RETHINK
	end
end

-- Place the piece at the ghost, or demolish the piece under the pointer.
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
	local spot, remote = target, placeRemote
	if not spot or not spot.valid or not remote then
		return
	end
	local cx, cz = BuildingConfig.CenterXZ(spot.slot)
	-- The server snaps again: an upper floor is asked for from the storey below it (BuildingConfig.LayerFor).
	local layer = spot.slot.Layer - (if spot.def.KeyKind == "Floor" then 1 else 0)
	remote:FireServer(spot.def.Id, Vector3.new(cx, spot.levelY, cz), layer, spot.slot.Dir or 0)
	pendingKeys[spot.key] = os.clock() + PENDING
	target = nil
	thinkClock = RETHINK
end

-- The place button went down or up. Holding keeps placing.
function BuildController.Hold(on: boolean)
	if on and active then
		BuildController.Confirm()
		nextRepeat = os.clock() + config.HoldDelay
	end
	holding = on and active and not demolishMode
	repeating = holding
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
		if payload.action == "Place" and not payload.ok then
			table.clear(pendingKeys)
			table.clear(ground)
		end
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
		if input.UserInputType == Enum.UserInputType.MouseButton1 and not UIKit.isTouch() then
			BuildController.Hold(true)
		elseif input.KeyCode == Enum.KeyCode.R then
			BuildController.Rotate()
		elseif input.KeyCode == Enum.KeyCode.X then
			BuildController.SetDemolish(not demolishMode)
		end
	end)
	PadInput.on("Place", function()
		BuildController.Hold(true)
	end, function()
		BuildController.Hold(false)
	end)
	PadInput.on("Turn", BuildController.Rotate)
	PadInput.on("Demolish", function()
		BuildController.SetDemolish(not demolishMode)
	end)
	PadInput.on("BuildDone", function()
		BuildController.SetActive(false)
	end)
	PadInput.on("BuildToggle", BuildController.Toggle)
	PadInput.on("Build", BuildController.Toggle)
	local function step(by: number)
		local bar = BuildingConfig.Bar :: { string }
		local index = table.find(bar, selected) or 1
		BuildController.Select(bar[(index - 1 + by) % #bar + 1])
	end
	PadInput.on("PreviousPiece", function()
		step(-1)
	end)
	PadInput.on("NextPiece", function()
		step(1)
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			holding = false
			repeating = false
		end
	end)
end

-- A new session wipes every structure: leave build mode and forget what was streamed in.
function BuildController.Clear()
	BuildController.SetActive(false)
	demolishMode = false
	table.clear(occupied)
	table.clear(keyOf)
	table.clear(pendingKeys)
	table.clear(ground)
	previewReason = nil
end

return BuildController
