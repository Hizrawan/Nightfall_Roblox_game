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
local ClassModifiers = require(ServerScriptService.Systems.ClassModifiers)

type Kind = "slots" | "hotbar"

local BAG_SLOTS = GameConfig.Inventory.BagSlots
local HOTBAR_SLOTS = GameConfig.Inventory.HotbarSlots

local inventories: { [number]: Types.InventoryData } = {}
local flushPending: { [number]: boolean } = {}
local changedRemote: RemoteEvent
local requestRemote: RemoteEvent
local selectRemote: RemoteEvent
local snapshotLimiter = RateLimiter.new(5, 10)
local selectLimiter = RateLimiter.new(10, 5)

local InventoryService = {}

-- Fires (player: Player) after any change to that player's inventory.
InventoryService.Changed = Signal.new()

local function newInventory(): Types.InventoryData
	return { slots = {}, hotbar = {}, capacity = BAG_SLOTS }
end

-- L12: the Forager class adds bag slots. A filled slot is never cut off.
local function fitCapacity(player: Player, inv: Types.InventoryData)
	local capacity = BAG_SLOTS + math.floor(ClassModifiers.Get(player, "BagSlots"))
	for index in inv.slots do
		capacity = math.max(capacity, index)
	end
	inv.capacity = capacity
end

local function inventoryOf(player: Player): Types.InventoryData
	local inv = inventories[player.UserId]
	if not inv then
		inv = newInventory()
		inventories[player.UserId] = inv
	end
	fitCapacity(player, inv)
	return inv
end

local function listFor(inv: Types.InventoryData, kind: Kind): { [number]: Types.ItemStack? }
	return if kind == "slots" then inv.slots else inv.hotbar
end

local function sizeFor(inv: Types.InventoryData, kind: Kind): number
	return if kind == "slots" then inv.capacity else HOTBAR_SLOTS
end

type SlotList = { list: { [number]: Types.ItemStack? }, size: number }

-- The two slot lists in search order (hotbar first for tools, bag first otherwise).
local function listsOf(inv: Types.InventoryData, hotbarFirst: boolean): { SlotList }
	local bag: SlotList = { list = inv.slots, size = inv.capacity }
	local hotbar: SlotList = { list = inv.hotbar, size = HOTBAR_SLOTS }
	return if hotbarFirst then { hotbar, bag } else { bag, hotbar }
end

-- Equipped hotbar slot per UserId (0 = nothing held). Kept separate from the inventory so a
-- selection never mutates item data; it is dropped when the slot empties or the player leaves.
local selected: { [number]: number } = {}

-- The selection as it really is right now: an index pointing at an empty slot reads as 0, so a
-- tool that broke can never stay "held".
local function equippedIndex(userId: number, inv: Types.InventoryData): number
	local index = selected[userId]
	if index and inv.hotbar[index] then
		return index
	end
	return 0
end

local function selectedRef(player: Player): Types.InventoryItemRef?
	local inv = inventoryOf(player)
	local index = equippedIndex(player.UserId, inv)
	local stack = if index > 0 then inv.hotbar[index] else nil
	if not stack then
		return nil
	end
	return { id = stack.id, kind = "hotbar", index = index }
end

local function toPayload(player: Player): Types.InventoryPayload
	local inv = inventoryOf(player)
	local slots: { Types.ItemStack | false } = {}
	for index = 1, inv.capacity do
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
	return {
		capacity = inv.capacity,
		slots = slots,
		hotbar = hotbar,
		selected = equippedIndex(player.UserId, inv),
	}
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
			changedRemote:FireClient(player, toPayload(player))
		end
	end)
end

-- Free room for an item: partial stacks plus empty slots (bag only for resources).
local function roomFor(inv: Types.InventoryData, def: ItemConfig.ItemDef): number
	if def.StackSize > 1 then
		local room = 0
		for index = 1, inv.capacity do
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
	for index = 1, inv.capacity do
		if inv.slots[index] == nil then
			room += 1
		end
	end
	return room
end

function InventoryService.Init()
	changedRemote = Remotes.get("InventoryChanged")
	requestRemote = Remotes.get("RequestInventory")
	selectRemote = Remotes.get("HotbarSelect")
end

function InventoryService.Start()
	requestRemote.OnServerEvent:Connect(function(player: Player)
		-- Takes no arguments, so only rate limiting is needed.
		if not snapshotLimiter:check(player) then
			return
		end
		changedRemote:FireClient(player, toPayload(player))
	end)

	-- Equip a hotbar slot (GDD 16 hotbar): the slot is held in hand until another is picked or
	-- this one is picked again (index 0). The server validates the index and the slot contents.
	selectRemote.OnServerEvent:Connect(function(player: Player, index: unknown)
		if typeof(index) ~= "number" or index ~= (index :: number) then
			return
		end
		if not selectLimiter:check(player) then
			return
		end
		local wanted = math.floor(index :: number)
		if wanted ~= 0 and (wanted < 1 or wanted > HOTBAR_SLOTS) then
			return
		end
		local inv = inventoryOf(player)
		if wanted ~= 0 and not inv.hotbar[wanted] then
			-- An empty slot is not a tool: ignore it instead of equipping nothing.
			return
		end
		if equippedIndex(player.UserId, inv) == wanted then
			return
		end
		selected[player.UserId] = wanted
		markDirty(player)
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		snapshotLimiter:clear(player)
		selectLimiter:clear(player)
		selected[player.UserId] = nil
	end)
