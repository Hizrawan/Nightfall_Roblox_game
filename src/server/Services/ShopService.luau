--!strict
-- ShopService (lobby hub): the Robux cosmetic shop and the state the hub UI shows.
--   * Items come from ShopConfig: Developer Products and a Game Pass (paid, Roblox sets the price)
--     and titles unlocked for free by daily-mission stars. Cosmetics only (GDD 17): titles (a name
--     tag over the head) and trails; they never touch gameplay and are not inventory, so death and
--     the session wipe cannot remove them.
--   * Purchases: the client only asks (HubAction "Buy"); the server prompts the purchase and grants
--     the item in MarketplaceService.ProcessReceipt, answering Granted only after the profile is
--     durably saved (otherwise NotProcessedYet and Roblox retries; PurchaseIds make a retry safe).
--     Game Pass ownership is also re-checked when a player joins.
--   * Studio only: Buy on an item whose product / pass id is still 0 grants it for free, to test
--     the UI without Creator Dashboard setup.
-- Remotes: HubState (S->C, whole state), HubAction (C->S: Buy / Equip / Unequip / Refresh).
-- Mission completion and star unlocks arrive here from MissionService and are pushed as notices.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local ShopConfig = require(ReplicatedStorage.Shared.ShopConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Types = require(ReplicatedStorage.Shared.Types)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local Services = ServerScriptService.Services
local MissionService = require(Services.MissionService)
local PlayerProfileService = require(Services.PlayerProfileService)

local ShopService = {}

local limiter = RateLimiter.new(8, 5)
local stateRemote: RemoteEvent
local actionRemote: RemoteEvent
local prices: { [string]: number } = {} -- item id -> real Robux price
local productItem: { [number]: string } = {} -- ProductId -> item id
local passItem: { [number]: string } = {} -- GamePassId -> item id
local pendingSend: { [Player]: Types.HubNotice? | boolean } = {} -- true = send without notice
local cosmeticConnections: { [Player]: RBXScriptConnection } = {}

for _, item in ShopConfig.Items do
	if item.Source == "Product" and (item.ProductId or 0) > 0 then
		productItem[item.ProductId :: number] = item.Id
	elseif item.Source == "GamePass" and (item.GamePassId or 0) > 0 then
		passItem[item.GamePassId :: number] = item.Id
	end
end

local function isConfigured(item: ShopConfig.Item): boolean
	if item.Source == "Product" then
		return (item.ProductId or 0) > 0
	elseif item.Source == "GamePass" then
		return (item.GamePassId or 0) > 0
	end
	return true -- Stars items are always unlockable
end

-- State ---------------------------------------------------------------------------------------

local function buildState(player: Player, notice: Types.HubNotice?): Types.HubStatePayload
	local available = PlayerProfileService.IsAvailable(player)
	local equipped = PlayerProfileService.GetEquipped(player)
	local items: { Types.HubItem } = {}
	for _, item in ShopConfig.Items do
		local entry: Types.HubItem = {
			id = item.Id,
			kind = item.Kind,
			source = item.Source,
			priceRobux = prices[item.Id] or item.PriceHint,
			available = available and isConfigured(item),
			owned = PlayerProfileService.Owns(player, item.Id),
			equipped = equipped[item.Kind] == item.Id,
			starsRequired = item.StarsRequired,
		}
		table.insert(items, entry)
	end
	return {
		profileAvailable = available,
		items = items,
		missions = MissionService.GetMissions(player),
		stars = PlayerProfileService.GetStars(player),
		resetsIn = MissionService.SecondsUntilReset(),
		notice = notice,
	}
end

local function sendNow(player: Player, notice: Types.HubNotice?)
	stateRemote:FireClient(player, buildState(player, notice))
end

-- Progress events arrive in bursts (gathering): coalesce them to one update per tick.
local function queueSend(player: Player, notice: Types.HubNotice?)
	local existing = pendingSend[player]
	if notice or existing == nil then
		pendingSend[player] = notice or true
	end
end

-- Cosmetics on the character ---------------------------------------------------------------------

local function clearCosmetics(character: Model)
	for _, child in character:GetDescendants() do
		if child:GetAttribute("ShopCosmetic") == true then
			child:Destroy()
		end
	end
end

local function applyCosmetics(player: Player, character: Model)
	clearCosmetics(character)
	local equipped = PlayerProfileService.GetEquipped(player)
	local head = character:FindFirstChild("Head")
	local root = character:FindFirstChild("HumanoidRootPart")

	local title = if equipped.Title then ShopConfig.GetItem(equipped.Title) else nil
	if
		title
		and title.Text
		and head
		and head:IsA("BasePart")
		and PlayerProfileService.Owns(player, title.Id)
	then
		local gui = Instance.new("BillboardGui")
		gui.Name = "TitleTag"
		gui.Adornee = head
		gui.Size = UDim2.fromOffset(160, 22)
		gui.StudsOffsetWorldSpace = Vector3.new(0, 3.4, 0)
		gui.MaxDistance = 70
		gui:SetAttribute("ShopCosmetic", true)
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Text = title.Text
		label.TextScaled = true
		label.Font = Enum.Font.GothamBold
		label.TextColor3 = title.Color
		label.TextStrokeTransparency = 0.5
		label.Parent = gui
		gui.Parent = head
	end

	local trail = if equipped.Trail then ShopConfig.GetItem(equipped.Trail) else nil
	if trail and root and root:IsA("BasePart") and PlayerProfileService.Owns(player, trail.Id) then
		local top = Instance.new("Attachment")
		top.Name = "TrailTop"
		top.Position = Vector3.new(0, 1.2, 0)
		top:SetAttribute("ShopCosmetic", true)
		top.Parent = root
		local bottom = Instance.new("Attachment")
		bottom.Name = "TrailBottom"
		bottom.Position = Vector3.new(0, -1.2, 0)
		bottom:SetAttribute("ShopCosmetic", true)
		bottom.Parent = root
		local effect = Instance.new("Trail")
		effect.Attachment0 = top
		effect.Attachment1 = bottom
		effect.Color = ColorSequence.new(trail.Color)
		effect.Transparency = NumberSequence.new(0.2, 1)
		effect.Lifetime = 0.8
		effect.LightEmission = 0.6
		effect:SetAttribute("ShopCosmetic", true)
		effect.Parent = root
	end
end

local function refreshCosmetics(player: Player)
	local character = player.Character
	if character then
		applyCosmetics(player, character)
	end
end

-- Granting -----------------------------------------------------------------------------------

local function equipIfEmpty(player: Player, item: ShopConfig.Item)
	if PlayerProfileService.GetEquipped(player)[item.Kind] == nil then
		PlayerProfileService.SetEquipped(player, item.Kind, item.Id)
	end
end

-- Titles unlocked by mission stars are free: grant every one that is now reachable.
local function checkStarUnlocks(player: Player)
	local stars = PlayerProfileService.GetStars(player)
	for _, item in ShopConfig.Items do
		if
			item.Source == "Stars"
			and stars >= (item.StarsRequired or math.huge)
			and not PlayerProfileService.Owns(player, item.Id)
		then
			if PlayerProfileService.Grant(player, item.Id, nil) then
				equipIfEmpty(player, item)
				queueSend(player, { kind = "Unlocked", itemId = item.Id })
				refreshCosmetics(player)
			end
		end
	end
end

local function grantPurchase(player: Player, item: ShopConfig.Item, purchaseId: string?): boolean
	if not PlayerProfileService.Grant(player, item.Id, purchaseId) then
		return false
	end
	equipIfEmpty(player, item)
	if not PlayerProfileService.Save(player) then
		return false
	end
	refreshCosmetics(player)
	queueSend(player, { kind = "Purchased", itemId = item.Id })
	return true
end

local function syncGamePasses(player: Player)
	for passId, itemId in passItem do
		local item = ShopConfig.GetItem(itemId)
		if item and not PlayerProfileService.Owns(player, itemId) then
			local ok, owns = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, passId)
			end)
			if ok and owns then
				PlayerProfileService.Grant(player, itemId, nil)
				equipIfEmpty(player, item)
			end
		end
	end
