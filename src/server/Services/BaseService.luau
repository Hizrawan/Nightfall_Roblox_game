--!strict
-- BaseService (GDD Bab 9.1, 19.3.6): base claiming with a Claim Flag, ownership, per-member
-- permissions and Release. Server-authoritative: the client only asks to claim at the spot in
-- front of the character; every rule below is checked here, with no yields between the checks
-- and the changes, so two simultaneous claims cannot both succeed.
-- Rules: session running, player has a group, the group has no active base, a living character,
-- a Claim Flag in the bag, dry ground that is flat enough and close in height, outside safe and
-- no-build zones, and at least MinFlagDistance from every other active flag.
-- Permissions: Owner (the claimer) > Builder > Access > None. Teammates start at
-- GameConfig.Bases.DefaultMemberLevel; the owner changes them with SetBasePermission.
-- District mode: SessionService gives every team its base (GrantBase); claiming with a flag item is switched off
-- (GameConfig.Bases.ClaimEnabled).
-- Release: when the team loses the match (MatchService): flag removed, claim dropped. Structures
-- (BuildingService, M7) must listen to `Released` and apply the 25% HP decay (GDD 8.5).
-- SessionService commands this service (SetOpen / Reset).

local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local GroundProbe = require(ServerScriptService.Systems.GroundProbe)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local ActionAnim = require(ServerScriptService.Systems.ActionAnim)
local GroupService = require(ServerScriptService.Services.GroupService)
local InventoryService = require(ServerScriptService.Services.InventoryService)

local config = GameConfig.Bases

local RANK: { [string]: number } = { None = 0, Access = 1, Builder = 2, Owner = 3 }
local SETTABLE: { [string]: boolean } = { Builder = true, Access = true, None = true }

local bases: { [string]: Types.BaseData } = {}
local baseOfGroup: { [string]: string } = {} -- groupId -> active baseId
local flagModels: { [string]: Instance } = {} -- baseId -> flag Model (server only)
local nextBaseNumber = 0
local open = false
local claimLimiter = RateLimiter.new(config.RateLimit.Max, config.RateLimit.Window)
local permissionLimiter = RateLimiter.new(6, 5)
local updatedRemote: RemoteEvent
local resultRemote: RemoteEvent
local baseFolder: Folder? = nil

local BaseService = {}

-- Fires (base: BaseData) after a claim, and (base: BaseData, reason: string) after a Release.
BaseService.Claimed = Signal.new()
BaseService.Released = Signal.new()

local function respond(
	player: Player,
	action: "Claim" | "SetPermission",
	ok: boolean,
	reason: string?
)
	local payload: Types.BaseResultPayload = { action = action, ok = ok, reason = reason }
	resultRemote:FireClient(player, payload)
end

local function levelOf(base: Types.BaseData, userId: number): Types.BasePermissionLevel
	return base.permissions[userId] or "None"
end

local function ownerOf(base: Types.BaseData): number
	for userId, level in base.permissions do
		if level == "Owner" then
			return userId
		end
	end
	return 0
end

local function nameOf(userId: number): string
	local player = Players:GetPlayerByUserId(userId)
	return if player then player.DisplayName else "Player"
end

local function buildInfo(
	base: Types.BaseData,
	group: Types.GroupData,
	forUserId: number
): Types.BaseInfoPayload
	local members: { Types.BaseMemberInfo } = {}
	for _, userId in group.members do
		table.insert(
			members,
			{ userId = userId, name = nameOf(userId), level = levelOf(base, userId) }
		)
	end
	return {
		id = base.id,
		position = base.claimPosition,
		radius = base.claimRadius,
		state = base.state,
		ownerUserId = ownerOf(base),
		myLevel = levelOf(base, forUserId),
		members = members,
	}
end

-- Sends the group's current base (or "no base") to every online member.
local function broadcast(group: Types.GroupData, releasedReason: string?)
	local baseId = baseOfGroup[group.id]
	local base = if baseId then bases[baseId] else nil
	for _, player in GroupService.GetMemberPlayers(group) do
		local payload: Types.BaseUpdatedPayload = {
			base = if base then buildInfo(base, group, player.UserId) else nil,
			releasedReason = releasedReason,
		}
		updatedRemote:FireClient(player, payload)
	end
