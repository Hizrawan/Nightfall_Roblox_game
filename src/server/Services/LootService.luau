--!strict
-- LootService (GDD Bab 7, 19.3.8): server-owned loot bags and validated pickup. Items are moved,
-- never copied, and nothing here yields between check and transfer, so two players cannot take
-- the same stack. Bags live under Workspace/Runtime/LootBags, tagged `LootBag`.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local PromptAnchor = require(ServerScriptService.Systems.PromptAnchor)
local ActionAnim = require(ServerScriptService.Systems.ActionAnim)
local GroupService = require(ServerScriptService.Services.GroupService)
local InventoryService = require(ServerScriptService.Services.InventoryService)

local CONFIG = GameConfig.Loot

type Bag = {
	id: number,
	position: Vector3,
	items: { Types.ItemStack },
	part: BasePart, -- prompt anchor (the graybox Part, or the template's primary MeshPart)
	root: Instance, -- what to destroy: the Part itself, or the cloned template Model
	expiresAt: number, -- os.clock time
	groupId: string?, -- only this team may take it (boss loot)
}

local bags: { Bag } = {} -- oldest first
local nextId = 0
local lastPickup: { [Player]: number } = {}
local feedbackRemote: RemoteEvent

local LootService = {}

local function getFolder(): Folder
	local runtime = workspace:FindFirstChild("Runtime") :: Instance
	local folder = runtime:FindFirstChild("LootBags")
	if not folder then
		local created = Instance.new("Folder")
		created.Name = "LootBags"
		created.Parent = runtime
		return created
	end
	return folder :: Folder
end

local function remove(bag: Bag)
	local index = table.find(bags, bag)
	if index then
		table.remove(bags, index)
		bag.root:Destroy()
	end
end

-- A merge pushes `expiresAt` back, so re-check instead of removing on the first timer.
local function expire(bag: Bag)
	local left = bag.expiresAt - os.clock()
	if left > 0 then
		task.delay(left, expire, bag)
	else
		remove(bag)
	end
end

local function countItems(bag: Bag): number
	local total = 0
	for _, stack in bag.items do
		total += stack.qty
	end
	return total
end

local function pickup(player: Player, bag: Bag)
	local now = os.clock()
	if table.find(bags, bag) == nil or now - (lastPickup[player] or 0) < CONFIG.PickupCooldown then
		return
	end
	lastPickup[player] = now
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if
		not humanoid
		or humanoid.Health <= 0
		or not root
		or not root:IsA("BasePart")
		or (root.Position - bag.position).Magnitude > CONFIG.MaxPickupDistance
	then
		return
	end
	if bag.groupId then
		local group = GroupService.GetGroupOf(player)
		if not group or group.id ~= bag.groupId then
			feedbackRemote:FireClient(
				player,
				{ ok = false, taken = 0, remaining = 0, locked = true } :: Types.LootFeedbackPayload
			)
			return
		end
	end
	local taken = 0
	for index = #bag.items, 1, -1 do
		local stack = bag.items[index]
		taken += InventoryService.AddStack(player, stack)
		if stack.qty <= 0 then
			table.remove(bag.items, index)
		end
	end
	local payload: Types.LootFeedbackPayload =
		{ ok = taken > 0, taken = taken, remaining = countItems(bag) }
	feedbackRemote:FireClient(player, payload)
	if taken > 0 then
		ActionAnim.Player(player, "Loot")
	end
	if #bag.items == 0 then
		remove(bag)
	end
end

function LootService.Init()
	feedbackRemote = Remotes.get("LootFeedback")
end

function LootService.Start()
	Players.PlayerRemoving:Connect(function(player: Player)
		lastPickup[player] = nil
	end)
end

-- Creates a bag holding `items` at `position` (merged into a bag that is very close).
function LootService.Drop(position: Vector3, items: { Types.ItemStack }, groupId: string?)
	if #items == 0 then
		return
	end
	for _, bag in bags do
		if
			bag.groupId == groupId
			and (bag.position - position).Magnitude < CONFIG.MergeDistance
		then
			for _, stack in items do
				local merged = false
				for _, existing in bag.items do
					if existing.id == stack.id then
						existing.qty += stack.qty
						merged = true
						break
					end
				end
				if not merged then
					table.insert(bag.items, stack)
				end
			end
			-- expiry is NOT extended: a busy spot must not keep a bag alive forever
			return
		end
	end
	while #bags >= CONFIG.MaxBags do
		warn(`[RAX] loot bag limit reached, removing bag {bags[1].id}`)
		remove(bags[1])
	end

	nextId += 1
	-- A template in ServerStorage.ItemModels.LootBag (PropModelInstaller; no PrimaryPart, WorldPivot
	-- at the bottom-centre, so clone:PivotTo puts the bag's bottom exactly on `position`) wins over
	-- the plain Part bag; the graybox bag's bottom also sits exactly at `position`.
	local part: BasePart
	local root: Instance
	local itemFolder = ServerStorage:FindFirstChild("ItemModels")
	local template = itemFolder and itemFolder:FindFirstChild("LootBag")
	local clone = if template and template:IsA("Model") then template:Clone() else nil
	local anchor = if clone then clone:FindFirstChildWhichIsA("BasePart", true) else nil
	if clone and anchor then
		clone.Name = `LootBag{nextId}`
		for _, descendant in clone:GetDescendants() do
			if descendant:IsA("BasePart") then
				descendant.Anchored = true
				descendant.CanCollide = false
				descendant.CanQuery = false
				descendant.CanTouch = false
			end
		end
		clone:PivotTo(CFrame.new(position))
		part = anchor
		root = clone
	else
		if clone then
			clone:Destroy()
		end
		local grayPart = Instance.new("Part")
		grayPart.Name = `LootBag{nextId}`
		grayPart.Size = Vector3.new(2, 1.5, 2)
		grayPart.Color = Color3.fromRGB(150, 100, 50)
		grayPart.Material = Enum.Material.Fabric
		grayPart.Anchored = true
		grayPart.CanCollide = false
		grayPart.CanQuery = false
		grayPart.Position = position + Vector3.new(0, 0.75, 0)
		part = grayPart
		root = grayPart
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = Locale.get("loot.take")
	prompt.ObjectText = Locale.get("loot.bag")
	prompt.HoldDuration = 0.3
	prompt.MaxActivationDistance = CONFIG.PromptDistance
	prompt.RequiresLineOfSight = false
	PromptAnchor.Above(prompt, root, part)

	local bag: Bag = {
		id = nextId,
		position = part.Position,
		items = items,
		part = part,
		root = root,
		expiresAt = os.clock() + CONFIG.BagDespawn,
		groupId = groupId,
	}
	table.insert(bags, bag)
	prompt.Triggered:Connect(function(player: Player)
		pickup(player, bag)
	end)
	CollectionService:AddTag(root, "LootBag")
	root.Parent = getFolder()

	task.delay(CONFIG.BagDespawn, expire, bag)
end

function LootService.Reset()
	for _, bag in bags do
		bag.root:Destroy()
	end
	table.clear(bags)
	table.clear(lastPickup)
end

return LootService
