--!strict
-- InventoryUI: the hotbar (always there in a session) and the bag (button or B). Items are pictures; one click
-- does the obvious thing: hold a tool, wear armor, eat, drink, bandage, put a station down. Display only: it
-- renders InventoryController state and sends requests, the server decides.

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local ArmorConfig = require(ReplicatedStorage.Shared.ArmorConfig)
local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local CombatAnim = require(script.Parent.CombatAnim)
local CraftingController = require(script.Parent.CraftingController)
local BuildController = require(script.Parent.BuildController)
local HudKit = require(script.Parent.HudKit)
local InventoryController = require(script.Parent.InventoryController)
local ItemIcon = require(script.Parent.ItemIcon)
local PhaseController = require(script.Parent.PhaseController)
local ResourceController = require(script.Parent.ResourceController)
local PadInput = require(script.Parent.PadInput)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local make = UIKit.make

local PANEL = "Bag"
local HOTBAR_SLOTS = 5
local COLUMNS = 5
local GAP = HudKit.GAP
local SLOT = HudKit.SLOT
local HEAD = if UIKit.isTouch() then 76 else 50 -- the close button is bigger on touch
local ARMOR_W = 104 -- left column of the bag
local CONSUMABLES: { [string]: boolean } = { Food = true, Water = true, Bandage = true }

local root: any
local bag: any
local bagGrid: any
local armorSlot: any
local armorLabel: any
local hintLabel: any
local hotbar: { any } = {}
local bagSlots: { any } = {}
local lastSelected = 0

local InventoryUI = {}