end

local function getFolder(): Folder
	local existing = baseFolder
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
	folder.Name = "Bases"
	folder.Parent = runtime
	baseFolder = folder
	return folder
end

-- Flag: pole, cloth, a translucent ring showing the claim radius, and the group name.
-- A template in ServerStorage.StationModels.ClaimFlag (PropModelInstaller) supplies the Pole and
-- Cloth mesh parts by name (CaptureFlagService prompts on Pole and hides Cloth while away); the
-- ring and name sign are always code-built here.
local function buildFlag(base: Types.BaseData, group: Types.GroupData, ground: Vector3): Model
	local model = Instance.new("Model")
	model.Name = "BaseFlag"

	local pole: BasePart? = nil
	local cloth: BasePart? = nil
	local folder = ServerStorage:FindFirstChild("StationModels")
	local template = folder and folder:FindFirstChild("ClaimFlag")
	if template and template:IsA("Model") then
		local clone = template:Clone()
		clone:PivotTo(CFrame.new(ground))
		local tPole = clone:FindFirstChild("Pole")
		local tCloth = clone:FindFirstChild("Cloth")
		if tPole and tPole:IsA("BasePart") and tCloth and tCloth:IsA("BasePart") then
			pole = tPole
			cloth = tCloth
			for _, descendant in clone:GetDescendants() do
				if descendant:IsA("BasePart") then
					descendant.Anchored = true
					descendant.CanTouch = false
					descendant.Parent = model
				end
			end
		else
			warn(
				"[BaseService] ClaimFlag template needs Pole and Cloth parts; using the graybox flag"
			)
			clone:Destroy()
		end
	end
	if not pole then
		local grayPole = Instance.new("Part")
		grayPole.Name = "Pole"
		grayPole.Size = Vector3.new(0.6, 14, 0.6)
		grayPole.CFrame = CFrame.new(ground + Vector3.new(0, 7, 0))
		grayPole.Color = Color3.fromRGB(90, 80, 70)
		grayPole.Material = Enum.Material.Wood
		grayPole.Anchored = true
		grayPole.Parent = model
		pole = grayPole
	end
	if not cloth then
		local grayCloth = Instance.new("Part")
		grayCloth.Name = "Cloth"
		grayCloth.Size = Vector3.new(0.2, 4, 6)
		grayCloth.CFrame = CFrame.new(ground + Vector3.new(0, 11.5, 3.3))
		grayCloth.Color = Color3.fromRGB(200, 60, 60)
		grayCloth.Material = Enum.Material.Fabric
		grayCloth.Anchored = true
		grayCloth.CanCollide = false
		grayCloth.Parent = model
		cloth = grayCloth
	end
	local polePart = pole :: BasePart
	if cloth then
		cloth.CanCollide = false -- the banner never blocks movement (graybox cloth did not either)
	end

	local ring = Instance.new("Part")
	ring.Name = "Radius"
	ring.Shape = Enum.PartType.Cylinder
	ring.Size = Vector3.new(0.3, base.claimRadius * 2, base.claimRadius * 2)
	ring.CFrame = CFrame.new(ground + Vector3.new(0, 0.3, 0)) * CFrame.Angles(0, 0, math.pi / 2)
	ring.Color = Color3.fromRGB(200, 60, 60)
	ring.Material = Enum.Material.Neon
	ring.Transparency = 0.92
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanTouch = false
	ring.CanQuery = false
	ring.Parent = model

	local sign = Instance.new("BillboardGui")
	sign.Adornee = polePart
	sign.Size = UDim2.fromOffset(200, 36)
	-- 17 studs above the flag base, whatever the pole part's own pivot is (graybox pole centre: +7).
	sign.StudsOffsetWorldSpace = Vector3.new(0, 17, 0) - (polePart.Position - ground)
	sign.MaxDistance = 200
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = group.name
	label.TextScaled = true
	label.Font = Enum.Font.BuilderSansBold
	label.TextColor3 = Color3.fromRGB(235, 238, 245)
	label.TextStrokeTransparency = 0.5
	label.Parent = sign
	sign.Parent = polePart

	-- The team colour is the colour of the district.
	local zone = WorldConfig.ZoneAt(ground.X, ground.Z)
	if zone and zone.Kind == "District" then
		ring.Color = zone.Color
		if cloth then
			cloth.Color = zone.Color
		end
	end

	model.PrimaryPart = polePart
	model:SetAttribute("BaseId", base.id)
	model:SetAttribute("OwnerGroupId", base.ownerGroupId)
	model:SetAttribute("IslandId", WorldConfig.IslandId)
	CollectionService:AddTag(model, "BaseFlag")
	return model
