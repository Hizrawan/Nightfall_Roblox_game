--!strict
-- CaptureFlagService (M14, GDD 13.2, 19.3.15): the base flag of every active base can be stolen
-- during Raid Active and delivered to a neutral Capture Point.
-- Flow: Home -> (hostile holds the prompt) Carried -> (dies / leaves) Dropped -> (defender touches
-- it, or ReturnSeconds pass) Home. A carrier that stays CaptureSeconds inside a Capture Point
-- captures it: VictoryService records a "CTF" victory for the carrier's group, the target
-- group's base is Released, a Team is split into Solo groups, and every defeated player gets a
-- small starter kit (GDD 13.2, P-15). Everyone else keeps playing; nothing here ends the session.
-- State: one Flag per active base (FlagData in Types), kept in server memory only. The Home flag
-- IS the BaseService flag Model (its Cloth is hidden while the flag is away); a Dropped flag is a
-- separate Model under Workspace/Runtime/CaptureFlags.
-- Carrier rules: WalkSpeed x CarrierSpeedMultiplier; the Player attribute `CarryingFlag` is set so
-- BaseService / BuildingService / StationService can refuse claiming, building and placing without
-- requiring this (higher-level) service.
-- Flags return home automatically when: the raid ends, the carrier leaves the island, falls into
-- the void or enters a safe zone (config), or a dropped flag times out / lands in water.
-- SessionService commands this service (SetOpen / Reset / SendSnapshot).

local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local GroundProbe = require(ServerScriptService.Systems.GroundProbe)
local ActionAnim = require(ServerScriptService.Systems.ActionAnim)
local MoveSpeed = require(ServerScriptService.Systems.MoveSpeed)
local Services = ServerScriptService.Services
local BaseService = require(Services.BaseService)
local CombatService = require(Services.CombatService)
local GroupService = require(Services.GroupService)
local InventoryService = require(Services.InventoryService)
local PhaseService = require(Services.PhaseService)
local VictoryService = require(Services.VictoryService)

local CONFIG = GameConfig.CaptureFlag
local TICK_SECONDS = 0.5

type Flag = {
	data: Types.FlagData,
	baseId: string,
	ownerName: string,
	home: Vector3,
	homeModel: Instance?, -- BaseService flag Model
	homePrompt: ProximityPrompt?,
	droppedModel: Model?,
	carrierBanner: Part?,
	carrierMarker: BillboardGui?,
	carrierPos: Vector3?,
	captureSince: number?,
	progress: number?, -- 0..1 while the carrier stands in a Capture Point
}

local CaptureFlagService = {}

-- Fires (attackerIds: {number}, defenderIds: {number}, targetName: string) after a capture.
-- M16 can count `playersDefeated` / defeats from it; the CTF victory itself goes through
-- VictoryService.Recorded.
CaptureFlagService.Captured = Signal.new()

local flags: { [string]: Flag } = {} -- flagId (= baseId) -> flag
local carrying: { [Player]: string } = {} -- carrier -> flagId
local lastTrigger: { [Player]: number } = {}
local capturePoints: { Vector3 } = {}
local open = false
local folder: Folder? = nil
local remote: RemoteEvent

local function now(): number
	return workspace:GetServerTimeNow()
end

local function flatDistance(a: Vector3, b: Vector3): number
	return Vector2.new(a.X - b.X, a.Z - b.Z).Magnitude
end

local function living(player: Player): (Humanoid?, BasePart?)
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if humanoid and humanoid.Health > 0 and root and root:IsA("BasePart") then
		return humanoid, root
	end
	return nil, nil
end

local function outOfBounds(position: Vector3): boolean
	return position.Y < CONFIG.KillY
		or flatDistance(position, Vector3.zero)
			> WorldConfig.IslandRadius + CONFIG.OutOfBoundsPadding
end

local function getFolder(): Folder
	local existing = folder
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
	local created = Instance.new("Folder")
	created.Name = "CaptureFlags"
	created.Parent = runtime
	folder = created
	return created
