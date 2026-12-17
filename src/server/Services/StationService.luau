--!strict
-- StationService: minimal placement of crafting stations (Campfire, Workbench) so the M5 recipe
-- loop is playable. It is a STAND-IN: GDD Bab 9 gives placement, grid, health, claim radius and
-- permissions to BuildingService (M7) and base claiming (M6). When those land, BuildingService
-- takes over placing these items; the contract other systems rely on stays the same: an Instance
-- tagged `CraftingStation` with attributes StationType, OwnerUserId, OwnerGroupId, IslandId.
-- Rules enforced here: in session, player has a group and is alive, owns the item, the spot is dry
-- ground outside safe / no-build zones, stations keep their distance, and a per-player cap.
-- Stations live under Workspace/Runtime/Stations and are wiped with the session.
-- SessionService commands this service (SetOpen / Reset).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local GroundProbe = require(ServerScriptService.Systems.GroundProbe)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local ActionAnim = require(ServerScriptService.Systems.ActionAnim)
local GroupService = require(ServerScriptService.Services.GroupService)
local InventoryService = require(ServerScriptService.Services.InventoryService)

local TAG = "CraftingStation"

local config = GameConfig.Crafting

local open = false
local limiter = RateLimiter.new(4, 5)
local resultRemote: RemoteEvent
local stationFolder: Folder? = nil

local StationService = {}

-- Fires (player: Player, stationType: string, model: Model) after a station is placed.
StationService.Placed = Signal.new()

local function respond(player: Player, ok: boolean, itemId: string?, reason: string?)
	local payload: Types.StationResultPayload = { ok = ok, itemId = itemId, reason = reason }
	resultRemote:FireClient(player, payload)
end

local function getFolder(): Folder
	local existing = stationFolder
	if existing and existing.Parent then
		return existing
	end
	local runtime = workspace:FindFirstChild("Runtime")
	if not runtime then
		local created = Instance.new("Folder")
		created.Name = "Runtime"
		created.Parent = workspace
		runtime = created
	end
	local folder = Instance.new("Folder")
	folder.Name = "Stations"
	folder.Parent = runtime
	stationFolder = folder
	return folder
end

local function addPart(
	model: Model,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cframe
	part.Color = color
	part.Material = material
	part.Anchored = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = model
	return part
end

-- Graybox visuals; real models replace them later. A template in ServerStorage.StationModels
-- (PropModelInstaller, pivot at the bottom-centre) wins; a Campfire template keeps the graybox's
-- PointLight on its Glow part so the light radius gameplay sees is unchanged.
local function buildModel(stationType: string, ground: Vector3, yaw: number): Model
	local folder = ServerStorage:FindFirstChild("StationModels")
	local template = folder and folder:FindFirstChild(stationType)
	if template and template:IsA("Model") then
		local clone = template:Clone()
		clone.Name = stationType
		for _, descendant in clone:GetDescendants() do
			if descendant:IsA("BasePart") then
				descendant.Anchored = true
				descendant.CanTouch = false
			end
		end
		clone:PivotTo(CFrame.new(ground) * CFrame.Angles(0, yaw, 0))
		if stationType == "Campfire" then
			local glow = clone:FindFirstChild("Glow", true)
			if glow and glow:IsA("BasePart") and not glow:FindFirstChildOfClass("PointLight") then
				local light = Instance.new("PointLight")
				light.Color = Color3.fromRGB(255, 170, 80)
				light.Range = 22
				light.Brightness = 2
				light.Parent = glow
			end
		end
		return clone
	end
	local model = Instance.new("Model")
	model.Name = stationType
	local base = CFrame.new(ground) * CFrame.Angles(0, yaw, 0)
	local main: Part
	if stationType == "Workbench" then
		main = addPart(
			model,
			"Top",
			Vector3.new(5, 0.6, 2.6),
			base * CFrame.new(0, 3, 0),
			Color3.fromRGB(140, 100, 62),
			Enum.Material.Wood
		)
		for _, x in { -2.1, 2.1 } do
			for _, z in { -0.9, 0.9 } do
				addPart(
					model,
					"Leg",
					Vector3.new(0.5, 2.7, 0.5),
					base * CFrame.new(x, 1.35, z),
					Color3.fromRGB(100, 70, 45),
					Enum.Material.Wood
				)
			end
		end
	else -- Campfire
		main = addPart(
			model,
			"Ring",
			Vector3.new(3.2, 0.8, 3.2),
			base * CFrame.new(0, 0.4, 0),
			Color3.fromRGB(110, 110, 118),
			Enum.Material.Slate
		)
		local flame = addPart(
			model,
			"Flame",
			Vector3.new(1.2, 1.6, 1.2),
			base * CFrame.new(0, 1.6, 0),
			Color3.fromRGB(255, 140, 40),
			Enum.Material.Neon
		)
		flame.CanCollide = false
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 170, 80)
		light.Range = 22
		light.Brightness = 2
		light.Parent = flame
	end
	model.PrimaryPart = main
	return model