end

local function onProfileLoaded(player: Player)
	if PlayerProfileService.IsAvailable(player) then
		syncGamePasses(player)
		checkStarUnlocks(player)
	end
	refreshCosmetics(player)
	queueSend(player, nil)
end

-- Actions from the client ---------------------------------------------------------------------

local function handleAction(player: Player, action: string, itemId: string?)
	if action == "Refresh" then
		sendNow(player, nil)
		return
	end
	local item = if itemId then ShopConfig.GetItem(itemId) else nil
	if not item then
		sendNow(player, { kind = "Error", reason = "Unknown" })
		return
	end
	if not PlayerProfileService.IsAvailable(player) then
		sendNow(player, { kind = "Error", reason = "NoProfile" })
		return
	end

	if action == "Buy" then
		if PlayerProfileService.Owns(player, item.Id) then
			sendNow(player, { kind = "Error", reason = "AlreadyOwned", itemId = item.Id })
		elseif item.Source == "Stars" then
			sendNow(player, { kind = "Error", reason = "NotAvailable", itemId = item.Id })
		elseif not isConfigured(item) then
			if RunService:IsStudio() then
				grantPurchase(player, item, nil) -- Studio test: free unlock
			else
				sendNow(player, { kind = "Error", reason = "NotAvailable", itemId = item.Id })
			end
		elseif item.Source == "Product" then
			MarketplaceService:PromptProductPurchase(player, item.ProductId :: number)
		else
			MarketplaceService:PromptGamePassPurchase(player, item.GamePassId :: number)
		end
	elseif action == "Equip" then
		if not PlayerProfileService.Owns(player, item.Id) then
			sendNow(player, { kind = "Error", reason = "NotOwned", itemId = item.Id })
			return
		end
		PlayerProfileService.SetEquipped(player, item.Kind, item.Id)
		refreshCosmetics(player)
		sendNow(player, nil)
	elseif action == "Unequip" then
		if PlayerProfileService.GetEquipped(player)[item.Kind] == item.Id then
			PlayerProfileService.SetEquipped(player, item.Kind, nil)
			refreshCosmetics(player)
		end
		sendNow(player, nil)
	end