end

-- Networking -------------------------------------------------------------------------------

local function buildFlagInfos(forPlayer: Player): { Types.FlagInfo }
	local myGroup = GroupService.GetGroupOf(forPlayer)
	local list: { Types.FlagInfo } = {}
	for _, flag in flags do
		local data = flag.data
		local carrierName: string? = nil
		if data.carrierId then
			local carrier = Players:GetPlayerByUserId(data.carrierId)
			if carrier then
				carrierName = carrier.DisplayName
			end
		end
		table.insert(list, {
			id = data.id,
			ownerName = flag.ownerName,
			state = data.state,
			carrierName = carrierName,
			position = data.position,
			mine = myGroup ~= nil and myGroup.id == data.ownerGroupId,
			returnsAt = if data.state == "Dropped" and data.droppedAt
				then data.droppedAt + CONFIG.ReturnSeconds
				else nil,
		})
	end
	return list
end

local function sendTo(player: Player, event: Types.FlagEvent?)
	local carriedId = carrying[player]
	local carried = if carriedId then flags[carriedId] else nil
	local payload: Types.FlagUpdatePayload = {
		flags = buildFlagInfos(player),
		capturePoints = capturePoints,
		captureRadius = CONFIG.CapturePointRadius,
		carrying = carriedId,
		captureProgress = if carried then carried.progress else nil,
		event = event,
	}
	remote:FireClient(player, payload)
end

local function broadcast(event: Types.FlagEvent?)
	for _, player in Players:GetPlayers() do
		sendTo(player, event)
	end
end

-- Visuals ----------------------------------------------------------------------------------

local function makePrompt(
	flag: Flag,
	actionKey: string,
	onTriggered: (Player) -> ()
): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "FlagPrompt"
	prompt.ActionText = Locale.get(actionKey)
	prompt.ObjectText = Locale.format("ctf.flagOf", flag.ownerName)
	prompt.HoldDuration = CONFIG.PromptHoldSeconds
	prompt.MaxActivationDistance = CONFIG.PromptDistance
	prompt.RequiresLineOfSight = false
	prompt.Triggered:Connect(onTriggered)
	return prompt
end

local function makeLabel(text: string, adornee: Instance, offset: Vector3): BillboardGui
	local gui = Instance.new("BillboardGui")
	gui.Adornee = adornee :: any
	gui.AlwaysOnTop = true
	gui.Size = UDim2.fromOffset(200, 28)
	gui.StudsOffsetWorldSpace = offset
	gui.MaxDistance = 2000
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextScaled = true
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = Color3.fromRGB(255, 215, 90)
	label.TextStrokeTransparency = 0.4
	label.Parent = gui
	return gui
end

-- The Home flag is the BaseService flag: hide its cloth while the flag is away.
local function setHomeState(flag: Flag, atHome: boolean)
	local model = flag.homeModel
	if model then
		local cloth = model:FindFirstChild("Cloth")
		if cloth and cloth:IsA("BasePart") then
			cloth.Transparency = if atHome then 0 else 1
		end
	end
	local prompt = flag.homePrompt
	if prompt then
		prompt.Enabled = atHome
	end
end

local function destroyDropped(flag: Flag)
	local model = flag.droppedModel
	if model then
		model:Destroy()
		flag.droppedModel = nil
	end
end