end

local function ownedCount(player: Player): number
	local count = 0
	for _, instance in CollectionService:GetTagged(TAG) do
		if instance:GetAttribute("OwnerUserId") == player.UserId then
			count += 1
		end
	end
	return count
end

local function tooCloseToStation(position: Vector3): boolean
	for _, instance in CollectionService:GetTagged(TAG) do
		if instance:IsA("Model") then
			local delta = instance:GetPivot().Position - position
			if Vector3.new(delta.X, 0, delta.Z).Magnitude < config.StationSpacing then
				return true
			end
		end
	end
	return false
end

-- Places the station for an item the player owns. Returns (true, nil) or (false, reasonCode).
function StationService.Place(player: Player, itemId: string): (boolean, string?)
	if not open then
		return false, "NotInSession"
	end
	local group = GroupService.GetGroupOf(player)
	if group == nil then
		return false, "NoGroup"
	end
	if player:GetAttribute("CarryingFlag") == true then
		return false, "CarryingFlag" -- set by CaptureFlagService (M14)
	end
	local def = ItemConfig.Get(itemId)
	local stationType = if def then def.StationType else nil
	if not def or not stationType then
		return false, "NotPlaceable"
	end

	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return false, "NoCharacter"
	end

	if InventoryService.CountItem(player, itemId) < 1 then
		return false, "NoItem"
	end
	if ownedCount(player) >= config.MaxStationsPerPlayer then
		return false, "LimitReached"
	end

	local look = root.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 0.01 then
		flat = Vector3.new(0, 0, -1)
	end
	local target = root.Position + flat.Unit * config.PlaceDistance

	local zone = WorldConfig.ZoneAt(target.X, target.Z)
	if zone and (zone.Safe or zone.NoBuild) then
		return false, "NoBuildZone"
	end
	-- Start the ray at head height so a station goes on a foundation floor, not on its roof.
	local hit = GroundProbe.CastOnStructures(target.X, target.Z, root.Position.Y + 4)
	if
		not hit
		or hit.Material == Enum.Material.Water
		or hit.Position.Y <= WorldConfig.SeaLevel + 1
	then
		return false, "NoGround"
	end
	-- Foundations are floor; any other piece (a wall or door under the ray) is in the way.
	local pieceModel = hit.Instance:FindFirstAncestorOfClass("Model")
	local pieceType = if pieceModel then pieceModel:GetAttribute("PieceType") else nil
	if pieceType ~= nil and pieceType ~= "Foundation" then
		return false, "TooClose"
	end
	-- Stops placing onto a cliff top or roof the player is standing under.
	if math.abs(hit.Position.Y - root.Position.Y) > config.MaxPlaceHeightDelta then
		return false, "NoGround"
	end
	if tooCloseToStation(hit.Position) then
		return false, "TooClose"
	end

	-- Everything validated and nothing above yields: take the item, then create the station.
	if not InventoryService.RemoveItem(player, itemId, 1) then
		return false, "NoItem"
	end
	local yaw = math.atan2(-flat.X, -flat.Z)
	local model = buildModel(stationType, hit.Position, yaw)
	model:SetAttribute("StationType", stationType)
	model:SetAttribute("OwnerUserId", player.UserId)
	model:SetAttribute("OwnerGroupId", group.id)
	model:SetAttribute("IslandId", WorldConfig.IslandId)
	CollectionService:AddTag(model, TAG)
	model.Parent = getFolder()
	ActionAnim.Player(player, "Build")
	StationService.Placed:Fire(player, stationType, model)
	return true, nil
end

function StationService.Init()
	resultRemote = Remotes.get("StationResult")
end

function StationService.Start()
	local placeRemote = Remotes.get("PlaceStation")
	placeRemote.OnServerEvent:Connect(function(player: Player, itemId: unknown)
		if typeof(itemId) ~= "string" or #itemId > 32 then
			return
		end
		if not limiter:check(player) then
			return
		end
		local ok, reason = StationService.Place(player, itemId)
		respond(player, ok, itemId, reason)
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		limiter:clear(player)
	end)
end

function StationService.SetOpen(isOpen: boolean)
	open = isOpen
end

-- Session wipe: stations are destroyed (Runtime is also cleared by SessionService).
function StationService.Reset()
	open = false
	local folder = stationFolder
	if folder then
		folder:Destroy()
		stationFolder = nil
	end
end

return StationService
