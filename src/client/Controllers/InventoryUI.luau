--!strict
-- InventoryUI: hotbar (always visible in a session), bag panel (button or B key) and the
-- gather toast ("+3 Wood", "Bag is full."). Display only: it renders InventoryController state.
--
-- The hotbar is a fantasy action bar: dark glass slots with rarity strips, a key number chip,
-- item name, stack count badge and a bright gold rim on the held slot. Clicking a slot (or
-- pressing 1-5) equips it, the server confirms through InventoryChanged and the equipped slot
-- turns gold and stays held in hand (CombatAnim.SetHeld). Clicking the equipped slot puts it away.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local CombatAnim = require(script.Parent.CombatAnim)
local InventoryController = require(script.Parent.InventoryController)
local PhaseController = require(script.Parent.PhaseController)
local ResourceController = require(script.Parent.ResourceController)
local UIKit = require(script.Parent.UIKit)

local make = UIKit.make

local TOAST_DURATION = 2
local SLOT_SIZE = 58 -- >= 44 px touch target (GDD Bab 16)
local BAG_COLUMNS = 5
local HOTBAR_SLOTS = 5
local HOTBAR_GAP = 6
local SHELF_H = 70
local SHELF_W = HOTBAR_SLOTS * SLOT_SIZE + (HOTBAR_SLOTS - 1) * HOTBAR_GAP + 20

local root: any
local hotbarFrame: any
local bagPanel: any
local bagGrid: any
local toastLabel: any
local toastUntil = 0
local hotbarSlots: { [number]: any } = {}
local selectRemote: RemoteEvent

local InventoryUI = {}

-- Only tools and weapons are worth holding in hand; everything else (resources, placeables)
-- equips for the HUD but shows no prop.
local function heldItemId(itemId: string?): string?
	if not itemId then
		return nil
	end
	local def = ItemConfig.Get(itemId)
	if not def then
		return nil
	end
	return if def.Kind == "Tool" or def.Kind == "Weapon" then itemId else nil
end

local function makeSlot(parent: Instance, order: number, isHotbar: boolean): any
	local slot = make("TextButton", {
		LayoutOrder = order,
		Size = UDim2.fromOffset(SLOT_SIZE, SLOT_SIZE),
		BackgroundColor3 = UIKit.COLOR_CARD,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
	}, parent)
	UIKit.corner(slot, 11)
	UIKit.stroke(slot, UIKit.COLOR_EDGE, 1, 0.35)

	-- Soft top highlight so the slot reads as a polished gem socket.
	local gloss = make("Frame", {
		Name = "Gloss",
		Position = UDim2.fromOffset(1, 1),
		Size = UDim2.new(1, -2, 0, 22),
		BackgroundColor3 = Color3.fromRGB(160, 190, 255),
		BackgroundTransparency = 0.94,
		BorderSizePixel = 0,
		Active = false,
	}, slot)
	UIKit.corner(gloss, 9)

	-- Key number chip in the top-left corner.
	local keyChip = make("TextLabel", {
		Name = "KeyChip",
		Text = tostring(order),
		Position = UDim2.fromOffset(3, 3),
		Size = UDim2.fromOffset(16, 15),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
		Font = UIKit.FONT_STRONG,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
	}, slot)
	UIKit.corner(keyChip, 5)
	UIKit.stroke(keyChip, UIKit.COLOR_TRIM, 1, 0.55)

	-- Stack count badge in the top-right corner.
	local qtyChip = make("Frame", {
		Name = "QtyChip",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -3, 0, 3),
		Size = UDim2.fromOffset(26, 14),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BackgroundTransparency = 0.02,
		BorderSizePixel = 0,
		Visible = false,
	}, slot)
	UIKit.corner(qtyChip, 6)
	UIKit.stroke(qtyChip, UIKit.COLOR_GOLD_DEEP, 1, 0.4)
	make("TextLabel", {
		Name = "QtyLabel",
		Text = "",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Font = UIKit.FONT_STRONG,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextSize = 9,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
	}, qtyChip)

	-- Item name centred under the chips.
	local nameLabel = make("TextLabel", {
		Name = "NameLabel",
		Text = "",
		Position = UDim2.fromOffset(3, 17),
		Size = UDim2.new(1, -6, 1, -23),
		BackgroundTransparency = 1,
		Font = UIKit.FONT_MEDIUM,
		TextColor3 = UIKit.COLOR_TEXT,
		TextScaled = true,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
	}, slot)
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 11, MinTextSize = 7 }, nameLabel)

	-- Thin rarity strip along the bottom edge.
	local rarity = make("Frame", {
		Name = "RarityStrip",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 1, -2),
		Size = UDim2.new(0.55, 0, 0, 2),
		BackgroundColor3 = UIKit.COLOR_MUTED,
		BorderSizePixel = 0,
		Visible = false,
	}, slot)
	UIKit.corner(rarity, 2)

	slot:SetAttribute("Order", order)
	slot:SetAttribute("Hotbar", isHotbar)
	UIKit.hover(slot, UIKit.COLOR_CARD, UIKit.COLOR_CARD_HOVER, UIKit.COLOR_ACCENT_SOFT)
	return slot