end

function InventoryService.Snapshot(player: Player): Types.InventoryPayload
	return toPayload(player)
end

function InventoryService.SendSnapshot(player: Player)
	changedRemote:FireClient(player, toPayload(player))
end

-- True if the whole quantity fits right now.
function InventoryService.CanAdd(player: Player, itemId: string, qty: number): boolean
	local def = ItemConfig.Get(itemId)
	if not def or qty ~= math.floor(qty) or qty <= 0 then
		return false
	end
	return roomFor(inventoryOf(player), def) >= qty
end

-- Adds as much as fits to `inv` and returns how many were added (0..qty). Pure data change:
-- callers decide about markDirty.
local function addTo(inv: Types.InventoryData, def: ItemConfig.ItemDef, qty: number): number
	local remaining = qty

	if def.StackSize > 1 then
		-- Top up existing stacks first, then open empty bag slots.
		for index = 1, inv.capacity do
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
		for index = 1, inv.capacity do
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

	return qty - remaining
end

local function countIn(inv: Types.InventoryData, itemId: string): number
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

-- Removes `qty` of an item from `inv`. The caller has already checked that enough exist.
local function removeFrom(inv: Types.InventoryData, itemId: string, qty: number)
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
end

local function cloneInventory(inv: Types.InventoryData): Types.InventoryData
	local copy = newInventory()
	copy.capacity = inv.capacity
	for index = 1, inv.capacity do
		local stack = inv.slots[index]
		if stack then
			copy.slots[index] = { id = stack.id, qty = stack.qty, durability = stack.durability }
		end
	end
	for index = 1, HOTBAR_SLOTS do
		local stack = inv.hotbar[index]
		if stack then
			copy.hotbar[index] = { id = stack.id, qty = stack.qty, durability = stack.durability }
		end
	end
	return copy
end

-- Adds as much as fits and returns how many were added (0..qty). Callers that need
-- all-or-nothing check CanAdd first; nothing is ever deleted when the bag is full.
function InventoryService.AddItem(player: Player, itemId: string, qty: number): number
	local def = ItemConfig.Get(itemId)
	if not def or qty ~= math.floor(qty) or qty <= 0 then
		return 0
	end
	local added = addTo(inventoryOf(player), def, qty)
	if added > 0 then
		markDirty(player)
	end
	return added
end

function InventoryService.CountItem(player: Player, itemId: string): number
	return countIn(inventoryOf(player), itemId)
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
	local inv = inventoryOf(player)
	if qty ~= math.floor(qty) or qty <= 0 or countIn(inv, itemId) < qty then
		return false
	end
	removeFrom(inv, itemId, qty)
	markDirty(player)
	return true
end

-- Runs "remove `remove`, then add `addQty` x `addItemId`" on a copy of the inventory. Returns the
-- copy on success, or (nil, reason): UnknownItem, MissingMaterials, InventoryFull. Removing first
-- matters: the ingredients free the slots the result may need.
local function simulateExchange(
	player: Player,
	remove: { [string]: number },
	addItemId: string,
	addQty: number
): (Types.InventoryData?, string?)
	local def = ItemConfig.Get(addItemId)
	if not def or addQty ~= math.floor(addQty) or addQty <= 0 then
		return nil, "UnknownItem"
	end
	local live = inventoryOf(player)
	for itemId, qty in remove do
		if ItemConfig.Get(itemId) == nil or qty ~= math.floor(qty) or qty <= 0 then
			return nil, "UnknownItem"
		end
		if countIn(live, itemId) < qty then
			return nil, "MissingMaterials"
		end
	end
	local copy = cloneInventory(live)
	for itemId, qty in remove do
		removeFrom(copy, itemId, qty)
	end
	if addTo(copy, def, addQty) < addQty then
		return nil, "InventoryFull"
	end
	return copy, nil
end

-- Dry run of Exchange: true if it would succeed right now.
function InventoryService.CanExchange(
	player: Player,
	remove: { [string]: number },
	addItemId: string,
	addQty: number
): (boolean, string?)
	local copy, reason = simulateExchange(player, remove, addItemId, addQty)
	return copy ~= nil, reason
end

-- Atomic swap used by crafting: either every ingredient is removed and the whole result is
-- added, or nothing changes. Synchronous (no yields), so nothing can interleave.
function InventoryService.Exchange(
	player: Player,
	remove: { [string]: number },
	addItemId: string,
	addQty: number
): (boolean, string?)
	local copy, reason = simulateExchange(player, remove, addItemId, addQty)
	if not copy then
		return false, reason
	end
	inventories[player.UserId] = copy
	markDirty(player)
	return true, nil
end