local function makeSlot(parent: Instance, order: number, key: string?): any
	local slot = make("TextButton", {
		LayoutOrder = order,
		Size = UDim2.fromOffset(SLOT, SLOT),
		BackgroundColor3 = UIKit.COLOR_CARD,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
	}, parent)
	UIKit.corner(slot, 10)
	UIKit.stroke(slot, UIKit.COLOR_EDGE, 1, 0.4)
	ItemIcon.new(slot, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.86, 0.86),
		ZIndex = 2,
	})
	-- Only for an item without a model.
	local fallback = UIKit.makeLabel("", slot, {
		Name = "Fallback",
		Position = UDim2.fromOffset(4, 14),
		Size = UDim2.new(1, -8, 1, -28),
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	make("UITextSizeConstraint", { MaxTextSize = 11 }, fallback)
	HudKit.countLabel(slot)
	-- Durability: a thin line that shortens and turns red.
	local wear = make("Frame", {
		Name = "Wear",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 7, 1, -4),
		Size = UDim2.new(1, -14, 0, 3),
		BackgroundColor3 = UIKit.COLOR_SUCCESS,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 3,
	}, slot)
	UIKit.corner(wear, 2)
	if key then
		HudKit.keyChip(slot, key, "") -- a controller steps through the slots
	end
	UIKit.hover(slot, UIKit.COLOR_CARD, UIKit.COLOR_CARD_HOVER, UIKit.COLOR_ACCENT_SOFT)
	return slot
end

local function fillSlot(slot: any, stack: Types.ItemStack | false)
	local id = if stack then stack.id else nil
	local drawn = ItemIcon.set(slot.Icon, id)
	slot.Fallback.Text = if id and not drawn then Locale.get("item." .. id) else ""
	slot.Count.Text = if stack and stack.qty > 1 then tostring(stack.qty) else ""
	local def = if id then ItemConfig.Get(id) else nil
	local share = 1
	if stack and stack.durability and def and def.MaxDurability then
		share = math.clamp(stack.durability / def.MaxDurability, 0, 1)
	end
	slot.Wear.Visible = share < 1
	slot.Wear.Size = UDim2.new(share, -14 * share, 0, 3)
	slot.Wear.BackgroundColor3 = UIKit.COLOR_DANGER:Lerp(UIKit.COLOR_SUCCESS, share)
end

local function highlight(slot: any, on: boolean)
	local stroke = slot:FindFirstChildOfClass("UIStroke")
	stroke.Color = if on then UIKit.COLOR_GOLD_BRIGHT else UIKit.COLOR_EDGE
	stroke.Thickness = if on then 2.5 else 1
	stroke.Transparency = if on then 0 else 0.4
end

local function describe(id: string): string
	local name = Locale.get("item." .. id)
	local armor = ArmorConfig.Get(id)
	if armor then
		return `{name}  -{math.round(armor.Reduction * 100)}% damage`
	end
	return name
end

local function useItem(def: ItemConfig.ItemDef)
	if CONSUMABLES[def.Id] then
		Remotes.get("ConsumeItem"):FireServer(def.Id)
	elseif def.StationType then
		CraftingController.PlaceStation(def.Id)
	elseif def.Id == "ClaimFlag" then
		UIState.set("panel", "Base")
	else
		HudKit.message(describe(def.Id))
	end
end

local function useBagSlot(index: number)
	local stack = InventoryController.GetState().slots[index]
	local def = if stack then ItemConfig.Get(stack.id) else nil
	if not def then
		return
	end
	if def.Kind == "Armor" or def.Kind == "Tool" or def.Kind == "Weapon" then
		Remotes.get("EquipFromBag"):FireServer(index)
	else
		useItem(def)
	end
end

local function toggleHotbar(index: number)
	local state = InventoryController.GetState()
	local stack = state.hotbar[index]
	local def = if stack then ItemConfig.Get(stack.id) else nil
	if def and def.Kind == "Placeable" then
		useItem(def)
	elseif def then
		Remotes.get("HotbarSelect"):FireServer(if state.selected == index then 0 else index)
	end
end

-- Controller: the next slot with something to hold. Counted from the last press, because the server answers later.
local steppedTo, steppedAt = 0, 0
local function stepHotbar(by: number)
	local state = InventoryController.GetState()
	local from = if os.clock() - steppedAt < 0.6 then steppedTo else (state.selected or 0)
	if from == 0 and by < 0 then
		from = 1
	end
	for count = 1, HOTBAR_SLOTS do
		local index = (from - 1 + by * count) % HOTBAR_SLOTS + 1
		local stack = state.hotbar[index]
		local def = if stack then ItemConfig.Get(stack.id) else nil
		if def and def.Kind ~= "Placeable" then
			if index ~= from then
				steppedTo, steppedAt = index, os.clock()
				Remotes.get("HotbarSelect"):FireServer(index)
			end
			return
		end
	end
end

local function addBagSlot(index: number)
	local slot = makeSlot(bagGrid, index)
	bagSlots[index] = slot
	slot.Activated:Connect(function()
		useBagSlot(index)
	end)
	local function tell()
		local stack = InventoryController.GetState().slots[index]
		hintLabel.Text = if stack then describe(stack.id) else Locale.get("inv.hint")
	end
	slot.MouseEnter:Connect(tell)
	slot.SelectionGained:Connect(tell)
end

local function render()
	local state = InventoryController.GetState()
	-- L12: the bag can grow (Forager).
	local capacity = if state.capacity > 0 then state.capacity else 20
	for index = #bagSlots, capacity + 1, -1 do
		bagSlots[index]:Destroy()
		bagSlots[index] = nil
	end
	for index = #bagSlots + 1, capacity do
		addBagSlot(index)
	end
	local rows = math.ceil(capacity / COLUMNS)
	bag.Size =
		UDim2.fromOffset(ARMOR_W + COLUMNS * (SLOT + GAP) + 26, rows * (SLOT + GAP) + HEAD + 34)

	for index, slot in hotbar do
		fillSlot(slot, state.hotbar[index] or false)
		highlight(slot, state.selected == index)
	end
	for index, slot in bagSlots do
		fillSlot(slot, state.slots[index] or false)
	end
	local armor = state.armor
	fillSlot(armorSlot, armor)
	highlight(armorSlot, armor ~= false)
	local spec = if armor then ArmorConfig.Get(armor.id) else nil
	armorLabel.Text = if spec
		then Locale.format("inv.armorOn", math.round(spec.Reduction * 100))
		else Locale.get("inv.armorNone")

	-- The held tool follows the server's selection (local player only).
	local held = if state.selected > 0 then state.hotbar[state.selected] else false
	local def = if held then ItemConfig.Get(held.id) else nil
	CombatAnim.SetHeld(
		if held and def and (def.Kind == "Tool" or def.Kind == "Weapon") then held.id else nil
	)
	if held and state.selected ~= lastSelected then
		HudKit.message(describe(held.id), false, 1.2)
	end
	lastSelected = state.selected
end

local function setBag(open: boolean)
	bag.Visible = open and root.Visible
	if bag.Visible then
		hintLabel.Text = Locale.get("inv.hint")
		UIState.set("panel", PANEL)
	end
end

local function renderVisibility()
	root.Visible = PhaseController.GetSessionState() == "InSession"
	if not root.Visible then
		bag.Visible = false
	end
end

local function build()
	local gui = make("ScreenGui", {
		Name = "RAXInventory",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 4,
	}, nil)
	UIKit.applyScale(gui)
	root = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
	}, gui)

	local shelf = make("Frame", {
		Name = "Hotbar",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -HudKit.BOTTOM),
		Size = UDim2.fromOffset(HudKit.BAR_W, HudKit.BAR_H),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
	}, root)
	HudKit.Shelf = shelf
	UIKit.corner(shelf, 14)
	UIKit.goldStroke(shelf, 1.2, 0.35)
	UIKit.hList(shelf, GAP, { HorizontalAlignment = Enum.HorizontalAlignment.Center })
	for index = 1, HOTBAR_SLOTS do
		local slot = makeSlot(shelf, index, tostring(index))
		hotbar[index] = slot
		HudKit.Buttons["Slot" .. index] = slot
		slot.Activated:Connect(function()
			toggleHotbar(index)
		end)
	end

	local button = HudKit.button(root, "BagButton", "LootBag", "B", function()
		setBag(not bag.Visible)
	end, "Bag")
	HudKit.place(button, "right", 0)

	bag = make("Frame", {
		Name = "Bag",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -HudKit.MESSAGE_Y - 34),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BorderSizePixel = 0,
		Visible = false,
	}, HudKit.panelGui("RAXBag"))
	UIKit.gilded(bag)
	UIKit.heading(bag, Locale.get("inv.title"), {
		Position = UDim2.fromOffset(16, 10),
		Size = UDim2.new(1, -80, 0, 26),
	})
	local close = UIKit.closeButton(bag, function()
		setBag(false)
	end)
	PadInput.removePanel(bag)
	PadInput.addPanel({
		frame = bag,
		close = function()
			setBag(false)
		end,
		first = function(): GuiObject?
			return bagSlots[1]
		end,
		open = true, -- down to the hotbar
	})
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -8, 0, 8)

	-- Worn armor on the left.
	armorSlot = makeSlot(bag, 0)
	armorSlot.Size = UDim2.fromOffset(84, 96)
	armorSlot.Position = UDim2.fromOffset(14, HEAD)
	armorSlot.Activated:Connect(function()
		Remotes.get("EquipFromBag"):FireServer(0)
	end)
	armorLabel = UIKit.makeLabel("", bag, {
		Position = UDim2.fromOffset(10, HEAD + 100),
		Size = UDim2.fromOffset(92, 52),
		TextScaled = false,
		TextSize = 12,
		TextWrapped = true,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Top,
	})

	bagGrid = make("Frame", {
		Position = UDim2.fromOffset(ARMOR_W + 10, HEAD),
		Size = UDim2.new(1, -ARMOR_W - 20, 1, -HEAD - 26),
		BackgroundTransparency = 1,
	}, bag)
	make("UIGridLayout", {
		CellSize = UDim2.fromOffset(SLOT, SLOT),
		CellPadding = UDim2.fromOffset(GAP, GAP),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, bagGrid)
	hintLabel = UIKit.makeLabel("", bag, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, ARMOR_W + 10, 1, -8),
		Size = UDim2.new(1, -ARMOR_W - 20, 0, 18),
		TextScaled = false,
		TextSize = 13,
		TextColor3 = UIKit.COLOR_MUTED,
	})

	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