end

-- Active base of a group, if any.
function BaseService.GetBaseOf(group: Types.GroupData): Types.BaseData?
	local baseId = baseOfGroup[group.id]
	return if baseId then bases[baseId] else nil
end

-- The flag Model of an active base (CaptureFlagService adds its prompt to it).
function BaseService.GetFlagModel(baseId: string): Instance?
	return flagModels[baseId]
end

-- Base by id, active or Released (BuildingService keeps the id on every piece).
function BaseService.GetBaseById(baseId: string): Types.BaseData?
	return bases[baseId]
end

-- Active base whose claim radius contains the XZ position (used by BuildingService in M7).
function BaseService.GetBaseAt(position: Vector3): Types.BaseData?
	for _, base in bases do
		if base.state == "Active" then
			local delta = base.claimPosition - position
			if Vector3.new(delta.X, 0, delta.Z).Magnitude <= base.claimRadius then
				return base
			end
		end
	end
	return nil
end

-- True when the player's level on `base` is at least `minimum` ("Access", "Builder", "Owner").
function BaseService.HasPermission(player: Player, base: Types.BaseData, minimum: string): boolean
	if base.state ~= "Active" then
		return false
	end
	local needed = RANK[minimum]
	if needed == nil then
		return false
	end
	return (RANK[levelOf(base, player.UserId)] or 0) >= needed
end

-- Creates the base of `group` with `ownerId` as Owner. The caller did every check.
local function createBase(
	group: Types.GroupData,
	ownerId: number,
	position: Vector3
): Types.BaseData
	nextBaseNumber += 1
	local permissions: { [number]: "Owner" | "Builder" | "Access" } = {}
	for _, userId in group.members do
		permissions[userId] = if config.DefaultMemberLevel == "Access" then "Access" else "Builder"
	end
	permissions[ownerId] = "Owner"

	local base: Types.BaseData = {
		id = `B{nextBaseNumber}`,
		ownerGroupId = group.id,
		claimPosition = position,
		claimRadius = config.ClaimRadius,
		permissions = permissions,
		pieceIds = {},
		flagId = nil,
		claimedAt = workspace:GetServerTimeNow(),
		state = "Active",
	}
	local model = buildFlag(base, group, position)
	model.Parent = getFolder()
	base.flagId = base.id
	bases[base.id] = base
	baseOfGroup[group.id] = base.id
	flagModels[base.id] = model
	group.baseId = base.id

	broadcast(group, nil)
	BaseService.Claimed:Fire(base)
	return base
end

-- District mode: the flag stands in the team's district from the start.
function BaseService.GrantBase(group: Types.GroupData, position: Vector3): Types.BaseData?
	if baseOfGroup[group.id] ~= nil then
		return nil
	end
	return createBase(group, group.leaderId, position)
end