-- Highest tier of a `toolClass` tool the player carries, or nil if none. The equipped hotbar slot
-- wins when it holds a tool of that class (the held tool is what you gather with); otherwise the
-- best tier in the hotbar first, then the bag, so a crafted tool still works when all five hotbar
-- slots are full (moving items between bag and hotbar has no remote yet).
function InventoryService.GetBestToolTier(player: Player, toolClass: string): number?
	local held = selectedRef(player)
	if held then
		local heldDef = ItemConfig.Get(held.id)
		if heldDef and heldDef.ToolClass == toolClass then
			return heldDef.Tier or 1
		end
	end
	local inv = inventoryOf(player)
	local best: number? = nil
	for _, entry in listsOf(inv, true) do
		for index = 1, entry.size do
			local stack = entry.list[index]
			local def = if stack then ItemConfig.Get(stack.id) else nil
			if def and def.ToolClass == toolClass then
				local tier = def.Tier or 1
				if best == nil or tier > best then
					best = tier
				end
			end
		end
	end
	return best
end

-- The equipped hotbar slot (0 = nothing held) and the item in it.
function InventoryService.GetSelectedIndex(player: Player): number
	return equippedIndex(player.UserId, inventoryOf(player))
end

function InventoryService.GetSelectedRef(player: Player): Types.InventoryItemRef?
	return selectedRef(player)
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
		or (fromKind == toKind and fromIndex == toIndex)
	then
		return false
	end

	local inv = inventoryOf(player)
	if fromIndex > sizeFor(inv, fromKind) or toIndex > sizeFor(inv, toKind) then
		return false
	end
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

-- Removes and returns every stack (full loot, GDD Bab 7). One synchronous step, so the items
-- cannot exist both in the inventory and in the caller's loot bag.
function InventoryService.TakeAll(player: Player): { Types.ItemStack }
	local inv = inventoryOf(player)
	local taken: { Types.ItemStack } = {}
	for _, entry in listsOf(inv, true) do
		for index = 1, entry.size do
			local stack = entry.list[index]
			if stack then
				table.insert(taken, stack)
				entry.list[index] = nil
			end
		end
	end
	if #taken > 0 then
		markDirty(player)
	end
	return taken
end

-- Moves as much of `stack` as fits into the inventory, keeping a tool's durability. `stack.qty`
-- is reduced by the amount moved, which is also returned.
function InventoryService.AddStack(player: Player, stack: Types.ItemStack): number
	local def = ItemConfig.Get(stack.id)
	if not def or stack.qty <= 0 then
		return 0
	end
	local inv = inventoryOf(player)
	local moved = 0
	if def.StackSize > 1 then
		moved = addTo(inv, def, stack.qty)
	else
		for _, entry in listsOf(inv, true) do
			for index = 1, entry.size do
				if moved == 0 and entry.list[index] == nil then
					entry.list[index] = { id = stack.id, qty = 1, durability = stack.durability }
					moved = 1
				end
			end
		end
	end
	stack.qty -= moved
	if moved > 0 then
		markDirty(player)
	end
	return moved
end

-- Item ids in the hotbar by slot (read-only view used to pick a weapon).
function InventoryService.GetHotbarIds(player: Player): { [number]: string }
	local ids: { [number]: string } = {}
	for index, stack in inventoryOf(player).hotbar do
		if stack then
			ids[index] = stack.id
		end
	end
	return ids
end

-- Every occupied slot as a small reference, hotbar first then bag (read-only view used to pick
-- the best weapon even when the hotbar is full and the tool sits in the bag).
function InventoryService.GetItemRefs(player: Player): { Types.InventoryItemRef }
	local inv = inventoryOf(player)
	local refs: { Types.InventoryItemRef } = {}
	for index = 1, HOTBAR_SLOTS do
		local stack = inv.hotbar[index]
		if stack then
			table.insert(refs, { id = stack.id, kind = "hotbar", index = index })
		end
	end
	for index = 1, inv.capacity do
		local stack = inv.slots[index]
		if stack then
			table.insert(refs, { id = stack.id, kind = "slots", index = index })
		end
	end
	return refs
end

-- Wears one item stack down; it breaks (disappears) at zero durability. Works for hotbar and bag.
function InventoryService.WearItem(player: Player, kind: Kind, index: number, amount: number)
	local inv = inventoryOf(player)
	local list = listFor(inv, kind)
	local stack = list[index]
	if not stack or stack.durability == nil or amount <= 0 then
		return
	end
	local left = stack.durability - amount
	if left <= 0 then
		list[index] = nil
	else
		stack.durability = left
	end
	markDirty(player)
end

-- Wears a hotbar item down; it breaks (disappears) at zero durability.
function InventoryService.WearHotbar(player: Player, index: number, amount: number)
	InventoryService.WearItem(player, "hotbar", index, amount)
end

function InventoryService.Clear(player: Player)
	inventories[player.UserId] = newInventory()
	selected[player.UserId] = nil
	markDirty(player)
end

-- Drops every inventory (session wipe).
function InventoryService.Reset()
	table.clear(inventories)
	table.clear(selected)
	for _, player in Players:GetPlayers() do
		markDirty(player)
	end
end

return InventoryService