function InventoryUI.Start()
	build()
	InventoryController.Changed:Connect(render)
	PhaseController.SessionChanged:Connect(renderVisibility)
	ResourceController.Feedback:Connect(function(payload: Types.GatherFeedbackPayload)
		HudKit.message(ResourceController.Describe(payload), not payload.ok)
	end)
	PadInput.on("Bag", function()
		if Players.LocalPlayer:GetAttribute("Carrying") == nil then -- else B puts the player down (DownUI)
			setBag(true)
		end
	end)
	PadInput.on("PreviousTool", function()
		stepHotbar(-1)
	end)
	PadInput.on("NextTool", function()
		stepHotbar(1)
	end)
	UIState.track(PANEL, bag)
	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" and value ~= PANEL then
			bag.Visible = false
		end
	end)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed or not root.Visible then
			return
		end
		if input.KeyCode == Enum.KeyCode.B then
			setBag(not bag.Visible)
			return
		end
		local index = input.KeyCode.Value - Enum.KeyCode.One.Value + 1
		if index >= 1 and index <= HOTBAR_SLOTS and not BuildController.IsActive() then
			toggleHotbar(index)
		end
	end)
	-- The pictures can arrive after the first snapshot.
	task.spawn(function()
		local icons = ReplicatedStorage:WaitForChild("ItemIcons")
		task.wait(1)
		render()
		ContentProvider:PreloadAsync({ icons, ReplicatedStorage:FindFirstChild("WeaponModels") })
	end)
	render()
	renderVisibility()
end

return InventoryUI
