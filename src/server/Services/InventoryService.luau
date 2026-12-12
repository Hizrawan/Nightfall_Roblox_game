--!strict
-- InventoryService (GDD Bab 6.4, 19.3.7): server-side bag and hotbar, the only door for item
-- mutations. Every operation is synchronous (no yields), so two operations can never
-- interleave. Inventories live in server memory keyed by UserId and are wiped with the session
-- (Reset); they survive a player leaving so a reconnect inside the session keeps its items.
-- Resources only use bag slots; tools prefer the hotbar. Not yet implemented: the InventoryMove
-- and InventoryDrop remotes (drop needs LootService, M9; moving needs the inventory UI, M17).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)

type Kind = "slots" | "hotbar"

local BAG_SLOTS = GameConfig.Inventory.BagSlots
local HOTBAR_SLOTS = GameConfig.Inventory.HotbarSlots

local inventories: { [number]: Types.InventoryData } = {}
local flushPending: { [number]: boolean } = {}
local changedRemote: RemoteEvent
local requestRemote: RemoteEvent
local snapshotLimiter = RateLimiter.new(5, 10)

local InventoryService = {}

-- Fires (player: Player) after any change to that player's inventory.
InventoryService.Changed = Signal.new()

local function newInventory(): Types.InventoryData
	return { slots = {}, hotbar = {}, capacity = BAG_SLOTS }
end

local function inventoryOf(player: Player): Types.InventoryData
	local existing = inventories[player.UserId]
	if existing then
		return existing
	end
	local created = newInventory()
	inventories[player.UserId] = created
	return created
end

local function listFor(inv: Types.InventoryData, kind: Kind): { [number]: Types.ItemStack? }
	return if kind == "slots" then inv.slots else inv.hotbar
end

local function sizeFor(kind: Kind): number
	return if kind == "slots" then BAG_SLOTS else HOTBAR_SLOTS
end

type SlotList = { list: { [number]: Types.ItemStack? }, size: number }

-- The two slot lists in search order (hotbar first for tools, bag first otherwise).
local function listsOf(inv: Types.InventoryData, hotbarFirst: boolean): { SlotList }
	local bag: SlotList = { list = inv.slots, size = BAG_SLOTS }
	local hotbar: SlotList = { list = inv.hotbar, size = HOTBAR_SLOTS }
	return if hotbarFirst then { hotbar, bag } else { bag, hotbar }
end

local function toPayload(inv: Types.InventoryData): Types.InventoryPayload
	local slots: { Types.ItemStack | false } = {}
	for index = 1, BAG_SLOTS do
		local stack = inv.slots[index]
		slots[index] = if stack
			then { id = stack.id, qty = stack.qty, durability = stack.durability }
			else false
	end
	local hotbar: { Types.ItemStack | false } = {}
	for index = 1, HOTBAR_SLOTS do
		local stack = inv.hotbar[index]
		hotbar[index] = if stack
			then { id = stack.id, qty = stack.qty, durability = stack.durability }
			else false
	end
	return { capacity = BAG_SLOTS, slots = slots, hotbar = hotbar }
end

-- Coalesces several mutations in one frame into a single remote.
local function markDirty(player: Player)
	InventoryService.Changed:Fire(player)
	local userId = player.UserId
	if flushPending[userId] then
		return
	end
	flushPending[userId] = true
	task.defer(function()
		flushPending[userId] = nil
		if player.Parent == Players then
			changedRemote:FireClient(player, toPayload(inventoryOf(player)))
		end
	end)
end

-- Free room for an item: partial stacks plus empty slots (bag only for resources).
local function roomFor(inv: Types.InventoryData, def: ItemConfig.ItemDef): number
	if def.StackSize > 1 then
		local room = 0
		for index = 1, BAG_SLOTS do
			local stack = inv.slots[index]
			if stack == nil then
				room += def.StackSize
			elseif stack.id == def.Id then
				room += def.StackSize - stack.qty
			end
		end
		return room
	end
	-- Non-stackable: one per empty slot, hotbar and bag.
	local room = 0
	for index = 1, HOTBAR_SLOTS do
		if inv.hotbar[index] == nil then
			room += 1
		end
	end
	for index = 1, BAG_SLOTS do
		if inv.slots[index] == nil then
			room += 1
		end
	end
	return room
end

function InventoryService.Init()
	changedRemote = Remotes.get("InventoryChanged")
	requestRemote = Remotes.get("RequestInventory")
end

function InventoryService.Start()
	requestRemote.OnServerEvent:Connect(function(player: Player)
		-- Takes no arguments, so only rate limiting is needed.
		if not snapshotLimiter:check(player) then
			return
		end
		changedRemote:FireClient(player, toPayload(inventoryOf(player)))
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		snapshotLimiter:clear(player)
	end)
end

function InventoryService.Snapshot(player: Player): Types.InventoryPayload
	return toPayload(inventoryOf(player))
end

function InventoryService.SendSnapshot(player: Player)
	changedRemote:FireClient(player, toPayload(inventoryOf(player)))
end

-- True if the whole quantity fits right now.
function InventoryService.CanAdd(player: Player, itemId: string, qty: number): boolean
	local def = ItemConfig.Get(itemId)
	if not def or qty ~= math.floor(qty) or qty <= 0 then
		return false
	end
	return roomFor(inventoryOf(player), def) >= qty
end