local function createDropped(flag: Flag, onTriggered: (Player) -> ())
	destroyDropped(flag)
	local ground = flag.data.position
	local model = Instance.new("Model")
	model.Name = "DroppedFlag"

	local pole = Instance.new("Part")
	pole.Name = "Pole"
	pole.Size = Vector3.new(0.6, 8, 0.6)
	pole.CFrame = CFrame.new(ground + Vector3.new(0, 4, 0))
	pole.Color = Color3.fromRGB(90, 80, 70)
	pole.Material = Enum.Material.Wood
	pole.Anchored = true
	pole.CanCollide = false
	pole.CanTouch = false
	pole.Parent = model

	local cloth = Instance.new("Part")
	cloth.Name = "Cloth"
	cloth.Size = Vector3.new(0.2, 3, 4.5)
	cloth.CFrame = CFrame.new(ground + Vector3.new(0, 6.2, 2.4))
	cloth.Color = Color3.fromRGB(200, 60, 60)
	cloth.Material = Enum.Material.Neon
	cloth.Anchored = true
	cloth.CanCollide = false
	cloth.CanTouch = false
	cloth.CanQuery = false
	cloth.Parent = model

	local attachment = Instance.new("Attachment")
	attachment.Position = Vector3.new(0, -2, 0)
	attachment.Parent = pole
	makePrompt(flag, "ctf.prompt.dropped", onTriggered).Parent = attachment
	makeLabel(Locale.format("ctf.flagOf", flag.ownerName), pole, Vector3.new(0, 6, 0)).Parent = pole

	model.PrimaryPart = pole
	model:SetAttribute("FlagId", flag.data.id)
	model:SetAttribute("OwnerGroupId", flag.data.ownerGroupId)
	model:SetAttribute("IslandId", WorldConfig.IslandId)
	CollectionService:AddTag(model, "DroppedFlag")
	model.Parent = getFolder()
	flag.droppedModel = model
end

local function setCarrierSpeed(player: Player, carrier: boolean)
	-- MoveSpeed owns WalkSpeed (MovementService sprint and this penalty multiply together).
	MoveSpeed.SetModifier(player, "flag", if carrier then CONFIG.CarrierSpeedMultiplier else nil)
end

-- A banner on the carrier's back and a marker over their head (visible to everyone, GDD 13.2).
local function attachCarrierVisuals(flag: Flag, player: Player)
	local character = player.Character
	if not character then
		return
	end
	local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
	local head = character:FindFirstChild("Head")
	if torso and torso:IsA("BasePart") then
		local banner = Instance.new("Part")
		banner.Name = "CarriedFlag"
		banner.Size = Vector3.new(0.3, 5, 3.5)
		banner.Color = Color3.fromRGB(200, 60, 60)
		banner.Material = Enum.Material.Neon
		banner.Massless = true
		banner.CanCollide = false
		banner.CanTouch = false
		banner.CanQuery = false
		banner.CFrame = torso.CFrame * CFrame.new(0, 2, 1.1)
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = torso
		weld.Part1 = banner
		weld.Parent = banner
		banner.Parent = character
		flag.carrierBanner = banner
	end
	if head and head:IsA("BasePart") then
		local marker =
			makeLabel(Locale.format("ctf.marker", flag.ownerName), head, Vector3.new(0, 3.5, 0))
		marker.Name = "CarrierMarker"
		marker.Parent = head
		flag.carrierMarker = marker
	end
end

-- Releases the carrier (speed, attribute, visuals). Leaves the flag's own state to the caller.
local function clearCarrier(flag: Flag)
	local userId = flag.data.carrierId
	local player = if userId then Players:GetPlayerByUserId(userId) else nil
	if player then
		carrying[player] = nil
		player:SetAttribute("CarryingFlag", nil)
		setCarrierSpeed(player, false)
	end
	if flag.carrierBanner then
		flag.carrierBanner:Destroy()
		flag.carrierBanner = nil
	end
	if flag.carrierMarker then
		flag.carrierMarker:Destroy()
		flag.carrierMarker = nil
	end
	flag.data.carrierId = nil
	flag.captureSince = nil
	flag.progress = nil
	flag.carrierPos = nil
end

-- Flag state changes -----------------------------------------------------------------------

local function returnFlag(flag: Flag, reason: string)
	local wasAway = flag.data.state ~= "Home"
	clearCarrier(flag)
	destroyDropped(flag)
	flag.data.state = "Home"
	flag.data.position = flag.home
	flag.data.droppedAt = nil
	setHomeState(flag, true)
	if wasAway then
		broadcast({ kind = "Returned", owner = flag.ownerName, reason = reason })
	end