end

-- Real prices (cached once); the config hint is shown until they load.
local function loadPrices()
	for _, item in ShopConfig.Items do
		local infoType = if item.Source == "Product"
			then Enum.InfoType.Product
			else Enum.InfoType.GamePass
		local id = if item.Source == "Product"
			then item.ProductId
			elseif item.Source == "GamePass" then item.GamePassId
			else nil
		if id and id > 0 then
			task.spawn(function()
				local ok, info = pcall(function()
					return MarketplaceService:GetProductInfo(id, infoType)
				end)
				if ok and type(info) == "table" and type(info.PriceInRobux) == "number" then
					prices[item.Id] = info.PriceInRobux
				end
			end)
		end
	end
end

-- The shop kiosk on the lobby platform: a counter with a sign and a prompt. The client opens the
-- hub when it triggers (ProximityPromptService.PromptTriggered, attribute "HubKiosk").
local KIOSK_OFFSET = Vector3.new(34, 0, 12) -- from the lobby centre, east of the spawn pad

local function lobbyFolder(): Folder
	local world = workspace:FindFirstChild("World")
	if not world then
		local created = Instance.new("Folder")
		created.Name = "World"
		created.Parent = workspace
		world = created
	end
	local lobby = world:FindFirstChild("Lobby")
	if not lobby then
		local created = Instance.new("Folder")
		created.Name = "Lobby"
		created.Parent = world
		lobby = created
	end
	return lobby :: Folder
end

local function buildKiosk()
	local folder = lobbyFolder()
	if folder:FindFirstChild("ShopKiosk") then
		return
	end
	local base = WorldConfig.Lobby.Center + KIOSK_OFFSET -- the platform surface
	local model = Instance.new("Model")
	model.Name = "ShopKiosk"

	local function part(
		name: string,
		size: Vector3,
		offset: Vector3,
		color: Color3,
		material: Enum.Material
	): Part
		local created = Instance.new("Part")
		created.Name = name
		created.Size = size
		created.CFrame = CFrame.new(base + offset) * CFrame.Angles(0, math.rad(-90), 0) -- faces the spawn pad (-X)
		created.Anchored = true
		created.Color = color
		created.Material = material
		created.TopSurface = Enum.SurfaceType.Smooth
		created.BottomSurface = Enum.SurfaceType.Smooth
		created.Parent = model
		return created
	end

	local counter = part(
		"Counter",
		Vector3.new(8, 3.5, 3),
		Vector3.new(0, 1.75, 0),
		Color3.fromRGB(120, 85, 55),
		Enum.Material.Wood
	)
	part(
		"BackPanel",
		Vector3.new(8, 8, 0.6),
		Vector3.new(2.2, 4, 0),
		Color3.fromRGB(60, 62, 75),
		Enum.Material.Metal
	)
	part(
		"Awning",
		Vector3.new(9, 0.6, 6),
		Vector3.new(0.8, 8.4, 0),
		Color3.fromRGB(200, 70, 60),
		Enum.Material.Fabric
	)
	local sign = part(
		"Sign",
		Vector3.new(8, 1.6, 0.4),
		Vector3.new(0, 10, 0),
		Color3.fromRGB(255, 190, 70),
		Enum.Material.Neon
	)
	sign.CanCollide = false

	local gui = Instance.new("BillboardGui")
	gui.Name = "KioskSign"
	gui.Adornee = sign
	gui.AlwaysOnTop = true
	gui.Size = UDim2.fromOffset(300, 40)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 2.2, 0)
	gui.MaxDistance = 250
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = Locale.get("hub.kiosk")
	label.TextScaled = true
	label.Font = Enum.Font.GothamBold
	label.TextColor3 = Color3.fromRGB(255, 220, 120)
	label.TextStrokeTransparency = 0.3
	label.Parent = gui
	gui.Parent = sign

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "HubPrompt"
	prompt.ActionText = Locale.get("hub.open")
	prompt.ObjectText = Locale.get("hub.title")
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 14
	prompt.RequiresLineOfSight = false
	prompt:SetAttribute("HubKiosk", true)
	prompt.Parent = counter

	model.PrimaryPart = counter
	model.Parent = folder