-- Places a base for the player's group. Returns (true, nil) or (false, reasonCode).
function BaseService.ClaimBase(player: Player): (boolean, string?)
	if not open or not config.ClaimEnabled then
		return false, "NotInSession"
	end
	local group = GroupService.GetGroupOf(player)
	if group == nil then
		return false, "NoGroup"
	end
	if baseOfGroup[group.id] ~= nil then
		return false, "AlreadyHasBase"
	end
	if config.LeaderOnlyClaim and group.leaderId ~= player.UserId then
		return false, "NotLeader"
	end
	if player:GetAttribute("CarryingFlag") == true then
		return false, "CarryingFlag" -- set by CaptureFlagService (M14)
	end

	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return false, "NoCharacter"
	end
	if InventoryService.CountItem(player, config.FlagItemId) < 1 then
		return false, "NoFlag"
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
	-- Centre plus four neighbours: a flag on a thin shelf or a cliff edge fails the spread check.
	local hit = GroundProbe.Cast(target.X, target.Z)
	if not hit then
		return false, "NoGround"
	end
	local feetY = root.Position.Y - 3 -- HumanoidRootPart is about 3 studs above the feet
	local lowest, highest = hit.Position.Y, hit.Position.Y
	local spacing = config.SampleSpacing
	local samples: { RaycastResult } = { hit }
	for _, offset in
		{
			Vector3.new(spacing, 0, 0),
			Vector3.new(-spacing, 0, 0),
			Vector3.new(0, 0, spacing),
			Vector3.new(0, 0, -spacing),
		}
	do
		local sample = GroundProbe.Cast(target.X + offset.X, target.Z + offset.Z)
		if not sample then
			return false, "NoGround"
		end
		lowest = math.min(lowest, sample.Position.Y)
		highest = math.max(highest, sample.Position.Y)
		table.insert(samples, sample)
	end
	for _, sample in samples do
		if
			sample.Material == Enum.Material.Water
			or sample.Position.Y <= WorldConfig.SeaLevel + 1
		then
			return false, "NoGround"
		end
		local slope = math.deg(math.acos(math.clamp(sample.Normal.Y, -1, 1)))
		if slope > config.MaxSlopeDegrees then
			return false, "TooSteep"
		end
	end
	if
		highest - lowest > config.MaxHeightSpread
		or math.abs(hit.Position.Y - feetY) > config.MaxPlaceHeightDelta
	then
		return false, "TooSteep"
	end
	for _, other in bases do
		if other.state == "Active" then
			local delta = other.claimPosition - hit.Position
			if Vector3.new(delta.X, 0, delta.Z).Magnitude < config.MinFlagDistance then
				return false, "TooCloseToBase"
			end
		end
	end

	-- Everything validated and nothing above yields: take the flag, then create the base.
	if not InventoryService.RemoveItem(player, config.FlagItemId, 1) then
		return false, "NoFlag"
	end
	createBase(group, player.UserId, hit.Position)
	ActionAnim.Player(player, "Claim")
	return true, nil
end

-- Drops the claim: the flag disappears and the spot can be claimed again by anyone.
function BaseService.ReleaseBase(baseId: string, reason: string): boolean
	local base = bases[baseId]
	if not base or base.state ~= "Active" then
		return false
	end
	base.state = "Released"
	local model = flagModels[baseId]
	if model then
		model:Destroy()
		flagModels[baseId] = nil
	end
	base.flagId = nil
	local group = GroupService.GetGroupById(base.ownerGroupId)
	if baseOfGroup[base.ownerGroupId] == baseId then
		baseOfGroup[base.ownerGroupId] = nil
	end
	if group then
		group.baseId = nil
		broadcast(group, reason)
	end
	BaseService.Released:Fire(base, reason)
	return true
end

-- Owner-only: sets a teammate's level to Builder, Access or None.
function BaseService.SetPermission(
	player: Player,
	targetUserId: number,
	level: string
): (boolean, string?)
	if not open then
		return false, "NotInSession"
	end
	local group = GroupService.GetGroupOf(player)
	local base = if group then BaseService.GetBaseOf(group) else nil
	if not group or not base then
		return false, "NoBase"
	end
	if levelOf(base, player.UserId) ~= "Owner" then
		return false, "NotOwner"
	end
	if
		not SETTABLE[level]
		or targetUserId == player.UserId
		or not table.find(group.members, targetUserId)
	then
		return false, "InvalidTarget"
	end
	if level == "None" then
		base.permissions[targetUserId] = nil
	elseif level == "Access" then
		base.permissions[targetUserId] = "Access"
	else
		base.permissions[targetUserId] = "Builder"
	end
	broadcast(group, nil)
	return true, nil
end