end

-- Gold = held in hand; anything else = not in use.
local function applySelection(slot: any, selected: boolean)
	slot.BackgroundColor3 = if selected then Color3.fromRGB(58, 48, 32) else UIKit.COLOR_CARD
	local stroke = slot:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Color = if selected then UIKit.COLOR_GOLD_BRIGHT else UIKit.COLOR_EDGE
		stroke.Thickness = if selected then UIKit.STROKE_SELECTED else UIKit.STROKE
		stroke.Transparency = if selected then 0 else 0.35
	end
	local keyChip = slot:FindFirstChild("KeyChip")
	if keyChip and keyChip:IsA("TextLabel") then
		keyChip.TextColor3 = if selected
			then Color3.fromRGB(255, 250, 235)
			else UIKit.COLOR_GOLD_BRIGHT
		keyChip.BackgroundColor3 = if selected
			then UIKit.COLOR_ACCENT_DEEP
			else UIKit.COLOR_PANEL_DEEP
	end
end

local function renderSlotContent(slot: any, stack: Types.ItemStack | false)
	local nameLabel = slot:FindFirstChild("NameLabel")
	local qtyChip = slot:FindFirstChild("QtyChip")
	local rarity = slot:FindFirstChild("RarityStrip")
	if not (nameLabel and qtyChip and rarity) then
		return
	end
	if not stack then
		nameLabel.Text = ""
		qtyChip.Visible = false
		rarity.Visible = false
		return
	end
	nameLabel.Text = Locale.get("item." .. stack.id)
	if stack.qty > 1 then
		qtyChip.Visible = true
		local qtyLabel = qtyChip:FindFirstChild("QtyLabel")
		if qtyLabel and qtyLabel:IsA("TextLabel") then
			qtyLabel.Text = "x" .. tostring(stack.qty)
		end
	else
		qtyChip.Visible = false
	end
	local def = ItemConfig.Get(stack.id)
	rarity.Visible = true
	rarity.BackgroundColor3 = UIKit.rarityColor(if def then def.Rarity else "Common")
end

local function equip(index: number)
	selectRemote:FireServer(index)
end

local function renderInventory()
	local state = InventoryController.GetState()
	-- L12: the bag can be larger than 20 slots (Forager). Add or remove slot labels to match.
	local capacity = if state.capacity > 0 then state.capacity else 20
	local existing = 0
	for _, child in bagGrid:GetChildren() do
		if child:IsA("GuiObject") then
			if child.LayoutOrder > capacity then
				child:Destroy()
			else
				existing += 1
			end
		end
	end
	for index = existing + 1, capacity do
		makeSlot(bagGrid, index, false)
	end
	local rows = math.ceil(capacity / BAG_COLUMNS)
	local gridWidth = BAG_COLUMNS * SLOT_SIZE + (BAG_COLUMNS - 1) * 6
	bagPanel.Size = UDim2.fromOffset(gridWidth + 20, rows * (SLOT_SIZE + 6) + 46)

	local selected = state.selected or 0
	for index = 1, HOTBAR_SLOTS do
		local slot = hotbarSlots[index]
		if slot then
			local stack = state.hotbar[index] or false
			renderSlotContent(slot, stack)
			applySelection(slot, selected == index and stack ~= false)
		end
	end
	for _, child in bagGrid:GetChildren() do
		if child:IsA("GuiObject") then
			local stack = state.slots[child.LayoutOrder] or false
			renderSlotContent(child, stack)
			applySelection(child, false)
		end
	end

	-- The held tool follows the server's selection (local player only).
	local heldStack = if selected > 0 then state.hotbar[selected] else false
	CombatAnim.SetHeld(heldItemId(if heldStack then heldStack.id else nil))
end

local function renderVisibility()
	local show = PhaseController.GetSessionState() == "InSession"
	root.Visible = show
	if not show then
		bagPanel.Visible = false
	end
end

local function showToast(text: string, isError: boolean)
	toastLabel.Text = text
	toastLabel.TextColor3 = if isError then UIKit.COLOR_ERROR else UIKit.COLOR_GOLD_BRIGHT
	toastLabel.Visible = true
	toastUntil = os.clock() + TOAST_DURATION
end

local function toggleBag()
	bagPanel.Visible = not bagPanel.Visible
end