end

function ShopService.Init()
	stateRemote = Remotes.get("HubState")
	actionRemote = Remotes.get("HubAction")
end

function ShopService.Start()
	buildKiosk()
	loadPrices()

	MarketplaceService.ProcessReceipt = function(
		info: { [string]: any }
	): Enum.ProductPurchaseDecision
		local player = Players:GetPlayerByUserId(info.PlayerId)
		if not player then
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		local itemId = productItem[info.ProductId]
		local item = if itemId then ShopConfig.GetItem(itemId) else nil
		if not item then
			warn("[ShopService] receipt for an unknown product " .. tostring(info.ProductId))
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		local purchaseId = tostring(info.PurchaseId)
		if PlayerProfileService.IsPurchaseStored(player, purchaseId) then
			return Enum.ProductPurchaseDecision.PurchaseGranted -- a retried receipt, already stored
		end
		if grantPurchase(player, item, purchaseId) then
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	MarketplaceService.PromptGamePassPurchaseFinished:Connect(
		function(player: Player, passId: number, purchased: boolean)
			local itemId = passItem[passId]
			local item = if itemId then ShopConfig.GetItem(itemId) else nil
			if purchased and item and not PlayerProfileService.Owns(player, item.Id) then
				-- Ownership is re-checked on every join, so a failed save here is recovered later.
				grantPurchase(player, item, nil)
			end
		end
	)

	actionRemote.OnServerEvent:Connect(function(player: Player, action: unknown, itemId: unknown)
		if typeof(action) ~= "string" or #action > 12 then
			return
		end
		if itemId ~= nil and (typeof(itemId) ~= "string" or #itemId > 40) then
			return
		end
		if not limiter:check(player) then
			return
		end
		handleAction(player, action, itemId :: string?)
	end)

	PlayerProfileService.Loaded:Connect(onProfileLoaded)
	MissionService.Changed:Connect(function(player: Player, completedId: string?)
		if completedId then
			checkStarUnlocks(player)
			queueSend(player, { kind = "MissionDone", missionId = completedId })
		else
			queueSend(player, nil)
		end
	end)
	Players.PlayerAdded:Connect(function(player: Player)
		cosmeticConnections[player] = player.CharacterAdded:Connect(function(character: Model)
			applyCosmetics(player, character)
		end)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		local connection = cosmeticConnections[player]
		if connection then
			connection:Disconnect()
			cosmeticConnections[player] = nil
		end
		pendingSend[player] = nil
		limiter:clear(player)
	end)
	for _, player in Players:GetPlayers() do
		cosmeticConnections[player] = player.CharacterAdded:Connect(function(character: Model)
			applyCosmetics(player, character)
		end)
		if PlayerProfileService.IsAvailable(player) then
			onProfileLoaded(player)
		end
	end

	-- Coalesced state pushes (at most one per player per second).
	while true do
		task.wait(1)
		local batch: { { player: Player, notice: Types.HubNotice? } } = {}
		for player, value in pendingSend do
			table.insert(
				batch,
				{ player = player, notice = if typeof(value) == "table" then value else nil }
			)
		end
		table.clear(pendingSend)
		for _, item in batch do
			if item.player.Parent then
				sendNow(item.player, item.notice)
			end
		end
	end
end

return ShopService