-- A member leaves `group` (server exit, Recruitment Reject / Join): pass Ownership on and Release
-- the base when no original member is left (GDD 8.5). Call it while the player is still in the
-- group. `revoke` also removes the leaver's own access (a recruited player must not keep building
-- in the base they left); a server exit keeps it so a rejoining player is not locked out.
function BaseService.HandleMemberDeparture(group: Types.GroupData, player: Player, revoke: boolean?)
	local base = BaseService.GetBaseOf(group)
	if not base then
		return
	end

	local remaining: { number } = {}
	for _, userId in group.originalMembers do
		local other = Players:GetPlayerByUserId(userId)
		if other and other ~= player and table.find(group.members, userId) then
			table.insert(remaining, userId)
		end
	end
	if #remaining == 0 then
		-- Nobody left in the server: DownService counts down and MatchService then releases the base.
		return
	end

	if levelOf(base, player.UserId) == "Owner" then
		-- The online original member with the highest level (join order breaks ties) takes over,
		-- and is promoted to Builder first if the owner had taken their access away.
		local successor = remaining[1]
		for _, userId in remaining do
			if (RANK[levelOf(base, userId)] or 0) > (RANK[levelOf(base, successor)] or 0) then
				successor = userId
			end
		end
		base.permissions[player.UserId] = "Builder"
		base.permissions[successor] = "Owner"
	end
	if revoke then
		base.permissions[player.UserId] = nil
	end
	-- The leaving player may still be a member here, so refresh the roster once they are gone.
	task.defer(broadcast, group, nil)
end

-- A recruited player joined `group` (Recruitment Join): give them the team's default level and
-- refresh everyone's view of the base.
function BaseService.HandleMemberArrival(group: Types.GroupData, player: Player)
	local base = BaseService.GetBaseOf(group)
	if base and base.permissions[player.UserId] == nil then
		base.permissions[player.UserId] = if config.DefaultMemberLevel == "Access"
			then "Access"
			else "Builder"
	end
	broadcast(group, nil)
end

local function onPlayerLeaving(player: Player)
	local group = GroupService.GetGroupOf(player)
	if group then
		BaseService.HandleMemberDeparture(group, player, false)
	end
end

-- Sends the current base (or "no base") to one player, e.g. after a rejoin.
function BaseService.SendSnapshot(player: Player)
	local group = GroupService.GetGroupOf(player)
	if not group then
		return
	end
	local base = BaseService.GetBaseOf(group)
	local payload: Types.BaseUpdatedPayload = {
		base = if base then buildInfo(base, group, player.UserId) else nil,
	}
	updatedRemote:FireClient(player, payload)
end

function BaseService.Init()
	updatedRemote = Remotes.get("BaseUpdated")
	resultRemote = Remotes.get("BaseResult")
end

function BaseService.Start()
	local claimRemote = Remotes.get("ClaimBaseRequest")
	local permissionRemote = Remotes.get("SetBasePermission")

	claimRemote.OnServerEvent:Connect(function(player: Player)
		if not claimLimiter:check(player) then
			return
		end
		local ok, reason = BaseService.ClaimBase(player)
		respond(player, "Claim", ok, reason)
	end)

	permissionRemote.OnServerEvent:Connect(function(player: Player, userId: unknown, level: unknown)
		if typeof(userId) ~= "number" or typeof(level) ~= "string" or #level > 12 then
			return
		end
		if userId ~= userId or userId % 1 ~= 0 or userId <= 0 then
			return
		end
		if not permissionLimiter:check(player) then
			return
		end
		local ok, reason = BaseService.SetPermission(player, userId, level)
		respond(player, "SetPermission", ok, reason)
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		claimLimiter:clear(player)
		permissionLimiter:clear(player)
		if open then
			onPlayerLeaving(player)
		end
	end)
end

function BaseService.SetOpen(isOpen: boolean)
	open = isOpen
end

-- Session wipe: forget every base and remove the flags.
function BaseService.Reset()
	open = false
	table.clear(bases)
	table.clear(baseOfGroup)
	table.clear(flagModels)
	nextBaseNumber = 0
	local folder = baseFolder
	if folder then
		folder:Destroy()
		baseFolder = nil
	end
end

return BaseService