local function build()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = make("ScreenGui", {
		Name = "RAXInventory",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 4,
	}, nil)
	UIKit.applyScale(gui)
	root = make(
		"Frame",
		{ Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false },
		gui
	)

	-- Glass shelf behind the hotbar slots so they read as one ornate action bar.
	local shelf = make("Frame", {
		Name = "HotbarShelf",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -10),
		Size = UDim2.fromOffset(SHELF_W, SHELF_H),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
	}, root)
	UIKit.glassBody(shelf)
	UIKit.corner(shelf, 16)
	UIKit.goldStroke(shelf, 1.2, 0.4)
	local shelfSheen = make("Frame", {
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -4, 0, 16),
		BackgroundColor3 = Color3.fromRGB(160, 190, 255),
		BackgroundTransparency = 0.94,
		BorderSizePixel = 0,
		Active = false,
	}, shelf)
	UIKit.corner(shelfSheen, 12)

	-- Hotbar slots: bottom centre, lifted 6 px inside the shelf.
	hotbarFrame = make("Frame", {
		Name = "Hotbar",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -16),
		Size = UDim2.fromOffset(HOTBAR_SLOTS * (SLOT_SIZE + HOTBAR_GAP) - HOTBAR_GAP, SLOT_SIZE),
		BackgroundTransparency = 1,
	}, root)
	make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, HOTBAR_GAP),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	}, hotbarFrame)
	for index = 1, HOTBAR_SLOTS do
		local slot = makeSlot(hotbarFrame, index, true)
		hotbarSlots[index] = slot
		slot.Activated:Connect(function()
			local state = InventoryController.GetState()
			local stack = state.hotbar[index] or false
			if not stack then
				return
			end
			equip(if (state.selected or 0) == index then 0 else index)
		end)
	end

	-- Bag button: right of the shelf.
	local bagButton = make("TextButton", {
		Name = "BagButton",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0.5, SHELF_W / 2 + 8, 1, -24),
		Size = UDim2.fromOffset(58, 42),
		BackgroundColor3 = UIKit.COLOR_CARD,
		BorderSizePixel = 0,
		Font = UIKit.FONT_TITLE,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextScaled = true,
		AutoButtonColor = false,
		Text = string.upper(Locale.get("inv.toggle")) .. " [B]",
	}, root)
	UIKit.plaque(bagButton)
	UIKit.hover(bagButton, UIKit.COLOR_PANEL, UIKit.COLOR_CARD_HOVER, UIKit.COLOR_ACCENT_SOFT)
	make("UITextSizeConstraint", { MaxTextSize = 15, MinTextSize = 8 }, bagButton)
	bagButton.Activated:Connect(toggleBag)

	-- Bag panel: ornate glass panel above the hotbar.
	local gridWidth = BAG_COLUMNS * SLOT_SIZE + (BAG_COLUMNS - 1) * 6
	bagPanel = make("Frame", {
		Name = "BagPanel",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -SHELF_H - 18),
		Size = UDim2.fromOffset(gridWidth + 20, 4 * (SLOT_SIZE + 6) + 46),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.04,
		BorderSizePixel = 0,
		Visible = false,
	}, root)
	UIKit.gilded(bagPanel)
	UIKit.makeLabel(string.upper(Locale.get("inv.title")), bagPanel, {
		Position = UDim2.fromOffset(14, 8),
		Size = UDim2.new(1, -28, 0, 22),
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextSize = 17,
	})
	local divider = make("Frame", {
		BackgroundColor3 = UIKit.COLOR_TRIM,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(10, 34),
		Size = UDim2.new(1, -20, 0, 1),
	}, bagPanel)
	UIKit.make("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.5, 0),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, divider)
	bagGrid = make("Frame", {
		Position = UDim2.fromOffset(10, 42),
		Size = UDim2.new(1, -20, 1, -50),
		BackgroundTransparency = 1,
	}, bagPanel)
	make("UIGridLayout", {
		CellSize = UDim2.fromOffset(SLOT_SIZE, SLOT_SIZE),
		CellPadding = UDim2.fromOffset(6, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, bagGrid)
	for index = 1, 20 do
		makeSlot(bagGrid, index, false)
	end

	-- Toast: above the hotbar shelf.
	toastLabel = make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -SHELF_H - 16),
		Size = UDim2.fromOffset(320, 30),
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
		Font = UIKit.FONT_TITLE,
		TextSize = 16,
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BackgroundTransparency = 0.08,
		Visible = false,
	}, root)
	UIKit.corner(toastLabel, 14)
	UIKit.goldStroke(toastLabel, 1, 0.4)
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 16, MinTextSize = 10 }, toastLabel)
	toastLabel.ZIndex = 5

	gui.Parent = playerGui
end

function InventoryUI.Start()
	selectRemote = Remotes.get("HotbarSelect")
	build()

	InventoryController.Changed:Connect(renderInventory)
	PhaseController.SessionChanged:Connect(renderVisibility)
	ResourceController.Feedback:Connect(function(payload: Types.GatherFeedbackPayload)
		showToast(ResourceController.Describe(payload), not payload.ok)
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed then
			return
		end
		if input.KeyCode == Enum.KeyCode.B then
			toggleBag()
			return
		end
		-- 1-5 equip the matching hotbar slot; the same key again puts the tool away.
		local number = input.KeyCode.Name
		if #number == 1 and number >= "1" and number <= "5" then
			local index = tonumber(number) :: number
			local state = InventoryController.GetState()
			local stack = state.hotbar[index] or false
			if not stack then
				return
			end
			equip(if (state.selected or 0) == index then 0 else index)
		end
	end)

	RunService.Heartbeat:Connect(function()
		if toastLabel.Visible and os.clock() >= toastUntil then
			toastLabel.Visible = false
		end
	end)

	renderInventory()
	renderVisibility()
end

return InventoryUI