end

-- Removes a flag for good (base released, captured or wiped). Frees its carrier first.
local function removeFlag(flag: Flag)
	clearCarrier(flag)
	destroyDropped(flag)
	if flag.homePrompt then
		flag.homePrompt:Destroy()
		flag.homePrompt = nil
	end
	flags[flag.data.id] = nil
end

-- Can the player reach the flag right now? (Server-side distance check, never the prompt's.)
local function inReach(flag: Flag, player: Player): boolean
	local _, root = living(player)
	if not root then
		return false
	end
	local position = flag.data.position
	return flatDistance(root.Position, position) <= CONFIG.PickupDistance
		and math.abs(root.Position.Y - position.Y) <= CONFIG.PickupMaxHeight
end

-- Hostile player takes a Home / Dropped flag. Returns nil on success or a stable reason code.
local function pickup(flag: Flag, player: Player): string?
	if not open or not CONFIG.Enabled or flags[flag.data.id] ~= flag then
		return "NotAvailable"
	end
	if not PhaseService.IsRaidActive() then
		return "NotRaid"
	end
	local group = GroupService.GetGroupOf(player)
	if not group then
		return "NoGroup"
	end
	if group.id == flag.data.ownerGroupId then
		return "OwnFlag"
	end
	if carrying[player] ~= nil then
		return "AlreadyCarrying"
	end
	if flag.data.state == "Carried" then
		return "NotAvailable"
	end
	local _, root = living(player)
	if not root then
		return "NoCharacter"
	end
	if not inReach(flag, player) then
		return "TooFar"
	end

	-- Everything validated and nothing below yields.
	destroyDropped(flag)
	flag.data.state = "Carried"
	flag.data.carrierId = player.UserId
	flag.data.droppedAt = nil
	flag.data.position = root.Position
	flag.carrierPos = root.Position
	flag.captureSince = nil
	flag.progress = nil
	carrying[player] = flag.data.id
	player:SetAttribute("CarryingFlag", true)
	setHomeState(flag, false)
	setCarrierSpeed(player, true)
	attachCarrierVisuals(flag, player)
	ActionAnim.Player(player, "Interact")
	broadcast({ kind = "Taken", actor = player.DisplayName, owner = flag.ownerName })
	return nil
end

-- One prompt for everybody: defenders return a dropped flag, hostile players take it.
local function interact(flag: Flag, player: Player)
	local last = lastTrigger[player]
	if last and os.clock() - last < CONFIG.TriggerCooldown then
		return
	end
	lastTrigger[player] = os.clock()
	if flags[flag.data.id] ~= flag then
		return
	end
	local group = GroupService.GetGroupOf(player)
	if group and group.id == flag.data.ownerGroupId then
		if flag.data.state == "Dropped" and open and inReach(flag, player) then
			returnFlag(flag, "Defender")
		else
			sendTo(player, { kind = "Denied", reason = "OwnFlag" })
		end
		return
	end
	local reason = pickup(flag, player)
	if reason then
		sendTo(player, { kind = "Denied", reason = reason })
	end
end

-- Drops the flag where the carrier was. In water, outside the island or in the void it just
-- returns home (GDD 19.3.15: flag outside the map auto-returns).
local function dropFlag(flag: Flag, position: Vector3)
	local ground = GroundProbe.Cast(position.X, position.Z)
	if
		not ground
		or outOfBounds(position)
		or ground.Material == Enum.Material.Water
		or ground.Position.Y <= WorldConfig.SeaLevel
	then
		returnFlag(flag, "Lost")
		return
	end
	local carrierName = "?"
	local userId = flag.data.carrierId
	local carrier = if userId then Players:GetPlayerByUserId(userId) else nil
	if carrier then
		carrierName = carrier.DisplayName
	end
	clearCarrier(flag)
	flag.data.state = "Dropped"
	flag.data.position = ground.Position
	flag.data.droppedAt = now()
	setHomeState(flag, false)
	createDropped(flag, function(player: Player)
		interact(flag, player)
	end)
	broadcast({ kind = "Dropped", actor = carrierName, owner = flag.ownerName })
end

-- Capture: the carrier's group wins, the owner's group is defeated (GDD 13.2).
local function capture(flag: Flag, carrier: Player)
	local attackerGroup = GroupService.GetGroupOf(carrier)
	local targetGroup = GroupService.GetGroupById(flag.data.ownerGroupId)
	local attackerName = if attackerGroup then attackerGroup.name else carrier.DisplayName
	local targetName = flag.ownerName
	local attackerIds: { number } = if attackerGroup
		then table.clone(attackerGroup.members)
		else { carrier.UserId }
	local defenderIds: { number } = if targetGroup then table.clone(targetGroup.members) else {}
	local defenders: { Player } = if targetGroup
		then GroupService.GetMemberPlayers(targetGroup)
		else {}
	local baseId = flag.baseId

	ActionAnim.Player(carrier, "Capture")
	removeFlag(flag) -- also frees the carrier
	VictoryService.Record(
		"CTF",
		attackerIds,
		{ winnerName = attackerName, targetName = targetName }
	)
	-- Release first: it still needs the owner group to notify its members.
	BaseService.ReleaseBase(baseId, "Captured")
	if targetGroup then
		GroupService.SplitToSolos(targetGroup)
	end
	local kit = CONFIG.DefeatKit :: { [string]: number }
	for _, player in defenders do
		for itemId, qty in kit do
			InventoryService.AddItem(player, itemId, qty)
		end
	end
	CaptureFlagService.Captured:Fire(attackerIds, defenderIds, targetName)
	broadcast({ kind = "Captured", actor = attackerName, owner = targetName, target = targetName })
	for _, player in defenders do
		sendTo(player, { kind = "Defeated" })
	end
end

-- Per-tick checks ----------------------------------------------------------------------------

local function tickCarried(flag: Flag, raid: boolean)
	local userId = flag.data.carrierId
	local carrier = if userId then Players:GetPlayerByUserId(userId) else nil
	local root: BasePart? = nil
	if carrier then
		local _, found = living(carrier)
		root = found
	end
	if not carrier or not root then
		dropFlag(flag, flag.carrierPos or flag.home) -- died, left or has no character
		return
	end
	local position = root.Position
	flag.carrierPos = position
	flag.data.position = position
	if not raid then
		returnFlag(flag, "NightEnd")
		return
	end
	if outOfBounds(position) then
		returnFlag(flag, "OutOfBounds")
		return
	end
	local zone = WorldConfig.ZoneAt(position.X, position.Z)
	if CONFIG.ReturnWhenCarrierInSafeZone and zone and zone.Safe then
		returnFlag(flag, "SafeZone")
		return
	end

	local inside = false
	for _, point in capturePoints do
		if flatDistance(position, point) <= CONFIG.CapturePointRadius then
			inside = true
			break
		end
	end
	if inside then
		local since = flag.captureSince or now()
		flag.captureSince = since
		local progress = math.clamp((now() - since) / CONFIG.CaptureSeconds, 0, 1)
		if progress >= 1 then
			capture(flag, carrier)
			return
		end
		flag.progress = progress
		sendTo(carrier, nil)
	elseif flag.captureSince ~= nil then
		flag.captureSince = nil
		flag.progress = nil
		sendTo(carrier, nil)
	end
end

local function tickDropped(flag: Flag, raid: boolean)
	if not raid then
		returnFlag(flag, "NightEnd")
		return
	end
	if outOfBounds(flag.data.position) then
		returnFlag(flag, "OutOfBounds")
		return
	end
	local droppedAt = flag.data.droppedAt or now()
	if now() - droppedAt >= CONFIG.ReturnSeconds then
		returnFlag(flag, "Timeout")
		return
	end
	-- A defender who walks over it returns it at once.
	local owner = GroupService.GetGroupById(flag.data.ownerGroupId)
	if not owner then
		return
	end
	for _, member in GroupService.GetMemberPlayers(owner) do
		local _, root = living(member)
		if
			root
			and flatDistance(root.Position, flag.data.position) <= CONFIG.DefenderTouchRadius
			and math.abs(root.Position.Y - flag.data.position.Y) <= CONFIG.PickupMaxHeight
		then
			returnFlag(flag, "Defender")
			return
		end
	end
end

local function tick()
	if not open then
		return
	end
	local raid = PhaseService.IsRaidActive()
	local list: { Flag } = {}
	for _, flag in flags do
		table.insert(list, flag)
	end
	for _, flag in list do
		if flags[flag.data.id] == flag then
			if flag.data.state == "Carried" then
				tickCarried(flag, raid)
			elseif flag.data.state == "Dropped" then
				tickDropped(flag, raid)
			end
		end
	end
end

-- Flag lifecycle (bases) ---------------------------------------------------------------------

local function createFlag(base: Types.BaseData)
	if not CONFIG.Enabled or flags[base.id] then
		return
	end
	local group = GroupService.GetGroupById(base.ownerGroupId)
	if not group then
		return
	end
	local flag: Flag = {
		data = {
			id = base.id,
			ownerGroupId = base.ownerGroupId,
			state = "Home",
			carrierId = nil,
			position = base.claimPosition,
			droppedAt = nil,
		},
		baseId = base.id,
		ownerName = group.name,
		home = base.claimPosition,
		homeModel = nil,
		homePrompt = nil,
		droppedModel = nil,
		carrierBanner = nil,
		carrierMarker = nil,
		carrierPos = nil,
		captureSince = nil,
		progress = nil,
	}
	local model = BaseService.GetFlagModel(base.id)
	flag.homeModel = model
	local pole = if model then model:FindFirstChild("Pole") else nil
	if pole and pole:IsA("BasePart") then
		local attachment = Instance.new("Attachment")
		attachment.Name = "CaptureFlagAnchor"
		attachment.Position = Vector3.new(0, -4, 0) -- about 3 studs above the ground
		attachment.Parent = pole
		local prompt = makePrompt(flag, "ctf.prompt.take", function(player: Player)
			interact(flag, player)
		end)
		prompt.Parent = attachment
		flag.homePrompt = prompt
	else
		warn(`[CaptureFlagService] base {base.id} has no flag model; its flag cannot be taken`)
	end
	flags[flag.data.id] = flag
	broadcast(nil)
end

local function onReleased(base: Types.BaseData)
	local flag = flags[base.id]
	if flag then
		removeFlag(flag)
		broadcast(nil)
	end
end

local function onPhaseChanged(phase: Types.PhaseState)
	if phase.name == "RaidActive" then
		return
	end
	-- The raid is over: every flag that is away goes home (GDD 13.2).
	for _, flag in flags do
		if flag.data.state ~= "Home" then
			returnFlag(flag, "NightEnd")
		end
	end
end

local function onPlayerKilled(victim: Player)
	local flagId = carrying[victim]
	local flag = if flagId then flags[flagId] else nil
	if not flag then
		return
	end
	local _, root = living(victim)
	local character = victim.Character
	local deadRoot = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local position = flag.carrierPos or flag.home
	if root then
		position = root.Position
	elseif deadRoot and deadRoot:IsA("BasePart") then
		position = deadRoot.Position
	end
	dropFlag(flag, position)
end

local function onPlayerRemoving(player: Player)
	local flagId = carrying[player]
	local flag = if flagId then flags[flagId] else nil
	if flag then
		local _, root = living(player)
		dropFlag(flag, if root then root.Position else (flag.carrierPos or flag.home))
	end
	carrying[player] = nil
	lastTrigger[player] = nil
end

-- Capture Points (neutral zones from WorldConfig) --------------------------------------------

local function buildCapturePoints()
	table.clear(capturePoints)
	for _, zone in WorldConfig.Zones do
		if zone.Kind ~= "CapturePoint" then
			continue
		end
		local x, z = zone.Center.X, zone.Center.Y
		local hit = GroundProbe.Cast(x, z)
		local y = if hit then hit.Position.Y else 10
		local centre = Vector3.new(x, y, z)
		table.insert(capturePoints, centre)

		local model = Instance.new("Model")
		model.Name = "CapturePoint"
		local radius = CONFIG.CapturePointRadius

		local ring = Instance.new("Part")
		ring.Name = "Ring"
		ring.Shape = Enum.PartType.Cylinder
		ring.Size = Vector3.new(0.4, radius * 2, radius * 2)
		ring.CFrame = CFrame.new(centre + Vector3.new(0, 0.3, 0)) * CFrame.Angles(0, 0, math.pi / 2)
		ring.Color = zone.Color
		ring.Material = Enum.Material.Neon
		ring.Transparency = 0.85
		ring.Anchored = true
		ring.CanCollide = false
		ring.CanTouch = false
		ring.CanQuery = false
		ring.Parent = model

		local beacon = Instance.new("Part")
		beacon.Name = "Beacon"
		beacon.Size = Vector3.new(2, 60, 2)
		beacon.CFrame = CFrame.new(centre + Vector3.new(0, 30, 0))
		beacon.Color = zone.Color
		beacon.Material = Enum.Material.Neon
		beacon.Transparency = 0.5
		beacon.Anchored = true
		beacon.CanCollide = false
		beacon.CanTouch = false
		beacon.CanQuery = false
		beacon.Parent = model

		local sign = makeLabel(Locale.get("ctf.capturePoint"), beacon, Vector3.new(0, 34, 0))
		sign.Parent = beacon

		model:SetAttribute("IslandId", WorldConfig.IslandId)
		CollectionService:AddTag(model, "CapturePoint")
		model.Parent = getFolder()
	end
end

-- Lifecycle / SessionService API ---------------------------------------------------------------

function CaptureFlagService.Init()
	remote = Remotes.get("FlagUpdate")
end

function CaptureFlagService.Start()
	BaseService.Claimed:Connect(createFlag)
	BaseService.Released:Connect(onReleased)
	PhaseService.PhaseChanged:Connect(onPhaseChanged)
	CombatService.PlayerKilled:Connect(onPlayerKilled)
	Players.PlayerRemoving:Connect(onPlayerRemoving)

	while true do
		task.wait(TICK_SECONDS)
		local ok, err = pcall(tick)
		if not ok then
			warn("[CaptureFlagService] tick error: " .. tostring(err))
		end
	end
end

function CaptureFlagService.SetOpen(isOpen: boolean)
	if open == isOpen then
		return
	end
	open = isOpen
	if isOpen then
		if CONFIG.Enabled then
			buildCapturePoints()
		end
		broadcast(nil)
	else
		-- Session over: free every carrier. Flags themselves go at the wipe.
		for _, flag in flags do
			if flag.data.state ~= "Home" then
				returnFlag(flag, "SessionEnd")
			end
		end
	end
end

function CaptureFlagService.SendSnapshot(player: Player)
	sendTo(player, nil)
end

function CaptureFlagService.IsCarrier(player: Player): boolean
	return carrying[player] ~= nil
end

-- Session wipe: forget every flag and remove the Capture Points.
function CaptureFlagService.Reset()
	open = false
	local list: { Flag } = {}
	for _, flag in flags do
		table.insert(list, flag)
	end
	for _, flag in list do
		removeFlag(flag)
	end
	table.clear(flags)
	table.clear(carrying)
	table.clear(lastTrigger)
	table.clear(capturePoints)
	local existing = folder
	if existing then
		existing:Destroy()
		folder = nil
	end
	for _, player in Players:GetPlayers() do
		player:SetAttribute("CarryingFlag", nil)
	end
	broadcast(nil)
end

return CaptureFlagService