-- Adds as much as fits and returns how many were added (0..qty). Callers that need
-- all-or-nothing check CanAdd first; nothing is ever deleted when the bag is full.
function InventoryService.AddItem(player: Player, itemId: string, qty: number): number
	local def = ItemConfig.Get(itemId)
	if not def or qty ~= math.floor(qty) or qty <= 0 then
		return 0
	end
	local inv = inventoryOf(player)
	local remaining = qty

	if def.StackSize > 1 then
		-- Top up existing stacks first, then open empty bag slots.
		for index = 1, BAG_SLOTS do
			local stack = inv.slots[index]
			if
				remaining > 0
				and stack ~= nil
				and stack.id == def.Id
				and stack.qty < def.StackSize
			then
				local take = math.min(remaining, def.StackSize - stack.qty)
				stack.qty += take
				remaining -= take
			end
		end
		for index = 1, BAG_SLOTS do
			if remaining > 0 and inv.slots[index] == nil then
				local take = math.min(remaining, def.StackSize)
				inv.slots[index] = { id = def.Id, qty = take }
				remaining -= take
			end
		end
	else
		for _, entry in listsOf(inv, true) do
			for index = 1, entry.size do
				if remaining > 0 and entry.list[index] == nil then
					entry.list[index] = { id = def.Id, qty = 1, durability = def.MaxDurability }
					remaining -= 1
				end
			end
		end
	end

	local added = qty - remaining
	if added > 0 then
		markDirty(player)
	end
	return added
end

function InventoryService.CountItem(player: Player, itemId: string): number
	local inv = inventoryOf(player)
	local total = 0
	for _, entry in listsOf(inv, false) do
		for index = 1, entry.size do
			local stack = entry.list[index]
			if stack and stack.id == itemId then
				total += stack.qty
			end
		end
	end
	return total
end

-- items: { [itemId]: quantity }. True only if every entry is present.
function InventoryService.HasItems(player: Player, items: { [string]: number }): boolean
	for itemId, qty in items do
		if
			qty ~= math.floor(qty)
			or qty <= 0
			or InventoryService.CountItem(player, itemId) < qty
		then
			return false
		end
	end
	return true
end

-- All-or-nothing removal. Returns false (and changes nothing) if the items are not all there.
function InventoryService.RemoveItem(player: Player, itemId: string, qty: number): boolean
	if qty ~= math.floor(qty) or qty <= 0 or InventoryService.CountItem(player, itemId) < qty then
		return false
	end
	local inv = inventoryOf(player)
	local remaining = qty
	for _, entry in listsOf(inv, false) do
		for index = 1, entry.size do
			local stack = entry.list[index]
			if remaining > 0 and stack ~= nil and stack.id == itemId then
				local take = math.min(remaining, stack.qty)
				stack.qty -= take
				remaining -= take
				if stack.qty <= 0 then
					entry.list[index] = nil
				end
			end
		end
	end
	markDirty(player)
	return true
end

-- Highest tier of a `toolClass` tool in the hotbar, or nil if none. Until equipping exists
-- (combat/HUD milestones) the hotbar stands in for "tools in hand".
function InventoryService.GetBestToolTier(player: Player, toolClass: string): number?
	local inv = inventoryOf(player)
	local best: number? = nil
	for index = 1, HOTBAR_SLOTS do
		local stack = inv.hotbar[index]
		local def = if stack then ItemConfig.Get(stack.id) else nil
		if def and def.ToolClass == toolClass then
			local tier = def.Tier or 1
			if best == nil or tier > best then
				best = tier
			end
		end
	end
	return best
end

-- Swaps two slots, or merges them when both hold the same stackable item. Indices are
-- validated here, so a client-supplied slot can be passed straight in.
function InventoryService.MoveItem(
	player: Player,
	fromKind: Kind,
	fromIndex: number,
	toKind: Kind,
	toIndex: number
): boolean
	if
		(fromKind ~= "slots" and fromKind ~= "hotbar") or (toKind ~= "slots" and toKind ~= "hotbar")
	then
		return false
	end
	if
		fromIndex ~= math.floor(fromIndex)
		or toIndex ~= math.floor(toIndex)
		or fromIndex < 1
		or toIndex < 1
		or fromIndex > sizeFor(fromKind)
		or toIndex > sizeFor(toKind)
		or (fromKind == toKind and fromIndex == toIndex)
	then
		return false
	end

	local inv = inventoryOf(player)
	local fromList = listFor(inv, fromKind)
	local toList = listFor(inv, toKind)
	local source = fromList[fromIndex]
	if not source then
		return false
	end
	local target = toList[toIndex]
	local def = ItemConfig.Get(source.id)
	if not def then
		return false
	end

	if target and target.id == source.id and def.StackSize > 1 then
		local take = math.min(source.qty, def.StackSize - target.qty)
		target.qty += take
		source.qty -= take
		if source.qty <= 0 then
			fromList[fromIndex] = nil
		end
	else
		fromList[fromIndex] = target
		toList[toIndex] = source
	end
	markDirty(player)
	return true
end

function InventoryService.Clear(player: Player)
	inventories[player.UserId] = newInventory()
	markDirty(player)
end

-- Drops every inventory (session wipe).
function InventoryService.Reset()
	table.clear(inventories)
	for _, player in Players:GetPlayers() do
		markDirty(player)
	end
end

return InventoryService
